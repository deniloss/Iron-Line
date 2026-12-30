extends Node3D
## M8.5: терраин-арена на карте владельца `demo_map.tscn` (Terrain3D + 4 здания).
## Юниты, отряды, стенки и контроллеры лежат в TerrainArena.tscn статически — видны
## и правятся во вьюпорте/инспекторе. Этот скрипт при старте только:
## - переносит камеру на бой и отключает старую CameraRig карты;
## - добавляет зданиям карты коллизию слоя 4 (AABB мешей) и CoverSource(0.8);
## - строит StaticBody3D по сетке высот для навмеша (коллайдер Terrain3D — не узел сцены),
##   переносит NavigationRegion3D в ноль и связывает контроллеры.
## Правило AGENTS.md: расставленные объекты и юниты живут в .tscn, не в коде.

## Площадка для сетки высот навмеша: покрывает бой и здания.
const NAV_AREA: AABB = AABB(Vector3(-175.0, 0.0, 425.0), Vector3(95.0, 0.0, 90.0))
const NAV_STEP: float = 2.0
## Качество зданий-укрытий при автоматическом «низком луче».
const BUILDING_QUALITY: float = 0.8
const CAMERA_CENTER: Vector3 = Vector3(-135.0, 0.0, 469.0)

var _map: Node3D = null
var _terrain: Node = null
var _nav_region: NavigationRegion3D = null


## Статичные CoverPointNode сцены регистрируются в своих _ready (это раньше _ready
## родителя), поэтому реестр чистим ещё в _enter_tree — до их регистрации.
func _enter_tree() -> void:
	CoverIndex.clear()


func _ready() -> void:
	GameState.reset_for_new_match()
	_map = get_node_or_null(^"Map") as Node3D
	if _map == null:
		push_error("TerrainArena: нет узла Map (demo_map.tscn)")
		return
	_terrain = _map.get_node_or_null(^"Terrain3D")
	TerrainProbe.set_terrain(_terrain)
	_setup_camera()
	_setup_buildings()
	_build_terrain_nav_collider()
	# Группы, записанные в .tscn, PackedScene при пересохранении мог потерять —
	# проставляем в рантайме, как SquadArena (до await первого кадра пекла навмеша).
	_mark_navmesh_sources(self)
	_setup_navigation()
	_link_controllers()
	_check_navigation_bake()


func _exit_tree() -> void:
	TerrainProbe.clear()
	CoverIndex.clear()


func _mark_navmesh_sources(node: Node) -> void:
	if node is StaticBody3D:
		node.add_to_group(&"navmesh_source")
	for child: Node in node.get_children():
		_mark_navmesh_sources(child)


func _link_controllers() -> void:
	var orders: OrderController = get_node_or_null(^"OrderController") as OrderController
	var ability: AbilityController = get_node_or_null(^"AbilityController") as AbilityController
	if ability != null:
		ability.order_controller = orders
	var scenario: ScenarioController = get_node_or_null(^"ScenarioController") as ScenarioController
	if scenario != null:
		scenario.units_root = self
	var ai: EnemyAIController = get_node_or_null(^"EnemyAI") as EnemyAIController
	if ai != null:
		ai.units_root = self


func _setup_camera() -> void:
	var old_rig: Node = _map.get_node_or_null(^"CameraRig")
	if old_rig != null:
		old_rig.queue_free()
	var rig: CameraRig = _map.get_node_or_null(^"CameraRig2") as CameraRig
	if rig != null:
		rig.global_position = CAMERA_CENTER
		rig.zoom_distance = 46.0
		rig.zoom_distance_max = 70.0


func _is_map_prop(node: Node) -> bool:
	var excluded: Array[String] = [
		"Terrain3D", "NavigationRegion3D", "CameraRig", "CameraRig2", "DirectionalLight3D",
	]
	return excluded.has(String(node.name)) or node.get_script() != null


