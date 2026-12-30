class_name OrderController
extends Node
## Приказ движения по ПКМ. Shift+ПКМ добавляет приказ в очередь.
## Работает на паузе (`PROCESS_MODE_ALWAYS`): приказы ставятся, симуляция стоит.
## S1: если выделены отряды, приказ адресуется отряду (`Squad.order_move`),
## несколько отрядов получают якоря простой сеткой. Юниты без отряда — старый путь.

const GROUP_SELECTION: StringName = &"selection_controller"
const RAY_LENGTH: float = 2000.0
## Зазор между якорями соседних отрядов сверх ширины их строя, м.
const SQUAD_ANCHOR_GAP: float = 4.0
## S3: сколько отрядов получают приказ за один физический кадр (порционная раздача
## путей: у отряда 5 бойцов — это ≤ 10 личных маршрутов за кадр вместо всех сразу).
const SQUADS_PER_FRAME: int = 2

@export var order_action: StringName = &"order_move"
@export var terrain_layer: int = 1

## S3: отложенные приказы отрядам: [{squad: Squad, point: Vector3, queue: bool}].
var _pending_squad_orders: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## S3: порционная раздача. OrderController — Always, поэтому на паузе очередь тоже
## расходится (по 2 отряда за физический кадр), а не копится до снятия паузы.
func _physics_process(_delta: float) -> void:
	_dispatch_pending_squad_orders()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse: InputEventMouseButton = event
	# Alt+ПКМ — орбита камеры RTSCamera; приказ движения по этой комбинации не ставится.
	if mouse.button_index != MOUSE_BUTTON_RIGHT or not mouse.is_action_pressed(order_action):
		return
	if mouse.alt_pressed:
		return

	var point: Variant = ground_point(mouse.position)
	if point == null:
		return

	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return

	var squads: Array[Squad] = _selection_squads(selection)
	if not squads.is_empty():
		issue_squad_order(point, mouse.shift_pressed, squads)
		get_viewport().set_input_as_handled()
		return

	var units: Array[Unit] = []
	units.assign(selection.call("get_selected"))
	issue_order(point, mouse.shift_pressed, units)
	get_viewport().set_input_as_handled()


## Раздать приказ по выбранным юнитам. Отряд получает отдельные слоты построения,
## одиночный юнит идёт прямо в точку. Публичный метод — для тестов и будущих клавиш.
## S1: если среди units есть бойцы отрядов, они получают приказ как отряд.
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

	var squads: Array[Squad] = []
	var solo: Array[Unit] = []
	for unit: Unit in targets:
		if unit == null or not is_instance_valid(unit):
			continue
		var squad: Squad = unit.squad
		if squad != null and is_instance_valid(squad) and squad.is_alive():
			if not squads.has(squad):
				squads.append(squad)
		elif not solo.has(unit):
			solo.append(unit)
	if not squads.is_empty():
		issue_squad_order(point, queue, squads)
		if not solo.is_empty():
			_issue_unit_order(point, queue, solo)
		return
	_issue_unit_order(point, queue, targets)


## S1-приказ отрядам. Если squads не переданы — берёт выбранные отряды.
## Один отряд идёт точно в точку; несколько разносятся сеткой якорей
## с шагом «ширина строя + 4 м», чтобы не сходиться в одну точку.
## S3: приказ не исполняется синхронно — он встаёт в очередь и раздаётся
## порциями `SQUADS_PER_FRAME` за физический кадр (R1/BL-006: не строить все
## маршруты в одном кадре). Кто куда идёт, не меняется: якоря считаются сразу.
func issue_squad_order(point: Vector3, queue: bool = false, squads: Array[Squad] = []) -> void:
	var targets: Array[Squad] = []
	for squad: Squad in squads:
		if squad != null and is_instance_valid(squad) and squad.is_alive() and not targets.has(squad):
			targets.append(squad)
	if targets.is_empty():
		var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
		for squad: Squad in _selection_squads(selection):
			if squad.is_alive() and not targets.has(squad):
				targets.append(squad)
	if targets.is_empty():
		return
	var anchors: Array[Vector3] = build_squad_anchors(point, targets)
	for index: int in targets.size():
		_pending_squad_orders.append({
			"squad": targets[index],
			"point": anchors[index],
			"queue": queue,
			"clear_serial": targets[index].get_clear_serial(),
		})


## Сколько отрядов ещё ждут своей порции приказа (S3, для тестов и отладки).
func get_pending_squad_order_count() -> int:
	return _pending_squad_orders.size()


func _dispatch_pending_squad_orders() -> void:
	var dispatched: int = 0
	while not _pending_squad_orders.is_empty() and dispatched < SQUADS_PER_FRAME:
		var task: Dictionary = _pending_squad_orders.pop_front()
		dispatched += 1
		var squad: Squad = task.get("squad") as Squad
		if squad == null or not is_instance_valid(squad) or not squad.is_alive():
			continue
		if squad.get_clear_serial() != int(task.get("clear_serial", 0)):
			# Приказ успели снять вручную, пока задача ждала своей порции.
			continue
		var point: Vector3 = task.get("point", Vector3.ZERO)
		var queue: bool = bool(task.get("queue", false))
		squad.order_move(point, queue)


## Сетка якорей вокруг точки приказа. Порядок результата = порядок squads.
## S3: сетка развёрнута по направлению подхода (центроид отрядов → точка):
## колонки идут поперёк подхода, ряды — вдоль. Шаг — max(ширина строя) + 4 м,
## поэтому якоря (и их слоты) соседних отрядов не совпадают и не наезжают.
func build_squad_anchors(point: Vector3, squads: Array[Squad]) -> Array[Vector3]:
	var anchors: Array[Vector3] = []
	if squads.is_empty():
		return anchors
	var step: float = 0.0
	var centroid: Vector3 = Vector3.ZERO
	for squad: Squad in squads:
		step = maxf(step, squad.get_frontage() + SQUAD_ANCHOR_GAP)
		centroid += squad.anchor
	centroid /= float(squads.size())
	step = maxf(step, SQUAD_ANCHOR_GAP)
	var forward: Vector3 = point - centroid
	forward.y = 0.0
	if forward.length() < 0.1:
		forward = Formation.FALLBACK_DIRECTION
	else:
		forward = forward.normalized()
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	var columns: int = int(ceil(sqrt(float(squads.size()))))
	var rows: int = int(ceil(float(squads.size()) / float(columns)))
	for index: int in squads.size():
		var column: int = index % columns
		var row: int = index / columns
		var offset: Vector3 = (
			right * ((float(column) - float(columns - 1) * 0.5) * step)
			+ forward * ((float(row) - float(rows - 1) * 0.5) * step)
		)
		anchors.append(point + offset)
	return anchors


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


## Старый путь M1: одиночный юнит идёт прямо в точку, группа — по слотам Formation.
func _issue_unit_order(point: Vector3, queue: bool, targets: Array[Unit]) -> void:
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


func _selection_squads(selection: Node) -> Array[Squad]:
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
