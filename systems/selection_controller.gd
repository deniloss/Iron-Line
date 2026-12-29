class_name SelectionController
extends Node
## Выделение своих юнитов кликом и рамкой. Работает на паузе (`PROCESS_MODE_ALWAYS`).
## Рамку рисует узел из группы `selection_box` (см. `ui/selection_box.gd`), если он есть.
## S1: выбор бойца из отряда раскрывается в весь отряд; враг по-прежнему не выделяется.
## Юниты без squad (M1–M5) идут старым путём.

const GROUP_SELECTION_BOX: StringName = &"selection_box"
const GROUP_SELECTION: StringName = &"selection_controller"
const RAY_LENGTH: float = 2000.0

@export var select_action: StringName = &"select"
@export var selectable_layer: int = 6
@export var drag_threshold: float = 6.0

## Плоский список выбранных живых бойцов (включая всех живых бойцов выбранных отрядов).
var _selected: Array[Unit] = []
var _selected_squads: Array[Squad] = []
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


## Погибший юнит убирается из выделения; если погиб весь отряд — убирается и отряд.
func _on_unit_died(unit: Unit) -> void:
	var squad: Squad = unit.squad
	var affected: bool = _selected.has(unit)
	if squad != null and is_instance_valid(squad) and _selected_squads.has(squad):
		affected = true
	if not affected:
		return
	_prune_selection()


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


## Выделить всех своих юнитов внутри экранной рамки. Попадание в бойца раскрывает отряд.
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
## Юнит из отряда → выбирается отряд целиком.
func select_units(nodes: Array, additive: bool = false) -> void:
	var units: Array[Unit] = []
	for node: Node in nodes:
		var unit: Unit = node as Unit
		if unit != null:
			units.append(unit)
	_set_selection(units, additive)


## Живые бойцы выбранных отрядов (и выбранные одиночные юниты без отряда).
func get_selected() -> Array[Unit]:
	var copy: Array[Unit] = []
	copy.assign(_selected)
	return copy


func get_selected_squads() -> Array[Squad]:
	var copy: Array[Squad] = []
	copy.assign(_selected_squads)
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


## Собрать следующее выделение из входных юнитов (отряд раскрывается) и применить.
func _set_selection(units: Array[Unit], additive: bool) -> void:
	var next_squads: Array[Squad] = []
	var next_solo: Array[Unit] = []
	if additive:
		next_squads.assign(_selected_squads)
		for unit: Unit in _selected:
			if _is_selectable(unit) and unit.squad == null and not next_solo.has(unit):
				next_solo.append(unit)

	for unit: Unit in units:
		if not _is_selectable(unit):
			continue
		var squad: Squad = unit.squad
		if squad != null and is_instance_valid(squad) and squad.is_alive() and squad.team == Unit.Team.PLAYER:
			if not next_squads.has(squad):
				next_squads.append(squad)
		elif not next_solo.has(unit):
			next_solo.append(unit)

	_apply_selection(next_squads, next_solo)


## Пересчитать выделение после смерти: живы ли отряды, кто из бойцов ещё жив.
func _prune_selection() -> void:
	var next_squads: Array[Squad] = []
	for squad: Squad in _selected_squads:
		if squad != null and is_instance_valid(squad) and squad.is_alive() and squad.team == Unit.Team.PLAYER:
			next_squads.append(squad)
	var next_solo: Array[Unit] = []
	for unit: Unit in _selected:
		if _is_selectable(unit) and unit.squad == null:
			next_solo.append(unit)
	_apply_selection(next_squads, next_solo)


## Единая точка изменения выделения: кольца, `_selected`, сигналы.
func _apply_selection(next_squads: Array[Squad], next_solo: Array[Unit]) -> void:
	var squads: Array[Squad] = []
	for squad: Squad in next_squads:
		if squad == null or not is_instance_valid(squad) or not squad.is_alive():
			continue
		if squad.team != Unit.Team.PLAYER:
			continue
		squads.append(squad)

	var next_units: Array[Unit] = []
	for squad: Squad in squads:
		for unit: Unit in squad.get_alive_members():
			if not next_units.has(unit):
				next_units.append(unit)
	for unit: Unit in next_solo:
		if not _is_selectable(unit):
			continue
		if unit.squad != null and squads.has(unit.squad):
			continue
		if not next_units.has(unit):
			next_units.append(unit)

	for unit: Unit in _selected:
		if unit != null and is_instance_valid(unit) and not next_units.has(unit):
			unit.set_selected(false)
	for unit: Unit in next_units:
		unit.set_selected(true)

	_selected = next_units
	_selected_squads = squads
	EventBus.selection_changed.emit(get_selected())
	EventBus.squad_selection_changed.emit(get_selected_squads())


func _is_selectable(unit: Unit) -> bool:
	return (
		unit != null
		and is_instance_valid(unit)
		and unit.is_alive()
		and unit.is_player()
	)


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
