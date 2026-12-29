class_name NavPath
extends RefCounted
## Путь юнита: коридор по навмешу, «резинка» с отжимом от стен и упрощение линии.
## Навмеш задаёт только коридор; запас от стен считается физическим запросом формы,
## поэтому линия пути может лежать вне навмеша — по ней юнита ведёт `Unit`.
## Чистая навигационная математика: не знает про UI, камеру и правила боя.
##
## Порядок: путь по навмешу -> сгущение -> несколько проходов «резинки»
## (точка тянется к середине соседей, затем отжимается от стен) -> упрощение линии.
## Сглаживание убирает зигзаги: линия идёт дугой вокруг угла, а не зубцами.

## Слои `terrain` (1) и `cover_hard` (4): только они мешают движению.
const BLOCKER_MASK: int = (1 << 0) | (1 << 3)
## Высота проверки габаритов: от земли до роста юнита.
const FREE_HEIGHT: float = 1.5
const BODY_MARGIN: float = 0.05
## Бинарный поиск сдвига вбок и запас расстояния, на котором он ищется.
const PUSH_STEPS: int = 6
const PUSH_EXTRA: float = 1.0
## Сгущение и «резинка»: шаг точек, число проходов и доля сглаживания.
const DENSIFY_STEP: float = 0.7
const SMOOTH_ITERATIONS: int = 8
const SMOOTH_WEIGHT: float = 0.5
## Допуск упрощения линии: меньше — точнее, больше — ровнее.
const SIMPLIFY_TOLERANCE: float = 0.07
const MIN_POINT_GAP: float = 0.35
const FALLBACK_TANGENT: Vector3 = Vector3(0.0, 0.0, -1.0)
## Кэш проверок «свободно»: мир статичен, поэтому ответ зависит только от точки и радиуса.
## Ячейка 0,25 м; при смене радиуса или переполнении кэш сбрасывается.
const CACHE_CELL: float = 4.0
const CACHE_LIMIT: int = 4096

static var _cache_radius: float = -1.0
static var _free_cache: Dictionary = {}
static var _probe_shape: CylinderShape3D = null
static var _probe_query: PhysicsShapeQueryParameters3D = null


## Путь от `from` до `to` с зазором `clearance` от стен.
static func build_route(
	world: World3D,
	from: Vector3,
	to: Vector3,
	clearance: float,
	body_radius: float
) -> PackedVector3Array:
	PerfCounters.path_builds += 1
	if world == null:
		return PackedVector3Array([from, to])
	var raw: PackedVector3Array = NavigationServer3D.map_get_path(
		world.navigation_map, from, to, true
	)
	if raw.size() < 2:
		return PackedVector3Array([from, to])

	# Поле боя плоское: держим маршрут на уровне земли юнита, иначе высота навмеша
	# (полметра над землёй) тянет за собой и линию, и сглаживание.
	var points: PackedVector3Array = PackedVector3Array()
	points.append(from)
	for index: int in range(1, raw.size() - 1):
		var vertex: Vector3 = raw[index]
		vertex.y = from.y
		points.append(vertex)
	var destination: Vector3 = raw[raw.size() - 1]
	destination.y = from.y
	points.append(destination)

	var dense: PackedVector3Array = _densify(points, DENSIFY_STEP)
	var smoothed: PackedVector3Array = _smooth(world, dense, clearance)
	# Конечная точка — выбор игрока: отодвигаем только на габарит тела.
	smoothed[smoothed.size() - 1] = push_clear(
		world,
		smoothed[smoothed.size() - 1],
		body_radius + 0.2,
		_tangent_at(smoothed, smoothed.size() - 1)
	)
	var simplified: PackedVector3Array = _simplify(smoothed, SIMPLIFY_TOLERANCE)
	# Страховка: если упрощение всё же задело угол, середины отрезков отжимаются.
	var checked: PackedVector3Array = _relax_segments(world, simplified, clearance)
	var route: PackedVector3Array = _simplify(checked, SIMPLIFY_TOLERANCE)
	PerfCounters.path_points += route.size()
	return route


## Сдвинуть точку вбок от стены так, чтобы до неё было не меньше `clearance`.
## Ищем минимальный сдвиг в обе стороны от направления пути: это и есть «объехать».
static func push_clear(
	world: World3D, point: Vector3, clearance: float, tangent: Vector3
) -> Vector3:
	if world == null or clearance <= 0.0:
		return point
	if is_free(world, point, clearance):
		return point
	var side: Vector3 = tangent.cross(Vector3.UP)
	side.y = 0.0
	if side.length() < 0.001:
		return _push_any_direction(world, point, clearance)
	side = side.normalized()
	var right_distance: float = _clear_distance(world, point, side, clearance)
	var left_distance: float = _clear_distance(world, point, -side, clearance)
	if right_distance <= left_distance and right_distance < INF:
		return point + side * right_distance
	if left_distance < INF:
		return point - side * left_distance
	return _push_any_direction(world, point, clearance)


