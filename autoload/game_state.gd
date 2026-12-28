extends Node
## Общее состояние матча: тактическая пауза, скорость времени и рестарт.
## Узел всегда активен, чтобы принимать ввод и на паузе.

const PAUSE_ACTION: StringName = &"toggle_pause"
const RESTART_ACTION: StringName = &"restart_match"
const TIME_SCALE_ACTIONS: Array[StringName] = [
	&"time_scale_1",
	&"time_scale_2",
	&"time_scale_3",
]
const TIME_SCALE_MIN: float = 1.0
const TIME_SCALE_MAX: float = 3.0

var is_paused: bool:
	get:
		return _is_paused

var time_scale: float = 1.0

var _is_paused: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	time_scale = 1.0
	Engine.time_scale = 1.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(RESTART_ACTION):
		restart_match()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(PAUSE_ACTION):
		toggle_pause()
		get_viewport().set_input_as_handled()
		return

	for index: int in TIME_SCALE_ACTIONS.size():
		if event.is_action_pressed(TIME_SCALE_ACTIONS[index]):
			set_time_scale(float(index + 1))
			get_viewport().set_input_as_handled()
			return


func toggle_pause() -> void:
	set_paused(not _is_paused)


func set_paused(value: bool) -> void:
	if _is_paused == value:
		return
	_is_paused = value
	get_tree().paused = value
	EventBus.pause_changed.emit(value)


## Скорость симуляции: ×1, ×2 или ×3. Значения вне диапазона приводятся к ×1.
func set_time_scale(value: float) -> void:
	var clamped: float = clampf(value, TIME_SCALE_MIN, TIME_SCALE_MAX)
	if is_equal_approx(time_scale, clamped):
		return
	time_scale = clamped
	Engine.time_scale = clamped
	EventBus.time_scale_changed.emit(clamped)


## Сброс состояния перед новой сценой матча: пауза снята, время ×1.
## Сигналы отправляются только для изменившихся значений, чтобы HUD не пропустил смену.
func reset_for_new_match() -> void:
	var pause_changed: bool = _is_paused
	var scale_changed: bool = not is_equal_approx(time_scale, 1.0)
	_is_paused = false
	time_scale = 1.0
	Engine.time_scale = 1.0
	get_tree().paused = false
	if pause_changed:
		EventBus.pause_changed.emit(false)
	if scale_changed:
		EventBus.time_scale_changed.emit(1.0)


## Перезапуск текущего матча. Работает и на паузе, и после победы/поражения.
func restart_match() -> void:
	reset_for_new_match()
	if get_tree().current_scene != null:
		get_tree().call_deferred("reload_current_scene")