## Здания карты: Node3D с мешами, без коллизий. Добавляем коробку-коллайдер
## по общему AABB мешей (слой 4) и CoverSource (качество 0.8).
func _setup_buildings() -> void:
	for child: Node in _map.get_children():
		if not (child is Node3D) or _is_map_prop(child):
			continue
		var meshes: Array[Node] = child.find_children("*", "MeshInstance3D", true, false)
		if meshes.is_empty():
			continue
		var building: Node3D = child as Node3D
		var combined: AABB = AABB()
		var first: bool = true
		for entry: Node in meshes:
			var mesh_instance: MeshInstance3D = entry as MeshInstance3D
			if mesh_instance == null or mesh_instance.mesh == null:
				continue
			var local_transform: Transform3D = (
				building.global_transform.affine_inverse() * mesh_instance.global_transform
			)
			var aabb: AABB = _transform_aabb(mesh_instance.get_aabb(), local_transform)
			if first:
				combined = aabb
				first = false
			else:
				combined = combined.merge(aabb)
		if first or combined.size.length_squared() < 0.0001:
			continue
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "CoverBody"
		body.collision_layer = 1 << 3
		body.collision_mask = 0
		body.position = combined.get_center()
		var shape: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = combined.size
		shape.shape = box
		body.add_child(shape)
		var source: CoverSource = CoverSource.new()
		source.name = "CoverSource"
		source.quality = BUILDING_QUALITY
		source.sector_yaw_degrees = 360.0
		body.add_child(source)
		building.add_child(body)


func _transform_aabb(aabb: AABB, transform: Transform3D) -> AABB:
	var result: AABB = AABB(transform * aabb.position, Vector3.ZERO)
	for corner_index: int in 8:
		var corner: Vector3 = aabb.position + Vector3(
			aabb.size.x if (corner_index & 1) != 0 else 0.0,
			aabb.size.y if (corner_index & 2) != 0 else 0.0,
			aabb.size.z if (corner_index & 4) != 0 else 0.0
		)
		result = result.expand(transform * corner)
	return result


## Навмеш печётся по статическим коллайдерам (geometry_parsed_geometry_type = 1),
## а коллайдер Terrain3D — внутренний объект расширения, в дерево сцены не входит.
## Поэтому строим StaticBody3D по той же сетке высот, что и TerrainProbe.
func _build_terrain_nav_collider() -> void:
	var mesh: ArrayMesh = TerrainProbe.build_nav_mesh(NAV_AREA, NAV_STEP)
	if mesh == null:
		return
	var arrays: Array = mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces: PackedVector3Array = PackedVector3Array()
	for index: int in indices:
		faces.append(vertices[index])
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "TerrainNavBody"
	body.collision_layer = 1 << 0
	body.collision_mask = 0
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


func _setup_navigation() -> void:
	_nav_region = _map.get_node_or_null(^"NavigationRegion3D") as NavigationRegion3D
	if _nav_region == null:
		return
	# Регион в карте смещён; навмеш ожидает локальные координаты — возвращаем в ноль.
	_nav_region.global_position = Vector3.ZERO
	if _nav_region.navigation_mesh != null:
		_nav_region.navigation_mesh.geometry_parsed_geometry_type = 1
		_nav_region.navigation_mesh.geometry_source_geometry_mode = 1
		_nav_region.navigation_mesh.geometry_source_group_name = &"navmesh_source"


## NavigationBaker в _ready ждёт кадр; наши коллайдеры добавляются в этом же кадре
## и попадают в печь. Если сетка почему-то осталась пустой — печём ещё раз.
func _check_navigation_bake() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree() or _nav_region == null:
		return
	if _nav_region.navigation_mesh == null:
		return
	if _nav_region.navigation_mesh.get_polygon_count() == 0:
		_nav_region.bake_navigation_mesh(false)
		NavigationServer3D.map_force_update(get_world_3d().navigation_map)
