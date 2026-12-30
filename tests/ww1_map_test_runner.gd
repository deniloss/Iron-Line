extends Node
## Headless-проверки карты «WW1 Trench» (`scenes/arenas/WW1Map.tscn`):
## рельеф Terrain3D с окопами и бруствером-укрытием, воронки, полосы проволоки,
## дома-укрытия на слое 4, статические узлы в `.tscn` (правило AGENTS.md),
## навмеш по сетке высот и вход отряда в окоп.
##
## Форма окопа проверяется как механика, а не как картинка: «низкий луч»
## (`CoverSystem.LOW_RAY_HEIGHT = 0.45`) должен перекрываться бруствером,
## а луч в глаза — проходить, иначе цели либо не видно (стена), либо укрытия нет.

var _checks: int = 0
var _failures: int = 0
var _map: Node3D = null
var _terrain: Node = null
var _data: Object = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	if _map != null and is_instance_valid(_map):
		_map.queue_free()
	CoverIndex.clear()
	TerrainProbe.clear()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	print("WW1MapTest")
	var packed: PackedScene = load("res://scenes/arenas/WW1Map.tscn") as PackedScene
	_check(packed != null, "WW1Map.tscn загружается")
	if packed == null:
		return
	_test_scene_file(packed)
	_map = packed.instantiate() as Node3D
	add_child(_map)
	await get_tree().process_frame
	await get_tree().physics_frame
	for _i: int in 10:
		await get_tree().physics_frame
	_test_terrain()
	_test_trench_cover()
	_test_wire()
	_test_houses()
	await _test_navigation()


# --- сам файл сцены: объекты лежат статически, а не создаются кодом в _ready ---

func _test_scene_file(packed: PackedScene) -> void:
	var state: SceneState = packed.get_state()
	var names: Array[String] = []
	var cover_points: int = 0
	for index: int in state.get_node_count():
		var node_name: String = String(state.get_node_name(index))
		names.append(node_name)
		if node_name.begins_with("Cover") and node_name.length() == 7:
			cover_points += 1
	for required: String in [
		"WorldEnvironment", "Sun", "Terrain3D", "FieldWorks", "BarbedWire", "Sandbags",
		"Village", "CoverPoints", "PlayerFront", "EnemyFront", "NavigationRegion3D",
		"RTSCamera",
	]:
		_check(names.has(required), "WW1Map.tscn: узел %s лежит в сцене статически" % required)
	var houses: int = 0
	for house_name: String in [
		"PlayerFarmhouse0", "PlayerFarmhouse1", "PlayerBarn",
		"EnemyFarmhouse0", "EnemyBarn", "EnemyFarmhouse1",
	]:
		if names.has(house_name):
			houses += 1
	_check(houses == 6, "WW1Map.tscn: 6 домов в сцене (найдено %d)" % houses)
	_check(cover_points == 50, "WW1Map.tscn: 50 точек укрытия в сцене (найдено %d)" % cover_points)
	# Группа `navmesh_source` объявлена в самих сценах домов: для инстанса в родительской
	# сцене SceneState группы под-сцены не показывает, поэтому проверяем файлы домов.
	var house_groups_ok: bool = true
	for house_path: String in ["res://scenes/props/WW1Farmhouse.tscn", "res://scenes/props/WW1Barn.tscn"]:
		var house_packed: PackedScene = load(house_path) as PackedScene
		var has_group: bool = false
		if house_packed != null:
			var house_state: SceneState = house_packed.get_state()
			for index: int in house_state.get_node_count():
				if house_state.get_node_groups(index).has("navmesh_source"):
					has_group = true
					break
		house_groups_ok = house_groups_ok and has_group
	_check(house_groups_ok, "Сцены домов объявляют группу navmesh_source в файле")


# --- рельеф ------------------------------------------------------------------

func _test_terrain() -> void:
	_terrain = _map.get_node_or_null(^"Terrain3D")
	_check(_terrain != null, "В карте есть узел Terrain3D")
	_check(TerrainProbe.has_terrain(), "WW1Map подключил TerrainProbe к своему рельефу")
	if _terrain == null:
		return
	_data = _terrain.get("data") as Object
	_check(_data != null, "У Terrain3D есть данные рельефа")
	_check(int(_terrain.get("collision_mode")) == 3, "Коллизия рельефа включена (Full Game)")
	_check(int(_terrain.get("collision_layer")) == 1, "Рельеф на слое terrain (1)")
	_check(int(_terrain.get("collision_mask")) == 0, "Рельеф ничего не ищет (mask 0)")
	_check(
		bool(_data.call("has_regionp", Vector3(128.0, 0.0, 128.0))),
		"Регион рельефа 256×256 загружен с диска"
	)
	# Профиль высот: ничейная земля выше обеих передовых линий (гребень в центре).
	var player_line: float = _height(128.0, 65.0)
	var crest: float = _height(128.0, 128.0)
	var enemy_line: float = _height(128.0, 188.7)
	_check(crest > player_line + 1.0, "Гребень выше передовой игрока (%.2f > %.2f + 1.0)" % [crest, player_line])
	_check(crest > enemy_line + 1.0, "Гребень выше передовой противника (%.2f > %.2f + 1.0)" % [crest, enemy_line])
	var span: float = _max_height() - _min_height()
	_check(span > 3.0 and span < 12.0, "Перепад высот карты в разумных пределах (%.2f м)" % span)


