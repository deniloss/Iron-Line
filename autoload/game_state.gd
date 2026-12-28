extends Node
## Общее состояние матча: тактическая пауза.
## Узел всегда активен, чтобы принимать ввод и на паузе.

const PAUSE_ACTION: StringName = &"toggle_pause"

var is_paused: bool:
	get:
		return _is_paused

var _is_paused: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(PAUSE_ACTION):
		toggle_pause()
		get_viewport().set_input_as_handled()


func toggle_pause() -> void:
	set_paused(not _is_paused)


func set_paused(value: bool) -> void:
	if _is_paused == value:
		return
	_is_paused = value
	get_tree().paused = value
	EventBus.pause_changed.emit(value)
