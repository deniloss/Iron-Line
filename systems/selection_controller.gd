class_name SelectionController
extends Node
## Выделение своих юнитов кликом и рамкой. Работает на паузе (`PROCESS_MODE_ALWAYS`).
## Рамку рисует узел из группы `selection_box` (см. `ui/selection_box.gd`), если он есть.

const GROUP_SELECTION_BOX: StringName = &"selection_box"
const GROUP_SELECTION: StringName = &"selection_controller"
const RAY_LENGTH: float = 2000.0

@export var select_action: StringName = &"select"
@export var selectable_layer: int = 6
@export var drag_threshold: float = 6.0

var _selected: Array[Unit] = []
var _press_position: Vector2 = Vector2.ZERO
var _press_active: bool = false
var _box: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(GROUP_SELECTION)
	EventBus.unit_died.connect(_on_unit_died)


func _exit_tree() -> void:
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)


## Погибший юнит убирается из выделения.
func _on_unit_died(unit: Unit) -> void:
	if not _selected.has(unit):
		return
	_selected.erase(unit)
	EventBus.selection_changed.emit(get_selected())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _press_active:
		_show_box(_press_position, event.position)
		return
	if not (event is InputEventMouseButton):
		return

	var mouse: InputEventMouseButton = event
	if mouse.button_index != MOUSE_BUTTON_LEFT:
		return

	if mouse.is_action_pressed(select_action):
		_press_position = mouse.position
		_press_active = true
		return

	if mouse.is_action_released(select_action) and _press_active:
		_press_active = false
		_hide_box()
		var additive: bool = mouse.shift_pressed
		if mouse.position.distance_to(_press_position) <= drag_threshold:
			select_at(mouse.position, additive)
		else:
			var box: Rect2 = Rect2(_press_position, mouse.position - _press_position).abs()
			select_in_rect(box, additive)


## Выделить юнита под точкой экрана; пустая точка снимает выделение.
func select_at(screen_position: Vector2, additive: bool = false) -> void:
	var unit: Unit = _pick_unit(screen_position)
	if unit == null:
		if not additive:
			_set_selection([], false)
		return
	_set_selection([unit], additive)


## Выделить всех своих юнитов внутри экранной рамки.
func select_in_rect(screen_rect: Rect2, additive: bool = false) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return

	var found: Array[Unit] = []
	for node: Node in get_tree().get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not unit.is_player():
			continue
		if camera.is_position_behind(unit.global_position):
			continue
		if screen_rect.has_point(camera.unproject_position(unit.global_position)):
			found.append(unit)

	_set_selection(found, additive)


func clear_selection() -> void:
	_set_selection([], false)


## Программное выделение: используется тестами и будущими горячими клавишами.
func select_units(nodes: Array, additive: bool = false) -> void:
	var units: Array[Unit] = []
	for node: Node in nodes:
		var unit: Unit = node as Unit
		if unit != null:
			units.append(unit)
	_set_selection(units, additive)


func get_selected() -> Array[Unit]:
	var copy: Array[Unit] = []
	copy.assign(_selected)
	return copy


func _pick_unit(screen_position: Vector2) -> Unit:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return null

	var from: Vector3 = camera.project_ray_origin(screen_position)
	var to: Vector3 = from + camera.project_ray_normal(screen_position) * RAY_LENGTH
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, to, 1 << (selectable_layer - 1)
	)
	var world: World3D = get_viewport().find_world_3d()
	if world == null:
		return null
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var unit: Unit = hit.get("collider") as Unit
	# Вражеские юниты не выделяются: иначе игрок раздаёт приказы чужой стороне.
	if unit == null or not unit.is_player():
		return null
	return unit


func _set_selection(units: Array[Unit], additive: bool) -> void:
	var next: Array[Unit] = []
	if additive:
		next.assign(_selected)
	for unit: Unit in units:
		# Выделять можно только своих: враг не должен получать приказы игрока.
		if unit == null or not is_instance_valid(unit) or not unit.is_player():
			continue
		if not next.has(unit):
			next.append(unit)

	for unit: Unit in _selected:
		if unit != null and is_instance_valid(unit) and not next.has(unit):
			unit.set_selected(false)

	_selected.clear()
	for unit: Unit in next:
		unit.set_selected(true)
		_selected.append(unit)

	EventBus.selection_changed.emit(get_selected())


func _show_box(from: Vector2, to: Vector2) -> void:
	var box: Control = _get_box()
	if box == null:
		return
	box.call("show_rect", from, to)


func _hide_box() -> void:
	var box: Control = _get_box()
	if box == null:
		return
	box.call("hide_rect")


func _get_box() -> Control:
	if _box != null and is_instance_valid(_box):
		return _box
	_box = get_tree().get_first_node_in_group(GROUP_SELECTION_BOX) as Control
	return _box
