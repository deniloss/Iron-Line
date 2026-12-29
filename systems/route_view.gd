class_name RouteView
extends MeshInstance3D
## Рисует оставшийся маршрут выделенных юнитов: от текущей позиции до последней точки очереди.
## Линия лежит на земле и перекрывается моделями (проверка глубины включена), поэтому
## пройденная часть исчезает, а поверх юнита и препятствий линия не рисуется.

const GROUP_SELECTION: StringName = &"selection_controller"
const LINE_HEIGHT: float = 0.05

var _immediate: ImmediateMesh
var _material: StandardMaterial3D
var _last_points: Array[Vector3] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_immediate = ImmediateMesh.new()
	mesh = _immediate

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color(0.95, 0.85, 0.35)
	_material.no_depth_test = false
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.orders_changed.connect(_on_orders_changed)
	_rebuild()


## Пока у выделенных юнитов есть приказы, маршрут пересобирается каждый кадр:
## так из линии уходит уже пройденный участок.
func _process(_delta: float) -> void:
	if _has_orders():
		_rebuild()


func _exit_tree() -> void:
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)
	if EventBus.orders_changed.is_connected(_on_orders_changed):
		EventBus.orders_changed.disconnect(_on_orders_changed)


## Точки последней отрисовки — для тестов и отладки.
func get_last_points() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(_last_points)
	return copy


func _on_selection_changed(_units: Array[Unit]) -> void:
	_rebuild()


func _on_orders_changed(_unit: Unit) -> void:
	_rebuild()


func _has_orders() -> bool:
	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return false
	for unit: Unit in selection.call("get_selected"):
		if not unit.get_orders().is_empty():
			return true
	return false


func _rebuild() -> void:
	if _immediate == null:
		return
	_immediate.clear_surfaces()
	_last_points.clear()

	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return
	var units: Array[Unit] = selection.call("get_selected")
	if units.is_empty():
		return
	var has_segment: bool = false
	for unit: Unit in units:
		if unit.get_display_path().size() >= 2:
			has_segment = true
			break
	if not has_segment:
		return

	_immediate.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for unit: Unit in units:
		var points: Array[Vector3] = unit.get_display_path()
		if points.size() < 2:
			continue
		for index: int in range(points.size() - 1):
			var from_point: Vector3 = points[index]
			var to_point: Vector3 = points[index + 1]
			from_point.y = LINE_HEIGHT
			to_point.y = LINE_HEIGHT
			_last_points.append(from_point)
			_immediate.surface_add_vertex(from_point)
			_immediate.surface_add_vertex(to_point)
	_immediate.surface_end()
