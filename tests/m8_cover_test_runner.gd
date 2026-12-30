extends Node
## Headless-проверки M8.1: CoverPoint, CoverSystem, CoverIndex, «низкий луч»
## и интеграция укрытия в выстрел. Запуск:
## godot --headless --path . res://tests/m8_cover_test_runner.tscn

var _checks: int = 0
var _failures: int = 0
var _units: Array[Unit] = []
var _extras: Array[Node] = []
var _wall: StaticBody3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	CoverIndex.clear()
	TerrainProbe.clear()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_test_sector_math()
	_test_factors()
	_test_index()
	_spawn_ground()
	await get_tree().physics_frame
	await get_tree().physics_frame
	await _test_low_ray()
	await _test_unit_integration()
	await _cleanup_all()


func _test_sector_math() -> void:
	print("CoverPointTest")
	var point: CoverPoint = CoverPoint.new()
	point.position = Vector3.ZERO
	point.normal = Vector3(0.0, 0.0, -1.0)
	point.quality = 0.60
	point.half_angle_degrees = 60.0
	point.radius = 1.0
	_check(is_equal_approx(point.protection_from(Vector3(0.0, 0.0, -10.0)), 0.60), "Сектор 0° — полное качество")
	_check(is_equal_approx(point.protection_from(Vector3(-8.66, 0.0, -5.0)), 0.60), "Сектор 60° — полное качество")
	_check(absf(point.protection_from(Vector3(-9.66, 0.0, -2.59)) - 0.30) < 0.01, "Сектор 75° — половина качества")
	_check(is_equal_approx(point.protection_from(Vector3(-10.0, 0.0, 0.0)), 0.0), "Сектор 90° — фланг, защиты нет")
	_check(is_equal_approx(point.protection_from(Vector3(0.0, 0.0, 10.0)), 0.0), "Сзади — защиты нет")
	_check(point.covers_point(Vector3(0.5, 0.0, 0.5)), "Точка в радиусе покрыта")
	_check(not point.covers_point(Vector3(2.0, 0.0, 0.0)), "Точка вне радиуса не покрыта")


func _test_factors() -> void:
	print("CoverSystemTest")
	_check(is_equal_approx(CoverSystem.quality_from_layer(1), CoverSystem.TERRAIN_QUALITY), "Слой terrain → 0.40")
	_check(is_equal_approx(CoverSystem.quality_from_layer(8), CoverSystem.HARD_QUALITY), "Слой cover_hard → 0.70")
	_check(is_equal_approx(CoverSystem.quality_from_layer(16), 0.0), "Посторонний слой — не укрытие")
	_check(is_equal_approx(CoverSystem.hit_factor(0.0), 1.0), "Без укрытия шанс попадания ×1")
	_check(absf(CoverSystem.hit_factor(0.85) - 0.49) < 0.0001, "При 0.85 шанс попадания ×0.49")
	_check(absf(CoverSystem.damage_factor(0.85, false) - 0.5325) < 0.0001, "При 0.85 урон по пехоте ×0.5325")
	_check(is_equal_approx(CoverSystem.damage_factor(0.85, true), 1.0), "Броня: укрытие урон не режет")
	_check(absf(CoverSystem.suppression_factor(0.85) - 0.575) < 0.0001, "При 0.85 подавление ×0.575")
	_check(absf(CoverSystem.hit_factor(5.0) - 0.49) < 0.0001, "Потолок защиты 0.85")


func _test_index() -> void:
	print("CoverIndexTest")
	CoverIndex.clear()
	var first: CoverPoint = CoverPoint.new()
	first.position = Vector3.ZERO
	first.normal = Vector3(0.0, 0.0, -1.0)
	first.quality = 0.5
	first.capacity = 1
	first.radius = 1.0
	var second: CoverPoint = CoverPoint.new()
	second.position = Vector3(0.0, 0.0, -20.0)
	second.normal = Vector3(0.0, 0.0, -1.0)
	second.quality = 0.8
	second.radius = 1.0
	_check(CoverIndex.register(first), "Точка регистрируется")
	_check(not CoverIndex.register(first), "Повторная регистрация отклоняется")
	CoverIndex.register(second)
	_check(CoverIndex.count() == 2, "В реестре две точки")
	_check(CoverIndex.best_protection(Vector3.ZERO, Vector3(0.0, 0.0, -10.0)) == 0.5, "Лучшая защита на позиции — 0.5")
	_check(CoverIndex.best_protection(Vector3.ZERO, Vector3(10.0, 0.0, 0.0)) == 0.0, "С фланга точка не защищает")
	var found: Array[CoverPoint] = CoverIndex.find_best(Vector3.ZERO, 20.0, Vector3(0.0, 0.0, -10.0))
	_check(found.has(first), "find_best находит точку в радиусе")
	_check(not found.has(second), "find_best не берёт точку снаружи radius")
	CoverIndex.unregister(first)
	_check(CoverIndex.count() == 1, "unregister снимает точку")
	CoverIndex.clear()
	_check(CoverIndex.count() == 0, "clear очищает реестр")


