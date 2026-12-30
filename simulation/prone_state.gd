class_name ProneState
extends RefCounted
## M8: «лежа» — состояние пехоты без укрытия под подавлением. Чистая математика.

const ENTER_SUPPRESSION: float = 35.0
const EXIT_SUPPRESSION: float = 20.0
const MIN_HOLD_SECONDS: float = 1.5
const SEARCH_RADIUS: float = 20.0
const SCAN_INTERVAL: float = 0.4

const DAMAGE_FACTOR: float = 0.70
const SUPPRESSION_FACTOR: float = 0.60
const HIT_FACTOR: float = 0.85
const SPEED_FACTOR: float = 0.40
## Точка прицела лежащего (вместо TARGET_HEIGHT = 1.0 у стоящего).
const TARGET_HEIGHT: float = 0.35


static func should_enter(suppression: float, has_free_cover: bool, has_orders: bool) -> bool:
	return (
		suppression >= ENTER_SUPPRESSION
		and not has_free_cover
		and not has_orders
	)


static func should_stay(suppression: float, held_seconds: float, has_free_cover: bool) -> bool:
	if has_free_cover:
		return false
	if held_seconds < MIN_HOLD_SECONDS:
		return true
	return suppression > EXIT_SUPPRESSION
