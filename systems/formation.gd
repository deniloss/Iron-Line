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


## S1: слоты отряда по стабильному номеру бойца (`slot_index`). Сетка
## ceil(sqrt(count)) с шагом `spacing`; фронт — поперёк направления от центроида
## живых к точке приказа. Индекс в результате = slot_index бойца, поэтому слот
## погибшего остаётся пустым, а остальные не съезжают. Сужение прохода (колонна) —
## этап S3, здесь всегда пробуется сетка.
static func build_squad_slots(
	world: World3D,
	centroid: Vector3,
	target: Vector3,
	count: int,
	spacing: float,
	body_radius: float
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
	var clearance: float = minf(spacing * 0.5, SLOT_CLEARANCE_CAP)
	for index: int in count:
		var column: int = index % columns
		var row: int = index / columns
		var lateral: float = (float(column) - float(columns - 1) * 0.5) * spacing
		# Первый ряд — ближе к цели, задние ряды уходят назад по направлению подхода.
		var depth: float = (float(row) - float(rows - 1) * 0.5) * spacing
		var slot: Vector3 = target + right * lateral + direction * depth
		slots.append(NavPath.find_free_point(world, slot, clearance, body_radius))
	return slots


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
