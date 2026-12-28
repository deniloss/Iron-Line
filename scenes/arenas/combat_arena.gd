extends Node3D
## Боевая арена M2: стрелки и пулемётный расчёт, LOS, подавление, трассеры.
## HUD показывает состояние тактической паузы и скорость времени.

@onready var _pause_label: Label = $HUD/PauseLabel


func _ready() -> void:
	EventBus.pause_changed.connect(_on_pause_changed)
	EventBus.time_scale_changed.connect(_on_time_scale_changed)
	_refresh_label()


func _exit_tree() -> void:
	if EventBus.pause_changed.is_connected(_on_pause_changed):
		EventBus.pause_changed.disconnect(_on_pause_changed)
	if EventBus.time_scale_changed.is_connected(_on_time_scale_changed):
		EventBus.time_scale_changed.disconnect(_on_time_scale_changed)


func _on_pause_changed(_is_paused: bool) -> void:
	_refresh_label()


func _on_time_scale_changed(_scale: float) -> void:
	_refresh_label()


func _refresh_label() -> void:
	_pause_label.text = "M2 · CombatArena\nSPACE — пауза: %s · скорость ×%d" % [
		"ДА" if GameState.is_paused else "нет",
		int(GameState.time_scale),
	]