func _test_trench_cover() -> void:
	# Окоп = канава 0.6 м + бруствер 0.6 м. Проверяем не картинку, а механику боя
	# настоящими лучами: «низкий луч» тела цели в глаза стрелка (`CoverSystem`) и
	# луч видимости (`LineOfSight`). Укрытие означает: тело закрыто, глаза видны.
	var world: World3D = _map.get_world_3d()
	var down: Dictionary = world.direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(128.0, 40.0, 65.05), Vector3(128.0, -20.0, 65.05), 1)
	)
	_check(not down.is_empty(), "Коллизия рельефа включена: луч сверху находит дно окопа")
	var total: int = 0
	var covered: int = 0
	var visible: int = 0
	var hollow: int = 0
	var crest_ok: int = 0
	var min_crest: float = 100.0
	for x: int in range(20, 239, 6):
		var xf: float = float(x)
		var center: float = 70.0 + 5.0 * sin(0.038 * xf)
		# Дно — минимум по канаве, гребень бруствера — максимум по его полосе
		# (одиночная точка попадает на склон траншеи и врёт).
		var floor_y: float = 100.0
		for offset: float in [-1.6, -0.8, 0.0, 0.8, 1.6]:
			floor_y = minf(floor_y, _height(xf, center + offset))
		var center_floor: float = _height(xf, center)
		var crest_y: float = -100.0
		for offset: float in [2.8, 3.4, 4.0, 4.6, 5.2]:
			crest_y = maxf(crest_y, _height(xf, center + offset))
		min_crest = minf(min_crest, crest_y - floor_y)
		if crest_y - floor_y > 0.85:
			crest_ok += 1
		if floor_y < _height(xf, center + 8.0) - 0.15:
			hollow += 1
		var target_feet: Vector3 = Vector3(xf, center_floor, center)
		var body_point: Vector3 = target_feet + Vector3(0.0, CoverSystem.LOW_RAY_HEIGHT, 0.0)
		var target_eyes: Vector3 = target_feet + Vector3(0.0, 1.3, 0.0)
		# Стрелок противника — в открытом поле: ищем точку в 18–30 м, где земля не
		# воронка (иначе он стоит ниже цели и луч уходит вниз, ещё в свой окоп).
		var field_y: float = _height(xf, center + 7.0)
		var shooter_x: float = xf + 11.0
		var shooter_z: float = 0.0
		for distance: float in [20.0, 25.0, 30.0, 18.0]:
			var candidate: float = center + distance
			if absf(_height(shooter_x, candidate) - field_y) < 0.45:
				shooter_z = candidate
				break
		if shooter_z <= 0.0:
			continue
		var shooter_feet: Vector3 = Vector3(shooter_x, _height(shooter_x, shooter_z), shooter_z)
		var shooter_eyes: Vector3 = shooter_feet + Vector3(0.0, 1.3, 0.0)
		var low: Dictionary = CoverSystem.low_ray(world, body_point, shooter_eyes)
		total += 1
		if float(low.get("quality", 0.0)) > 0.0:
			covered += 1
		if LineOfSight.has_line_of_sight(world, target_eyes, shooter_eyes):
			visible += 1
	_check(
		crest_ok >= int(total * 0.9),
		"Бруствер стоит выше дна окопа на 0.85+ м почти по всей линии: %d из %d (минимум %.2f м — стыки сапов и ходов сообщения)" % [
			crest_ok, total, min_crest
		]
	)
	_check(
		hollow >= int(total * 0.9),
		"Окоп остаётся выемкой относительно поля в 8 м: %d из %d" % [hollow, total]
	)
	_check(
		covered >= int(total * 0.95),
		"«Низкий луч» перекрывает тело по всей передовой: %d из %d (%.0f%%)" % [
			covered, total, 100.0 * float(covered) / float(total)
		]
	)
	_check(
		visible >= int(total * 0.80),
		"Луч в глаза проходит — позицию видно, но попасть трудно: %d из %d (%.0f%%)" % [
			visible, total, 100.0 * float(visible) / float(total)
		]
	)
	# Авторские точки укрытия на передовых линиях.
	_check(CoverIndex.count() == 50, "Точки укрытия зарегистрированы в CoverIndex (%d)" % CoverIndex.count())
	var floor_point: Vector3 = Vector3(128.0, _height(128.0, 65.05), 65.05)
	var threat: Vector3 = Vector3(128.0, 0.0, 120.0)
	var protection: float = CoverIndex.best_protection(floor_point, threat)
	_check(
		is_equal_approx(protection, 0.70),
		"Боец в окопе получает защиту окопа 0.70 (получено %.2f)" % protection
	)
	_check(
		CoverIndex.best_protection(floor_point, Vector3(128.0, 0.0, 10.0)) < 0.70,
		"Сектор укрытия не работает в тыл (фланг и тыл не режутся)"
	)


