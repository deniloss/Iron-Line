extends Node
## Headless-проверки M2: данные .tres, LOS, подавление, бой, здоровье, трассеры, боевая арена.
## Запуск: godot --headless --path . res://tests/m2_test_runner.tscn

const UNIT_SCRIPT_PATH: String = "res://entities/unit.gd"
const ARENA_SCENE_PATH: String = "res://scenes/arenas/CombatArena.tscn"
const RIFLE_WEAPON_PATH: String = "res://data/weapons/rifle.tres"
const MG_WEAPON_PATH: String = "res://data/weapons/mg.tres"
const RIFLEMAN_PROFILE_PATH: String = "res://data/units/rifleman.tres"
const MG_TEAM_PROFILE_PATH: String = "res://data/units/mg_team.tres"
const GROUP_UNITS: StringName = &"units"

var _checks: int = 0
var _failures: int = 0
var _units: Array[Unit] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_check_profiles()
	await _check_profile_applied()
	await _check_los_ray()
	await _check_los_blocks_fire()
	await _check_sight_range_targeting()
	_check_suppression_math()
	await _check_suppression_on_unit()
	await _check_suppression_from_fire()
	await _check_health_and_death()
	await _check_firing_and_tracer()
	await _check_tracer_ring_buffer()
	await _check_combat_arena()


# --- Данные ----------------------------------------------------------------


func _check_profiles() -> void:
	var rifle: WeaponProfile = load(RIFLE_WEAPON_PATH) as WeaponProfile
	var mg: WeaponProfile = load(MG_WEAPON_PATH) as WeaponProfile
	var rifleman: UnitProfile = load(RIFLEMAN_PROFILE_PATH) as UnitProfile
	var mg_team: UnitProfile = load(MG_TEAM_PROFILE_PATH) as UnitProfile

	_check(rifle != null and mg != null, "Профили оружия .tres загружаются")
	_check(rifleman != null and mg_team != null, "Профили юнитов .tres загружаются")
	if rifle == null or mg == null or rifleman == null or mg_team == null:
		return

	_check(rifle.id == &"rifle" and mg.id == &"mg", "У оружия есть id из .tres")
	_check(
		rifle.damage > 0.0 and rifle.fire_range > 0.0 and rifle.shot_interval > 0.0,
		"У винтовки заданы урон, дальность и темп"
	)
	_check(mg.shot_interval > 0.0, "У пулемёта задан темп стрельбы")
	_check(mg.suppression > 0.0 and rifle.suppression > 0.0, "Оружие начисляет подавление")
	_check(
		rifleman.weapon != null and rifleman.weapon.id == rifle.id,
		"Стрелок вооружён винтовкой из .tres"
	)
	_check(
		mg_team.weapon != null and mg_team.weapon.id == mg.id,
		"Пулемётный расчёт вооружён пулемётом из .tres"
	)
	_check(rifleman.max_health > 0.0 and mg_team.max_health > 0.0, "Здоровье обоих профилей задано")
	_check(rifleman.move_speed > 0.0 and mg_team.move_speed > 0.0, "Скорость обоих профилей задана")
	_check(
		rifleman.sight_range > 0.0 and mg_team.sight_range > 0.0,
		"У стрелка и пулемётного расчёта есть дальность видимости"
	)


