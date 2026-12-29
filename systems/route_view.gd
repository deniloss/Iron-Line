class_name RouteView
extends MeshInstance3D
## Рисует оставшийся маршрут выделенных юнитов: от текущей позиции до последней точки очереди.
## Линия лежит на земле и перекрывается моделями (проверка глубины включена), поэтому
## пройденная часть исчезает, а поверх юнита и препятствий линия не рисуется.
## S1: для выделенных отрядов рисуется ОДНА линия маршрута якоря
## (`Squad.get_display_route()`); кэш пересобирается по изменению (приказ, потери,
## сдвиг якоря на порог), а не каждый кадр. Юниты без отряда — старый путь.

const GROUP_SELECTION: StringName = &"selection_controller"
const LINE_HEIGHT: float = 0.05
## Шаг округления позиции якоря в ключе кэша отряда, м.
const SQUAD_ANCHOR_SNAP: float = 0.2

var _immediate: ImmediateMesh
var _material: StandardMaterial3D
var _last_points: Array[Vector3] = []
## Ключ последней отрисовки отрядов: [id, revision, alive_count, anchor cell...].
var _squad_signature: Array = []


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
	EventBus.squad_orders_changed.connect(_on_squad_orders_changed)
	EventBus.squad_selection_changed.connect(_on_squad_selection_changed)
	_rebuild()


func _exit_tree() -> void:
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)
	if EventBus.orders_changed.is_connected(_on_orders_changed):
		EventBus.orders_changed.disconnect(_on_orders_changed)
	if EventBus.squad_orders_changed.is_connected(_on_squad_orders_changed):
		EventBus.squad_orders_changed.disconnect(_on_squad_orders_changed)
	if EventBus.squad_selection_changed.is_connected(_on_squad_selection_changed):
		EventBus.squad_selection_changed.disconnect(_on_squad_selection_changed)


## Для юнитов без отряда линия по-прежнему «ползёт» за текущей позицией и
## пересобирается каждый кадр. Для отрядов — только когда изменился ключ кэша.
func _process(_delta: float) -> void:
	if _immediate == null:
		return
	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return
	var units: Array[Unit] = _selected_units(selection)
	if _has_plain_orders(units):
		_rebuild()
		return
	var squads: Array[Squad] = _selected_squads(selection)
	if squads.is_empty():
		return
	if _make_squad_signature(squads) != _squad_signature:
		_rebuild()


## Точки последней отрисовки — для тестов и отладки.
func get_last_points() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(_last_points)
	return copy


func _on_selection_changed(_units: Array[Unit]) -> void:
	_rebuild()


func _on_orders_changed(unit: Unit) -> void:
	# Приказы бойцов отряда приходят пачкой (по одному на бойца); линию отряда
	# перерисует общий squad_orders_changed, поэтому здесь их пропускаем.
	if unit != null and unit.squad != null:
		return
	_rebuild()


func _on_squad_orders_changed(_squad: Squad) -> void:
	_rebuild()


func _on_squad_selection_changed(_squads: Array[Squad]) -> void:
	_rebuild()


func _has_plain_orders(units: Array[Unit]) -> bool:
	for unit: Unit in units:
		if unit.squad != null:
			continue
		if not unit.get_orders().is_empty():
			return true
	return false


func _make_squad_signature(squads: Array[Squad]) -> Array:
	var signature: Array = []
	for squad: Squad in squads:
		if squad == null or not is_instance_valid(squad):
			continue
		var anchor: Vector3 = squad.anchor
		signature.append([
			squad.get_instance_id(),
			squad.get_route_revision(),
			squad.alive_count,
			int(round(anchor.x / SQUAD_ANCHOR_SNAP)),
			int(round(anchor.z / SQUAD_ANCHOR_SNAP)),
		])
	return signature


func _selected_units(selection: Node) -> Array[Unit]:
	var result: Array[Unit] = []
	if selection == null:
		return result
	var raw: Variant = selection.call("get_selected")
	if not (raw is Array):
		return result
	for node: Variant in raw:
		var unit: Unit = node as Unit
		if unit != null and is_instance_valid(unit):
			result.append(unit)
	return result


func _selected_squads(selection: Node) -> Array[Squad]:
	var result: Array[Squad] = []
	if selection == null or not selection.has_method("get_selected_squads"):
		return result
	var raw: Variant = selection.call("get_selected_squads")
	if not (raw is Array):
		return result
	for node: Variant in raw:
		var squad: Squad = node as Squad
		if squad != null and is_instance_valid(squad):
			result.append(squad)
	return result


func _rebuild() -> void:
	if _immediate == null:
		return
	_immediate.clear_surfaces()
	_last_points.clear()

	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		_squad_signature = []
		return
	var squads: Array[Squad] = _selected_squads(selection)
	var units: Array[Unit] = _selected_units(selection)
	_squad_signature = _make_squad_signature(squads)

	var squad_segment: bool = false
	for squad: Squad in squads:
		if squad.get_display_route().size() >= 2:
			squad_segment = true
			break
	var unit_segment: bool = false
	for unit: Unit in units:
		if unit.squad != null:
			continue
		if unit.get_display_path().size() >= 2:
			unit_segment = true
			break
	if not squad_segment and not unit_segment:
		return

	_immediate.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for squad: Squad in squads:
		_add_polyline(squad.get_display_route())
	for unit: Unit in units:
		if unit.squad != null:
			continue
		_add_polyline(unit.get_display_path())
	_immediate.surface_end()


## Добавить одну ломаную: на каждый отрезок — пара вершин (from, to).
func _add_polyline(points: Array[Vector3]) -> void:
	if points.size() < 2:
		return
	for index: int in range(points.size() - 1):
		var from_point: Vector3 = points[index]
		var to_point: Vector3 = points[index + 1]
		from_point.y = LINE_HEIGHT
		to_point.y = LINE_HEIGHT
		_last_points.append(from_point)
		_last_points.append(to_point)
		_immediate.surface_add_vertex(from_point)
		_immediate.surface_add_vertex(to_point)
