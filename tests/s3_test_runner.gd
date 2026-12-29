extends Node
## Headless-проверки M6 / S3: узкий проход → колонна, сторож застревания отряда,
## темп отряда (pace), сетка якорей нескольких отрядов и порционная раздача путей
## OrderController (не более 2 отрядов за физический кадр).
## Запуск: godot --headless --path . res://tests/s3_test_runner.tscn

const RIFLE_PROFILE_PATH: String = "res://data/squads/rifle_squad.tres"
const RIFLE_SPACING: float = 1.8
## Проход шириной 4 м: два бруствера x[-8,-2] и x[2,8], z[-3,3].
const GATE_LEFT_CENTER: Vector3 = Vector3(-5.0, 1.0, 0.0)
const GATE_RIGHT_CENTER: Vector3 = Vector3(5.0, 1.0, 0.0)
const GATE_WALL_SIZE: Vector3 = Vector3(6.0, 2.0, 6.0)
## Pace-мир и мир застревания стоят далеко от навигационной сетки первого мира.
const PACE_OFFSET_X: float = 200.0
const STUCK_OFFSET_X: float = -200.0


var _checks: int = 0
var _failures: int = 0
var _roots: Array[Node] = []
var _feedback: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	EventBus.command_feedback.connect(_on_command_feedback)
	await _run()
	await get_tree().process_frame
	_print_summary()
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	if EventBus.command_feedback.is_connected(_on_command_feedback):
		EventBus.command_feedback.disconnect(_on_command_feedback)
	get_tree().quit(1 if _failures > 0 else 0)


func _on_command_feedback(message: String) -> void:
	_feedback.append(message)


func _run() -> void:
	_check_contract()
	var world: Node3D = await _build_nav_world()
	await _check_formation(world)
	await _check_multi_order(world)
	await _cleanup_roots()
	for _i: int in 3:
		await get_tree().physics_frame
	await _check_pace()
	await _cleanup_roots()
	for _i: int in 3:
		await get_tree().physics_frame
	await _check_stuck()


# --- Контракт S3 ------------------------------------------------------------


func _check_contract() -> void:
	var unit: Unit = Unit.new()
	_check(is_equal_approx(unit.speed_cap, INF), "S3: Unit.speed_cap по умолчанию INF")
	var exported: bool = false
	for prop: Dictionary in unit.get_property_list():
		if String(prop.get("name", "")) == "speed_cap":
			exported = (int(prop["usage"]) & PROPERTY_USAGE_EDITOR) != 0
	_check(not exported, "S3: Unit.speed_cap — runtime-поле, не @export")
	unit.free()
	_check(is_equal_approx(Squad.WATCHDOG_INTERVAL, 0.5), "S3: сторож Squad тикает раз в 0.5 с")
	_check(is_equal_approx(Squad.STUCK_TIMEOUT, 1.5), "S3: порог застревания 1.5 с")
	_check(
		Squad.STUCK_FEEDBACK.contains("не может пройти")
		and Squad.STUCK_FEEDBACK.contains("приказ отменён"),
		"S3: текст command_feedback про застревание"
	)
	_check(
		OrderController.SQUADS_PER_FRAME >= 2 and OrderController.SQUADS_PER_FRAME <= 4,
		"S3: OrderController раздаёт 2–4 отряда за физический кадр (%d)"
		% OrderController.SQUADS_PER_FRAME
	)
	_check(
		is_equal_approx(Formation.SLOT_PUSH_TOLERANCE, 0.5)
		and is_equal_approx(Formation.SLOT_UNIQUE_FACTOR, 0.9),
		"S3: Formation — допуск отжима 0.5 м и порог уникальности 0.9 шага"
	)


# --- Мир с проходом 4 м и навигацией ---------------------------------------