func _check_profile_applied() -> void:
	var profile: UnitProfile = load(RIFLEMAN_PROFILE_PATH) as UnitProfile
	if profile == null:
		_check(false, "Профиль стрелка загружается для проверки применения")
		return

	var unit: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0))
	await get_tree().physics_frame
	_check(is_equal_approx(unit.max_health, profile.max_health), "Здоровье юнита берётся из UnitProfile")
	_check(is_equal_approx(unit.health, unit.max_health), "Юнит начинает с полным здоровьем")
	_check(
		is_equal_approx(unit.get_current_move_speed(), profile.move_speed),
		"Скорость юнита берётся из UnitProfile"
	)
	_check(
		is_equal_approx(unit.get_hit_chance(), profile.weapon.hit_chance),
		"Точность юнита берётся из WeaponProfile"
	)
	_check(
		is_equal_approx(unit.get_sight_range(), profile.sight_range),
		"Дальность видимости берётся из UnitProfile"
	)

	var sight_ring: MeshInstance3D = unit.get_node_or_null(^"SightRangeRing") as MeshInstance3D
	_check(sight_ring != null, "У юнита есть круг радиуса видимости")
	_check(sight_ring != null and not sight_ring.visible, "Без выделения круг видимости скрыт")
	unit.set_selected(true)
	_check(sight_ring != null and sight_ring.visible, "При выборе юнита появляется круг видимости")
	var torus: TorusMesh = null
	if sight_ring != null:
		torus = sight_ring.mesh as TorusMesh
	_check(
		torus != null
		and is_equal_approx((torus.inner_radius + torus.outer_radius) * 0.5, profile.sight_range),
		"Радиус круга равен дальности видимости"
	)
	unit.set_selected(false)
	_check(sight_ring != null and not sight_ring.visible, "При снятии выделения круг видимости скрывается")

	var plain: Unit = _spawn_unit(null, Unit.Team.ENEMY, Vector3(100.0, 0.0, 0.0))
	await get_tree().physics_frame
	_check(is_zero_approx(plain.get_hit_chance()), "Юнит без профиля не стреляет (кубик M1)")
	_check(plain.max_health > 0.0, "У юнита без профиля есть здоровье по умолчанию")
	await _clear_units()


# --- LOSTest ---------------------------------------------------------------


