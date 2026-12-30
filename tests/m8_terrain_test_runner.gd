extends Node
## Headless-проверки M8.5: TerrainArena на карте demo_map — здания как укрытие
## (слой 4 + CoverSource), рельеф как коллизия, навмеш по сетке высот, юниты на земле.

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	if _arena != null and is_instance_valid(_arena):
		_arena.queue_free()
	CoverIndex.clear()
	TerrainProbe.clear()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	print("TerrainArenaTest")
	var packed: PackedScene = load("res://scenes/arenas/TerrainArena.tscn") as PackedScene
	_check(packed != null, "TerrainArena.tscn загружается")
	if packed == null:
		return
	# AGENTS.md: расставленные юниты и объекты должны лежать в .tscn (видны во вьюпорте),
	# а не создаваться кодом в _ready. Проверяем сам файл сцены, не инстанс.
	var state: SceneState = packed.get_state()
	var raw_names: Array[String] = []
	var raw_units: int = 0
	var raw_squads: int = 0
	for index: int in state.get_node_count():
		var node_name: String = String(state.get_node_name(index))
		raw_names.append(node_name)
		# Юниты — инстансы Unit.tscn (get_node_type у инстанса может быть пуст);
		# Map — тоже инстанс, его не считаем.
		if state.get_node_instance(index) != null and node_name != "Map":
			raw_units += 1
		if node_name.ends_with("Squad") and state.get_node_type(index) == &"Node":
			raw_squads += 1
	_check(raw_names.has("PlayerForces") and raw_names.has("EnemyForces"), "TerrainArena.tscn: силы лежат в сцене статически")
	_check(raw_names.has("PlayerRifle0"), "TerrainArena.tscn: юниты перечислены в сцене (имя PlayerRifle0)")
	_check(raw_units == 32, "TerrainArena.tscn: 32 юнита-инстанса в сцене, видны во вьюпорте (найдено %d)" % raw_units)
	_check(raw_squads == 8, "TerrainArena.tscn: 8 узлов Squad в сцене (найдено %d)" % raw_squads)
	_check(raw_names.has("CoverWall0") and raw_names.has("CoverPoint0"), "TerrainArena.tscn: стенки и CoverPoint — узлы сцены")
	_check(raw_names.has("SelectionController") and raw_names.has("HUD"), "TerrainArena.tscn: контроллеры и HUD — узлы сцены")

	_arena = packed.instantiate() as Node3D
	add_child(_arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	for _i: int in 10:
		await get_tree().physics_frame
	await _test_map_and_cover()
	await _test_units_and_nav()


func _test_map_and_cover() -> void:
	var map: Node = _arena.get_node_or_null(^"Map")
	_check(map != null, "Арена инстансит карту владельца demo_map")
	_check(map != null and map.get_node_or_null(^"Terrain3D") != null, "В карте есть Terrain3D")
	_check(TerrainProbe.has_terrain(), "TerrainProbe подключён к рельефу карты")
	var terrain: Node = map.get_node_or_null(^"Terrain3D")
	if terrain != null:
		_check(int(terrain.get("collision_mode")) == 3, "Коллизия Terrain3D включена (FullGame)")
		_check(int(terrain.get("collision_layer")) == 1, "Terrain3D на слое terrain (1)")

	var buildings: int = 0
	var sources: int = 0
	for child: Node in map.get_children():
		if child is Node3D and child.find_children("*", "MeshInstance3D", true, false).size() > 0 \
			and child.get_script() == null and not String(child.name).begins_with("Camera") \
			and String(child.name) != "Terrain3D" and String(child.name) != "NavigationRegion3D":
			buildings += 1
			var body: StaticBody3D = child.get_node_or_null(^"CoverBody") as StaticBody3D
			_check(body != null, "Здание %s получило CoverBody" % child.name)
			if body != null:
				_check(body.collision_layer == (1 << 3), "Здание %s на слое cover_hard (4)" % child.name)
				_check(body.collision_mask == 0, "Здание %s ничего не ищет (mask 0)" % child.name)
				_check(body.is_in_group(&"navmesh_source"), "Здание %s в группе navmesh_source" % child.name)
			if child.get_node_or_null(^"CoverBody/CoverSource") != null:
				sources += 1
	_check(buildings >= 4, "На карте найдено 4 здания (найдено %d)" % buildings)
	_check(sources == buildings, "У каждого здания есть CoverSource")
	var wall: StaticBody3D = _arena.get_node_or_null(^"CoverWall0") as StaticBody3D
	_check(wall != null, "Низкая стенка арены создана")
	if wall != null:
		_check(wall.collision_layer == 8, "Стенка — слой cover_hard")
	_check(CoverIndex.count() >= 2, "CoverPointNode стенок зарегистрированы (%d)" % CoverIndex.count())

	# Коллизия здания реально ловит луч (физика, слой 8).
	if buildings > 0:
		var any_body: StaticBody3D = null
		for child: Node in map.get_children():
			if child is Node3D and child.find_children("*", "MeshInstance3D", true, false).size() > 0 \
				and child.get_script() == null and not String(child.name).begins_with("Camera") \
				and String(child.name) != "Terrain3D" and String(child.name) != "NavigationRegion3D":
				any_body = child.get_node_or_null(^"CoverBody") as StaticBody3D
				if any_body != null:
					break
		if any_body != null:
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				any_body.global_position + Vector3(40.0, 0.0, 0.0),
				any_body.global_position - Vector3(40.0, 0.0, 0.0),
				8
			)
			var hit: Dictionary = get_tree().root.world_3d.direct_space_state.intersect_ray(query)
			_check(not hit.is_empty() and hit.get("collider") == any_body, "Луч по слою 8 попадает в коллайдер здания")
			var source: CoverSource = any_body.get_node_or_null(^"CoverSource") as CoverSource
			_check(source != null and is_equal_approx(CoverSource.quality_of(any_body, 0.7, any_body.global_position), 0.8), "CoverSource здания поднимает качество до 0.8")


