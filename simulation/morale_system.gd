class_name MoraleSystem
extends RefCounted
## M8: мораль отряда — производная от среднего подавления живых и потерь.
## Состояния: держится / прижат / сломлен. Гистерезис — пороги входа выше выхода.

enum State { HELD, PINNED, BROKEN }

const PINNED_ENTER: float = 45.0
const PINNED_EXIT: float = 30.0
const BROKEN_ENTER: float = 100.0
## Выход из «сломлен»: давление не выше 45 и RECOVERY_SECONDS без нового подавления.
const BROKEN_EXIT: float = 45.0
const RECOVERY_SECONDS: float = 8.0
const RECOVERY_SUPPRESSION: float = 10.0


## Давление отряда: среднее подавление, усиленное потерями (0..200).
static func pressure(avg_suppression: float, loss_fraction: float) -> float:
	return clampf(avg_suppression, 0.0, 100.0) * (1.0 + clampf(loss_fraction, 0.0, 1.0))


## Следующее состояние с гистерезисом. `recover_seconds` — сколько секунд
## среднее подавление не выше RECOVERY_SUPPRESSION (для выхода из BROKEN).
static func evaluate(
	current: State, avg_suppression: float, loss_fraction: float, recover_seconds: float
) -> State:
	var value: float = pressure(avg_suppression, loss_fraction)
	match current:
		State.HELD:
			if value >= BROKEN_ENTER:
				return State.BROKEN
			if value >= PINNED_ENTER:
				return State.PINNED
			return State.HELD
		State.PINNED:
			if value >= BROKEN_ENTER:
				return State.BROKEN
			if value <= PINNED_EXIT:
				return State.HELD
			return State.PINNED
		State.BROKEN:
			if value <= BROKEN_EXIT and recover_seconds >= RECOVERY_SECONDS:
				return State.PINNED
			return State.BROKEN
	return State.HELD


static func label(state: State) -> String:
	match state:
		State.PINNED:
			return "прижат"
		State.BROKEN:
			return "сломлен"
	return "держится"
