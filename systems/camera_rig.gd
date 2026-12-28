class_name CameraRig
extends Node3D
## Обзорная камера: движение WASD по земле и зум колесом или жестами тачпада
## (`InputEventPanGesture` двумя пальцами и `InputEventMagnifyGesture` щипком).
## Работает на паузе (PROCESS_MODE_ALWAYS), чтобы обзор был доступен всегда.
## Камера — дочерний узел `Camera3D`, смотрит в точку рига; её поза считается из `zoom_distance`.

const ACTION_FORWARD: StringName = &"camera_forward"
const ACTION_BACK: StringName = &"camera_back"
const ACTION_LEFT: StringName = &"camera_left"
const ACTION_RIGHT: StringName = &"camera_right"
const ACTION_ZOOM_IN: StringName = &"camera_zoom_in"
const ACTION_ZOOM_OUT: StringName = &"camera_zoom_out"

@export var move_speed: float = 18.0
@export var zoom_step: float = 1.12
@export var zoom_distance_min: float = 6.0
@export var zoom_distance_max: float = 60.0
@export var zoom_distance: float = 14.0
@export_range(5.0, 89.0, 1.0) var pitch_degrees: float = 55.0
## Чувствительность зума двумя пальцами: доля шага zoom_step на единицу delta.y.
@export_range(0.01, 0.5, 0.01) var trackpad_scroll_sensitivity: float = 0.08
## Максимальная доля шага за одно событие, чтобы резкий жест не перебрасывал камеру.
@export_range(0.1, 1.0, 0.05) var trackpad_scroll_max_fraction: float = 0.5

var _camera: Camera3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_camera = get_node_or_null(^"Camera3D") as Camera3D
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "Camera3D"
		add_child(_camera)
	_camera.current = true
	zoom_distance = clampf(zoom_distance, zoom_distance_min, zoom_distance_max)
	_apply_zoom()


func _process(delta: float) -> void:
	apply_move(read_move_input(), delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventPanGesture:
		if apply_scroll_zoom((event as InputEventPanGesture).delta.y):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMagnifyGesture:
		if apply_magnify_zoom((event as InputEventMagnifyGesture).factor):
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(ACTION_ZOOM_IN):
		zoom_in()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(ACTION_ZOOM_OUT):
		zoom_out()
		get_viewport().set_input_as_handled()


## Текущий ввод: x — вправо, y — вперёд.
func read_move_input() -> Vector2:
	return Vector2(
		Input.get_axis(ACTION_LEFT, ACTION_RIGHT),
		Input.get_axis(ACTION_BACK, ACTION_FORWARD)
	)


## Смещение рига по земле. Длина ввода ограничена единицей, чтобы диагональ не была быстрее.
func apply_move(input: Vector2, delta: float) -> void:
	var direction: Vector2 = input.limit_length(1.0)
	if direction.is_zero_approx() or is_zero_approx(delta):
		return
	var basis: Basis = global_transform.basis
	var forward: Vector3 = -basis.z
	var right: Vector3 = basis.x
	forward.y = 0.0
	right.y = 0.0
	if forward.length_squared() < 0.0001 or right.length_squared() < 0.0001:
		return
	var offset: Vector3 = (right.normalized() * direction.x + forward.normalized() * direction.y) * move_speed * delta
	global_position += offset


func zoom_in() -> void:
	_set_zoom_distance(zoom_distance / zoom_step)


func zoom_out() -> void:
	_set_zoom_distance(zoom_distance * zoom_step)


## Двухпальцевая прокрутка тачпада: вверх (delta.y < 0) — приблизить, вниз — отдалить.
## Ход плавный: доля шага zoom_step пропорциональна delta.y и ограничена на событие.
func apply_scroll_zoom(delta_y: float) -> bool:
	if is_zero_approx(delta_y):
		return false
	var steps: float = clampf(
		-delta_y * trackpad_scroll_sensitivity,
		-trackpad_scroll_max_fraction,
		trackpad_scroll_max_fraction
	)
	_set_zoom_distance(zoom_distance * pow(zoom_step, -steps))
	return true


## Щипок двумя пальцами: factor > 1 приближает, factor < 1 отдаляет.
func apply_magnify_zoom(factor: float) -> bool:
	if factor <= 0.0 or is_equal_approx(factor, 1.0):
		return false
	_set_zoom_distance(zoom_distance / factor)
	return true


func _set_zoom_distance(value: float) -> void:
	zoom_distance = clampf(value, zoom_distance_min, zoom_distance_max)
	_apply_zoom()


func _apply_zoom() -> void:
	if _camera == null:
		return
	var pitch: float = deg_to_rad(pitch_degrees)
	_camera.position = Vector3(0.0, sin(pitch) * zoom_distance, cos(pitch) * zoom_distance)
	_camera.rotation = Vector3(-pitch, 0.0, 0.0)