func _test_units_and_nav() -> void:
	var units: Array[Node] = get_tree().get_nodes_in_group(&"units")
	_check(units.size() == 32, "На арене 32 бойца (4 отряда × 2 стороны), найдено %d" % units.size())
	var squads: Array[Node] = get_tree().get_nodes_in_group(&"squads")
	_check(squads.size() == 8, "На арене 8 отрядов, найдено %d" % squads.size())
	_check(get_tree().get_first_node_in_group(&"trench_layer") != null, "TrenchLayer добавлен в группу")
	_check(_arena.get_node_or_null(^"TrenchLayer") != null, "В арене есть узел TrenchLayer")
	_check(_arena.get_node_or_null(^"HUD") != null, "В арене есть HUD")

	var on_ground: int = 0
	for node: Node in units:
		var unit: Unit = node as Unit
		if unit == null or not unit.is_alive():
			continue
		var ground: float = TerrainProbe.height_at(unit.global_position)
		if absf(unit.global_position.y - ground) < 0.35:
			on_ground += 1
	_check(on_ground == units.size(), "Все бойцы стоят на высоте рельефа (%d/%d)" % [on_ground, units.size()])

	var nav: NavigationRegion3D = _arena.get_node_or_null(^"Map/NavigationRegion3D") as NavigationRegion3D
	_check(nav != null, "В карте есть NavigationRegion3D")
	if nav != null:
		_check(nav.global_position.is_zero_approx(), "Регион навмеша перенесён в ноль координат")
		_check(nav.navigation_mesh != null, "У региона есть NavigationMesh")
		if nav.navigation_mesh != null:
			_check(nav.navigation_mesh.get_polygon_count() > 0, "Навмеш испечён (%d полигонов)" % nav.navigation_mesh.get_polygon_count())
			var nav_map: RID = nav.get_navigation_map()
			if nav_map.is_valid():
				var start: Vector3 = Vector3(-132.0, 0.1, 456.0)
				var goal: Vector3 = Vector3(-132.0, 0.1, 478.0)
				var path: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, start, goal, true)
				_check(path.size() > 1, "Навмеш строит путь от своих до врага (%d точек)" % path.size())

	# Главная сцена не переключена (до приёмки M8).
	var main_scene: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_check(main_scene.ends_with("FrontlineArena.tscn") or main_scene.ends_with("scenes/main.tscn"), "Главная сцена всё ещё FrontlineArena")


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M8 terrain tests: %d checks, %d failed" % [_checks, _failures])
