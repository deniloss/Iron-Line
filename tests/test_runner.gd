extends Node
## Headless-проверки M0. Запуск:
## godot --headless --path . res://tests/test_runner.tscn

const LAYER_NAMES: Dictionary[int, String] = {
	1: "terrain",
	2: "units_player",
	3: "units_enemy",
	4: "cover_hard",
	5: "smoke_los_blocker",
	6: "selectable",
}

var _checks: int = 0
var _failures: int = 0


class ProcessProbe extends Node:
	var process_count: int = 0

	func _process(_delta: float) -> void:
		process_count += 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_check_pause_state()
	await _check_process_modes()
	await _check_pause_action_input()
	await _check_main_scene()
	_check_project_settings()


func _check_pause_state() -> void:
	GameState.set_paused(false)
	_check(not GameState.is_paused and not get_tree().paused, "Стартовое состояние: симуляция не на паузе")

	var observed: Array[bool] = []
	var record_pause: Callable = func(value: bool) -> void: observed.append(value)
	EventBus.pause_changed.connect(record_pause)

	GameState.toggle_pause()
	_check(GameState.is_paused and get_tree().paused, "toggle_pause включает паузу")
	GameState.toggle_pause()
	_check(not GameState.is_paused and not get_tree().paused, "повторный toggle_pause снимает паузу")
	_check(observed == [true, false], "EventBus.pause_changed сообщает оба перехода")

	EventBus.pause_changed.disconnect(record_pause)


func _check_process_modes() -> void:
	GameState.set_paused(false)
	var pausable_probe: ProcessProbe = ProcessProbe.new()
	var always_probe: ProcessProbe = ProcessProbe.new()
	add_child(pausable_probe)
	add_child(always_probe)
	pausable_probe.process_mode = Node.PROCESS_MODE_PAUSABLE
	always_probe.process_mode = Node.PROCESS_MODE_ALWAYS

	await get_tree().process_frame
	await get_tree().process_frame
	var pausable_before: int = pausable_probe.process_count
	var always_before: int = always_probe.process_count

	GameState.set_paused(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(pausable_probe.process_count == pausable_before, "Pausable-узел не обрабатывается на паузе")
	_check(always_probe.process_count > always_before, "Always-узел продолжает обрабатываться на паузе")

	GameState.set_paused(false)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(pausable_probe.process_count > pausable_before, "После снятия паузы Pausable-узел снова обрабатывается")
	_check(GameState.process_mode == Node.PROCESS_MODE_ALWAYS, "GameState работает в режиме Always")

	pausable_probe.queue_free()
	always_probe.queue_free()


func _check_pause_action_input() -> void:
	GameState.set_paused(false)
	var event: InputEventAction = InputEventAction.new()
	event.action = &"toggle_pause"
	event.pressed = true
	Input.parse_input_event(event)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(GameState.is_paused, "input action toggle_pause включает паузу")

	var release: InputEventAction = InputEventAction.new()
	release.action = &"toggle_pause"
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame

	GameState.set_paused(false)


func _check_main_scene() -> void:
	GameState.set_paused(false)
	var packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	_check(packed != null, "Главная сцена загружается")
	if packed == null:
		return

	var instance: Node = packed.instantiate()
	add_child(instance)
	await get_tree().process_frame

	var label: Label = instance.get_node_or_null("CombatArena/HUD/PauseLabel") as Label
	_check(label != null, "В главной сцене есть HUD-индикатор паузы")
	if label == null:
		instance.queue_free()
		return
	_check("пауза: нет" in label.text, "HUD показывает отсутствие паузы")

	GameState.set_paused(true)
	await get_tree().process_frame
	_check("пауза: ДА" in label.text, "HUD обновляется при включении паузы")

	GameState.set_paused(false)
	await get_tree().process_frame
	_check("пауза: нет" in label.text, "HUD обновляется при снятии паузы")

	instance.queue_free()
	await get_tree().process_frame


func _check_project_settings() -> void:
	_check(InputMap.has_action(&"toggle_pause"), "В input map есть действие toggle_pause")

	for layer: int in LAYER_NAMES:
		var setting_name: String = "layer_names/3d_physics/layer_%d" % layer
		var actual: String = str(ProjectSettings.get_setting(setting_name, ""))
		_check(actual == LAYER_NAMES[layer], "Слой %d называется %s" % [layer, LAYER_NAMES[layer]])

	var main_scene_path: String = str(
		ProjectSettings.get_setting("application/run/main_scene", "")
	)
	_check(
		main_scene_path == "res://scenes/main.tscn"
		or main_scene_path == "res://scenes/arenas/FrontlineArena.tscn",
		"Главная сцена — scenes/main.tscn или FrontlineArena.tscn"
	)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M0 tests: %d checks, %d failed" % [_checks, _failures])
