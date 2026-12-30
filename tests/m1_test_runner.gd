extends Node
## Headless-проверки M1, шаг 1 — камера. Запуск:
## godot --headless --path . res://tests/m1_test_runner.tscn

const CAMERA_SCRIPT_PATH: String = "res://addons/rts_camera_3d/rts_camera.gd"
const UNIT_SCRIPT_PATH: String = "res://entities/unit.gd"
const SELECTION_SCRIPT_PATH: String = "res://systems/selection_controller.gd"
const SELECTION_BOX_SCRIPT_PATH: String = "res://ui/selection_box.gd"
const ARENA_SCENE_PATH: String = "res://scenes/arenas/TestArena.tscn"
const UNITS_GROUP: StringName = &"units"
const TIME_SCALE_ACTIONS: Array[StringName] = [
	&"time_scale_1",
	&"time_scale_2",
	&"time_scale_3",
]
const MOVE_ACTIONS: Array[StringName] = [
	&"move_forward",
	&"move_backward",
	&"move_left",
	&"move_right",
]
const ROTATE_ACTIONS: Array[StringName] = [
	&"rotate_left",
	&"rotate_right",
]

var _checks: int = 0
var _failures: int = 0
var _rts_camera: RTSCamera = null
var _controller: Node
var _units: Array[Node3D] = []
var _test_camera: Camera3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_check_input_actions()
	await _create_rts_camera()
	_check_camera_contract()
	_check_camera_rotation_actions()
	_check_camera_orbit_binding()
	_check_camera_wheel_zoom()
	await _check_move_on_pause()
	if _rts_camera != null:
		_rts_camera.queue_free()
	await get_tree().process_frame
	await _create_selection_scene()
	await _check_selection()
	_cleanup_selection()
	await get_tree().process_frame
	await _check_arena_scene()
	await _check_orders()
	await _check_route_around_obstacle()
	await _check_formation()
	await _check_time_scale()
	await _check_obstacle_collision()


func _check_input_actions() -> void:
	for action: StringName in MOVE_ACTIONS:
		_check(InputMap.has_action(action), "В input map есть действие %s" % action)
	for action: StringName in ROTATE_ACTIONS:
		_check(InputMap.has_action(action), "В input map есть действие %s" % action)
	_check(InputMap.has_action(&"sprint"), "В input map есть действие sprint")
	_check(InputMap.has_action(&"select"), "В input map есть действие select")
	_check(
		not InputMap.has_action(&"camera_forward") and not InputMap.has_action(&"camera_zoom_in"),
		"Старые действия CameraRig убраны из input map"
	)


func _create_rts_camera() -> void:
	var script: GDScript = load(CAMERA_SCRIPT_PATH) as GDScript
	_check(script != null, "Скрипт RTSCamera загружается")
	if script == null:
		return

	_rts_camera = script.new() as RTSCamera
	_check(_rts_camera != null, "RTSCamera создаётся из скрипта аддона")
	if _rts_camera == null:
		return

	_rts_camera.position = Vector3(0.0, 20.0, 20.0)
	_rts_camera.pan_on_screen_edge = false
	add_child(_rts_camera)
	await get_tree().process_frame


func _check_camera_contract() -> void:
	if _rts_camera == null:
		_check(false, "RTSCamera доступна")
		return

	_check(_rts_camera.process_mode == Node.PROCESS_MODE_ALWAYS, "RTSCamera работает в режиме Always")
	_check(_rts_camera.current, "RTSCamera становится активной камерой")
	_check(_rts_camera.position.y > 0.0, "Камера стоит выше земли")
	_check(_rts_camera.rotation.x < 0.0, "Камера смотрит вниз")


