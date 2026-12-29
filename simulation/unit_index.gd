class_name UnitIndex
extends RefCounted
## Пространственный индекс юнитов: выборка кандидатов по сетке вместо полного перебора
## группы `units` на каждый скан цели. Индекс пересобирается не чаще раза в
## `REBUILD_INTERVAL_MSEC` миллисекунд и при явном `invalidate()`.
## Чистая навигационная математика: не знает про UI, камеру и правила боя.

const CELL_SIZE: float = 8.0
const REBUILD_INTERVAL_MSEC: int = 100
## Запас к радиусу запроса: юнит мог сдвинуться между пересборками индекса
## (скорость до ~4,2 м/с, за 100 мс это меньше полуметра).
const QUERY_MARGIN: float = 2.0

## Две сетки: по индексу стороны (`Unit.Team`). Скану цели нужны только чужие.
static var _cells_by_team: Array[Dictionary] = [{}, {}]
static var _built_at_msec: int = -1000000
static var _rebuilt_count: int = 0


## Сбросить индекс: следующий запрос пересоберёт его.
static func invalidate() -> void:
	_built_at_msec = -1000000


## Юниты в радиусе `radius` от точки (с запасом `QUERY_MARGIN`); может быть больше,
## чем строго попадающих в радиус. Точную проверку дистанции делает вызывающий.
## `team_filter` — сторона: `-1` любые, иначе только юниты этой стороны.
static func query(center: Vector3, radius: float, team_filter: int = -1) -> Array[Unit]:
	_ensure_fresh()
	var result: Array[Unit] = []
	var reach: float = maxf(radius, 0.0) + QUERY_MARGIN
	var min_x: int = floori((center.x - reach) / CELL_SIZE)
	var max_x: int = floori((center.x + reach) / CELL_SIZE)
	var min_z: int = floori((center.z - reach) / CELL_SIZE)
	var max_z: int = floori((center.z + reach) / CELL_SIZE)
	var team_start: int = 0
	var team_end: int = 1
	if team_filter >= 0 and team_filter < _cells_by_team.size():
		team_start = team_filter
		team_end = team_filter
	for team_index: int in range(team_start, team_end + 1):
		var cells: Dictionary = _cells_by_team[team_index]
		for cell_x: int in range(min_x, max_x + 1):
			for cell_z: int in range(min_z, max_z + 1):
				var bucket: Array = cells.get(Vector2i(cell_x, cell_z), [])
				for node: Variant in bucket:
					var unit: Unit = node as Unit
					if unit == null or not is_instance_valid(unit) or not unit.is_alive():
						continue
					var dx: float = unit.global_position.x - center.x
					var dz: float = unit.global_position.z - center.z
					if dx * dx + dz * dz <= reach * reach:
						result.append(unit)
	return result


## Сколько раз индекс пересобирался — для тестов.
static func get_rebuild_count() -> int:
	return _rebuilt_count


static func cell_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / CELL_SIZE), floori(position.z / CELL_SIZE))


static func _ensure_fresh() -> void:
	var now: int = Time.get_ticks_msec()
	if now - _built_at_msec < REBUILD_INTERVAL_MSEC:
		return
	_rebuild(now)


static func _rebuild(now: int) -> void:
	_cells_by_team[0].clear()
	_cells_by_team[1].clear()
	_rebuilt_count += 1
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not unit.is_alive():
			continue
		var cells: Dictionary = _cells_by_team[unit.team]
		var key: Vector2i = cell_of(unit.global_position)
		var bucket: Array = cells.get(key, [])
		bucket.append(unit)
		cells[key] = bucket
	_built_at_msec = now
