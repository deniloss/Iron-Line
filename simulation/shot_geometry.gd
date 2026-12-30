class_name ShotGeometry
extends RefCounted
## Чистая геометрия точки прилёта трассера (M7). Не знает про сцены, UI и `Unit._rng`:
## получает мир, точки и номер выстрела, возвращает итоговую точку.
##
## Правила M7 (вердикт владельца 2026-12-30):
## - hit — конец ровно в снимке прицела (`aim`);
## - miss — детерминированно 50/50 «земля рядом» (недолёт/вбок 0,55–0,9 м у ног)
##   или «пролёт рядом» (за цель 1–3 м, вбок 0,55–1,1 м либо выше верха модели);
## - видимый отрезок промаха не входит в капсулу цели (зазор ≥ 0,15 м);
## - первая преграда на пути (только terrain и cover_hard, маска 9) обрывает трассер.
## Отдельный `RandomNumberGenerator` с фиксированным seed: боевой `Unit._rng`
## (hit-chance и последовательность попаданий) не расходуется.

## Одна скорость для всего оружия в M7: τ = расстояние / 160.
const TRACER_SPEED_MPS: float = 160.0
## Только terrain (1) и cover_hard (4). Дым (5) и юниты (2, 3) трассер не останавливают.
const BLOCKER_MASK: int = (1 << 0) | (1 << 3)
## Капсула цели — как тело юнита (`unit.gd`).
const BODY_RADIUS: float = 0.4
const BODY_HEIGHT: float = 1.6
## Минимальный зазор между видимым отрезком промаха и капсулой цели.
const MIN_CLEARANCE: float = 0.15
const GROUND_NEAR_MIN: float = 0.55
const GROUND_NEAR_MAX: float = 0.9
const FLYBY_MIN: float = 1.0
const FLYBY_MAX: float = 3.0
const FLYBY_SIDE_MIN: float = 0.55
const FLYBY_SIDE_MAX: float = 1.1
## Доля пролётов «выше верха модели» среди варианта «пролёт рядом».
const FLYBY_ABOVE_CHANCE: float = 0.35
## Фиксированный seed визуального RNG; номер выстрела подмешивается в `_miss_seed`.
const MISS_SEED: int = 0x7A3C19
const SEED_SHOT_STEP: int = 7919
const PUSH_STEP: float = 0.01
const PUSH_ATTEMPTS: int = 8

static var _miss_rng: RandomNumberGenerator = RandomNumberGenerator.new()


## Время полёта от `from` до `to` при единой скорости M7.
static func travel_time(from: Vector3, to: Vector3) -> float:
	return from.distance_to(to) / TRACER_SPEED_MPS


## Итоговая точка прилёта. `target_base` — снимок `target.global_position` в момент
## выстрела (ноги цели); `aim` — снимок `target.get_target_point()`.
static func resolve_impact(
	world: World3D,
	from: Vector3,
	aim: Vector3,
	target_base: Vector3,
	hit: bool,
	shot_index: int
) -> Vector3:
	if hit:
		return aim
	var candidate: Vector3 = _miss_candidate(from, aim, target_base, shot_index)
	return clip_to_blockers(world, from, candidate)


## Первое попадание луча в terrain/cover_hard; иначе — сам `to`.
static func clip_to_blockers(world: World3D, from: Vector3, to: Vector3) -> Vector3:
	if world == null or from.is_equal_approx(to):
		return to
	PerfCounters.raycasts += 1
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, to, BLOCKER_MASK
	)
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return to
	var point: Vector3 = hit["position"]
	return point


## Зазор от точки до капсулы цели (отрицательный — точка внутри).
static func point_clearance(point: Vector3, target_base: Vector3) -> float:
	return _segment_distance(point, point, _capsule_start(target_base), _capsule_end(target_base)) \
		- BODY_RADIUS


## Минимальный зазор между отрезком и капсулой цели (отрицательный — отрезок входит).
static func segment_clearance(from: Vector3, to: Vector3, target_base: Vector3) -> float:
	return _segment_distance(from, to, _capsule_start(target_base), _capsule_end(target_base)) \
		- BODY_RADIUS


## Начало осевого отрезка капсулы: низ цилиндра (полусфера снизу — радиус).
static func _capsule_start(target_base: Vector3) -> Vector3:
	return target_base + Vector3(0.0, BODY_RADIUS, 0.0)


## Конец осевого отрезка капсулы: верх цилиндра.
static func _capsule_end(target_base: Vector3) -> Vector3:
	return target_base + Vector3(0.0, BODY_HEIGHT - BODY_RADIUS, 0.0)


static func _miss_seed(shot_index: int) -> int:
	return MISS_SEED + maxi(shot_index, 0) * SEED_SHOT_STEP