## Свободная точка рядом с желаемой: для точки приказа и слотов построения.
static func find_free_point(
	world: World3D, point: Vector3, clearance: float, body_radius: float
) -> Vector3:
	if world == null or is_free(world, point, clearance):
		return point
	var pushed: Vector3 = _push_any_direction(world, point, clearance)
	if is_free(world, pushed, body_radius + BODY_MARGIN):
		return pushed
	var step: float = maxf(clearance, 0.5)
	for ring: int in [1, 2]:
		for index: int in 8:
			var angle: float = TAU * float(index) / 8.0
			var candidate: Vector3 = (
				pushed + Vector3(cos(angle), 0.0, sin(angle)) * step * float(ring)
			)
			if is_free(world, candidate, body_radius + BODY_MARGIN):
				return candidate
	return pushed


## Влезает ли тело радиуса `radius` в точку: цилиндр от земли до `FREE_HEIGHT`.
## Ответ кэшируется по ячейке 0,25 м: мир статичен, а «резинка» спрашивает
## почти одни и те же точки на каждом проходе.
static func is_free(world: World3D, point: Vector3, radius: float) -> bool:
	if world == null:
		return true
	if not is_equal_approx(radius, _cache_radius):
		_cache_radius = radius
		_free_cache.clear()
	if _free_cache.size() > CACHE_LIMIT:
		_free_cache.clear()
	var key: Vector3i = Vector3i(
		roundi(point.x * CACHE_CELL), 0, roundi(point.z * CACHE_CELL)
	)
	var cached: Variant = _free_cache.get(key)
	if cached != null:
		return cached as bool
	var value: bool = _query_free(world, point, radius)
	_free_cache[key] = value
	return value


## Один запрос формы без аллокаций: фигура и параметры запроса переиспользуются.
static func _query_free(world: World3D, point: Vector3, radius: float) -> bool:
	if _probe_shape == null:
		_probe_shape = CylinderShape3D.new()
		_probe_shape.height = FREE_HEIGHT
		_probe_query = PhysicsShapeQueryParameters3D.new()
		_probe_query.shape = _probe_shape
		_probe_query.collision_mask = BLOCKER_MASK
		_probe_query.collide_with_areas = false
		_probe_query.collide_with_bodies = true
	_probe_shape.radius = radius
	_probe_query.transform = Transform3D(
		Basis(), point + Vector3(0.0, FREE_HEIGHT * 0.5 + 0.05, 0.0)
	)
	return world.direct_space_state.intersect_shape(_probe_query, 1).is_empty()


## Минимальный сдвиг в направлении, после которого точка свободна с запасом.
## `INF`, если даже на пределе сдвига места нет.
static func _clear_distance(
	world: World3D, point: Vector3, direction: Vector3, clearance: float
) -> float:
	var limit: float = clearance + PUSH_EXTRA
	if not is_free(world, point + direction * limit, clearance):
		return INF
	var low: float = 0.0
	var high: float = limit
	for _step: int in PUSH_STEPS:
		var middle: float = (low + high) * 0.5
		if is_free(world, point + direction * middle, clearance):
			high = middle
		else:
			low = middle
	return high


## Запасной вариант: перебор восьми направлений, если «вбок» уйти некуда.
static func _push_any_direction(world: World3D, point: Vector3, clearance: float) -> Vector3:
	var best: Vector3 = point
	var best_distance: float = INF
	for index: int in 8:
		var angle: float = TAU * float(index) / 8.0
		var direction: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
		var distance: float = _clear_distance(world, point, direction, clearance)
		if distance < best_distance:
			best_distance = distance
			best = point + direction * distance
	return best


## Сгущение отрезков: «резинке» нужны промежуточные точки, иначе она не гнётся.
static func _densify(points: PackedVector3Array, step: float) -> PackedVector3Array:
	var result: PackedVector3Array = PackedVector3Array()
	for index: int in points.size():
		result.append(points[index])
		if index >= points.size() - 1:
			break
		var from_point: Vector3 = points[index]
		var to_point: Vector3 = points[index + 1]
		var pieces: int = int(floor(_flat_distance(from_point, to_point) / step))
		for piece: int in range(1, pieces + 1):
			var t: float = float(piece) / float(pieces + 1)
			result.append(from_point.lerp(to_point, t))
	return result


