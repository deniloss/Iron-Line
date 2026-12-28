class_name SuppressionSystem
extends RefCounted
## Подавление пехоты 0–100: чистая математика без UI и камеры.
## Чем выше подавление, тем медленнее юнит и тем хуже он стреляет.
## Восстановление начинается после паузы без нового подавления (см. `UnitProfile`).

const MAX_VALUE: float = 100.0
## При подавлении 100 скорость падает вдвое, а точность — до 35% от обычной.
const MIN_SPEED_FACTOR: float = 0.5
const MIN_ACCURACY_FACTOR: float = 0.35
const DEFAULT_RECOVERY_DELAY: float = 2.5
const DEFAULT_RECOVERY_RATE: float = 8.0


## Добавить подавление, не выходя за 0–100.
static func add(current: float, amount: float) -> float:
	return clampf(current + maxf(amount, 0.0), 0.0, MAX_VALUE)


## Убывание подавления за `delta` секунд с указанной скоростью.
static func recover(current: float, delta: float, rate: float = DEFAULT_RECOVERY_RATE) -> float:
	return clampf(current - maxf(rate, 0.0) * maxf(delta, 0.0), 0.0, MAX_VALUE)


## Множитель скорости движения: 1.0 без подавления, MIN_SPEED_FACTOR при 100.
static func speed_factor(value: float) -> float:
	var weight: float = clampf(value, 0.0, MAX_VALUE) / MAX_VALUE
	return lerpf(1.0, MIN_SPEED_FACTOR, weight)


## Множитель вероятности попадания: 1.0 без подавления, MIN_ACCURACY_FACTOR при 100.
static func accuracy_factor(value: float) -> float:
	var weight: float = clampf(value, 0.0, MAX_VALUE) / MAX_VALUE
	return lerpf(1.0, MIN_ACCURACY_FACTOR, weight)
