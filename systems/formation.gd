class_name Formation
extends RefCounted
## Построение отряда: разводит точку приказа на отдельные слоты сетки,
## чтобы отряд не сходился в одну точку и не толкался (BL-002).
## Слоты лежат вокруг точки приказа, фронт развёрнут поперёк направления подхода.
## Чистая математика расстановки: не знает про UI, камеру и бой.

const INFANTRY_SPACING: float = 1.8
const TANK_SPACING: float = 4.0
const STATIC_SPACING: float = 3.0
## Зазор от стен для слота: половина шага, но не больше этого значения.
const SLOT_CLEARANCE_CAP: float = 1.2
const FALLBACK_DIRECTION: Vector3 = Vector3(0.0, 0.0, -1.0)
## S3: насколько `find_free_point` имеет право сдвинуть слот, иначе это уже колонна.
const SLOT_PUSH_TOLERANCE: float = 0.5
## Слоты должны стоять друг от друга не ближе этой доли шага строя.
const SLOT_UNIQUE_FACTOR: float = 0.9
## Шаг выборки маршрута якоря при проверке, влезает ли по нему фронт строя.
const ROUTE_SAMPLE_FACTOR: float = 0.5
const MIN_ROUTE_SAMPLE: float = 0.25


## Результат выбора построения S3: слоты по `slot_index` и признак колонны.
class SquadFormation extends RefCounted:
	var slots: Array[Vector3] = []
	var is_column: bool = false


## Слоты для отряда: результат выровнен по `units` (индекс в -> точка для этого юнита).
static func build_slots(units: Array[Unit], target: Vector3) -> Array[Vector3]:
	var slots: Array[Vector3] = []
	if units.is_empty():
		return slots
	if units.size() == 1:
		slots.append(target)
		return slots

	var spacing: float = _spacing(units)
	var direction: Vector3 = _approach_direction(units, target)
	var right: Vector3 = direction.cross(Vector3.UP).normalized()
	var columns: int = int(ceil(sqrt(float(units.size()))))
	var rows: int = int(ceil(float(units.size()) / float(columns)))
	var world: World3D = units[0].get_world_3d()
	var body_radius: float = units[0].get_body_radius()
	var clearance: float = minf(spacing * 0.5, SLOT_CLEARANCE_CAP)

	var grid: Array[Vector3] = []
	for index: int in units.size():
		var column: int = index % columns
		var row: int = index / columns
		var lateral: float = (float(column) - float(columns - 1) * 0.5) * spacing
		# Первый ряд — ближе к отряду, задние ряды уходят за точку приказа.
		var depth: float = (float(row) - float(rows - 1) * 0.5) * spacing
		var slot: Vector3 = target + right * lateral + direction * depth
		grid.append(NavPath.find_free_point(world, slot, clearance, body_radius))

	# Жадная раздача: ближайший юнит получает ближайший свободный слот.
	var taken: Array[bool] = []
	taken.resize(grid.size())
	taken.fill(false)
	var order: Array[int] = []
	for index: int in units.size():
		order.append(index)
	order.sort_custom(
		func(left: int, right_index: int) -> bool:
			return (
				units[left].global_position.distance_to(target)
				< units[right_index].global_position.distance_to(target)
			)
	)

	slots.resize(units.size())
	for unit_index: int in order:
		var best_index: int = -1
		var best_distance: float = INF
		for slot_index: int in grid.size():
			if taken[slot_index]:
				continue
			var distance: float = units[unit_index].global_position.distance_to(grid[slot_index])
			if distance < best_distance:
				best_distance = distance
				best_index = slot_index
		if best_index < 0:
			continue
		taken[best_index] = true
		slots[unit_index] = grid[best_index]
	return slots