func _check_camera_rotation_actions() -> void:
	if _rts_camera == null:
		_check(false, "RTSCamera доступна")
		return

	_rts_camera.rotation_degrees = Vector3.ZERO
	Input.action_press(&"rotate_left")
	_rts_camera.call("_handle_rotation", 0.5)
	Input.action_release(&"rotate_left")
	_check(_rts_camera.rotation.y > 0.01, "rotate_left вращает камеру")

	_rts_camera.rotation_degrees = Vector3.ZERO
	Input.action_press(&"rotate_right")
	_rts_camera.call("_handle_rotation", 0.5)
	Input.action_release(&"rotate_right")
	_check(_rts_camera.rotation.y < -0.01, "rotate_right вращает камеру")
	_rts_camera.rotation_degrees = Vector3(_rts_camera.default_rotation_x, 0.0, 0.0)


func _check_camera_orbit_binding() -> void:
	if _rts_camera == null:
		_check(false, "RTSCamera доступна")
		return

	_rts_camera.rotation_degrees = Vector3(_rts_camera.default_rotation_x, 0.0, 0.0)
	var start_yaw: float = _rts_camera.rotation.y
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.relative = Vector2(24.0, 0.0)

	var plain_right: InputEventMouseButton = InputEventMouseButton.new()
	plain_right.button_index = MOUSE_BUTTON_RIGHT
	plain_right.pressed = true
	plain_right.alt_pressed = false
	_rts_camera.call("_unhandled_input", plain_right)
	_rts_camera.call("_unhandled_input", motion)
	_check(
		is_equal_approx(_rts_camera.rotation.y, start_yaw),
		"ПКМ без Alt не вращает камеру (это приказ движения)"
	)

	var alt_right: InputEventMouseButton = InputEventMouseButton.new()
	alt_right.button_index = MOUSE_BUTTON_RIGHT
	alt_right.pressed = true
	alt_right.alt_pressed = true
	_rts_camera.call("_unhandled_input", alt_right)
	var yaw_before_orbit: float = _rts_camera.rotation.y
	_rts_camera.call("_unhandled_input", motion)
	_check(not is_equal_approx(_rts_camera.rotation.y, yaw_before_orbit), "Alt+ПКМ вращает камеру")

	var release: InputEventMouseButton = InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_RIGHT
	release.pressed = false
	_rts_camera.call("_unhandled_input", release)
	var yaw_after_release: float = _rts_camera.rotation.y
	_rts_camera.call("_unhandled_input", motion)
	_check(
		is_equal_approx(_rts_camera.rotation.y, yaw_after_release),
		"Отпускание ПКМ останавливает орбиту"
	)
	_rts_camera.rotation_degrees = Vector3(_rts_camera.default_rotation_x, 0.0, 0.0)


func _check_camera_wheel_zoom() -> void:
	if _rts_camera == null:
		_check(false, "RTSCamera доступна")
		return

	_rts_camera.zoom_to_mouse = false
	_rts_camera.zoom_smoothness = 10.0
	_rts_camera.max_zoom_backward = 30.0
	_rts_camera.position = Vector3(0.0, 20.0, 20.0)
	_rts_camera.rotation_degrees = Vector3(_rts_camera.default_rotation_x, 0.0, 0.0)

	_rts_camera.call("_unhandled_input", _wheel_event(MOUSE_BUTTON_WHEEL_UP))
	_rts_camera.call("_process", 0.1)
	var after_up: float = _rts_camera.position.y
	_check(after_up < 20.0, "Колесо вверх приближает камеру")
	_rts_camera.call("_process", 0.1)

	_rts_camera.call("_unhandled_input", _wheel_event(MOUSE_BUTTON_WHEEL_DOWN))
	_rts_camera.call("_process", 0.1)
	_check(_rts_camera.position.y > after_up, "Колесо вниз отдаляет камеру")
	_rts_camera.call("_process", 0.1)

	for _i: int in 40:
		_rts_camera.call("_unhandled_input", _wheel_event(MOUSE_BUTTON_WHEEL_DOWN))
		_rts_camera.call("_process", 0.1)
	_check(
		_rts_camera.position.y <= _rts_camera.max_zoom_backward + 0.01,
		"Зум упирается в max_zoom_backward"
	)
	_rts_camera.zoom_to_mouse = true


func _wheel_event(button: MouseButton) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	return event