## «Резинка»: точки тянутся к середине соседей, затем отжимаются от стен.
## Так линия становится дугой без зигзагов, но не проходит вплотную к препятствию.
static func _smooth(
	world: World3D, points: PackedVector3Array, clearance: float
) -> PackedVector3Array:
	if points.size() < 3:
		return points
	var result: PackedVector3Array = points
	for _iteration: int in SMOOTH_ITERATIONS:
		for index: int in range(1, result.size() - 1):
			var middle: Vector3 = (result[index - 1] + result[index + 1]) * 0.5
			result[index] = result[index].lerp(middle, SMOOTH_WEIGHT)
		for index: int in range(1, result.size() - 1):
			result[index] = push_clear(world, result[index], clearance, _tangent_at(result, index))
	return result


## Направление пути в точке: от предыдущей точки к следующей.
static func _tangent_at(points: PackedVector3Array, index: int) -> Vector3:
	var previous: Vector3 = points[maxi(index - 1, 0)]
	var next_point: Vector3 = points[mini(index + 1, points.size() - 1)]
	var tangent: Vector3 = next_point - previous
	tangent.y = 0.0
	if tangent.length() < 0.001:
		return FALLBACK_TANGENT
	return tangent.normalized()


## Страховка после упрощения: середины отрезков тоже отжимаются, если задели угол.
static func _relax_segments(
	world: World3D, points: PackedVector3Array, clearance: float
) -> PackedVector3Array:
	var result: PackedVector3Array = PackedVector3Array()
	for index: int in points.size():
		result.append(points[index])
		if index >= points.size() - 1:
			break
		var from_point: Vector3 = points[index]
		var to_point: Vector3 = points[index + 1]
		var tangent: Vector3 = to_point - from_point
		tangent.y = 0.0
		if tangent.length() < 0.001:
			continue
		tangent = tangent.normalized()
		for sample_index: int in range(1, 3):
			var t: float = float(sample_index) / 3.0
			var sample: Vector3 = from_point.lerp(to_point, t)
			var pushed: Vector3 = push_clear(world, sample, clearance, tangent)
			if _flat_distance(pushed, sample) > 0.05:
				result.append(pushed)
	return result


## Упрощение линии (Дуглас — Пекер): убирает точки, которые почти лежат на прямой,
## поэтому в маршруте остаются только реальные изгибы, а не зубцы от сдвигов.
static func _simplify(points: PackedVector3Array, tolerance: float) -> PackedVector3Array:
	if points.size() < 3:
		return points
	var keep: PackedByteArray = PackedByteArray()
	keep.resize(points.size())
	keep.fill(0)
	keep[0] = 1
	keep[points.size() - 1] = 1
	var stack: Array[Vector2i] = [Vector2i(0, points.size() - 1)]
	while not stack.is_empty():
		var span: Vector2i = stack.pop_back()
		var first: int = span.x
		var last: int = span.y
		var worst_distance: float = 0.0
		var worst_index: int = -1
		for index: int in range(first + 1, last):
			var distance: float = _flat_point_segment_distance(
				points[index], points[first], points[last]
			)
			if distance > worst_distance:
				worst_distance = distance
				worst_index = index
		if worst_index >= 0 and worst_distance > tolerance:
			keep[worst_index] = 1
			stack.append(Vector2i(first, worst_index))
			stack.append(Vector2i(worst_index, last))
	var result: PackedVector3Array = PackedVector3Array()
	for index: int in points.size():
		if keep[index] == 1:
			result.append(points[index])
	return _dedupe(result)


static func _dedupe(points: PackedVector3Array) -> PackedVector3Array:
	if points.size() < 2:
		return points
	var result: PackedVector3Array = PackedVector3Array()
	var last: Vector3 = points[points.size() - 1]
	for index: int in points.size() - 1:
		var point: Vector3 = points[index]
		if result.is_empty() or _flat_distance(result[result.size() - 1], point) >= MIN_POINT_GAP:
			result.append(point)
	if result.is_empty():
		result.append(points[0])
	if _flat_distance(result[result.size() - 1], last) < 0.05:
		result[result.size() - 1] = last
	else:
		result.append(last)
	return result


static func _flat_distance(from_point: Vector3, to_point: Vector3) -> float:
	return Vector2(from_point.x - to_point.x, from_point.z - to_point.z).length()


## Расстояние от точки до отрезка в плане — мера «насколько точка выбивается из линии».
static func _flat_point_segment_distance(
	point: Vector3, from_point: Vector3, to_point: Vector3
) -> float:
	var segment: Vector2 = Vector2(to_point.x - from_point.x, to_point.z - from_point.z)
	var length_squared: float = segment.length_squared()
	if length_squared < 0.000001:
		return Vector2(point.x - from_point.x, point.z - from_point.z).length()
	var offset: Vector2 = Vector2(point.x - from_point.x, point.z - from_point.z)
	var t: float = clampf(offset.dot(segment) / length_squared, 0.0, 1.0)
	var closest: Vector2 = Vector2(from_point.x, from_point.z) + segment * t
	return Vector2(point.x - closest.x, point.z - closest.y).length()
