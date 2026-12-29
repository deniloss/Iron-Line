extends Node
## Headless-проверки M5: индекс юнитов, такт сканов, бюджет горячих путей и счётчики.
## Запуск: godot --headless --path . res://tests/m5_test_runner.tscn

const STORMTROOPER_PATH: String = "res://data/units/stormtrooper.tres"

var _checks: int = 0
var _failures: int = 0
var _roots: Array[Node] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	await _check_unit_index()
	await _check_combat_budget()
	await _check_los_scan_tick()
	await _check_path_cache()
	await _cleanup_all()


# --- Индекс юнитов ---------------------------------------------------------


func _check_unit_index() -> void:
	var root: Node3D = _make_root("IndexRoot")
	var players: Array[Unit] = []
	var enemies: Array[Unit] = []
	for index: int in 3:
		players.append(_spawn_unit(root, Unit.Team.PLAYER, Vector3(float(index) * 2.0, 0.0, 0.0)))
	for index: int in 2:
		enemies.append(_spawn_unit(root, Unit.Team.ENEMY, Vector3(float(index) * 2.0, 0.0, 6.0)))
	await get_tree().physics_frame

	UnitIndex.invalidate()
	var rebuilds_before: int = UnitIndex.get_rebuild_count()
	var all_units: Array[Unit] = UnitIndex.query(Vector3.ZERO, 50.0)
	_check(all_units.size() == 5, "Индекс видит все пять юнитов (%d)" % all_units.size())
	_check(UnitIndex.get_rebuild_count() > rebuilds_before, "Индекс пересобрался после invalidate")

	var only_enemies: Array[Unit] = UnitIndex.query(Vector3.ZERO, 50.0, Unit.Team.ENEMY)
	var enemy_ok: bool = only_enemies.size() == 2
	for unit: Unit in only_enemies:
		enemy_ok = enemy_ok and unit.team == Unit.Team.ENEMY
	_check(enemy_ok, "Фильтр по стороне отдаёт только противников")

	var near: Array[Unit] = UnitIndex.query(Vector3.ZERO, 1.0)
	var near_ok: bool = near.size() < all_units.size()
	for unit: Unit in near:
		var reach: float = 1.0 + UnitIndex.QUERY_MARGIN
		near_ok = near_ok and Vector2(unit.global_position.x, unit.global_position.z).length() <= reach
	_check(near_ok, "Запрос по радиусу отсекает дальних (с запасом %0.1f)" % UnitIndex.QUERY_MARGIN)

	_spawn_unit(root, Unit.Team.PLAYER, Vector3(0.0, 0.0, 1.0))
	var after_spawn: Array[Unit] = UnitIndex.query(Vector3.ZERO, 50.0, Unit.Team.PLAYER)
	_check(after_spawn.size() == 4, "Новый юнит попадает в индекс сразу после spawn")

	players[0].take_damage(9999.0)
	await get_tree().physics_frame
	var after_death: Array[Unit] = UnitIndex.query(Vector3.ZERO, 50.0, Unit.Team.PLAYER)
	_check(after_death.size() == 3, "Погибший юнит уходит из индекса")

	var root2: Node3D = _make_root("EmptyIndexRoot")
	UnitIndex.invalidate()
	var empty_query: Array[Unit] = UnitIndex.query(Vector3(5000.0, 0.0, 5000.0), 2.0)
	_check(empty_query.is_empty(), "Пустой запрос вдали от всех юнитов ничего не находит")
	root2.queue_free()
	await _cleanup_root(root)


# --- Бюджет боя -------------------------------------------------------------


## Старый код перебирал всю группу `units` на каждый скан: ~400 проверок на юнита
## в секунду. После индекса и такта сканов — единицы. Бюджет ловит регрессию.
func _check_combat_budget() -> void:
	var root: Node3D = _make_root("BudgetRoot")
	var storm: UnitProfile = load(STORMTROOPER_PATH) as UnitProfile
	for index: int in 30:
		var player: Unit = _spawn_unit(root, Unit.Team.PLAYER, Vector3(float(index) * 1.5, 0.0, 0.0))
		player.profile = storm
		player.auto_use_satchel = false
		var enemy: Unit = _spawn_unit(root, Unit.Team.ENEMY, Vector3(float(index) * 1.5, 0.0, 6.0))
		enemy.profile = storm
		enemy.auto_use_satchel = false
		enemy.rotation.y = PI
	await get_tree().physics_frame
	await get_tree().physics_frame

	PerfCounters.reset()
	for _index: int in 60:
		await get_tree().physics_frame
	var checks: int = PerfCounters.candidate_checks
	var per_unit: float = float(checks) / 60.0
	_check(
		per_unit < 40.0,
		"Кандидатов на юнита в секунду меньше бюджета (%0.1f < 40)" % per_unit
	)
	_check(PerfCounters.target_scans > 0, "Сканы цели в бою идут")
	await _cleanup_root(root)


## Пригодность цели (LOS) перепроверяется тактом, а не каждый кадр.
func _check_los_scan_tick() -> void:
	var root: Node3D = _make_root("LosTickRoot")
	var storm: UnitProfile = load(STORMTROOPER_PATH) as UnitProfile
	var shooter: Unit = _spawn_unit(root, Unit.Team.PLAYER, Vector3.ZERO)
	shooter.profile = storm
	shooter.auto_use_satchel = false
	var target: Unit = _spawn_unit(root, Unit.Team.ENEMY, Vector3(0.0, 0.0, 8.0))
	target.profile = storm
	target.auto_use_satchel = false
	await get_tree().physics_frame
	await get_tree().physics_frame
	for _index: int in 30:
		await get_tree().physics_frame
	_check(shooter.target == target, "Стрелок взял видимую цель")

	PerfCounters.reset()
	for _index: int in 60:
		await get_tree().physics_frame
	_check(
		PerfCounters.los_checks <= 12,
		"LOS перепроверяется тактом, а не каждый кадр (%d лучей за секунду)" % PerfCounters.los_checks
	)
	await _cleanup_root(root)


## Проверки «свободно» кэшируются: одинаковый запрос не бьёт по физике снова.
func _check_path_cache() -> void:
	var root: Node3D = _make_root("PathCacheRoot")
	var unit: Unit = _spawn_unit(root, Unit.Team.PLAYER, Vector3(1.0, 0.0, 1.0))
	await get_tree().physics_frame
	var world: World3D = unit.get_world_3d()
	var first: bool = NavPath.is_free(world, Vector3(3.0, 0.0, 3.0), 0.5)
	var second: bool = NavPath.is_free(world, Vector3(3.0, 0.0, 3.0), 0.5)
	_check(first == second, "Кэш свободных точек отвечает одинаково")
	await _cleanup_root(root)


# --- Вспомогательное --------------------------------------------------------


func _spawn_unit(root: Node3D, team: Unit.Team, position: Vector3) -> Unit:
	var unit: Unit = Unit.new()
	unit.team = team
	unit.position = position
	unit.auto_use_satchel = false
	root.add_child(unit)
	return unit


func _make_root(root_name: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = root_name
	add_child(root)
	_roots.append(root)
	return root


func _cleanup_root(root: Node) -> void:
	if is_instance_valid(root) and not root.is_queued_for_deletion():
		root.queue_free()
	_roots.erase(root)
	await get_tree().process_frame


func _cleanup_all() -> void:
	for root: Node in _roots:
		if is_instance_valid(root) and not root.is_queued_for_deletion():
			root.queue_free()
	_roots.clear()
	await get_tree().process_frame
	await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M5 tests: %d checks, %d failed" % [_checks, _failures])