## Слоты сетки по стабильному номеру бойца (`slot_index`), без проверок S3.
## Индекс в результате = slot_index бойца, поэтому слот погибшего остаётся пустым,
## а остальные не съезжают. Проверку узости и откат в колонну делает
## `build_squad_formation` (S3).
static func build_squad_slots(
	world: World3D,
	centroid: Vector3,
	target: Vector3,
	count: int,
	spacing: float,
	body_radius: float
) -> Array[Vector3]:
	var slots: Array[Vector3] = _build_squad_grid(centroid, target, count, spacing)
	if slots.is_empty():
		return slots
	var clearance: float = minf(spacing * 0.5, SLOT_CLEARANCE_CAP)
	for index: int in slots.size():
		slots[index] = NavPath.find_free_point(world, slots[index], clearance, body_radius)
	return slots


## S3: выбрать построение. Сначала пробуется сетка; она годится, только если все
## её слоты свободны ДО отжима, `find_free_point` не сдвинул их больше чем на
## 0.5 м, слоты не налезают друг на друга, а фронт строя проходит по коридору
## маршрута якоря. Иначе — колонна вдоль маршрута от цели назад с шагом spacing.
static func build_squad_formation(
	world: World3D,
	route: PackedVector3Array,
	centroid: Vector3,
	target: Vector3,
	count: int,
	spacing: float,
	body_radius: float
) -> SquadFormation:
	var result: SquadFormation = SquadFormation.new()
	if count <= 0:
		return result
	var clearance: float = minf(spacing * 0.5, SLOT_CLEARANCE_CAP)
	var ideal: Array[Vector3] = _build_squad_grid(centroid, target, count, spacing)
	var slots: Array[Vector3] = []
	var grid_ok: bool = ideal.size() == count
	if grid_ok:
		for index: int in ideal.size():
			if not NavPath.is_free(world, ideal[index], body_radius):
				grid_ok = false
				break
			var pushed: Vector3 = NavPath.find_free_point(
				world, ideal[index], clearance, body_radius
			)
			if _flat_distance(pushed, ideal[index]) > SLOT_PUSH_TOLERANCE:
				grid_ok = false
				break
			slots.append(pushed)
	if grid_ok and not _slots_unique(slots, spacing):
		grid_ok = false
	if grid_ok and not _route_fits_formation(world, route, count, spacing, body_radius):
		grid_ok = false
	if grid_ok:
		result.slots = slots
		return result
	result.is_column = true
	result.slots = build_column_slots(route, centroid, target, count, spacing)
	return result


## Колонна S3: точки вдоль маршрута якоря от цели назад с шагом spacing.
## Индекс слота = slot_index; если маршрут короче колонны — продолжаем назад
## по направлению последнего отрезка. Возвращает count точек (или меньше при count<=0).
static func build_column_slots(
	route: PackedVector3Array,
	centroid: Vector3,
	target: Vector3,
	count: int,
	spacing: float
) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if count <= 0:
		return result
	var path: PackedVector3Array = route
	if path.size() < 2:
		path = PackedVector3Array([centroid, target])
	# Маршрут разворачиваем: индекс 0 — цель, дальше — назад по пройденной линии.
	var reversed: Array[Vector3] = []
	reversed.append(path[path.size() - 1])
	for index: int in range(path.size() - 2, -1, -1):
		reversed.append(path[index])
	var backward: Vector3 = Vector3.ZERO
	if reversed.size() >= 2:
		backward = reversed[1] - reversed[0]
		backward.y = 0.0
	if backward.length() < 0.001:
		backward = centroid - target
		backward.y = 0.0
	if backward.length() < 0.001:
		backward = FALLBACK_DIRECTION
	backward = backward.normalized()

	result.append(reversed[0])
	var cursor: Vector3 = reversed[0]
	var segment: int = 0
	while result.size() < count:
		var remaining: float = spacing
		var point: Vector3 = cursor
		while remaining > 0.0001:
			if segment >= reversed.size() - 1:
				point += backward * remaining
				remaining = 0.0
				break
			var next_point: Vector3 = reversed[segment + 1]
			var to_next: Vector3 = next_point - point
			to_next.y = 0.0
			var length: float = to_next.length()
			if length <= remaining + 0.0001:
				remaining -= length
				point = next_point
				segment += 1
			else:
				point += to_next.normalized() * remaining
				remaining = 0.0
		cursor = point
		result.append(cursor)
	return result


