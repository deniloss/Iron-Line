class_name CoverIndex
extends RefCounted
## M8: статический пространственный реестр точек укрытия (прецедент UnitIndex).
## Сетка CELL_SIZE; регистрируют CoverPointNode и TrenchLayer, чистит арена в _ready
## (иначе статические данные протекают между тестами и сценами).

const CELL_SIZE: float = 8.0
const MAX_POINTS: int = 256

static var _cells: Dictionary = {}
static var _points: Array[CoverPoint] = []
static var _next_id: int = 1


static func clear() -> void:
	_cells.clear()
	_points.clear()
	_next_id = 1


static func count() -> int:
	return _points.size()


static func get_points() -> Array[CoverPoint]:
	var copy: Array[CoverPoint] = []
	copy.assign(_points)
	return copy


static func register(point: CoverPoint) -> bool:
	if point == null or _points.has(point):
		return false
	if _points.size() >= MAX_POINTS:
		return false
	if point.id == 0:
		point.id = _next_id
		_next_id += 1
	_points.append(point)
	var key: Vector2i = cell_of(point.position)
	var bucket: Array = _cells.get(key, [])
	bucket.append(point)
	_cells[key] = bucket
	return true


static func unregister(point: CoverPoint) -> void:
	if point == null:
		return
	if not _points.has(point):
		return
	_points.erase(point)
	var key: Vector2i = cell_of(point.position)
	var bucket: Array = _cells.get(key, [])
	bucket.erase(point)
	if bucket.is_empty():
		_cells.erase(key)
	else:
		_cells[key] = bucket


static func cell_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / CELL_SIZE), floori(position.z / CELL_SIZE))


## Точки, покрывающие `position` (в пределах radius), с защитой от `threat`.
## Отсортированы: сначала лучшая защита, при равенстве — ближайшая.
static func find_best(
	position: Vector3, radius: float, threat: Vector3, max_results: int = 4
) -> Array[CoverPoint]:
	var found: Array[CoverPoint] = []
	var reach: int = maxi(1, ceili(maxf(radius, 0.1) / CELL_SIZE))
	var center: Vector2i = cell_of(position)
	for cell_x: int in range(center.x - reach, center.x + reach + 1):
		for cell_z: int in range(center.y - reach, center.y + reach + 1):
			var bucket: Array = _cells.get(Vector2i(cell_x, cell_z), [])
			for entry: Variant in bucket:
				var point: CoverPoint = entry as CoverPoint
				if point == null:
					continue
				if found.has(point):
					continue
				if not point.covers_point(position):
					continue
				if point.distance_to(position) > radius:
					continue
				found.append(point)
	found.sort_custom(func(a: CoverPoint, b: CoverPoint) -> bool:
		var protection_a: float = a.protection_from(threat)
		var protection_b: float = b.protection_from(threat)
		if not is_equal_approx(protection_a, protection_b):
			return protection_a > protection_b
		return a.distance_to(position) < b.distance_to(position)
	)
	if found.size() > max_results:
		found.resize(max_results)
	return found


## Лучшая защита от `threat` среди точек, покрывающих позицию (0, если укрытия нет).
static func best_protection(position: Vector3, threat: Vector3) -> float:
	var best: float = 0.0
	var reach: int = 1
	var center: Vector2i = cell_of(position)
	for cell_x: int in range(center.x - reach, center.x + reach + 1):
		for cell_z: int in range(center.y - reach, center.y + reach + 1):
			var bucket: Array = _cells.get(Vector2i(cell_x, cell_z), [])
			for entry: Variant in bucket:
				var point: CoverPoint = entry as CoverPoint
				if point == null or not point.covers_point(position):
					continue
				best = maxf(best, point.protection_from(threat))
	return best


## Сколько живых бойцов сейчас стоит в зоне точки. `exclude` не считается:
## боец, который сам стоит у этой точки, не должен делать её «занятой» для себя.
static func occupant_count(point: CoverPoint, exclude: Unit = null) -> int:
	var count: int = 0
	for unit: Unit in UnitIndex.query(point.position, point.radius, -1):
		if unit == null or not is_instance_valid(unit) or not unit.is_alive():
			continue
		if unit == exclude:
			continue
		if point.distance_to(unit.global_position) <= point.radius:
			count += 1
	return count


## Есть ли в радиусе `radius` свободное (по capacity) укрытие с ненулевой защитой от threat.
static func has_free_cover(
	position: Vector3, radius: float, threat: Vector3, exclude: Unit = null
) -> bool:
	for point: CoverPoint in find_best(position, radius, threat, 8):
		if point.protection_from(threat) <= 0.001:
			continue
		if occupant_count(point, exclude) < maxi(point.capacity, 1):
			return true
	return false
