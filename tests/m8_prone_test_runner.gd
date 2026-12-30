extends Node
## Headless-проверки M8.2: «лежа» — пороги, гистерезис, множители,
## приоритет приказа и отмена при появлении укрытия.

var _checks: int = 0
var _failures: int = 0
var _units: Array[Unit] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	CoverIndex.clear()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_test_pure()
	await _test_unit_states()


func _test_pure() -> void:
	print("ProneStateTest")
	_check(ProneState.should_enter(35.0, false, false), "Подавление 35 без укрытия и приказа → лечь")
	_check(not ProneState.should_enter(34.9, false, false), "Порог входа 35")
	_check(not ProneState.should_enter(40.0, true, false), "Есть свободное укрытие — не ложится")
	_check(not ProneState.should_enter(40.0, false, true), "Есть приказ — не ложится")
	_check(ProneState.should_stay(10.0, 1.0, false), "Удержание 1.5 с не даёт вскочить сразу")
	_check(not ProneState.should_stay(10.0, 2.0, false), "После удержания и подавления ≤20 встаёт")
	_check(ProneState.should_stay(25.0, 2.0, false), "Подавление выше 20 удерживает лежать")
	_check(not ProneState.should_stay(30.0, 0.2, true), "Появилось укрытие — встаёт")


func _test_unit_states() -> void:
	print("UnitProneTest")
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"prone_test"
	profile.max_health = 100.0
	profile.move_speed = 4.0
	profile.sight_range = 30.0
	profile.weapon = null
	profile.has_shovel = false
	var unit: Unit = _spawn(profile, Vector3(0.0, 0.0, 0.0))
	_check(not unit.is_prone, "Новый боец стоит")
	_check(unit.get_prone_hit_factor() == 1.0 and unit.get_prone_damage_factor() == 1.0, "Стоящий — множители 1.0")

	unit.suppression = 40.0
	unit._tick_prone(0.01)
	_check(unit.is_prone, "Подавление 40 без укрытия — ложится")
	_check(absf(unit.get_prone_hit_factor() - 0.85) < 0.0001, "Лежачий: попадание ×0.85")
	_check(absf(unit.get_prone_damage_factor() - 0.70) < 0.0001, "Лежачий: урон ×0.70")
	_check(absf(unit.get_prone_suppression_factor() - 0.60) < 0.0001, "Лежачий: подавление ×0.60")
	_check(absf(unit.get_prone_speed_factor() - 0.40) < 0.0001, "Лежачий: скорость ×0.40")
	var target_y: float = unit.get_target_point().y - unit.global_position.y
	_check(absf(target_y - 0.35) < 0.0001, "Точка прицела лежачего +0.35")

	unit.suppression = 5.0
	unit._tick_prone(0.01)
	_check(unit.is_prone, "После снятия подавления держится до истечения удержания")
	unit._tick_prone(1.6)
	_check(not unit.is_prone, "После удержания 1.5 с встаёт")
	_check(absf(unit.get_target_point().y - 1.0) < 0.0001, "Стоящий снова целится на +1.0")

	# Приказ игрока важнее авто-состояния.
	unit.suppression = 60.0
	unit._tick_prone(0.41)
	_check(unit.is_prone, "Снова лёг под огнём")
	unit.order_move(Vector3(3.0, 0.0, 0.0))
	_check(not unit.is_prone, "Любой order_move поднимает сразу")
	unit.suppression = 0.0
	unit.clear_orders()
	await get_tree().physics_frame

	# Свободное укрытие рядом отменяет лежание.
	CoverIndex.clear()
	var point: CoverPoint = CoverPoint.new()
	point.position = unit.global_position + Vector3(1.0, 0.0, 0.0)
	point.normal = unit.get_forward_direction()
	point.quality = 0.6
	point.radius = 1.0
	point.capacity = 1
	CoverIndex.register(point)
	unit.suppression = 60.0
	unit._tick_prone(0.5)
	_check(not unit.is_prone, "Рядом свободное укрытие — не ложится")
	CoverIndex.clear()
	await get_tree().process_frame

	unit.queue_free()
	_units.clear()
	await get_tree().process_frame


func _spawn(profile: UnitProfile, position: Vector3) -> Unit:
	var unit: Unit = Unit.new()
	unit.profile = profile
	unit.team = Unit.Team.PLAYER
	unit.position = position
	unit.auto_use_satchel = false
	add_child(unit)
	_units.append(unit)
	return unit


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M8 prone tests: %d checks, %d failed" % [_checks, _failures])