func _check_los_ray() -> void:
	print("LOSTest")
	var world: World3D = get_viewport().find_world_3d()
	_check(world != null, "Физический мир доступен для LOS")
	if world == null:
		return

	_check((LineOfSight.BLOCKER_MASK & (1 << 3)) != 0, "Маска LOS включает cover_hard")
	_check((LineOfSight.BLOCKER_MASK & (1 << 4)) != 0, "Маска LOS включает smoke_los_blocker")
	_check((LineOfSight.BLOCKER_MASK & (1 << 0)) != 0, "Маска LOS включает terrain")
	_check((LineOfSight.BLOCKER_MASK & (1 << 1)) == 0, "Юниты не блокируют линию видимости")

	var wall: StaticBody3D = _spawn_blocker(Vector3(0.0, 0.75, 0.0), Vector3(1.0, 1.5, 4.0), 4)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(
		not LineOfSight.has_line_of_sight(world, Vector3(-3.0, 1.3, 0.0), Vector3(3.0, 1.3, 0.0)),
		"Стена блокирует линию видимости"
	)
	_check(
		LineOfSight.has_line_of_sight(world, Vector3(-3.0, 1.3, 0.0), Vector3(-2.0, 1.3, 0.0)),
		"По свою сторону стены линия видимости свободна"
	)
	_check(
		LineOfSight.has_line_of_sight(world, Vector3(-3.0, 3.0, 0.0), Vector3(3.0, 3.0, 0.0)),
		"Луч выше стены проходит"
	)

	wall.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		LineOfSight.has_line_of_sight(world, Vector3(-3.0, 1.3, 0.0), Vector3(3.0, 1.3, 0.0)),
		"Без стены линия видимости свободна"
	)

	var smoke: StaticBody3D = _spawn_blocker(Vector3(0.0, 1.5, 0.0), Vector3(1.0, 3.0, 4.0), 5)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(
		not LineOfSight.has_line_of_sight(world, Vector3(-3.0, 1.3, 0.0), Vector3(3.0, 1.3, 0.0)),
		"Дым (слой smoke_los_blocker) блокирует линию видимости"
	)
	smoke.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _check_los_blocks_fire() -> void:
	var weapon: WeaponProfile = _make_weapon(15.0, 0.2, 30.0, 1.0, 0.0)
	var shooter_profile: UnitProfile = _make_profile(100.0, 4.0, weapon, 10.0, 8.0)
	var target_profile: UnitProfile = _make_profile(100.0, 4.0, null, 10.0, 8.0)

	var wall: StaticBody3D = _spawn_blocker(Vector3(0.0, 0.75, 0.0), Vector3(1.0, 1.5, 4.0), 4)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var shooter: Unit = _spawn_unit(shooter_profile, Unit.Team.PLAYER, Vector3(-3.0, 0.0, 0.0))
	var target: Unit = _spawn_unit(target_profile, Unit.Team.ENEMY, Vector3(3.0, 0.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	for _i: int in 30:
		await get_tree().physics_frame
	_check(
		shooter.target == null and shooter.shots_fired == 0,
		"За стеной нет цели и нет выстрелов"
	)
	_check(
		is_equal_approx(target.health, target.max_health),
		"Сквозь стену урон не проходит"
	)

	wall.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	var fired: bool = false
	for _i: int in 90:
		await get_tree().physics_frame
		if shooter.shots_fired > 0:
			fired = true
			break
	_check(fired, "После исчезновения стены стрелок открывает огонь")
	_check(shooter.target == target, "Целью выбран видимый противник")
	# M7: урон приходит по прилёту трассера (≤ 0,175 с), а не в кадре выстрела.
	for _i: int in 15:
		await get_tree().physics_frame
	_check(target.health < target.max_health, "Попадание снимает здоровье")
	await _clear_units()


func _check_sight_range_targeting() -> void:
	var weapon: WeaponProfile = _make_weapon(10.0, 0.2, 30.0, 1.0, 0.0)
	var shooter_profile: UnitProfile = _make_profile(100.0, 4.0, weapon, 10.0, 8.0)
	shooter_profile.sight_range = 5.0
	var shooter: Unit = _spawn_unit(shooter_profile, Unit.Team.PLAYER, Vector3(-5.0, 0.0, 0.0))
	var target: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, null),
		Unit.Team.ENEMY,
		Vector3(3.0, 0.0, 0.0)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_check(
		is_equal_approx(shooter.get_sight_range(), 5.0),
		"Дальность видимости настраивается у отдельного профиля"
	)
	_check(not shooter.can_see(target), "Враг за дальностью видимости не виден")
	for _i: int in 30:
		await get_tree().physics_frame
	_check(
		shooter.target == null and shooter.shots_fired == 0,
		"За дальностью видимости цель не выбирается и огонь не ведётся"
	)
	_check(
		is_equal_approx(target.health, target.max_health),
		"За дальностью видимости урон не проходит"
	)

	target.global_position = Vector3(-1.0, 0.0, 0.0)
	await get_tree().physics_frame
	_check(shooter.can_see(target), "В пределах дальности видимости враг виден")
	var fired: bool = false
	for _i: int in 90:
		await get_tree().physics_frame
		if shooter.shots_fired > 0:
			fired = true
			break
	_check(fired, "В пределах дальности видимости стрелок открывает огонь")
	_check(shooter.target == target, "Целью стал видимый противник в пределах дальности")
	await _clear_units()


# --- SuppressionTest -------------------------------------------------------


func _check_suppression_math() -> void:
	print("SuppressionTest")
	_check(is_equal_approx(SuppressionSystem.add(0.0, 30.0), 30.0), "Подавление прибавляется")
	_check(is_equal_approx(SuppressionSystem.add(90.0, 30.0), 100.0), "Подавление не выше 100")
	_check(is_equal_approx(SuppressionSystem.add(10.0, -5.0), 10.0), "Отрицательное подавление не убавляет шкалу")
	_check(is_equal_approx(SuppressionSystem.recover(100.0, 1.0, 8.0), 92.0), "Подавление восстанавливается по скорости")
	_check(is_equal_approx(SuppressionSystem.recover(3.0, 1.0, 8.0), 0.0), "Восстановление не уходит ниже нуля")
	_check(is_equal_approx(SuppressionSystem.speed_factor(0.0), 1.0), "Без подавления скорость обычная")
	_check(is_equal_approx(SuppressionSystem.speed_factor(100.0), 0.5), "При 100 подавления скорость вдвое ниже")
	_check(is_equal_approx(SuppressionSystem.accuracy_factor(0.0), 1.0), "Без подавления точность обычная")
	_check(is_equal_approx(SuppressionSystem.accuracy_factor(100.0), 0.35), "При 100 подавления точность — 35%")
	_check(
		SuppressionSystem.accuracy_factor(50.0) < 1.0
		and SuppressionSystem.accuracy_factor(50.0) > 0.35,
		"Между 0 и 100 точность падает плавно"
	)


func _check_suppression_on_unit() -> void:
	var weapon: WeaponProfile = _make_weapon(10.0, 5.0, 30.0, 0.8, 0.0)
	var profile: UnitProfile = _make_profile(100.0, 4.0, weapon, 0.15, 100.0)
	var unit: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	_check(is_zero_approx(unit.suppression), "В начале подавление равно нулю")
	_check(is_equal_approx(unit.get_hit_chance(), 0.8), "Без подавления точность равна базовой")
	_check(
		is_equal_approx(unit.get_current_move_speed(), 4.0),
		"Без подавления скорость равна базовой"
	)

	unit.add_suppression(100.0)
	_check(is_equal_approx(unit.suppression, 100.0), "Подавление доходит до 100")
	_check(
		is_equal_approx(unit.get_hit_chance(), 0.8 * 0.35),
		"Подавление 100 снижает точность юнита до 35%"
	)
	_check(
		is_equal_approx(unit.get_current_move_speed(), 4.0 * 0.5),
		"Подавление 100 снижает скорость юнита вдвое"
	)

	for _i: int in 3:
		await get_tree().physics_frame
	_check(unit.suppression >= 99.9, "До конца задержки подавление не восстанавливается")
	for _i: int in 12:
		await get_tree().physics_frame
	_check(unit.suppression < 100.0, "После задержки подавление начинает восстанавливаться")
	for _i: int in 60:
		await get_tree().physics_frame
	_check(is_zero_approx(unit.suppression), "Подавление полностью восстанавливается до нуля")
	_check(is_equal_approx(unit.get_hit_chance(), 0.8), "После восстановления точность вернулась")
	await _clear_units()


func _check_suppression_from_fire() -> void:
	var shooter_weapon: WeaponProfile = _make_weapon(5.0, 0.25, 30.0, 0.0, 20.0)
	var target_weapon: WeaponProfile = _make_weapon(1.0, 1000.0, 30.0, 0.8, 0.0)
	var shooter: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, shooter_weapon, 10.0, 8.0),
		Unit.Team.PLAYER,
		Vector3(-2.0, 0.0, 0.0)
	)
	var target: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, target_weapon, 10.0, 8.0),
		Unit.Team.ENEMY,
		Vector3(2.0, 0.0, 0.0)
	)
	var base_chance: float = target_weapon.hit_chance
	_check(
		is_equal_approx(target.get_hit_chance(), base_chance),
		"До обстрела точность цели базовая"
	)

	var fired: bool = false
	for _i: int in 120:
		await get_tree().physics_frame
		if shooter.shots_fired > 0:
			fired = true
			break
	_check(fired, "Стрелок начал обстрел цели в зоне видимости")
	_check(
		not shooter.last_shot_hit and is_equal_approx(target.health, target.max_health),
		"Промах не снимает здоровье"
	)
	# M7: подавление начисляется по прилёту трассера (4 м → 0,025 с).
	for _i: int in 8:
		await get_tree().physics_frame
	_check(
		is_equal_approx(target.suppression, 20.0),
		"Выстрел начисляет подавление даже при промахе"
	)
	_check(
		target.get_hit_chance() < base_chance,
		"Подавленная цель стреляет менее точно"
	)
	_check(
		is_equal_approx(
			target.get_hit_chance(),
			base_chance * SuppressionSystem.accuracy_factor(target.suppression)
		),
		"Точность подавленной цели — база × множитель подавления"
	)
	await _clear_units()