func _test_wire() -> void:
	var wire: MeshInstance3D = _map.get_node_or_null(^"FieldWorks/BarbedWire") as MeshInstance3D
	_check(wire != null, "Полоса проволоки — узел сцены FieldWorks/BarbedWire")
	if wire == null:
		return
	_check(wire.mesh != null and wire.mesh.get_surface_count() > 0, "У проволоки есть слитая сетка")
	var box: AABB = wire.mesh.get_aabb()
	_check(box.size.x > 200.0 and box.size.z > 90.0, "Проволока размотана по всем полосам: %s" % str(box))
	_check(wire.get_surface_override_material(0) != null, "У проволоки есть свой материал")
	_check(wire.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Проволока не отбрасывает тени")
	var triangles: int = 0
	for surface: int in wire.mesh.get_surface_count():
		triangles += wire.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX].size() / 3
	_check(triangles > 2000, "В сетке проволоки %d треугольников (столбы и нити)" % triangles)

	# Мешки бруствера: светлая линия по гребню — окоп читается сверху.
	var bags: MeshInstance3D = _map.get_node_or_null(^"FieldWorks/Sandbags") as MeshInstance3D
	_check(bags != null, "Мешки бруствера — узел сцены FieldWorks/Sandbags")
	if bags != null and bags.mesh != null:
		var bag_box: AABB = bags.mesh.get_aabb()
		_check(
			bag_box.size.x > 200.0 and bag_box.size.z > 90.0,
			"Мешки уложены по всем брустверам: %s" % str(bag_box)
		)
		var bag_material: StandardMaterial3D = bags.get_surface_override_material(0) as StandardMaterial3D
		_check(bag_material != null, "У мешков есть свой материал")
		if bag_material != null:
			_check(
				bag_material.albedo_color.get_luminance() > 0.3,
				"Мешки светлее земли — линия окопа видна (яркость %.2f)" % bag_material.albedo_color.get_luminance()
			)
		# Ряд мешков должен лежать в высотах рельефа, а не висеть плоско на y=0.
		var fits: int = 0
		for x: float in [40.0, 120.0, 200.0]:
			var crest_y: float = _height(x, 70.0 + 5.0 * sin(0.038 * x) + 3.85)
			if crest_y >= bag_box.position.y - 0.6 and crest_y <= bag_box.position.y + bag_box.size.y + 0.6:
				fits += 1
		_check(fits == 3, "Ряд мешков лежит по гребню бруствера в высотах рельефа (%d из 3)" % fits)


func _test_houses() -> void:
	var village: Node3D = _map.get_node_or_null(^"Village") as Node3D
	_check(village != null, "В карте есть деревня")
	if village == null:
		return
	_check(village.get_child_count() == 6, "В деревне 6 зданий (найдено %d)" % village.get_child_count())
	var bodies: int = 0
	var sources: int = 0
	var on_ground: int = 0
	for child: Node in village.get_children():
		var body: StaticBody3D = child as StaticBody3D
		if body == null:
			continue
		if body.collision_layer == (1 << 3) and body.collision_mask == 0:
			bodies += 1
		if body.is_in_group(&"navmesh_source"):
			bodies += 1
		if body.get_node_or_null(^"CoverSource") != null:
			sources += 1
		if absf(body.global_position.y - TerrainProbe.height_at(body.global_position)) < 0.25:
			on_ground += 1
	_check(bodies == 12, "Все 6 домов: слой cover_hard (4) и группа navmesh_source (%d из 12)" % bodies)
	_check(sources == 6, "У всех домов есть CoverSource (%d)" % sources)
	_check(on_ground == 6, "Дома стоят на своих выровненных площадках (%d из 6)" % on_ground)

	var house: StaticBody3D = village.get_child(0) as StaticBody3D
	if house == null:
		return
	var origin: Vector3 = house.global_position
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin + Vector3(0.0, 1.5, 14.0), origin + Vector3(0.0, 1.5, -14.0), 8
	)
	var hit: Dictionary = get_tree().root.world_3d.direct_space_state.intersect_ray(query)
	_check(
		not hit.is_empty() and hit.get("collider") == house,
		"Луч по слою 8 попадает в коллайдер дома (укрытие и обрыв трассера)"
	)
	_check(
		is_equal_approx(CoverSource.quality_of(house, 0.7, origin), 0.8),
		"CoverSource дома поднимает качество укрытия до 0.8"
	)