## Идеальная сетка отряда (без отжима от стен). Служебная для S1-слотов и S3.
static func _build_squad_grid(
	centroid: Vector3,
	target: Vector3,
	count: int,
	spacing: float
) -> Array[Vector3]:
	var slots: Array[Vector3] = []
	if count <= 0:
		return slots
	var direction: Vector3 = target - centroid
	direction.y = 0.0
	if direction.length() < 0.1:
		direction = FALLBACK_DIRECTION
	else:
		direction = direction.normalized()
	var right: Vector3 = direction.cross(Vector3.UP).normalized()
	var columns: int = int(ceil(sqrt(float(count))))
	var rows: int = int(ceil(float(count) / float(columns)))
	for index: int in count:
		var column: int = index % columns
		var row: int = index / columns
		var lateral: float = (float(column) - float(columns - 1) * 0.5) * spacing
		# Первый ряд — ближе к цели, задние ряды уходят назад по направлению подхода.
		var depth: float = (float(row) - float(rows - 1) * 0.5) * spacing
		slots.append(target + right * lateral + direction * depth)
	return slots


## S3: слоты сетки не должны совпадать/налезать: минимум 0.9 шага строя.
static func _slots_unique(slots: Array[Vector3], spacing: float) -> bool:
	var minimum: float = spacing * SLOT_UNIQUE_FACTOR
	for index: int in slots.size():
		for other: int in range(index + 1, slots.size()):
			if _flat_distance(slots[index], slots[other]) < minimum:
				return false
	return true


## S3: влезает ли фронт сетки в коридор маршрута якоря. Идём по отрезкам
## маршрута с шагом ~полшага строя и проверяем цилиндр тела в каждой колонке
## идеальной сетки поперёк движения. Узкий проход (4 м на 5 бойцов) не пройдёт.
static func _route_fits_formation(
	world: World3D,
	route: PackedVector3Array,
	count: int,
	spacing: float,
	body_radius: float
) -> bool:
	if world == null or route.size() < 2:
		return true
	var columns: int = int(ceil(sqrt(float(count))))
	var step: float = maxf(spacing * ROUTE_SAMPLE_FACTOR, MIN_ROUTE_SAMPLE)
	for index: int in range(route.size() - 1):
		var from_point: Vector3 = route[index]
		var to_point: Vector3 = route[index + 1]
		var tangent: Vector3 = to_point - from_point
		tangent.y = 0.0
		var length: float = tangent.length()
		if length < 0.01:
			continue
		tangent = tangent.normalized()
		var side: Vector3 = tangent.cross(Vector3.UP).normalized()
		var pieces: int = maxi(1, int(ceil(length / step)))
		for piece: int in range(pieces + 1):
			var point: Vector3 = from_point.lerp(to_point, float(piece) / float(pieces))
			for column: int in columns:
				var lateral: float = (float(column) - float(columns - 1) * 0.5) * spacing
				if not NavPath.is_free(world, point + side * lateral, body_radius):
					return false
	return true


## Шаг сетки по самому крупному юниту в отряде: танк не должен встать в шаг пехоты.
static func _spacing(units: Array[Unit]) -> float:
	var spacing: float = INFANTRY_SPACING
	for unit: Unit in units:
		spacing = maxf(spacing, _spacing_for(unit))
	return spacing


static func _spacing_for(unit: Unit) -> float:
	if unit == null:
		return INFANTRY_SPACING
	if unit.is_armored():
		return TANK_SPACING
	if unit.move_speed <= 0.01:
		return STATIC_SPACING
	return INFANTRY_SPACING


## Фронт построения разворачивается поперёк направления на точку приказа.
static func _approach_direction(units: Array[Unit], target: Vector3) -> Vector3:
	var centroid: Vector3 = Vector3.ZERO
	for unit: Unit in units:
		centroid += unit.global_position
	centroid /= float(units.size())
	var direction: Vector3 = target - centroid
	direction.y = 0.0
	if direction.length() < 0.1:
		return FALLBACK_DIRECTION
	return direction.normalized()


static func _flat_distance(from_point: Vector3, to_point: Vector3) -> float:
	return Vector2(from_point.x - to_point.x, from_point.z - to_point.z).length()