# --- Здоровье, смерть, трассеры, арена -------------------------------------


func _check_health_and_death() -> void:
	var unit: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, null),
		Unit.Team.PLAYER,
		Vector3(0.0, 0.0, 0.0)
	)
	await get_tree().physics_frame

	var bar: HealthBar = unit.get_node_or_null(^"HealthBar") as HealthBar
	_check(bar != null, "У юнита есть HealthBar")
	_check(bar != null and not bar.visible, "Полоска здоровья скрыта до урона")
	_check(is_equal_approx(unit.health, 100.0), "Здоровье юнита — 100")

	var damaged: Array[float] = []
	var record_damage: Callable = func(_unit: Unit, amount: float) -> void: damaged.append(amount)
	EventBus.unit_damaged.connect(record_damage)
	var died: Array[Unit] = []
	var record_death: Callable = func(dead: Unit) -> void: died.append(dead)
	EventBus.unit_died.connect(record_death)

	unit.take_damage(20.0)
	_check(is_equal_approx(unit.health, 80.0), "Урон снимает здоровье")
	_check(bar != null and bar.visible, "После урона полоска показана")
	_check(bar != null and is_equal_approx(bar.get_ratio(), 0.8), "Полоска показывает долю здоровья")
	_check(unit.is_alive(), "Юнит с остатком здоровья жив")

	unit.take_damage(-5.0)
	_check(is_equal_approx(unit.health, 80.0), "Отрицательный урон игнорируется")

	unit.take_damage(200.0)
	_check(is_zero_approx(unit.health) and not unit.is_alive(), "Летальный урон убивает юнита")
	_check(not unit.is_in_group(GROUP_UNITS), "Погибший юнит убран из группы units")
	_check(unit.collision_layer == 0, "Погибший юнит больше не участвует в физике")
	_check(died.size() == 1 and died[0] == unit, "Смерть публикует unit_died один раз")
	_check(
		damaged.size() == 2 and is_equal_approx(damaged[0], 20.0),
		"unit_damaged сообщает о каждом уроне"
	)
	_check(bar != null and not bar.visible, "После смерти полоска скрыта")

	EventBus.unit_damaged.disconnect(record_damage)
	EventBus.unit_died.disconnect(record_death)
	await _clear_units()


