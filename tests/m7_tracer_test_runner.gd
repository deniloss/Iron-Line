extends Node
## Headless-проверки M7 (кусок «трассеры + урон по прилёту»):
## TracerFlightTest, MissTracerTest, DamageOnArrivalTest, TracerCompatTest.
## Запуск: godot --headless --path . res://tests/m7_tracer_test_runner.tscn

var _checks: int = 0
var _failures: int = 0
var _units: Array[Unit] = []
var _extras: Array[Node] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	_spawn_ground()
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	await _check_tracer_flight()
	await _check_miss_tracer()
	await _check_damage_on_arrival()
	await _check_tracer_compat()
	await _cleanup_all()


# --- TracerFlightTest ------------------------------------------------------


## Полёт на 4 и 20 м: скорость головы, время полёта, длина стрика, истечение слота.
func _check_tracer_flight() -> void:
	print("TracerFlightTest")
	var tracer: TracerView = TracerView.new()
	add_child(tracer)
	await get_tree().process_frame
	_check(tracer.process_mode == Node.PROCESS_MODE_PAUSABLE, "Трассеры работают в Pausable")
	_check(TracerView.CAPACITY == 512, "Ёмкость кольцевого буфера — 512 слотов")
	_check(tracer.get_active_count() == 0, "Новый буфер трассеров пуст")

	var shooter: Unit = _spawn_unit(null, Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0))
	var target: Unit = _spawn_unit(null, Unit.Team.ENEMY, Vector3(0.0, 0.0, -20.0))
	await get_tree().physics_frame

	var short: Dictionary = await _emit_flight(tracer, shooter, target, 4.0, 1)
	_check(int(short["slot"]) >= 0, "Visual-запрос занимает слот трассера")
	_check(
		is_equal_approx(float(short["travel"]), 4.0 / ShotGeometry.TRACER_SPEED_MPS),
		"Время полёта 4 м — расстояние / 160 (0,025 с)"
	)
	_check(
		(short["head_start"] as Vector3).is_equal_approx(Vector3(0.0, 1.3, 0.0)),
		"Голова стартует в точке выстрела"
	)
	var speed_short: float = _speed_of(short)
	_check(
		speed_short >= 120.0 and speed_short <= 200.0,
		"Смещение головы на 4 м — в 120–200 м/с (%0.1f)" % speed_short
	)
	var streak_short: float = (short["head_end"] as Vector3).distance_to(short["tail_end"])
	_check(absf(streak_short - 1.0) < 0.05, "Длина стрика на 4 м — 1,0 м (%0.2f)" % streak_short)

	await get_tree().physics_frame
	_check(tracer.get_active_count() > 0, "На 4 м трассер ещё виден на следующем кадре")
	var tracer_mesh: ImmediateMesh = tracer.mesh as ImmediateMesh
	_check(
		tracer_mesh != null and tracer_mesh.get_surface_count() > 0,
		"Трассер нарисован в ImmediateMesh"
	)
	for _i: int in 10:
		await get_tree().physics_frame
	_check(tracer.get_active_count() == 0, "После полёта и послесвечения слот свободен")
	_check(
		tracer_mesh == null or tracer_mesh.get_surface_count() == 0,
		"ImmediateMesh очищен после истечения"
	)

	var long: Dictionary = await _emit_flight(tracer, shooter, target, 20.0, 3)
	_check(
		is_equal_approx(float(long["travel"]), 20.0 / ShotGeometry.TRACER_SPEED_MPS),
		"Время полёта 20 м — 0,125 с"
	)
	var speed_long: float = _speed_of(long)
	_check(
		speed_long >= 120.0 and speed_long <= 200.0,
		"Смещение головы на 20 м — в 120–200 м/с (%0.1f)" % speed_long
	)
	var streak_long: float = (long["head_end"] as Vector3).distance_to(long["tail_end"])
	_check(absf(streak_long - 4.0) < 0.1, "Длина стрика на 20 м — 4,0 м (%0.2f)" % streak_long)
	for _i: int in 12:
		await get_tree().physics_frame
	_check(tracer.get_active_count() == 0, "Длинный трассер истекает по flight_time + afterglow")

	tracer.queue_free()
	await get_tree().process_frame
	await _clear_units()


