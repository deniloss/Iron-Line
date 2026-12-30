class_name Entrenchment
extends RefCounted
## M8: окапывание пехоты с лопатой. Чистая математика: скорость, склон, качество.
## Визуал и CoverPoint ведёт TrenchLayer, состояние прогресса — Unit.

## Полный окоп за 25 с при entrench_rate = 1.0.
const FULL_SECONDS: float = 25.0
const MAX_SLOPE_DEGREES: float = 15.0
## Простоя (без приказа) до начала работы, с.
const IDLE_BEFORE_DIG: float = 1.5
## С этого прогресса появляется CoverPoint.
const COVER_APPEARS_AT: float = 0.35
const MIN_QUALITY: float = 0.35
const MAX_QUALITY: float = 0.85
const COVER_RADIUS: float = 1.0
const COVER_CAPACITY: int = 1
## Сколько окопов держит арена; старейший вытесняется.
const MAX_TRENCHES: int = 40


static func slope_degrees(normal: Vector3) -> float:
	return rad_to_deg(acos(clampf(normal.normalized().y, -1.0, 1.0)))


static func can_dig(slope: float) -> bool:
	return slope <= MAX_SLOPE_DEGREES + 0.001


static func slope_factor(slope: float) -> float:
	return lerpf(1.0, 0.5, clampf(slope / MAX_SLOPE_DEGREES, 0.0, 1.0))


## Прирост прогресса за секунду при `entrench_rate`; 0 — копать нельзя.
static func rate_per_second(entrench_rate: float, slope: float, suppression: float) -> float:
	if not can_dig(slope):
		return 0.0
	if entrench_rate <= 0.0:
		return 0.0
	var pressure: float = clampf(suppression, 0.0, 100.0) / 100.0
	return entrench_rate / FULL_SECONDS * slope_factor(slope) * (1.0 - 0.6 * pressure)


## Качество окопа: до 0.35 точки ещё нет; на 0.35 — 0.35, на 1.0 — 0.85.
static func quality_for(progress: float) -> float:
	if progress < COVER_APPEARS_AT:
		return 0.0
	var weight: float = (clampf(progress, 0.0, 1.0) - COVER_APPEARS_AT) / (1.0 - COVER_APPEARS_AT)
	return lerpf(MIN_QUALITY, MAX_QUALITY, weight)