func _test_low_ray() -> void:
	print("LowRayTest")
	var world: World3D = get_tree().root.world_3d
	var body_point: Vector3 = Vector3(0.0, 0.45, -0.35)
	var eye_point: Vector3 = Vector3(0.0, 1.3, -10.0)
	var clean: Dictionary = CoverSystem.low_ray(world, body_point, eye_point)
	_check(is_equal_approx(float(clean["quality"]), 0.0), "Пустое поле — низкий луч не перекрыт")
	_wall = _spawn_blocker(Vector3(0.0, 0.45, -3.0), Vector3(4.0, 0.9, 0.2), 4)
	await get_tree().physics_frame
	var blocked: Dictionary = CoverSystem.low_ray(world, body_point, eye_point)
	_check(is_equal_approx(float(blocked["quality"]), CoverSystem.HARD_QUALITY), "Стена перекрыла низкий луч → 0.70")
	_check(LineOfSight.has_line_of_sight(world, eye_point, Vector3(0.0, 1.0, 0.0)), "Глаза над стеной стену видят")
	_check(blocked.get("collider") != null, "Низкий луч вернул коллайдер")


func _test_unit_integration() -> void:
	print("UnitCoverTest")
	var shooter_weapon: WeaponProfile = _make_weapon(20.0, 0.05, 0.0, 1.0, 10.0)
	var target_weapon: WeaponProfile = _make_weapon(1.0, 0.05, 0.0, 0.0, 0.0)
	var shooter: Unit = _spawn_unit(_make_profile(200.0, shooter_weapon), Unit.Team.ENEMY, Vector3(0.0, 0.0, -10.0))
	var target: Unit = _spawn_unit(_make_profile(200.0, target_weapon), Unit.Team.PLAYER, Vector3(0.0, 0.0, 0.0))
	await get_tree().physics_frame
	var protection: float = target.get_cover_protection(shooter)
	_check(is_equal_approx(protection, CoverSystem.HARD_QUALITY), "Стена за целью даёт 0.70 без CoverSource")
	_check(not target.is_prone, "В укрытии боец не ложится")

	# CoverSource переопределяет качество.
	var source: CoverSource = CoverSource.new()
	source.quality = 0.9
	source.sector_yaw_degrees = 360.0
	_wall.add_child(source)
	_check(absf(target.get_cover_protection(shooter) - 0.85) < 0.0001, "CoverSource 0.9 и потолок 0.85")

	# Фланговый огонь: укрытие-точка не режет.
	CoverIndex.clear()
	var point: CoverPoint = CoverPoint.new()
	point.position = target.global_position
	point.normal = Vector3(0.0, 0.0, -1.0)
	point.quality = 0.8
	point.radius = 1.0
	CoverIndex.register(point)
	_check(absf(target.get_cover_protection(shooter) - 0.85) < 0.0001, "Точка + max() с геометрией даёт 0.85")
	var flank_shooter: Unit = _spawn_unit(
		_make_profile(200.0, _make_weapon(20.0, 0.05, 0.0, 1.0, 10.0)),
		Unit.Team.ENEMY, Vector3(10.0, 0.0, 0.0)
	)
	await get_tree().physics_frame
	_check(target.get_cover_protection(flank_shooter) < 0.01, "Фланговый огонь: ни точки, ни геометрии")
	source.queue_free()
	flank_shooter.queue_free()
	await get_tree().process_frame

	# Урон и подавление по прилёту с зафиксированной защитой.
	target.health = 100.0
	target.suppression = 0.0
	shooter._queue_flying_shot(target, 0.01, true, target.get_target_point(), 0.7)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var expected_damage: float = 20.0 * CoverSystem.damage_factor(0.7, false)
	_check(absf((100.0 - target.health) - expected_damage) < 0.01, "Урон по прилёту умножен на защиту 0.7")
	_check(absf(target.suppression - 10.0 * CoverSystem.suppression_factor(0.7)) < 0.01, "Подавление по прилёту умножено на защиту 0.7")

	# Кроме низкой точки, та же пуля бьёт без укрытия.
	CoverIndex.clear()
	target.health = 100.0
	target.suppression = 0.0
	shooter._queue_flying_shot(target, 0.01, true, target.get_target_point(), 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(absf((100.0 - target.health) - 20.0) < 0.01, "Без укрытия урон полный")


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


func _cleanup_all() -> void:
	for unit: Unit in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	for node: Node in _extras:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.queue_free()
	_extras.clear()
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
	print("M8 cover tests: %d checks, %d failed" % [_checks, _failures])