# --- навигация: окоп доступен отряду ---------------------------------------

func _test_navigation() -> void:
	var nav: NavigationRegion3D = _map.get_node_or_null(^"NavigationRegion3D") as NavigationRegion3D
	_check(nav != null, "В карте есть NavigationRegion3D")
	if nav == null:
		return
	_check(nav.navigation_mesh != null, "У региона есть NavigationMesh")
	if nav.navigation_mesh == null:
		return
	_check(
		nav.navigation_mesh.get_polygon_count() > 0,
		"Навмеш испечён по сетке высот (%d полигонов)" % nav.navigation_mesh.get_polygon_count()
	)
	_check(
		int(nav.navigation_mesh.geometry_parsed_geometry_type) == 1
			and String(nav.navigation_mesh.geometry_source_group_name) == "navmesh_source",
		"Навмеш собран по коллайдерам группы navmesh_source"
	)
	var map_rid: RID = nav.get_navigation_map()
	if not map_rid.is_valid():
		_check(false, "Карта навигации недоступна")
		return
	# Навигационная карта подхватывает испечённую сетку не в тот же кадр:
	# ждём, пока сервер увидит область (иначе путь пустой из-за гонки, а не бага).
	for attempt: int in 90:
		if nav.navigation_mesh.get_polygon_count() > 0:
			var probe: Vector3 = NavigationServer3D.map_get_closest_point(
				map_rid, Vector3(128.0, 0.0, 60.0)
			)
			if Vector2(probe.x - 128.0, probe.z - 60.0).length() < 3.0:
				break
		await get_tree().physics_frame
	# Путь из тыла игрока к передовой противника.
	var rear: Vector3 = Vector3(128.0, _height(128.0, 30.0), 30.0)
	var enemy_line: Vector3 = Vector3(128.0, _height(128.0, 188.0), 188.0)
	var path: PackedVector3Array = NavigationServer3D.map_get_path(map_rid, rear, enemy_line, true)
	_check(path.size() > 1, "Навмеш строит путь из тыла игрока к противнику (%d точек)" % path.size())
	# Ключевая проверка: дно окопа — проходимая зона, отряд может занять окоп.
	for trench: Array in [[128.0, 65.05, "игрока"], [128.0, 188.7, "противника"]]:
		var floor_point: Vector3 = Vector3(trench[0], _height(trench[0], trench[1]), trench[1])
		var closest: Vector3 = NavigationServer3D.map_get_closest_point(map_rid, floor_point)
		var distance: float = Vector2(closest.x, closest.z).distance_to(Vector2(floor_point.x, floor_point.z))
		_check(
			distance < 1.5,
			"Дно окопа %s — проходимая зона навмеша (ближайшая точка в %.2f м)" % [trench[2], distance]
		)
	# Проходимость самой канавы: путь вдоль окопа на 40 м.
	var along_start: Vector3 = Vector3(100.0, _height(100.0, 70.0 + 5.0 * sin(3.8)), 70.0 + 5.0 * sin(3.8))
	var along_end: Vector3 = Vector3(140.0, _height(140.0, 70.0 + 5.0 * sin(5.32)), 70.0 + 5.0 * sin(5.32))
	var trench_path: PackedVector3Array = NavigationServer3D.map_get_path(
		map_rid, along_start, along_end, true
	)
	_check(
		trench_path.size() > 1,
		"Навмеш ведёт путь вдоль окопа (%d точек)" % trench_path.size()
	)
	# Главная сцена не переключена: карта добавлена как отдельная сцена (F6).
	var main_scene: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_check(
		main_scene.ends_with("FrontlineArena.tscn") or main_scene.ends_with("scenes/main.tscn"),
		"Главная сцена всё ещё FrontlineArena"
	)


# --- утилиты ---------------------------------------------------------------

func _height(x: float, z: float) -> float:
	return float(_data.call("get_height", Vector3(x, 0.0, z)))


func _max_height() -> float:
	var highest: float = -1000.0
	for z: int in range(0, 256, 8):
		for x: int in range(0, 256, 8):
			highest = maxf(highest, _height(float(x), float(z)))
	return highest


func _min_height() -> float:
	var lowest: float = 1000.0
	for z: int in range(0, 256, 8):
		for x: int in range(0, 256, 8):
			lowest = minf(lowest, _height(float(x), float(z)))
	return lowest


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("WW1 map tests: %d checks, %d failed" % [_checks, _failures])