## Кандидат промаха: «земля рядом» либо «пролёт рядом». Детерминирован по shot_index.
static func _miss_candidate(
	from: Vector3, aim: Vector3, target_base: Vector3, shot_index: int
) -> Vector3:
	_miss_rng.seed = _miss_seed(shot_index)
	var ground_variant: bool = _miss_rng.randf() < 0.5
	var to_target: Vector3 = aim - from
	to_target.y = 0.0
	var forward: Vector3 = (
		to_target.normalized() if to_target.length_squared() > 0.0001 else Vector3.FORWARD
	)
	var side: Vector3 = forward.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()

	var candidate: Vector3
	if ground_variant:
		# Полуокружность «к стрелку»: недолёт или вбок, но никогда не за цель.
		var distance: float = _miss_rng.randf_range(GROUND_NEAR_MIN, GROUND_NEAR_MAX)
		var angle: float = _miss_rng.randf_range(PI * 0.5, PI * 1.5)
		var offset: Vector3 = (forward * cos(angle) + side * sin(angle)) * distance
		# Чуть ниже уровня ног: луч упрётся в terrain, и конец ляжет на землю.
		candidate = target_base + offset + Vector3(0.0, -0.05, 0.0)
	else:
		var beyond: float = _miss_rng.randf_range(FLYBY_MIN, FLYBY_MAX)
		var lateral: float = _miss_rng.randf_range(FLYBY_SIDE_MIN, FLYBY_SIDE_MAX)
		var lateral_sign: float = 1.0 if _miss_rng.randf() < 0.5 else -1.0
		if _miss_rng.randf() < FLYBY_ABOVE_CHANCE:
			# Выше верха модели: боковое смещение небольшое, высота над капсулой.
			candidate = target_base \
				+ forward * beyond \
				+ side * lateral_sign * _miss_rng.randf_range(0.0, 0.35) \
				+ Vector3(0.0, BODY_HEIGHT + _miss_rng.randf_range(0.25, 0.8), 0.0)
		else:
			candidate = target_base \
				+ forward * beyond \
				+ side * lateral_sign * lateral \
				+ Vector3(0.0, _miss_rng.randf_range(0.6, 1.2), 0.0)
	return _ensure_clearance(from, candidate, target_base)


## Детерминированно отодвигает конец, пока видимый отрезок не получит зазор ≥ MIN_CLEARANCE.
## Основной приём — сдвиг вбок от линии «стрелок → цель» (с поправкой на длину рычага):
## он одинаково работает и для недолёта, и для пролёта. Если он не помогает
## (пролёт строго над головой), конец поднимается вверх.
static func _ensure_clearance(from: Vector3, candidate: Vector3, target_base: Vector3) -> Vector3:
	var result: Vector3 = candidate
	var clearance: float = segment_clearance(from, result, target_base)
	var aim_direction: Vector3 = target_base - from
	aim_direction.y = 0.0
	if aim_direction.length_squared() < 0.0001:
		aim_direction = Vector3.FORWARD
	aim_direction = aim_direction.normalized()
	var side: Vector3 = aim_direction.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	var lever: float = from.distance_to(result) / maxf(from.distance_to(target_base), 0.001)
	for _attempt: int in PUSH_ATTEMPTS:
		if clearance >= MIN_CLEARANCE:
			return result
		var deficit: float = MIN_CLEARANCE - clearance + PUSH_STEP
		var lateral: float = (result - target_base).dot(side)
		var lateral_sign: float = 1.0 if lateral >= 0.0 else -1.0
		var pushed: Vector3 = result + side * lateral_sign * deficit * lever
		if segment_clearance(from, pushed, target_base) > clearance:
			result = pushed
		else:
			result += Vector3.UP * deficit
		clearance = segment_clearance(from, result, target_base)
	if clearance < MIN_CLEARANCE:
		result += Vector3.UP * (MIN_CLEARANCE - clearance + PUSH_STEP)
	return result


## Классическое расстояние между двумя отрезками (Ericson, Real-Time Collision Detection).
static func _segment_distance(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1: Vector3 = q1 - p1
	var d2: Vector3 = q2 - p2
	var r: Vector3 = p1 - p2
	var a: float = d1.dot(d1)
	var e: float = d2.dot(d2)
	var f: float = d2.dot(r)
	var s: float = 0.0
	var t: float = 0.0
	if a <= 0.000001 and e <= 0.000001:
		return r.length()
	if a <= 0.000001:
		s = 0.0
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c: float = d1.dot(r)
		if e <= 0.000001:
			t = 0.0
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b: float = d1.dot(d2)
			var denominator: float = a * e - b * b
			if denominator != 0.0:
				s = clampf((b * f - c * e) / denominator, 0.0, 1.0)
			else:
				s = 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	var closest_first: Vector3 = p1 + d1 * s
	var closest_second: Vector3 = p2 + d2 * t
	return (closest_first - closest_second).length()
