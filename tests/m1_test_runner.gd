extends Node
## Headless-проверки M1, шаг 1 — камера. Запуск:
## godot --headless --path . res://tests/m1_test_runner.tscn

const CAMERA_SCRIPT_PATH: String = "res://systems/camera_rig.gd"
const MOVE_ACTIONS: Array[StringName] = [
	&"camera_forward",
	&"camera_back",
	&"camera_left",
	&"camera_right",
]
const ZOOM_ACTIONS: Array[StringName] = [
	&"camera_zoom_in",
	&"camera_zoom_out",
]

var _checks: int = 0
var _failures: int = 0
var _rig: Node3D
var _camera: Camera3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_check_input_actions()
	await _create_rig()
	_check_rig_structure()
	_check_movement()
	_check_zoom()
	await _check_move_on_pause()
	if _rig != null:
		_rig.queue_free()


func _check_input_actions() -> void:
	for action: StringName in MOVE_ACTIONS:
		_check(InputMap.has_action(action), "В input map есть действие %s" % action)
	for action: StringName in ZOOM_ACTIONS:
		_check(InputMap.has_action(action), "В input map есть действие %s" % action)


func _create_rig() -> void:
	var script: GDScript = load(CAMERA_SCRIPT_PATH) as GDScript
	_check(script != null, "Скрипт камеры загружается")
	if script == null:
		return

	_rig = script.new() as Node3D
	_check(_rig != null, "CameraRig создаётся из скрипта")
	if _rig == null:
		return

	add_child(_rig)
	await get_tree().process_frame
	_camera = _rig.get_node_or_null(^"Camera3D") as Camera3D


func _check_rig_structure() -> void:
	if _rig == null:
		_check(false, "Риг камеры доступен")
		return

	_check(_rig.process_mode == Node.PROCESS_MODE_ALWAYS, "Риг работает в режиме Always")
	_check(_camera != null, "У рига есть дочерняя Camera3D")
	if _camera == null:
		return

	_check(_camera.current, "Камера рига активна")
	_check(_camera.position.y > 0.0, "Камера стоит выше рига")
	_check(_camera.rotation.x < 0.0, "Камера смотрит вниз")
	_check(
		is_equal_approx(_camera.position.length(), float(_rig.get("zoom_distance"))),
		"Дистанция камеры равна zoom_distance"
	)


func _check_movement() -> void:
	if _rig == null:
		_check(false, "Риг камеры доступен")
		return

	var speed: float = float(_rig.get("move_speed"))
	var delta: float = 0.5

	_rig.global_position = Vector3.ZERO
	_rig.call("apply_move", Vector2(0.0, 1.0), delta)
	var forward_position: Vector3 = _rig.global_position
	_check(
		is_equal_approx(forward_position.z, -speed * delta) and is_zero_approx(forward_position.x),
		"Ввод вперёд двигает риг по -Z на move_speed * delta"
	)

	_rig.global_position = Vector3.ZERO
	_rig.call("apply_move", Vector2(1.0, 0.0), delta)
	_check(
		is_equal_approx(_rig.global_position.x, speed * delta),
		"Ввод вправо двигает риг по +X"
	)

	_rig.global_position = Vector3.ZERO
	_rig.call("apply_move", Vector2(1.0, 1.0), delta)
	_check(
		is_equal_approx(_rig.global_position.length(), speed * delta),
		"Диагональ не быстрее одиночного ввода"
	)

	_rig.global_position = Vector3.ZERO
	_rig.call("apply_move", Vector2.ZERO, delta)
	_check(_rig.global_position.is_zero_approx(), "Без ввода риг стоит на месте")

	_rig.global_position = Vector3.ZERO


func _check_zoom() -> void:
	if _rig == null:
		_check(false, "Риг камеры доступен")
		return

	var min_distance: float = float(_rig.get("zoom_distance_min"))
	var max_distance: float = float(_rig.get("zoom_distance_max"))

	for _i: int in 40:
		_rig.call("zoom_in")
	_check(
		is_equal_approx(float(_rig.get("zoom_distance")), min_distance),
		"zoom_in упирается в минимальную дистанцию"
	)
	if _camera != null:
		_check(
			is_equal_approx(_camera.position.length(), min_distance),
			"Камера подтягивается к ригу при zoom_in"
		)

	for _i: int in 40:
		_rig.call("zoom_out")
	_check(
		is_equal_approx(float(_rig.get("zoom_distance")), max_distance),
		"zoom_out упирается в максимальную дистанцию"
	)
	if _camera != null:
		_check(
			is_equal_approx(_camera.position.length(), max_distance),
			"Камера отъезжает от рига при zoom_out"
		)


func _check_move_on_pause() -> void:
	if _rig == null:
		_check(false, "Риг камеры доступен")
		return

	GameState.set_paused(true)
	var start: Vector3 = _rig.global_position
	var press: InputEventAction = InputEventAction.new()
	press.action = &"camera_forward"
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var moved: bool = _rig.global_position.z < start.z

	var release: InputEventAction = InputEventAction.new()
	release.action = &"camera_forward"
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame

	_check(moved, "На паузе камера двигается по camera_forward")
	_check(GameState.is_paused, "Проверка паузы не сняла паузу")

	GameState.set_paused(false)
	_rig.global_position = Vector3.ZERO


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M1 tests: %d checks, %d failed" % [_checks, _failures])