func _check_move_on_pause() -> void:
	if _rts_camera == null:
		_check(false, "RTSCamera доступна")
		return

	GameState.set_paused(true)
	var start: Vector3 = _rts_camera.global_position
	Input.action_press(&"move_forward")
	_rts_camera.call("_update_movement_direction")
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var moved: bool = _rts_camera.global_position.z < start.z

	Input.action_release(&"move_forward")
	_rts_camera.call("_update_movement_direction")
	await get_tree().process_frame

	_check(moved, "На паузе камера двигается по move_forward")
	_check(GameState.is_paused, "Проверка паузы не сняла паузу")

	GameState.set_paused(false)
	_rts_camera.global_position = Vector3.ZERO


func _create_selection_scene() -> void:
	_test_camera = Camera3D.new()
	_test_camera.position = Vector3(0.0, 10.0, 10.0)
	add_child(_test_camera)
	_test_camera.look_at(Vector3.ZERO)
	_test_camera.current = true

	var unit_script: GDScript = load(UNIT_SCRIPT_PATH) as GDScript
	_check(unit_script != null, "Скрипт юнита загружается")
	if unit_script == null:
		return

	var placements: Array[Dictionary] = [
		{"position": Vector3(-3.0, 0.0, 0.0), "team": 0},
		{"position": Vector3(0.0, 0.0, 0.0), "team": 0},
		{"position": Vector3(3.0, 0.0, 0.0), "team": 1},
	]
	for placement: Dictionary in placements:
		var unit: Node3D = unit_script.new() as Node3D
		unit.set("team", placement["team"])
		unit.position = placement["position"]
		add_child(unit)
		_units.append(unit)

	var box_script: GDScript = load(SELECTION_BOX_SCRIPT_PATH) as GDScript
	var box: Control = box_script.new() as Control
	box.name = "SelectionBox"
	box.size = get_viewport().get_visible_rect().size
	add_child(box)

	var controller_script: GDScript = load(SELECTION_SCRIPT_PATH) as GDScript
	_controller = controller_script.new()
	add_child(_controller)

	await get_tree().physics_frame
	await get_tree().process_frame


func _check_selection() -> void:
	if _units.size() < 3 or _controller == null:
		_check(false, "Сцена выделения собрана")
		return

	var player_body: CollisionObject3D = _units[0] as CollisionObject3D
	var enemy_body: CollisionObject3D = _units[2] as CollisionObject3D
	_check((player_body.collision_layer & (1 << 1)) != 0, "Свой юнит на слое units_player")
	_check((player_body.collision_layer & (1 << 5)) != 0, "Свой юнит на слое selectable")
	_check((enemy_body.collision_layer & (1 << 2)) != 0, "Чужой юнит на слое units_enemy")

	_units[0].call("set_selected", true)
	var ring: Node3D = _units[0].get_node_or_null(^"SelectionRing") as Node3D
	_check(ring != null and ring.visible, "Выделение показывает кольцо")
	_units[0].call("set_selected", false)
	_check(ring != null and not ring.visible, "Снятие выделения скрывает кольцо")

	var observed: Array[Array] = []
	var record: Callable = func(units: Array[Unit]) -> void: observed.append(units)
	EventBus.selection_changed.connect(record)

	var screen_second: Vector2 = _test_camera.unproject_position(_units[1].global_position)
	_controller.call("select_at", screen_second)
	var selected: Array[Unit] = _controller.call("get_selected")
	_check(
		selected.size() == 1 and selected[0] == _units[1],
		"Клик по своему юниту выделяет его"
	)
	_check(observed.size() == 1 and observed[0].size() == 1, "Выделение публикует selection_changed")

	_controller.call("select_at", Vector2(4.0, 4.0))
	_check((_controller.call("get_selected") as Array).is_empty(), "Клик по пустому месту снимает выделение")

	var screen_first: Vector2 = _test_camera.unproject_position(_units[0].global_position)
	_controller.call("select_at", screen_first)
	_controller.call("select_at", screen_second, true)
	_check((_controller.call("get_selected") as Array).size() == 2, "Shift+клик добавляет второго юнита")

	_controller.call("clear_selection")
	var rect_two: Rect2 = Rect2(screen_first, screen_second - screen_first).abs().grow(8.0)
	_controller.call("select_in_rect", rect_two)
	_check((_controller.call("get_selected") as Array).size() == 2, "Рамка берёт двух своих юнитов")

	_controller.call("clear_selection")
	var screen_enemy: Vector2 = _test_camera.unproject_position(_units[2].global_position)
	var rect_all: Rect2 = Rect2(screen_first, screen_enemy - screen_first).abs().grow(12.0)
	_controller.call("select_in_rect", rect_all)
	_check((_controller.call("get_selected") as Array).size() == 2, "Рамка не берёт чужого юнита")

	EventBus.selection_changed.disconnect(record)

	await _check_selection_on_pause(screen_second)


