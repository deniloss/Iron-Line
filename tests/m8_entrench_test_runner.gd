extends Node
## Headless-проверки M8.3: окапывание — скорость, склон, появление CoverPoint,
## сохранение окопа после ухода, лимит 40, два MultiMesh на арену.

var _checks: int = 0
var _failures: int = 0
var _units: Array[Unit] = []
var _signals: int = 0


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
	_test_pure()
	await _test_layer_and_unit()
	await _test_limit()


func _test_pure() -> void:
	print("EntrenchmentTest")
	_check(absf(Entrenchment.rate_per_second(1.0, 0.0, 0.0) - 0.04) < 0.0001, "Полный окоп за 25 с при rate 1.0")
	_check(Entrenchment.rate_per_second(1.0, 16.0, 0.0) == 0.0, "Склон 16° — копать нельзя")
	_check(Entrenchment.rate_per_second(1.0, 14.0, 0.0) > 0.0, "Склон 14° — можно")
	_check(absf(Entrenchment.rate_per_second(1.0, 0.0, 100.0) - 0.016) < 0.0001, "Подавление 100 замедляет на 60%")
	_check(absf(Entrenchment.quality_for(0.35) - 0.35) < 0.0001, "На 0.35 качество 0.35")
	_check(absf(Entrenchment.quality_for(1.0) - 0.85) < 0.0001, "На 1.0 качество 0.85")
	_check(is_equal_approx(TerrainProbe.height_at(Vector3.ZERO), 0.0), "Без террейна высота 0")
	_check(TerrainProbe.normal_at(Vector3.ZERO).is_equal_approx(Vector3.UP), "Без террейна нормаль вверх")


func _test_layer_and_unit() -> void:
	print("TrenchLayerTest")
	EventBus.trench_progressed.connect(_count_signal)
	var layer: TrenchLayer = TrenchLayer.new()
	add_child(layer)
	await get_tree().process_frame
	var multi_count: int = 0
	for child: Node in layer.get_children():
		if child is MultiMeshInstance3D:
			multi_count += 1
	_check(multi_count == 2, "TrenchLayer: два MultiMeshInstance3D на арену")
	_check(layer.get_trench_count() == 0, "Новый слой пуст")

	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"digger"
	profile.max_health = 100.0
	profile.move_speed = 4.0
	profile.sight_range = 30.0
	profile.has_shovel = true
	profile.entrench_rate = 1.0
	var unit: Unit = _spawn(profile, Vector3(0.0, 0.0, 0.0))
	unit.set_physics_process(false)

	for _i: int in 14:
		unit._tick_entrench(0.1)
	_check(is_equal_approx(unit.entrench_progress, 0.0), "Первые 1.5 с — только простой, прогресса нет")
	_check(layer.get_trench_count() == 0, "Пока не копает — окопа нет")

	for _i: int in 100:
		unit._tick_entrench(0.1)
	_check(unit.entrench_progress > Entrenchment.COVER_APPEARS_AT, "Через ~10 с прогресс перешёл 0.35")
	_check(layer.get_trench_count() == 1, "Окоп создан на слое")
	_check(CoverIndex.count() == 1, "На 0.35 появился CoverPoint")
	_check(_signals > 0, "Сигнал trench_progressed дошёл до слоя")
	var point: CoverPoint = layer.get_cover_point_near(unit.global_position, 2.0)
	_check(point != null and point.kind == CoverPoint.Kind.ENTRENCHED, "Точка окопа — типа ENTRENCHED")
	_check(point != null and absf(point.protection_from(point.position + point.normal * 10.0) - point.quality) < 0.0001, "Окоп защищает с фронта")
	if point != null:
		_check(point.protection_from(point.position - point.normal * 10.0) == 0.0, "С тыла окоп не защищает")

	for _i: int in 200:
		unit._tick_entrench(0.1)
	_check(is_equal_approx(unit.entrench_progress, 1.0), "Через 25 с копания прогресс 1.0")
	_check(point != null and absf(point.quality - 0.85) < 0.001, "Полный окоп quality 0.85")

	# Уход: прогресс бойца сбрасывается, окоп и CoverPoint остаются.
	unit.order_move(Vector3(4.0, 0.0, 0.0))
	unit._tick_entrench(0.1)
	_check(is_equal_approx(unit.entrench_progress, 0.0), "При движении прогресс бойца сбрасывается")
	_check(layer.get_trench_count() == 1 and CoverIndex.count() == 1, "Окоп остался после ухода бойца")
	unit.clear_orders()

	# Боец без лопаты не копает.
	profile.has_shovel = false
	for _i: int in 300:
		unit._tick_entrench(0.1)
	_check(is_equal_approx(unit.entrench_progress, 0.0), "Без лопаты не копает")

	# Возврат к своему окопу — прогресс подхватывается.
	profile.has_shovel = true
	unit._entrench_idle = 0.0
	unit._tick_entrench(2.0)
	_check(unit.entrench_progress >= 0.85, "Вернувшись к окопу, боец подхватывает прогресс")

	unit.queue_free()
	_units.erase(unit)
	layer.queue_free()
	await get_tree().process_frame
	CoverIndex.clear()


func _test_limit() -> void:
	print("TrenchLimitTest")
	CoverIndex.clear()
	var layer: TrenchLayer = TrenchLayer.new()
	add_child(layer)
	await get_tree().process_frame
	for index: int in Entrenchment.MAX_TRENCHES + 1:
		var unit: Unit = _spawn(UnitProfile.new(), Vector3(float(index) * 8.0, 0.0, 0.0))
		unit.profile.id = &"limit"
		EventBus.trench_progressed.emit(unit, 0.5)
	_check(layer.get_trench_count() == Entrenchment.MAX_TRENCHES, "Лимит 40 окопов держится")
	_check(CoverIndex.count() <= Entrenchment.MAX_TRENCHES, "CoverPoint не больше лимита")
	_check(CoverIndex.count() == Entrenchment.MAX_TRENCHES, "После вытеснения в реестре 40 точек")
	for unit: Unit in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	layer.queue_free()
	await get_tree().process_frame
	CoverIndex.clear()
	if EventBus.trench_progressed.is_connected(_count_signal):
		EventBus.trench_progressed.disconnect(_count_signal)


func _count_signal(_unit: Unit, _progress: float) -> void:
	_signals += 1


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
	print("M8 entrench tests: %d checks, %d failed" % [_checks, _failures])
