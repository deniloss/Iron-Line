class_name AbilityController
extends Node
## Ручные команды M4: G — связка по ближнему чужому танку, F — дым в точку под курсором.
## Работает в `Always`, чтобы приказы можно было отдавать на тактической паузе.
## Расход зарядов и проверки — в `Unit`; контроллер только выбирает подходящего
## выделенного юнита и сообщает результат через `EventBus.command_feedback`.

const GROUP_SELECTION: StringName = &"selection_controller"
const ACTION_USE_SATCHEL: StringName = &"use_satchel"
const ACTION_DEPLOY_SMOKE: StringName = &"deploy_smoke"

## Ссылку задаёт арена; через неё берётся точка земли под курсором.
var order_controller: OrderController = null
var enabled: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.match_ended.connect(_on_match_ended)


func _exit_tree() -> void:
	if EventBus.match_ended.is_connected(_on_match_ended):
		EventBus.match_ended.disconnect(_on_match_ended)


func _on_match_ended(_victory: bool) -> void:
	enabled = false


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event.is_action_pressed(ACTION_USE_SATCHEL):
		use_satchel_for(_selected_units())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(ACTION_DEPLOY_SMOKE):
		var point: Variant = _cursor_ground_point()
		if point == null:
			EventBus.command_feedback.emit("Дым: наведите курсор на землю.")
		else:
			deploy_smoke_from(_selected_units(), point)
		get_viewport().set_input_as_handled()


## Потратить связку первым подходящим выделенным юнитом.
func use_satchel_for(units: Array[Unit]) -> bool:
	if not enabled:
		return false
	for unit: Unit in units:
		if unit == null or not is_instance_valid(unit):
			continue
		if unit.use_satchel_nearby():
			EventBus.command_feedback.emit("Связка брошена — танк обездвижен.")
			return true
	EventBus.command_feedback.emit(
		"Связка: нужен выделенный штурмовик с зарядом и чужой танк на ходу в радиусе действия."
	)
	return false


## Поставить дым в точку первым выделенным юнитом, который может туда добросить.
func deploy_smoke_from(units: Array[Unit], point: Vector3) -> bool:
	if not enabled:
		return false
	for unit: Unit in units:
		if unit == null or not is_instance_valid(unit):
			continue
		if unit.can_throw_smoke_at(point) and unit.throw_smoke(point):
			EventBus.command_feedback.emit("Дымовая завеса поставлена.")
			return true
	EventBus.command_feedback.emit(
		"Дым: нужен выделенный штурмовик с зарядом и точка в радиусе его броска."
	)
	return false


func _cursor_ground_point() -> Variant:
	if order_controller == null or not is_instance_valid(order_controller):
		return null
	return order_controller.ground_point(get_viewport().get_mouse_position())


func _selected_units() -> Array[Unit]:
	var result: Array[Unit] = []
	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return result
	var raw: Variant = selection.call("get_selected")
	if not (raw is Array):
		return result
	for node: Variant in raw:
		var unit: Unit = node as Unit
		if unit != null:
			result.append(unit)
	return result