func _check_selection_on_pause(screen_position: Vector2) -> void:
	_check(
		_controller.process_mode == Node.PROCESS_MODE_ALWAYS,
		"Контроллер выделения работает в режиме Always"
	)
	_controller.call("clear_selection")
	GameState.set_paused(true)

	# В headless растяжение окна искажает координаты мыши, поэтому событие
	# передаётся обработчику напрямую; в реальном окне работает обычный путь ввода.
	var press: InputEventMouseButton = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = screen_position
	_controller.call("_unhandled_input", press)

	var release: InputEventMouseButton = InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = screen_position
	_controller.call("_unhandled_input", release)

	await get_tree().process_frame
	var count: int = (_controller.call("get_selected") as Array).size()
	GameState.set_paused(false)
	_check(count == 1, "На паузе клик выделяет юнита")


func _cleanup_selection() -> void:
	for unit: Node3D in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	if _controller != null and is_instance_valid(_controller):
		_controller.queue_free()


func _check_arena_scene() -> void:
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	_check(packed != null, "Сцена арены загружается")
	if packed == null:
		return

	var arena: Node = packed.instantiate()
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame

	var units: Array[Node] = get_tree().get_nodes_in_group(UNITS_GROUP)
	_check(units.size() == 3, "На арене три юнита")

	var players: int = 0
	var enemies: int = 0
	for node: Node in units:
		if bool(node.call("is_player")):
			players += 1
		else:
			enemies += 1
	_check(players == 2 and enemies == 1, "На арене два своих юнита и один чужой")

	var ground_body: StaticBody3D = arena.get_node_or_null(^"Ground") as StaticBody3D
	_check(
		ground_body != null and ground_body.collision_layer == 1,
		"У земли есть коллизия на слое terrain"
	)

	var obstacle: StaticBody3D = arena.get_node_or_null(^"ObstacleA") as StaticBody3D
	_check(
		obstacle != null and obstacle.collision_layer == 8,
		"Препятствие на слое cover_hard"
	)
	_check(
		obstacle != null and obstacle.get_node_or_null(^"MeshInstance3D") != null,
		"У препятствия есть видимый куб"
	)

	var controller: Node = arena.get_node_or_null(^"SelectionController")
	_check(controller != null, "В арене есть SelectionController")

	var box: Control = arena.get_node_or_null(^"HUD/SelectionBox") as Control
	_check(box != null, "В HUD есть рамка выделения")
	_check(
		box != null and box.anchor_right == 1.0 and box.anchor_bottom == 1.0,
		"Рамка растянута на весь экран"
	)

	arena.queue_free()
	await get_tree().process_frame