func _check_firing_and_tracer() -> void:
	var tracer_view: TracerView = TracerView.new()
	add_child(tracer_view)
	await get_tree().process_frame
	var tracer_material: StandardMaterial3D = tracer_view.get("_material") as StandardMaterial3D
	_check(
		tracer_view.process_mode == Node.PROCESS_MODE_PAUSABLE,
		"Трассеры работают в Pausable и стоят на паузе"
	)
	_check(
		tracer_material != null and not tracer_material.no_depth_test,
		"Трассер не рисуется поверх стен"
	)

	var weapon: WeaponProfile = _make_weapon(12.0, 0.5, 30.0, 1.0, 0.0)
	var shooter: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, weapon),
		Unit.Team.PLAYER,
		Vector3(-2.0, 0.0, 0.0)
	)
	var target: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, null),
		Unit.Team.ENEMY,
		Vector3(2.0, 0.0, 0.0)
	)

	var shots: Array = []
	var record_shot: Callable = func(
		from_unit: Unit, to_unit: Unit, _from: Vector3, _to: Vector3
	) -> void:
		shots.append([from_unit, to_unit])
	EventBus.shot_fired.connect(record_shot)

	var fired: bool = false
	for _i: int in 120:
		await get_tree().physics_frame
		if shooter.shots_fired > 0:
			fired = true
			break

	_check(fired, "Стрелок открывает огонь по видимой цели")
	_check(
		shots.size() >= 1 and shots[0][0] == shooter and shots[0][1] == target,
		"shot_fired сообщает стрелка и цель"
	)
	_check(tracer_view.get_active_count() > 0, "Выстрел создаёт трассер")
	# Меш пересобирается отложенно (один раз за физический кадр) — ждём сборку.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var tracer_mesh: ImmediateMesh = tracer_view.mesh as ImmediateMesh
	_check(
		tracer_mesh != null and tracer_mesh.get_surface_count() > 0,
		"Трассер нарисован в ImmediateMesh"
	)
	# M7: урон приходит по прилёту трассера (4 м → 0,025 с), а не в кадре выстрела.
	for _i: int in 8:
		await get_tree().physics_frame
	_check(
		shooter.last_shot_hit
		and is_equal_approx(target.health, target.max_health - weapon.damage),
		"Попадание снимает урон оружия"
	)

	GameState.set_paused(true)
	var shots_at_pause: int = shooter.shots_fired
	for _i: int in 30:
		await get_tree().physics_frame
	_check(shooter.shots_fired == shots_at_pause, "На паузе огонь стоит")
	GameState.set_paused(false)

	EventBus.shot_fired.disconnect(record_shot)
	shooter.set_physics_process(false)
	for _i: int in 30:
		await get_tree().physics_frame
	_check(tracer_view.get_active_count() == 0, "Трассер исчезает через короткое время")

	tracer_view.queue_free()
	await _clear_units()
	await get_tree().process_frame


