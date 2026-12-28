class_name RouteView
extends MeshInstance3D
## Рисует маршрут выделенных юнитов: линия от юнита через все точки очереди.
## Работает на паузе, чтобы маршрут был виден при планировании.

const GROUP_SELECTION: StringName = &"selection_controller"
const LINE_HEIGHT: float = 0.15

var _immediate: ImmediateMesh
var _material: StandardMaterial3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_immediate = ImmediateMesh.new()
	mesh = _immediate

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color(0.95, 0.85, 0.35)
	_material.no_depth_test = true

	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.orders_changed.connect(_on_orders_changed)
	_rebuild()


func _exit_tree() -> void:
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)
	if EventBus.orders_changed.is_connected(_on_orders_changed):
		EventBus.orders_changed.disconnect(_on_orders_changed)


func _on_selection_changed(_units: Array[Unit]) -> void:
	_rebuild()


func _on_orders_changed(_unit: Unit) -> void:
	_rebuild()


func _rebuild() -> void:
	if _immediate == null:
		return
	_immediate.clear_surfaces()

	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return
	var units: Array[Unit] = selection.call("get_selected")
	if units.is_empty():
		return

	_immediate.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for unit: Unit in units:
		var points: Array[Vector3] = unit.get_route_points()
		for index: int in range(points.size() - 1):
			var from_point: Vector3 = points[index]
			var to_point: Vector3 = points[index + 1]
			from_point.y = LINE_HEIGHT
			to_point.y = LINE_HEIGHT
			_immediate.surface_add_vertex(from_point)
			_immediate.surface_add_vertex(to_point)
	_immediate.surface_end()