func _check_orders() -> void:
	_check(InputMap.has_action(&"order_move"), "В input map есть действие order_move")

	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	if packed == null:
		_check(false, "Сцена арены загружается для приказов")
		return

	var arena: Node = packed.instantiate()
	add_child(arena)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	var unit: Node3D = arena.get_node_or_null(^"UnitPlayer1") as Node3D
	var selection: Node = arena.get_node_or_null(^"SelectionController")
	var route_view: MeshInstance3D = arena.get_node_or_null(^"RouteView") as MeshInstance3D
	_check(unit != null and selection != null and route_view != null, "Арена готова к приказам")
	if unit == null or selection == null or route_view == null:
		arena.queue_free()
		return

	var map: RID = get_viewport().find_world_3d().navigation_map
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
		map, Vector3(-3, 0, 2), Vector3(6, 0, 6), true
	)
	# Навмеш печётся после process_frame, а карта синхронизируется на физическом кадре.
	# Ждём готовности карты (до 30 физических кадров), чтобы проверка не зависела от тайминга.
	for _attempt: int in 30:
		if path.size() >= 2:
			break
		await get_tree().physics_frame
		path = NavigationServer3D.map_get_path(map, Vector3(-3, 0, 2), Vector3(6, 0, 6), true)
	_check(path.size() >= 2, "Навигационная сетка арены испечена")

	unit.call("clear_orders")
	_check((unit.call("get_orders") as Array).is_empty(), "Очередь приказов пуста в начале")

	selection.call("select_units", [unit])
	unit.call("order_move", Vector3(6, 0, 6))
	_check((unit.call("get_orders") as Array).size() == 1, "Приказ ставит одну точку")

	unit.call("order_move", Vector3(-6, 0, 6), true)
	_check((unit.call("get_orders") as Array).size() == 2, "Shift-приказ добавляет точку в очередь")

	var immediate: ImmediateMesh = route_view.mesh as ImmediateMesh
	_check(
		immediate != null and immediate.get_surface_count() > 0,
		"Маршрут выделенного юнита нарисован"
	)

	var material: StandardMaterial3D = route_view.get("_material") as StandardMaterial3D
	_check(
		material != null and not material.no_depth_test,
		"Линия маршрута не рисуется поверх моделей"
	)

	GameState.set_paused(true)
	unit.global_position = Vector3(-3, 0, 2)
	await get_tree().process_frame
	await get_tree().process_frame
	var route_points: Array = route_view.call("get_last_points")
	_check(
		route_points.size() > 0 and _flat_distance(route_points[0], Vector3(-3, 0, 2)) < 0.2,
		"Маршрут начинается от текущей позиции юнита"
	)

	unit.global_position = Vector3(1, 0, 1)
	await get_tree().process_frame
	await get_tree().process_frame
	route_points = route_view.call("get_last_points")
	_check(
		route_points.size() > 0 and _flat_distance(route_points[0], Vector3(1, 0, 1)) < 0.2,
		"Пройденная часть маршрута убирается"
	)

	GameState.set_paused(true)
	var paused_start: Vector3 = unit.global_position
	for _i: int in 10:
		await get_tree().physics_frame
	var paused_moved: float = unit.global_position.distance_to(paused_start)
	unit.call("order_move", Vector3(0, 0, -6), true)
	_check((unit.call("get_orders") as Array).size() == 3, "На паузе приказ встаёт в очередь")
	_check(paused_moved < 0.01, "На паузе юнит стоит на месте")

	var move_start: Vector3 = unit.global_position
	GameState.set_paused(false)
	for _i: int in 60:
		await get_tree().physics_frame
	var moved: float = unit.global_position.distance_to(move_start)
	_check(moved > 0.5, "После снятия паузы юнит пошёл по маршруту")

	unit.call("clear_orders")
	arena.queue_free()
	await get_tree().process_frame


func _flat_distance(from_point: Vector3, to_point: Vector3) -> float:
	return Vector2(from_point.x - to_point.x, from_point.z - to_point.z).length()


func _wait_for_navmesh() -> void:
	var map: RID = get_viewport().find_world_3d().navigation_map
	for _attempt: int in 40:
		var path: PackedVector3Array = NavigationServer3D.map_get_path(
			map, Vector3(-3, 0, 2), Vector3(6, 0, 6), true
		)
		if path.size() >= 2:
			return
		await get_tree().physics_frame