## Ставит трассер в известные точки и меряет смещение головы за `ticks` физкадров.
func _emit_flight(
	tracer: TracerView, shooter: Unit, target: Unit, distance: float, ticks: int
) -> Dictionary:
	var from_position: Vector3 = Vector3(0.0, 1.3, 0.0)
	var to_position: Vector3 = Vector3(0.0, 1.3, -distance)
	var travel: float = ShotGeometry.travel_time(from_position, to_position)
	EventBus.shot_visual_requested.emit(
		shooter, target, from_position, to_position, true, travel
	)
	var slot: int = tracer.find_flight_slot()
	var head_start: Vector3 = tracer.get_head_position(slot)
	var elapsed: float = 0.0
	for _i: int in ticks:
		await get_tree().physics_frame
		elapsed += get_physics_process_delta_time()
	return {
		"slot": slot,
		"travel": travel,
		"head_start": head_start,
		"head_end": tracer.get_head_position(slot),
		"tail_end": tracer.get_tail_position(slot),
		"elapsed": elapsed,
	}


func _speed_of(sample: Dictionary) -> float:
	var elapsed: float = float(sample["elapsed"])
	if elapsed <= 0.0:
		return 0.0
	return (sample["head_start"] as Vector3).distance_to(sample["head_end"]) / elapsed


# --- MissTracerTest --------------------------------------------------------


## Серия промахов: конец и отрезок вне капсулы, оба варианта, подавление по прилёту.
func _check_miss_tracer() -> void:
	print("MissTracerTest")
	var visuals: Array = []
	var impacts: Array = []
	var on_visual: Callable = func(
		_shooter: Unit,
		_target: Unit,
		from_position: Vector3,
		to_position: Vector3,
		hit: bool,
		travel_time: float
	) -> void:
		visuals.append({
			"from": from_position, "to": to_position, "hit": hit, "travel": travel_time
		})
	var on_impact: Callable = func(
		_shooter: Unit, target_unit: Unit, point: Vector3, hit: bool
	) -> void:
		impacts.append({"target": target_unit, "point": point, "hit": hit})
	EventBus.shot_visual_requested.connect(on_visual)
	EventBus.shot_impacted.connect(on_impact)

	var miss_weapon: WeaponProfile = _make_weapon(10.0, 10.0, 30.0, 0.0, 7.0)
	for distance: float in [6.0, 12.0, 20.0]:
		visuals.clear()
		impacts.clear()
		var shooter: Unit = _spawn_unit(
			_make_profile(100.0, miss_weapon), Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0)
		)
		var target: Unit = _spawn_unit(
			_make_profile(100.0, null), Unit.Team.ENEMY, Vector3(0.0, 0.0, -distance)
		)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var fired: bool = false
		for _i: int in 150:
			await get_tree().physics_frame
			if shooter.shots_fired > 0:
				fired = true
				break
		_check(fired, "Промах на %0.0f м: стрелок открывает огонь" % distance)
		if not fired:
			await _clear_units()
			continue
		_check(
			visuals.size() == 1 and impacts.is_empty(),
			"Промах на %0.0f м: visual есть, прилёта ещё нет" % distance
		)
		if visuals.is_empty():
			await _clear_units()
			continue
		var shot: Dictionary = visuals[0]
		var from_point: Vector3 = shot["from"]
		var to_point: Vector3 = shot["to"]
		var travel: float = shot["travel"]
		var target_base: Vector3 = target.global_position
		_check(not bool(shot["hit"]), "Промах на %0.0f м: hit = false" % distance)
		_check(
			ShotGeometry.point_clearance(to_point, target_base) >= ShotGeometry.MIN_CLEARANCE - 0.001,
			"Промах на %0.0f м: конец вне капсулы цели" % distance
		)
		_check(
			ShotGeometry.segment_clearance(from_point, to_point, target_base)
				>= ShotGeometry.MIN_CLEARANCE - 0.001,
			"Промах на %0.0f м: видимый отрезок вне капсулы цели" % distance
		)
		_check(
			is_equal_approx(target.health, target.max_health)
				and is_zero_approx(target.suppression),
			"Промах на %0.0f м: урон и подавление не мгновенные" % distance
		)
		var frames: int = int(ceil(travel * 60.0)) + 3
		for _i: int in frames:
			await get_tree().physics_frame
		_check(
			is_equal_approx(target.health, target.max_health),
			"Промах на %0.0f м: здоровье не меняется и по прилёту" % distance
		)
		_check(
			is_equal_approx(target.suppression, miss_weapon.suppression),
			"Промах на %0.0f м: подавление начислено по прилёту" % distance
		)
		_check(
			impacts.size() == 1 and not bool(impacts[0]["hit"]),
			"Промах на %0.0f м: shot_impacted пришёл один раз с hit = false" % distance
		)
		if impacts.size() == 1:
			var impact_point: Vector3 = impacts[0]["point"]
			_check(
				impact_point.is_equal_approx(to_point),
				"Промах на %0.0f м: точка прилёта совпадает с концом трассера" % distance
			)
		await _clear_units()

	# Оба варианта промаха и повторяемость: 15 номеров выстрела на 8 дистанциях.
	var world: World3D = get_viewport().find_world_3d()
	_check(world != null, "Физический мир доступен геометрии промаха")
	var from_point: Vector3 = Vector3(0.0, 1.3, 0.0)
	var ground_count: int = 0
	var flyby_count: int = 0
	var all_clear: bool = true
	var total: int = 0
	for distance: float in [4.0, 6.0, 8.0, 12.0, 16.0, 20.0, 24.0, 28.0]:
		var loop_aim: Vector3 = Vector3(0.0, 1.0, -distance)
		var loop_base: Vector3 = Vector3(0.0, 0.0, -distance)
		for shot_index: int in range(1, 16):
			var point: Vector3 = ShotGeometry.resolve_impact(
				world, from_point, loop_aim, loop_base, false, shot_index
			)
			total += 1
			if point.y < 0.3:
				ground_count += 1
			else:
				flyby_count += 1
			all_clear = all_clear \
				and ShotGeometry.point_clearance(point, loop_base) \
					>= ShotGeometry.MIN_CLEARANCE - 0.001
			all_clear = all_clear \
				and ShotGeometry.segment_clearance(from_point, point, loop_base) \
					>= ShotGeometry.MIN_CLEARANCE - 0.001
	_check(
		ground_count > 0 and flyby_count > 0,
		"Встречаются оба варианта промаха: земля %d / пролёт %d" % [ground_count, flyby_count]
	)
	_check(all_clear, "Все %d промахов на 4–28 м вне капсулы цели" % total)
	var aim: Vector3 = Vector3(0.0, 1.0, -12.0)
	var base: Vector3 = Vector3(0.0, 0.0, -12.0)
	var first: Vector3 = ShotGeometry.resolve_impact(world, from_point, aim, base, false, 7)
	var second: Vector3 = ShotGeometry.resolve_impact(world, from_point, aim, base, false, 7)
	_check(first.is_equal_approx(second), "Геометрия промаха повторяема при одном seed")
	var other: Vector3 = ShotGeometry.resolve_impact(world, from_point, aim, base, false, 8)
	_check(not first.is_equal_approx(other), "Другой номер выстрела даёт другой промах")

	EventBus.shot_visual_requested.disconnect(on_visual)
	EventBus.shot_impacted.disconnect(on_impact)


