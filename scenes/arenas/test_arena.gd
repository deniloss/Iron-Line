extends Node3D
## Минимальная арена M0: показывает состояние тактической паузы.

@onready var _pause_label: Label = $HUD/PauseLabel


func _ready() -> void:
	EventBus.pause_changed.connect(_on_pause_changed)
	_refresh_pause_label(GameState.is_paused)


func _exit_tree() -> void:
	if EventBus.pause_changed.is_connected(_on_pause_changed):
		EventBus.pause_changed.disconnect(_on_pause_changed)


func _on_pause_changed(is_paused: bool) -> void:
	_refresh_pause_label(is_paused)


func _refresh_pause_label(is_paused: bool) -> void:
	_pause_label.text = "M0 · TestArena\nSPACE — пауза: %s" % ("ДА" if is_paused else "нет")