func _flat_point_box_distance(point: Vector3, box: AABB) -> float:
	var offset_x: float = maxf(
		maxf(box.position.x - point.x, 0.0), point.x - (box.position.x + box.size.x)
	)
	var offset_z: float = maxf(
		maxf(box.position.z - point.z, 0.0), point.z - (box.position.z + box.size.z)
	)
	return Vector2(offset_x, offset_z).length()


func _segment_box_distance(from_point: Vector3, to_point: Vector3, box: AABB) -> float:
	var best: float = INF
	for step: int in 21:
		var t: float = float(step) / 20.0
		best = minf(best, _flat_point_box_distance(from_point.lerp(to_point, t), box))
	return best


## BL-001: линия маршрута повторяет реальный путь и обходит препятствие с запасом.
func _check_route_around_obstacle() -> void:
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	if packed == null:
		_check(false, "Сцена арены загружается для проверки маршрута")
		return
	var arena: Node = packed.instantiate()
	add_child(arena)
	await _wait_for_navmesh()

	var unit: Unit = arena.get_node_or_null(^"UnitPlayer1") as Unit
	_check(unit != null, "Юнит арены доступен для проверки маршрута")
	if unit == null:
		arena.queue_free()
		await get_tree().process_frame
		return

	# ObstacleA: куб 2 x 1.5 x 2 в точке (-6, 0, -4), то есть x [-7, -5], z [-5, -3].
	var box: AABB = AABB(Vector3(-7.0, 0.0, -5.0), Vector3(2.0, 1.5, 2.0))
	unit.clear_orders()
	unit.global_position = Vector3(-3.0, 0.0, 2.0)
	unit.order_move(Vector3(-6.0, 0.0, -8.0))

	var points: Array[Vector3] = unit.get_display_path()
	_check(points.size() >= 3, "Маршрут вокруг препятствия не прямая (%d точек)" % points.size())
	var closest: float = INF
	var max_turn: float = 0.0
	for index: int in range(points.size() - 1):
		var segment_closest: float = _segment_box_distance(
			points[index], points[index + 1], box
		)
		closest = minf(closest, segment_closest)
	for index: int in range(1, points.size() - 1):
		var incoming: Vector3 = points[index] - points[index - 1]
		var outgoing: Vector3 = points[index + 1] - points[index]
		incoming.y = 0.0
		outgoing.y = 0.0
		if incoming.length() < 0.01 or outgoing.length() < 0.01:
			continue
		var turn: float = rad_to_deg(incoming.angle_to(outgoing))
		max_turn = maxf(max_turn, turn)
	_check(closest >= 1.2, "Линия обходит куб с запасом (%0.2f м)" % closest)
	_check(
		points.size() <= 14 and max_turn <= 60.0,
		"Линия маршрута без зигзагов (%d точек, макс. излом %0.1f°)" % [
			points.size(), max_turn
		]
	)
	_check(
		_flat_distance(points[0], Vector3(-3.0, 0.0, 2.0)) < 0.2,
		"Маршрут начинается от юнита"
	)
	_check(
		_flat_distance(points[points.size() - 1], Vector3(-6.0, 0.0, -8.0)) < 0.6,
		"Маршрут заканчивается у точки приказа"
	)

	GameState.set_time_scale(2.0)
	for _index: int in 240:
		await get_tree().physics_frame
	GameState.set_time_scale(1.0)

	var arrival: float = _flat_distance(unit.global_position, Vector3(-6.0, 0.0, -8.0))
	_check(arrival <= 1.0, "Юнит обошёл куб и дошёл до точки (%0.2f м)" % arrival)
	var inside: bool = (
		unit.global_position.x > box.position.x - 0.3
		and unit.global_position.x < box.position.x + box.size.x + 0.3
		and unit.global_position.z > box.position.z - 0.3
		and unit.global_position.z < box.position.z + box.size.z + 0.3
	)
	_check(not inside, "Юнит не прошёл сквозь препятствие")
	_check(unit.get_orders().is_empty(), "Приказ снимается после прибытия")

	arena.queue_free()
	await get_tree().process_frame