func _build_nav_world() -> Node3D:
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	var root: Node3D = Node3D.new()
	root.name = "S3NavWorld"
	add_child(root)
	_roots.append(root)
	_add_ground(root, Vector3.ZERO)
	_add_blocker(root, "GateLeft", GATE_LEFT_CENTER, GATE_WALL_SIZE)
	_add_blocker(root, "GateRight", GATE_RIGHT_CENTER, GATE_WALL_SIZE)

	var region: NavigationRegion3D = NavigationRegion3D.new()
	region.name = "S3Navigation"
	var navmesh: NavigationMesh = NavigationMesh.new()
	navmesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	navmesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	navmesh.geometry_source_group_name = &"navmesh_source"
	navmesh.cell_size = 0.5
	navmesh.agent_radius = 1.1
	region.navigation_mesh = navmesh
	root.add_child(region)
	await get_tree().process_frame
	region.bake_navigation_mesh(false)

	var map: RID = root.get_world_3d().navigation_map
	NavigationServer3D.map_force_update(map)
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Тот же приём, что у NavigationBaker: после bake регион может не дойти до
	# карты, если сцену добавили посреди кадра — отдаём ту же сетку ещё раз.
	region.navigation_mesh = region.navigation_mesh
	NavigationServer3D.map_force_update(map)
	var path_through_gate: PackedVector3Array = PackedVector3Array()
	for _attempt: int in 80:
		path_through_gate = NavigationServer3D.map_get_path(
			map, Vector3(0.0, 0.0, 8.0), Vector3(0.0, 0.0, -4.0), true
		)
		if path_through_gate.size() >= 2:
			break
		await get_tree().physics_frame
	_check(path_through_gate.size() >= 2, "S3 formation: навмеш с проходом 4 м испекся")
	return root


func _add_ground(root: Node3D, center: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"navmesh_source")
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 100.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	body.position = center
	root.add_child(body)