func _check_tracer_ring_buffer() -> void:
	print("TracerRingTest")
	var tracer_view: TracerView = TracerView.new()
	add_child(tracer_view)
	await get_tree().process_frame
	var capacity: int = TracerView.CAPACITY
	var tracer_mesh: ImmediateMesh = tracer_view.mesh as ImmediateMesh
	_check(capacity > 0, "У трассеров есть фиксированная ёмкость буфера")
	_check(tracer_view.get_active_count() == 0, "Новый буфер трассеров пуст")

	# Стрелок без профиля сам не стреляет — выстрелы подаём вручную, чтобы счёт был точным.
	var shooter: Unit = _spawn_unit(null, Unit.Team.PLAYER, Vector3(-2.0, 0.0, 0.0))
	var target: Unit = _spawn_unit(null, Unit.Team.ENEMY, Vector3(2.0, 0.0, 0.0))
	await get_tree().physics_frame
	var from_position: Vector3 = Vector3(-2.0, 1.3, 0.0)
	var to_position: Vector3 = Vector3(2.0, 1.3, 0.0)

	EventBus.shot_fired.emit(shooter, target, from_position, to_position)
	_check(tracer_view.get_active_count() == 1, "Выстрел добавляет трассер в буфер")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(
		tracer_mesh != null and tracer_mesh.get_surface_count() > 0,
		"Отложенная пересборка рисует трассер в ImmediateMesh"
	)

	# Переполнение: выстрелов больше, чем ёмкость, все в одном кадре.
	for _i: int in capacity + 64:
		EventBus.shot_fired.emit(shooter, target, from_position, to_position)
	_check(
		tracer_view.get_active_count() <= capacity,
		"Переполнение буфера не превышает ёмкость"
	)
	_check(
		tracer_view.get_active_count() == capacity,
		"При переполнении буфер полон и вытесняет самый старый трассер"
	)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(
		tracer_mesh != null and tracer_mesh.get_surface_count() > 0,
		"Пересборка после переполнения не ломает меш"
	)

	# Батчинг: пачка выстрелов в одном кадре должна дать одну пересборку меша.
	var rebuilds_before: int = int(tracer_view.get("_rebuilds"))
	for _i: int in 100:
		EventBus.shot_fired.emit(shooter, target, from_position, to_position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var rebuilds_after: int = int(tracer_view.get("_rebuilds"))
	_check(
		rebuilds_after - rebuilds_before <= 2,
		"Пачка выстрелов пересобирает меш не чаще раза в кадр"
	)

	for _i: int in 30:
		await get_tree().physics_frame
	_check(tracer_view.get_active_count() == 0, "После LIFETIME счётчик трассеров вернулся к 0")
	_check(
		tracer_mesh == null or tracer_mesh.get_surface_count() == 0,
		"После истечения трассеров ImmediateMesh очищен"
	)

	tracer_view.queue_free()
	await _clear_units()
	await get_tree().process_frame


func _check_combat_arena() -> void:
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	_check(packed != null, "CombatArena.tscn загружается")
	if packed == null:
		return

	var arena: Node = packed.instantiate()
	add_child(arena)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	var units: Array[Node] = get_tree().get_nodes_in_group(GROUP_UNITS)
	_check(units.size() >= 1, "На боевой арене есть юниты")

	var ground_mesh_instance: MeshInstance3D = arena.get_node_or_null(
		^"Ground/MeshInstance3D"
	) as MeshInstance3D
	var ground_plane: PlaneMesh = null
	if ground_mesh_instance != null:
		ground_plane = ground_mesh_instance.mesh as PlaneMesh
	_check(
		ground_plane != null
		and is_equal_approx(ground_plane.size.x, 120.0)
		and is_equal_approx(ground_plane.size.y, 120.0),
		"Карта CombatArena увеличена до 120×120"
	)
	var ground_shape: CollisionShape3D = arena.get_node_or_null(
		^"Ground/CollisionShape3D"
	) as CollisionShape3D
	var ground_box: BoxShape3D = null
	if ground_shape != null:
		ground_box = ground_shape.shape as BoxShape3D
	_check(
		ground_box != null
		and is_equal_approx(ground_box.size.x, 120.0)
		and is_equal_approx(ground_box.size.z, 120.0),
		"Коллизия земли увеличена вместе с картой"
	)
	var camera: RTSCamera = arena.get_node_or_null(^"RTSCamera") as RTSCamera
	_check(
		camera != null and camera.process_mode == Node.PROCESS_MODE_ALWAYS
		and camera.max_zoom_backward >= 49.0,
		"RTSCamera на арене, работает на паузе и может отъехать осмотреть карту"
	)

	var tracers: TracerView = arena.get_node_or_null(^"TracerView") as TracerView
	_check(tracers != null, "На арене есть TracerView")
	var label: Label = arena.get_node_or_null(^"HUD/PauseLabel") as Label
	_check(label != null and "M2" in label.text, "HUD боевой арены показывает M2")

	arena.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(get_tree().get_nodes_in_group(GROUP_UNITS).is_empty(), "После теста юниты арены убраны")


# --- Вспомогательные -------------------------------------------------------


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


func _make_profile(
	max_health: float,
	speed: float,
	weapon: WeaponProfile,
	delay: float = 2.5,
	rate: float = 8.0
) -> UnitProfile:
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"test"
	profile.max_health = max_health
	profile.move_speed = speed
	profile.weapon = weapon
	profile.suppression_recovery_delay = delay
	profile.suppression_recovery_rate = rate
	return profile


func _spawn_unit(profile: UnitProfile, team: Unit.Team, position: Vector3) -> Unit:
	var unit: Unit = Unit.new()
	unit.profile = profile
	unit.team = team
	unit.position = position
	add_child(unit)
	_units.append(unit)
	return unit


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
	return body


func _clear_units() -> void:
	for unit: Unit in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	await get_tree().process_frame
	await get_tree().process_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M2 tests: %d checks, %d failed" % [_checks, _failures])