## BL-002: отряд получает отдельные слоты и не сходится в одну точку.
func _check_formation() -> void:
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	var unit_scene: PackedScene = load("res://scenes/entities/Unit.tscn") as PackedScene
	if packed == null or unit_scene == null:
		_check(false, "Сцена арены загружается для проверки построения")
		return
	var arena: Node = packed.instantiate()
	add_child(arena)
	await _wait_for_navmesh()

	var units: Array[Unit] = []
	for node_name: StringName in [&"UnitPlayer1", &"UnitPlayer2"]:
		var existing: Unit = arena.get_node_or_null(NodePath(String(node_name))) as Unit
		if existing != null:
			units.append(existing)
	for index: int in 2:
		var extra: Unit = unit_scene.instantiate() as Unit
		extra.team = Unit.Team.PLAYER
		extra.position = Vector3(2.0 + float(index) * 2.0, 0.0, 3.0)
		arena.add_child(extra)
		units.append(extra)
	await get_tree().physics_frame

	var selection: Node = arena.get_node_or_null(^"SelectionController")
	var orders: Node = arena.get_node_or_null(^"OrderController")
	_check(
		selection != null and orders != null and units.size() == 4,
		"Отряд из четырёх юнитов готов к построению"
	)
	if selection == null or orders == null or units.size() != 4:
		arena.queue_free()
		await get_tree().process_frame
		return

	var target: Vector3 = Vector3(0.0, 0.0, -6.0)
	var enemy: Unit = arena.get_node_or_null(^"UnitEnemy1") as Unit
	if enemy != null:
		selection.call("select_units", [enemy])
		var picked: Array = selection.call("get_selected")
		_check(picked.is_empty(), "Вражеский юнит не выделяется")
	selection.call("select_units", units)
	orders.call("issue_order", target, false)

	var slots: Array[Vector3] = []
	var one_order_each: bool = true
	for unit: Unit in units:
		var current_orders: Array[Vector3] = unit.get_orders()
		if current_orders.size() != 1:
			one_order_each = false
			continue
		slots.append(current_orders[0])
	_check(one_order_each, "Каждый юнит отряда получил ровно один приказ")
	if not one_order_each:
		arena.queue_free()
		await get_tree().process_frame
		return

	var min_gap: float = INF
	var max_offset: float = 0.0
	for first: int in slots.size():
		max_offset = maxf(max_offset, _flat_distance(slots[first], target))
		for second: int in range(first + 1, slots.size()):
			min_gap = minf(min_gap, _flat_distance(slots[first], slots[second]))
	_check(min_gap >= 1.2, "Точки отряда разнесены (минимум %0.2f м)" % min_gap)
	_check(max_offset <= 6.0, "Слоты остаются рядом с точкой приказа (%0.2f м)" % max_offset)

	GameState.set_time_scale(2.0)
	for _index: int in 240:
		await get_tree().physics_frame
	GameState.set_time_scale(1.0)

	var closest_pair: float = INF
	for first: int in units.size():
		for second: int in range(first + 1, units.size()):
			closest_pair = minf(
				closest_pair,
				_flat_distance(units[first].global_position, units[second].global_position)
			)
	_check(
		closest_pair >= 0.7,
		"Юниты не столпились в одной точке (минимум %0.2f м)" % closest_pair
	)

	arena.queue_free()
	await get_tree().process_frame