# --- DamageOnArrivalTest ---------------------------------------------------


## Здоровье меняется только после полёта; shot_impacted приходит с точкой.
func _check_damage_on_arrival() -> void:
	print("DamageOnArrivalTest")
	var visuals: Array = []
	var impacts: Array = []
	var damaged: Array = []
	var on_visual: Callable = func(
		_shooter: Unit,
		_target: Unit,
		from_position: Vector3,
		to_position: Vector3,
		hit: bool,
		travel_time: float
	) -> void:
		visuals.append({
			"from": from_position, "to": to_position, "hit": hit, "travel": travel_time
		})
	var on_impact: Callable = func(
		_shooter: Unit, target_unit: Unit, point: Vector3, hit: bool
	) -> void:
		impacts.append({"target": target_unit, "point": point, "hit": hit})
	var on_damaged: Callable = func(_unit: Unit, amount: float) -> void:
		damaged.append(amount)
	EventBus.shot_visual_requested.connect(on_visual)
	EventBus.shot_impacted.connect(on_impact)
	EventBus.unit_damaged.connect(on_damaged)

	var weapon: WeaponProfile = _make_weapon(12.0, 10.0, 30.0, 1.0, 5.0)
	var shooter: Unit = _spawn_unit(
		_make_profile(100.0, weapon), Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0)
	)
	var target: Unit = _spawn_unit(
		_make_profile(100.0, null), Unit.Team.ENEMY, Vector3(0.0, 0.0, -20.0)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var fired: bool = await _wait_for_shot(shooter, 150)
	_check(fired, "Урон: стрелок открывает огонь по видимой цели")
	_check(visuals.size() == 1 and bool(visuals[0]["hit"]), "Урон: visual с hit = true")
	_check(
		is_equal_approx(target.health, target.max_health),
		"Урон: здоровье не меняется в кадре выстрела"
	)
	_check(impacts.is_empty(), "Урон: прилёт ещё не наступил")
	for _i: int in 3:
		await get_tree().physics_frame
	_check(
		is_equal_approx(target.health, target.max_health),
		"Урон: здоровье не меняется на половине полёта"
	)
	for _i: int in 8:
		await get_tree().physics_frame
	_check(
		is_equal_approx(target.health, target.max_health - weapon.damage),
		"Урон: здоровье снято по прилёту"
	)
	_check(impacts.size() == 1 and bool(impacts[0]["hit"]), "Урон: shot_impacted с hit = true")
	if impacts.size() == 1:
		var impact_point: Vector3 = impacts[0]["point"]
		_check(
			impact_point.is_equal_approx(Vector3(0.0, 1.0, -20.0)),
			"Урон: точка прилёта — снимок прицела"
		)
	_check(damaged.size() == 1 and is_equal_approx(damaged[0], weapon.damage), "Урон: unit_damaged один раз")

	# Мёртвая цель: урон не применяется, но событие прилёта публикуется.
	await _clear_units()
	visuals.clear()
	impacts.clear()
	damaged.clear()
	shooter = _spawn_unit(
		_make_profile(100.0, weapon), Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0)
	)
	target = _spawn_unit(
		_make_profile(100.0, null), Unit.Team.ENEMY, Vector3(0.0, 0.0, -20.0)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame
	fired = await _wait_for_shot(shooter, 150)
	_check(fired, "Мёртвая цель: выстрел состоялся")
	if fired:
		target.take_damage(9999.0)
		_check(not target.is_alive(), "Мёртвая цель: цель убита до прилёта")
		var damaged_before: int = damaged.size()
		for _i: int in 15:
			await get_tree().physics_frame
		_check(impacts.size() == 1, "Мёртвая цель: прилёт всё равно публикуется")
		if impacts.size() == 1:
			_check(bool(impacts[0]["hit"]), "Мёртвая цель: shot_impacted сохраняет hit = true")
		_check(
			damaged.size() == damaged_before,
			"Мёртвая цель: урон по мёртвой цели не применяется"
		)
		_check(is_zero_approx(target.health), "Мёртвая цель: здоровье не уходит в минус")

	EventBus.shot_visual_requested.disconnect(on_visual)
	EventBus.shot_impacted.disconnect(on_impact)
	EventBus.unit_damaged.disconnect(on_damaged)
	await _clear_units()


# --- TracerCompatTest ------------------------------------------------------


## 1 выстрел = 1 трассер, ручной legacy рисует линию, стена обрезает, дым — нет.
func _check_tracer_compat() -> void:
	print("TracerCompatTest")
	_check(ShotGeometry.BLOCKER_MASK == 9, "Маска трассера — terrain | cover_hard (9)")
	_check((ShotGeometry.BLOCKER_MASK & (1 << 4)) == 0, "Дым не преграда трассеру")
	_check(
		(ShotGeometry.BLOCKER_MASK & (1 << 1)) == 0
			and (ShotGeometry.BLOCKER_MASK & (1 << 2)) == 0,
		"Юниты не преграда трассеру"
	)

	var tracer: TracerView = TracerView.new()
	add_child(tracer)
	await get_tree().process_frame

	var weapon: WeaponProfile = _make_weapon(0.0, 10.0, 30.0, 0.0, 0.0)
	var shooter: Unit = _spawn_unit(
		_make_profile(100.0, weapon), Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0)
	)
	var target: Unit = _spawn_unit(
		_make_profile(100.0, null), Unit.Team.ENEMY, Vector3(0.0, 0.0, -8.0)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var fired: bool = await _wait_for_shot(shooter, 150)
	_check(fired, "Совместимость: реальный выстрел состоялся")
	_check(tracer.get_active_count() == 1, "Один выстрел — ровно один трассер (нет двойного)")
	_check(
		tracer.find_flight_slot() >= 0,
		"Реальный выстрел рисует летящий трассер, а не legacy-линию"
	)
	for _i: int in 20:
		await get_tree().physics_frame
	_check(tracer.get_active_count() == 0, "Реальный трассер истёк")

	var manual_shooter: Unit = _spawn_unit(null, Unit.Team.PLAYER, Vector3(20.0, 0.0, 0.0))
	var manual_target: Unit = _spawn_unit(null, Unit.Team.ENEMY, Vector3(20.0, 0.0, -8.0))
	await get_tree().physics_frame
	EventBus.shot_fired.emit(
		manual_shooter, manual_target, Vector3(20.0, 1.3, 0.0), Vector3(20.0, 1.0, -8.0)
	)
	_check(tracer.get_active_count() == 1, "Ручной старый shot_fired добавляет трассер")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var tracer_mesh: ImmediateMesh = tracer.mesh as ImmediateMesh
	_check(
		tracer_mesh != null and tracer_mesh.get_surface_count() > 0,
		"Ручной старый shot_fired рисует линию"
	)
	_check(tracer.find_flight_slot() == -1, "Legacy-линия статична, а не летит")
	for _i: int in 10:
		await get_tree().physics_frame
	_check(tracer.get_active_count() == 0, "Legacy-линия исчезает через 0,12 с")

	# Стена (cover_hard) обрезает трассер, дым (smoke_los_blocker) — нет.
	var world: World3D = get_viewport().find_world_3d()
	var wall: StaticBody3D = _spawn_blocker(Vector3(0.0, 3.0, -6.0), Vector3(4.0, 6.0, 0.5), 4)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var from_point: Vector3 = Vector3(0.0, 1.3, 0.0)
	var aim: Vector3 = Vector3(0.0, 1.0, -12.0)
	var base: Vector3 = Vector3(0.0, 0.0, -12.0)
	var clipped: Vector3 = ShotGeometry.resolve_impact(world, from_point, aim, base, false, 5)
	_check(
		clipped.z > -6.0 and clipped.z < -5.0,
		"Стена обрезает трассер у своей плоскости (z = %0.2f)" % clipped.z
	)
	wall.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	var smoke: StaticBody3D = _spawn_blocker(Vector3(0.0, 2.0, -6.0), Vector3(4.0, 4.0, 0.5), 5)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var through: Vector3 = ShotGeometry.resolve_impact(world, from_point, aim, base, false, 5)
	_check(through.z < -6.0, "Дым трассер не обрезает (z = %0.2f)" % through.z)
	smoke.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	tracer.queue_free()
	await get_tree().process_frame
	await _clear_units()


# --- Вспомогательные -------------------------------------------------------


func _spawn_ground() -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "TestGround"
	body.collision_layer = 1 << 0
	body.collision_mask = 0
	body.position = Vector3(0.0, -0.5, 0.0)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	_extras.append(body)


func _spawn_blocker(center: Vector3, size: Vector3, layer: int) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1 << (layer - 1)
	body.collision_mask = 0
	body.position = center
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	_extras.append(body)
	return body


func _make_weapon(
	damage: float, shot_interval: float, fire_range: float, hit_chance: float, suppression: float
) -> WeaponProfile:
	var weapon: WeaponProfile = WeaponProfile.new()
	weapon.id = &"test"
	weapon.damage = damage
	weapon.shot_interval = shot_interval
	weapon.fire_range = fire_range
	weapon.hit_chance = hit_chance
	weapon.suppression = suppression
	return weapon


func _make_profile(max_health: float, weapon: WeaponProfile) -> UnitProfile:
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"test"
	profile.max_health = max_health
	profile.move_speed = 4.0
	profile.sight_range = 30.0
	profile.weapon = weapon
	profile.suppression_recovery_delay = 10.0
	profile.suppression_recovery_rate = 8.0
	return profile


func _spawn_unit(profile: UnitProfile, team: Unit.Team, position: Vector3) -> Unit:
	var unit: Unit = Unit.new()
	unit.profile = profile
	unit.team = team
	unit.position = position
	unit.auto_use_satchel = false
	add_child(unit)
	_units.append(unit)
	return unit


func _wait_for_shot(shooter: Unit, max_frames: int) -> bool:
	for _i: int in max_frames:
		await get_tree().physics_frame
		if shooter.shots_fired > 0:
			return true
	return false


func _clear_units() -> void:
	for unit: Unit in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	await get_tree().process_frame
	await get_tree().process_frame


func _cleanup_all() -> void:
	await _clear_units()
	for node: Node in _extras:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.queue_free()
	_extras.clear()
	await get_tree().process_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M7 tracer tests: %d checks, %d failed" % [_checks, _failures])
