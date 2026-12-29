class_name OrderController
extends Node
## Приказ движения по ПКМ. Shift+ПКМ добавляет приказ в очередь.
## Работает на паузе (`PROCESS_MODE_ALWAYS`): приказы ставятся, симуляция стоит.

const GROUP_SELECTION: StringName = &"selection_controller"
const RAY_LENGTH: float = 2000.0

@export var order_action: StringName = &"order_move"
@export var terrain_layer: int = 1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse: InputEventMouseButton = event
	if mouse.button_index != MOUSE_BUTTON_RIGHT or not mouse.is_action_pressed(order_action):
		return

	var point: Variant = ground_point(mouse.position)
	if point == null:
		return

	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return

	var units: Array[Unit] = []
	units.assign(selection.call("get_selected"))
	issue_order(point, mouse.shift_pressed, units)
	get_viewport().set_input_as_handled()


## Раздать приказ по выбранным юнитам. Отряд получает отдельные слоты построения,
## одиночный юнит идёт прямо в точку. Публичный метод — для тестов и будущих клавиш.
func issue_order(point: Vector3, queue: bool = false, units: Array[Unit] = []) -> void:
	var targets: Array[Unit] = []
	targets.assign(units)
	if targets.is_empty():
		var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
		if selection == null:
			return
		targets.assign(selection.call("get_selected"))
	if targets.is_empty():
		return
	if targets.size() == 1:
		targets[0].order_move(point, queue)
		return
	var slots: Array[Vector3] = Formation.build_slots(targets, point)
	if slots.size() != targets.size():
		# Построение не сложилось — не оставляем юнитов без приказа.
		for unit: Unit in targets:
			unit.order_move(point, queue)
		return
	for index: int in targets.size():
		targets[index].order_move(slots[index], queue)


## Точка на земле под курсором; `null`, если луч не попал в слой `terrain`.
func ground_point(screen_position: Vector2) -> Variant:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return null

	var from: Vector3 = camera.project_ray_origin(screen_position)
	var to: Vector3 = from + camera.project_ray_normal(screen_position) * RAY_LENGTH
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, to, 1 << (terrain_layer - 1)
	)
	var world: World3D = get_viewport().find_world_3d()
	if world == null:
		return null
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	return hit.get("position")