func _check_obstacle_collision() -> void:
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	if packed == null:
		_check(false, "Сцена арены загружается для проверки коллизий")
		return

	var arena: Node = packed.instantiate()
	add_child(arena)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	var unit: Node3D = arena.get_node_or_null(^"UnitPlayer1") as Node3D
	_check(unit != null, "Юнит арены доступен для проверки коллизий")
	if unit == null:
		arena.queue_free()
		return

	var body: CollisionObject3D = unit as CollisionObject3D
	_check((body.collision_mask & (1 << 0)) != 0, "Юнит сталкивается с землёй")
	_check((body.collision_mask & (1 << 3)) != 0, "Юнит сталкивается с препятствиями")
	_check(
		(body.collision_mask & (1 << 1)) != 0 and (body.collision_mask & (1 << 2)) != 0,
		"Юнит сталкивается с другими юнитами"
	)
	_check((body.collision_mask & (1 << 5)) == 0, "Дым не блокирует движение")

	GameState.set_time_scale(3.0)
	unit.call("clear_orders")
	unit.global_position = Vector3(-6, 0, -1.5)
	unit.call("order_move", Vector3(-6, 0, -5))
	for _i: int in 90:
		await get_tree().physics_frame

	var inside_x: bool = absf(unit.global_position.x + 6.0) < 0.9
	var inside_z: bool = absf(unit.global_position.z + 4.0) < 0.9
	_check(
		not (inside_x and inside_z),
		"Юнит не заходит внутрь препятствия (позиция %0.2f, %0.2f)" % [
			unit.global_position.x, unit.global_position.z
		]
	)

	GameState.set_time_scale(1.0)
	unit.call("clear_orders")
	arena.queue_free()
	await get_tree().process_frame


func _check_time_scale() -> void:
	for action: StringName in TIME_SCALE_ACTIONS:
		_check(InputMap.has_action(action), "В input map есть действие %s" % action)

	var observed: Array[float] = []
	var record: Callable = func(scale: float) -> void: observed.append(scale)
	EventBus.time_scale_changed.connect(record)

	GameState.set_time_scale(1.0)
	GameState.set_time_scale(2.0)
	_check(is_equal_approx(Engine.time_scale, 2.0), "×2 меняет масштаб времени движка")
	GameState.set_time_scale(3.0)
	_check(is_equal_approx(Engine.time_scale, 3.0), "×3 меняет масштаб времени движка")
	_check(observed.size() == 2, "Смена скорости публикует time_scale_changed")
	GameState.set_time_scale(0.0)
	_check(is_equal_approx(Engine.time_scale, 1.0), "Недопустимая скорость приводится к ×1")
	EventBus.time_scale_changed.disconnect(record)

	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	if packed == null:
		_check(false, "Сцена арены загружается для проверки скорости")
		return

	var arena: Node = packed.instantiate()
	add_child(arena)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame

	var unit: Node3D = arena.get_node_or_null(^"UnitPlayer1") as Node3D
	if unit == null:
		_check(false, "Юнит арены доступен для проверки скорости")
		arena.queue_free()
		return

	GameState.set_time_scale(3.0)
	unit.call("clear_orders")
	unit.global_position = Vector3(-3, 0, 2)
	unit.call("order_move", Vector3(6, 0, 6))
	GameState.set_paused(true)
	var paused_start: Vector3 = unit.global_position
	for _i: int in 10:
		await get_tree().physics_frame
	_check(
		unit.global_position.distance_to(paused_start) < 0.01,
		"На паузе ×3 юнит стоит на месте"
	)
	GameState.set_paused(false)

	GameState.set_time_scale(1.0)
	unit.global_position = Vector3(-3, 0, 2)
	unit.call("order_move", Vector3(6, 0, 6))
	var slow_start: Vector3 = unit.global_position
	for _i: int in 20:
		await get_tree().physics_frame
	var slow_distance: float = unit.global_position.distance_to(slow_start)

	GameState.set_time_scale(3.0)
	unit.global_position = Vector3(-3, 0, 2)
	unit.call("order_move", Vector3(6, 0, 6))
	var fast_start: Vector3 = unit.global_position
	for _i: int in 20:
		await get_tree().physics_frame
	var fast_distance: float = unit.global_position.distance_to(fast_start)

	_check(
		fast_distance > slow_distance * 1.5,
		"На ×3 юнит проходит больше, чем на ×1 (%0.2f против %0.2f)" % [fast_distance, slow_distance]
	)

	GameState.set_time_scale(1.0)
	unit.call("clear_orders")
	arena.queue_free()
	await get_tree().process_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M1 tests: %d checks, %d failed" % [_checks, _failures])