func _add_blocker(root: Node3D, block_name: String, center: Vector3, size: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = block_name
	body.position = center
	body.collision_layer = 8
	body.collision_mask = 0
	body.add_to_group(&"navmesh_source")
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	root.add_child(body)


# --- Отрядные помощники ------------------------------------------------------


## Стартовые позиции 5 бойцов ровно по форме сетки 3×2 (центр = centroid).
func _squad_start_positions(center: Vector3) -> Array[Vector3]:
	return [
		center + Vector3(-1.8, 0.0, 0.9),
		center + Vector3(0.0, 0.0, 0.9),
		center + Vector3(1.8, 0.0, 0.9),
		center + Vector3(-1.8, 0.0, -0.9),
		center + Vector3(0.0, 0.0, -0.9),
	]


func _spawn_squad(
	root: Node3D, profile: SquadProfile, center: Vector3, squad_name: String
) -> Squad:
	var positions: Array[Vector3] = _squad_start_positions(center)
	var units: Array[Unit] = []
	for index: int in positions.size():
		var unit: Unit = Unit.new()
		unit.name = "%sUnit%d" % [squad_name, index + 1]
		unit.team = Unit.Team.PLAYER
		unit.profile = profile.members[index]
		unit.auto_use_satchel = false
		unit.position = positions[index]
		root.add_child(unit)
		units.append(unit)
	var squad: Squad = Squad.new()
	squad.name = squad_name
	squad.team = Unit.Team.PLAYER
	squad.profile = profile
	squad.display_name = squad_name
	squad.members = units
	root.add_child(squad)
	return squad


func _units_hold_slots(squad: Squad) -> bool:
	var slots: Array[Vector3] = squad.get_slot_positions()
	for unit: Unit in squad.get_alive_members():
		var unit_orders: Array[Vector3] = unit.get_orders()
		if unit_orders.size() != 1:
			return false
		if unit.slot_index < 0 or unit.slot_index >= slots.size():
			return false
		if not unit_orders[0].is_equal_approx(slots[unit.slot_index]):
			return false
	return true


func _all_units_idle(squad: Squad) -> bool:
	for unit: Unit in squad.get_alive_members():
		if not unit.get_orders().is_empty():
			return false
	return true


func _slots_unique(slots: Array[Vector3], spacing: float) -> bool:
	var minimum: float = spacing * 0.9
	for index: int in slots.size():
		for other: int in range(index + 1, slots.size()):
			if _flat_distance(slots[index], slots[other]) < minimum:
				return false
	return true


func _min_pair_gap(points: Array[Vector3]) -> float:
	var minimum: float = INF
	for index: int in points.size():
		for other: int in range(index + 1, points.size()):
			minimum = minf(minimum, _flat_distance(points[index], points[other]))
	return minimum


func _all_zero(points: Array[Vector3]) -> bool:
	for point: Vector3 in points:
		if point != Vector3.ZERO:
			return false
	return true


# --- SquadFormationTest ------------------------------------------------------


func _check_formation(world: Node3D) -> void:
	var profile: SquadProfile = load(RIFLE_PROFILE_PATH) as SquadProfile
	var squad: Squad = _spawn_squad(world, profile, Vector3(0.0, 0.0, 8.0), "FormationSquad")
	var selection: SelectionController = SelectionController.new()
	selection.name = "FormationSelection"
	world.add_child(selection)
	var route_view: RouteView = RouteView.new()
	route_view.name = "FormationRouteView"
	world.add_child(route_view)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(
		squad.initial_count == 5 and squad.alive_count == 5,
		"SquadFormationTest: отряд из 5 бойцов готов"
	)

	GameState.set_paused(true)
	await get_tree().process_frame
	selection.select_units([squad.members[0]])
	await get_tree().process_frame
	_check(
		selection.get_selected_squads().size() == 1 and selection.get_selected_squads()[0] == squad,
		"SquadFormationTest: отряд выбран для линии маршрута"
	)
	var spacing: float = squad.spacing
	_check(is_equal_approx(spacing, RIFLE_SPACING), "SquadFormationTest: шаг строя 1.8 м")

	# 1) Свободная площадка — сетка.
	var grid_target: Vector3 = Vector3(6.0, 0.0, 8.0)
	squad.order_move(grid_target, false)
	_check(
		not squad.is_column_formation(),
		"SquadFormationTest: на открытой площадке строится сетка"
	)
	var grid_slots: Array[Vector3] = squad.get_slot_positions()
	_check(
		grid_slots.size() == 5 and _slots_unique(grid_slots, spacing),
		"SquadFormationTest: слоты сетки уникальны (не ближе 0.9 шага)"
	)
	_check(
		_units_hold_slots(squad),
		"SquadFormationTest: каждый живой получил приказ в свой слот сетки"
	)
	var grid_route: Array[Vector3] = squad.get_display_route()
	_check(
		grid_route.size() >= 2
		and _flat_distance(grid_route[0], squad.anchor) < 0.05
		and _flat_distance(grid_route[grid_route.size() - 1], grid_target) < 0.8,
		"SquadFormationTest: маршрут якоря идёт от отряда к точке приказа"
	)
	var grid_line: Array[Vector3] = route_view.get_last_points()
	_check(
		grid_line.size() == (grid_route.size() - 1) * 2 and grid_line.size() > 0,
		"SquadFormationTest: RouteView рисует ОДНУ линию якоря, а не 5 линий бойцов"
	)

	# 2) Проход 4 м: сетка не влезает — колонна.
	var narrow_target: Vector3 = Vector3(0.0, 0.0, -4.0)
	squad.order_move(narrow_target, false)
	_check(
		squad.is_column_formation(),
		"SquadFormationTest: у прохода 4 м слот сетки не влезает → колонна"
	)
	var column_slots: Array[Vector3] = squad.get_slot_positions()
	_check(
		column_slots.size() == 5 and _slots_unique(column_slots, spacing),
		"SquadFormationTest: слоты колонны уникальны"
	)
	var spacing_ok: bool = true
	var max_spacing_error: float = 0.0
	for index: int in 4:
		var gap: float = _flat_distance(column_slots[index], column_slots[index + 1])
		max_spacing_error = maxf(max_spacing_error, absf(gap - spacing))
		spacing_ok = spacing_ok and gap >= 1.2 and gap <= 1.95
	_check(
		spacing_ok,
		"SquadFormationTest: колонна идёт с шагом ~spacing (макс. ошибка %0.2f м)"
		% max_spacing_error
	)
	_check(
		_flat_distance(column_slots[0], narrow_target) <= 0.5
		and column_slots[0].z < column_slots[4].z,
		"SquadFormationTest: голова колонны у цели, хвост тянется назад по маршруту"
	)
	_check(
		_units_hold_slots(squad),
		"SquadFormationTest: каждый живой получил приказ в свой слот колонны"
	)
	var column_route: Array[Vector3] = squad.get_display_route()
	_check(
		column_route.size() >= 2
		and _flat_distance(column_route[column_route.size() - 1], narrow_target) < 0.8,
		"SquadFormationTest: линия якоря одна и ведёт к цели в проходе"
	)
	var column_line: Array[Vector3] = route_view.get_last_points()
	_check(
		column_line.size() == (column_route.size() - 1) * 2,
		"SquadFormationTest: в колонне RouteView по-прежнему рисует одну линию отряда"
	)

	# 3) Следующий приказ снова пробует сетку — на площадке снова сетка.
	squad.order_move(grid_target, false)
	_check(
		not squad.is_column_formation(),
		"SquadFormationTest: новый приказ после колонны снова пробует сетку и получает её"
	)
	_check(
		_slots_unique(squad.get_slot_positions(), spacing) and _units_hold_slots(squad),
		"SquadFormationTest: после колонны слоты сетки снова уникальны и розданы"
	)

	# 4) Снова в проход и реально идём: все 5 должны дойти, не застряв.
	squad.order_move(narrow_target, false)
	_check(squad.is_column_formation(), "SquadFormationTest: повторный приказ в проход снова колонна")
	column_slots = squad.get_slot_positions()
	var feedback_before: int = _feedback.size()
	GameState.set_paused(false)
	GameState.set_time_scale(3.0)
	var frames: int = 0
	while (
		frames < 720
		and not (squad.get_orders().is_empty() and _all_units_idle(squad))
	):
		await get_tree().physics_frame
		frames += 1
	GameState.set_time_scale(1.0)
	_check(
		squad.get_orders().is_empty() and _all_units_idle(squad),
		"SquadFormationTest: отряд прошёл проход 4 м и дошёл до слотов (%d физ. кадров)" % frames
	)
	_check(
		_feedback.size() == feedback_before,
		"SquadFormationTest: по дороге сторож не отменял приказ (нет застревания)"
	)
	var max_arrival: float = 0.0
	for unit: Unit in squad.get_alive_members():
		max_arrival = maxf(
			max_arrival, _flat_distance(unit.global_position, column_slots[unit.slot_index])
		)
	_check(
		squad.alive_count == 5 and max_arrival <= 1.0,
		"SquadFormationTest: все 5 бойцов дошли до слотов колонны (макс. %0.2f м)"
		% max_arrival
	)
	_check(
		squad.get_display_route().size() <= 1,
		"SquadFormationTest: после прибытия линия маршрута отряда снята"
	)
	_check(
		_all_speed_caps_inf(squad),
		"SquadFormationTest: после прибытия speed_cap бойцов снова INF"
	)


func _all_speed_caps_inf(squad: Squad) -> bool:
	for unit: Unit in squad.get_alive_members():
		if not is_equal_approx(unit.speed_cap, INF):
			return false
	return true


# --- SquadMultiOrderTest + порционная раздача --------------------------------


func _check_multi_order(world: Node3D) -> void:
	GameState.set_paused(true)
	await get_tree().process_frame
	var profile: SquadProfile = load(RIFLE_PROFILE_PATH) as SquadProfile
	var centers: Array[Vector3] = [
		Vector3(-12.0, 0.0, 22.0), Vector3(-4.0, 0.0, 22.0),
		Vector3(4.0, 0.0, 22.0), Vector3(12.0, 0.0, 22.0),
	]
	var squads: Array[Squad] = []
	for index: int in centers.size():
		squads.append(_spawn_squad(world, profile, centers[index], "MultiSquad%d" % (index + 1)))
	var controller: OrderController = OrderController.new()
	controller.name = "S3OrderController"
	world.add_child(controller)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(
		squads.size() == 4 and squads[0].alive_count == 5,
		"SquadMultiOrderTest: 4 отряда по 5 бойцов готовы"
	)

	var point: Vector3 = Vector3(0.0, 0.0, 10.0)
	var anchors: Array[Vector3] = controller.build_squad_anchors(point, squads)
	_check(anchors.size() == 4, "SquadMultiOrderTest: сетка якорей — по якорю на отряд")
	_check(
		_min_pair_gap(anchors) >= 4.0,
		"SquadMultiOrderTest: якоря разнесены (мин. %0.2f м)" % _min_pair_gap(anchors)
	)
	var approach: Vector3 = point - _squads_centroid(squads)
	approach.y = 0.0
	approach = approach.normalized()
	var lateral: Vector3 = anchors[1] - anchors[0]
	lateral.y = 0.0
	var along: Vector3 = anchors[2] - anchors[0]
	along.y = 0.0
	_check(
		absf(lateral.normalized().dot(approach)) < 0.05
		and along.normalized().dot(approach) > 0.99,
		"SquadMultiOrderTest: сетка якорей ориентирована поперёк/вдоль направления подхода"
	)

	# Один клик на 4 отряда: вызов issue не строит пути синхронно.
	controller.issue_squad_order(point, false, squads)
	_check(
		controller.get_pending_squad_order_count() == 4,
		"SquadMultiOrderTest: приказ 4 отрядам встал в очередь (4 задачи)"
	)
	_check(
		squads[0].get_orders().is_empty() and squads[3].get_orders().is_empty(),
		"SquadMultiOrderTest: в кадре вызова issue ни один отряд ещё не строил маршрут"
	)
	var previous: int = controller.get_pending_squad_order_count()
	var max_drop: int = 0
	var frames: int = 0
	while previous > 0 and frames < 40:
		await get_tree().physics_frame
		var current: int = controller.get_pending_squad_order_count()
		max_drop = maxi(max_drop, previous - current)
		previous = current
		frames += 1
	_check(previous == 0 and frames >= 2, "SquadMultiOrderTest: очередь разошлась за %d физ. кадров" % frames)
	_check(
		max_drop > 0 and max_drop <= OrderController.SQUADS_PER_FRAME,
		"SquadMultiOrderTest: за один физ. кадр — не больше %d отрядов (факт. %d)"
		% [OrderController.SQUADS_PER_FRAME, max_drop]
	)

	var anchors_ok: bool = true
	var units_ok: bool = true
	var grids_ok: bool = true
	for index: int in squads.size():
		var squad: Squad = squads[index]
		anchors_ok = (
			anchors_ok
			and squad.orders.size() == 1
			and squad.orders[0].is_equal_approx(anchors[index])
		)
		grids_ok = grids_ok and not squad.is_column_formation()
		for unit: Unit in squad.get_alive_members():
			var unit_orders: Array[Vector3] = unit.get_orders()
			units_ok = (
				units_ok
				and unit_orders.size() == 1
				and unit_orders[0].is_equal_approx(squad.get_slot_position(unit.slot_index))
			)
	_check(anchors_ok, "SquadMultiOrderTest: каждый отряд получил свой якорь (не общую точку)")
	_check(grids_ok, "SquadMultiOrderTest: все 4 отряда строятся сеткой на открытой площадке")
	_check(units_ok, "SquadMultiOrderTest: каждый боец получил приказ в свой слот")
	var min_slot_gap: float = INF
	for first: int in squads.size():
		for second: int in range(first + 1, squads.size()):
			for slot_a: int in 5:
				for slot_b: int in 5:
					min_slot_gap = minf(
						min_slot_gap,
						_flat_distance(
							squads[first].get_slot_position(slot_a),
							squads[second].get_slot_position(slot_b)
						)
					)
	_check(
		min_slot_gap >= RIFLE_SPACING * 0.9,
		"SquadMultiOrderTest: слоты разных отрядов не налезают (мин. %0.2f м)" % min_slot_gap
	)

	# Очередь от нескольких отрядов на паузе: каждая точка — всем и каждому бойцу.
	var point_two: Vector3 = Vector3(0.0, 0.0, 8.0)
	controller.issue_squad_order(point_two, true, squads)
	_check(
		controller.get_pending_squad_order_count() == 4,
		"SquadMultiOrderTest: очередь 4 отрядов тоже встала в порционную очередь"
	)
	var queued_pending: int = controller.get_pending_squad_order_count()
	var queue_frames: int = 0
	while queued_pending > 0 and queue_frames < 40:
		await get_tree().physics_frame
		queued_pending = controller.get_pending_squad_order_count()
		queue_frames += 1
	var queue_ok: bool = queued_pending == 0
	var anchors_two: Array[Vector3] = controller.build_squad_anchors(point_two, squads)
	for index: int in squads.size():
		var squad: Squad = squads[index]
		queue_ok = queue_ok and squad.orders.size() == 2
		queue_ok = (
			queue_ok
			and squad.orders[0].is_equal_approx(anchors[index])
			and squad.orders[1].is_equal_approx(anchors_two[index])
		)
		for unit: Unit in squad.get_alive_members():
			queue_ok = queue_ok and unit.get_orders().size() == 2
	_check(queue_ok, "SquadMultiOrderTest: queue=true добавляет точку каждому отряду и бойцу (на паузе)")

	# Ручной clear_orders до раздачи отменяет только свою отложенную задачу
	# (как если бы приказ был снят сразу после синхронной выдачи).
	for squad: Squad in squads:
		squad.clear_orders()
	await get_tree().physics_frame
	controller.issue_squad_order(point, false, squads)
	squads[3].clear_orders()
	var serial_frames: int = 0
	while controller.get_pending_squad_order_count() > 0 and serial_frames < 40:
		await get_tree().physics_frame
		serial_frames += 1
	var serial_ok: bool = squads[3].get_orders().is_empty()
	for index: int in 3:
		serial_ok = serial_ok and squads[index].orders.size() == 1
	_check(
		serial_ok,
		"SquadMultiOrderTest: clear_orders до раздачи отменяет только свою отложенную задачу"
	)

	# Замер «до/после»: прямой синхронный цикл 4×order_move против отложенного issue.
	for squad: Squad in squads:
		squad.clear_orders()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var deferred_start: int = Time.get_ticks_usec()
	controller.issue_squad_order(point, false, squads)
	var deferred_usec: int = Time.get_ticks_usec() - deferred_start
	var deferred_pending: int = controller.get_pending_squad_order_count()
	var drain_frames: int = 0
	while controller.get_pending_squad_order_count() > 0 and drain_frames < 40:
		await get_tree().physics_frame
		drain_frames += 1
	for squad: Squad in squads:
		squad.clear_orders()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var direct_start: int = Time.get_ticks_usec()
	for index: int in 4:
		squads[index].order_move(anchors[index], false)
	var direct_usec: int = Time.get_ticks_usec() - direct_start
	print(
		"S3 PERF: issue_squad_order(4 отряда, 20 бойцов) = %d мкс, отложено %d; "
		% [deferred_usec, deferred_pending]
		+ "прямой синхронный цикл 4×Squad.order_move = %d мкс" % direct_usec
	)
	_check(
		deferred_pending == 4,
		"SquadMultiOrderTest: после issue в этом кадре пути 4 отрядов не строились (отложено %d)"
		% deferred_pending
	)
	_check(drain_frames >= 2, "SquadMultiOrderTest: остаток очереди досчитан в следующих кадрах")
	for squad: Squad in squads:
		squad.clear_orders()


func _squads_centroid(squads: Array[Squad]) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	for squad: Squad in squads:
		sum += squad.anchor
	return sum / float(maxi(squads.size(), 1))


# --- SquadPaceTest ------------------------------------------------------------


func _check_pace() -> void:
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	var root: Node3D = Node3D.new()
	root.name = "S3PaceWorld"
	add_child(root)
	_roots.append(root)
	_add_ground(root, Vector3(PACE_OFFSET_X, 0.0, 0.0))
	var profile: SquadProfile = load(RIFLE_PROFILE_PATH) as SquadProfile
	var center_a: Vector3 = Vector3(PACE_OFFSET_X, 0.0, 0.0)
	var center_b: Vector3 = Vector3(PACE_OFFSET_X + 25.0, 0.0, 0.0)
	var squad_a: Squad = _spawn_squad(root, profile, center_a, "PaceSquadA")
	var squad_b: Squad = _spawn_squad(root, profile, center_b, "PaceSquadB")
	var slow_index: int = 2
	for index: int in 5:
		var speed: float = 1.2 if index == slow_index else 4.0
		squad_a.members[index].move_speed = speed
		squad_b.members[index].move_speed = speed
	_check(
		is_equal_approx(squad_a.members[slow_index].move_speed, 1.2),
		"SquadPaceTest: у отряда есть боец со скоростью 1.2, остальные 4.0"
	)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(_all_speed_caps_inf(squad_a), "SquadPaceTest: до приказа speed_cap = INF")

	squad_a.members[0].add_suppression(60.0)
	var target_a: Vector3 = center_a + Vector3(0.0, 0.0, -12.0)
	var target_b: Vector3 = center_b + Vector3(0.0, 0.0, -12.0)
	squad_a.order_move(target_a, false)
	squad_b.order_move(target_b, false)

	var paced_caps_ok: bool = true
	var paced_current_ok: bool = true
	for unit: Unit in squad_a.get_alive_members():
		paced_caps_ok = paced_caps_ok and is_equal_approx(unit.speed_cap, 1.2)
		paced_current_ok = paced_current_ok and is_equal_approx(unit.get_current_move_speed(), 1.2)
	_check(
		paced_caps_ok,
		"SquadPaceTest: приказ ставит всем живым speed_cap = минимальной скорости (1.2)"
	)
	_check(
		paced_current_ok,
		"SquadPaceTest: get_current_move_speed = 1.2 у всех (подавление не меняет темп)"
	)
	# Контроль «как без pace»: снимаем ограничение вручную у второго отряда.
	for unit: Unit in squad_b.get_alive_members():
		unit.speed_cap = INF
	var unpaced_ok: bool = true
	for unit: Unit in squad_b.get_alive_members():
		unpaced_ok = unpaced_ok and is_equal_approx(unit.speed_cap, INF)
	_check(unpaced_ok, "SquadPaceTest: контрольный отряд без pace идёт с разными скоростями")

	GameState.set_time_scale(4.0)
	var units_a: Array[Unit] = squad_a.get_alive_members()
	var units_b: Array[Unit] = squad_b.get_alive_members()
	var arrival_a: Array[int] = []
	arrival_a.resize(units_a.size())
	arrival_a.fill(-1)
	var arrival_b: Array[int] = []
	arrival_b.resize(units_b.size())
	arrival_b.fill(-1)
	var frames: int = 0
	while frames < 600:
		await get_tree().physics_frame
		frames += 1
		var all_done: bool = true
		for index: int in units_a.size():
			if arrival_a[index] < 0 and units_a[index].get_orders().is_empty():
				arrival_a[index] = frames
			if arrival_a[index] < 0:
				all_done = false
		for index: int in units_b.size():
			if arrival_b[index] < 0 and units_b[index].get_orders().is_empty():
				arrival_b[index] = frames
			if arrival_b[index] < 0:
				all_done = false
		if all_done:
			break
	GameState.set_time_scale(1.0)
	var spread_a: int = _arrival_spread(arrival_a)
	var spread_b: int = _arrival_spread(arrival_b)
	_check(
		spread_a >= 0 and spread_b >= 0,
		"SquadPaceTest: оба отряда дошли до слотов (кадров: %d)" % frames
	)
	_check(
		spread_a >= 0 and spread_b > spread_a,
		"SquadPaceTest: с pace разброс прибытия меньше, чем без него (%d против %d кадров)"
		% [spread_a, spread_b]
	)
	var reset_ok: bool = _all_speed_caps_inf(squad_a)
	_check(reset_ok, "SquadPaceTest: после прибытия speed_cap снова INF")
	# Даём сторожу отряда тик 0.5 с (с запасом на реальные process-кадры headless)
	# и проверяем, что очередь отряда очищена.
	for _i: int in 120:
		await get_tree().physics_frame
		if squad_a.get_orders().is_empty() and squad_b.get_orders().is_empty():
			break
	_check(
		squad_a.get_orders().is_empty() and squad_b.get_orders().is_empty(),
		"SquadPaceTest: после прибытия очередь отряда очищена сторожем"
	)


func _arrival_spread(arrival: Array[int]) -> int:
	var earliest: int = 2147483647
	var latest: int = -1
	for frame: int in arrival:
		if frame < 0:
			return -1
		earliest = mini(earliest, frame)
		latest = maxi(latest, frame)
	return latest - earliest


# --- SquadStuckTest ----------------------------------------------------------


func _check_stuck() -> void:
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	var root: Node3D = Node3D.new()
	root.name = "S3StuckWorld"
	add_child(root)
	_roots.append(root)
	var center: Vector3 = Vector3(STUCK_OFFSET_X, 0.0, 0.0)
	_add_ground(root, center)
	# Бруствер поперёк всего фронта: слоты за ним, пути упираются в стену.
	_add_blocker(root, "StuckWall", center + Vector3(0.0, 1.0, -1.5), Vector3(60.0, 2.0, 1.0))
	var profile: SquadProfile = load(RIFLE_PROFILE_PATH) as SquadProfile
	var squad: Squad = _spawn_squad(root, profile, center + Vector3(0.0, 0.0, 1.5), "StuckSquad")
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(squad.get_alive_members().size() == 5, "SquadStuckTest: отряд из 5 бойцов готов")

	GameState.set_time_scale(2.0)
	var feedback_before: int = _feedback.size()
	squad.order_move(center + Vector3(0.0, 0.0, -6.0), false)
	_check(not squad.orders.is_empty(), "SquadStuckTest: отряд получил приказ за бруствер")
	# 18 физ. кадров при time_scale=2 — это 0.6 с симуляции: сторож ещё ДОЛЖЕН молчать.
	for _i: int in 18:
		await get_tree().physics_frame
	_check(
		squad.orders.size() == 1 and _feedback.size() == feedback_before,
		"SquadStuckTest: раньше 1.5 с без прогресса приказ не отменяется"
	)
	var waited: int = 0
	while waited < 240 and _feedback.size() == feedback_before:
		await get_tree().physics_frame
		waited += 1
	GameState.set_time_scale(1.0)
	_check(
		_feedback.size() == feedback_before + 1,
		"SquadStuckTest: застрявший отряд получил command_feedback (через %d физ. кадров)" % waited
	)
	if _feedback.size() > feedback_before:
		_check(
			_feedback[_feedback.size() - 1] == Squad.STUCK_FEEDBACK,
			"SquadStuckTest: текст «%s»" % Squad.STUCK_FEEDBACK
		)
	else:
		_check(false, "SquadStuckTest: текста command_feedback нет")
	_check(squad.get_orders().is_empty(), "SquadStuckTest: очередь отряда очищена")
	_check(_all_units_idle(squad), "SquadStuckTest: у всех бойцов приказы очищены")
	_check(
		_all_zero(squad.get_slot_positions()),
		"SquadStuckTest: слоты отряда сброшены в Vector3.ZERO"
	)
	_check(_all_speed_caps_inf(squad), "SquadStuckTest: speed_cap бойцов снова INF")
	_check(squad.get_display_route().size() <= 1, "SquadStuckTest: линия маршрута снята")

	# После отмены новый приказ на своей стороне стены выполняется до конца:
	# все дошли до слотов → тихое завершение без command_feedback.
	var before_completion: int = _feedback.size()
	GameState.set_time_scale(2.0)
	squad.order_move(center + Vector3(0.0, 0.0, 4.0), false)
	_check(
		not squad.is_column_formation(),
		"SquadStuckTest: после отмены новый приказ на открытом месте снова сетка"
	)
	var completion_frames: int = 0
	while (
		completion_frames < 360
		and not (squad.get_orders().is_empty() and _all_units_idle(squad))
	):
		await get_tree().physics_frame
		completion_frames += 1
	GameState.set_time_scale(1.0)
	_check(
		squad.get_orders().is_empty() and _all_units_idle(squad),
		"SquadStuckTest: новый приказ после отмены выполнен (%d физ. кадров)" % completion_frames
	)
	_check(
		_feedback.size() == before_completion,
		"SquadStuckTest: успешное прибытие к слотам не шлёт command_feedback"
	)


# --- Вспомогательное ---------------------------------------------------------


func _flat_distance(from_point: Vector3, to_point: Vector3) -> float:
	return Vector2(from_point.x - to_point.x, from_point.z - to_point.z).length()


func _cleanup_roots() -> void:
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	for root: Node in _roots:
		if is_instance_valid(root) and not root.is_queued_for_deletion():
			root.queue_free()
	_roots.clear()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("S3 tests: %d checks, %d failed" % [_checks, _failures])
