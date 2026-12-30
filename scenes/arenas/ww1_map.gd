extends Node3D
## Карта «WW1 Trench» (`scenes/arenas/WW1Map.tscn`): рельеф Terrain3D с окопами,
## брустверами, воронками и выемками под деревню, полосы проволоки и здания.
##
## Правило AGENTS.md: расставленные объекты (проволока, здания, точки укрытия,
## навмеш-регион, камера) — статические узлы `.tscn` с владельцем-корнем, видны
## и правятся во вьюпорте. Этот скрипт при старте делает только разрешённое:
## - отдаёт Terrain3D в `TerrainProbe` (иначе навмеш и окапывание не видят рельеф);
## - строит производную физику по геометрии карты — `StaticBody3D` по сетке высот
##   для навмеша: коллайдер Terrain3D — внутренний объект расширения, не узел сцены,
##   поэтому парсер навмеша его не видит (docs/M8_TERRAIN_COVER_SETUP.md §6);
## - дожимает печь навмеша, если она осталась пустой.

## Площадка сетки высот навмеша: вся карта 256×256 м минус 1 м по краям.
## Крайние точки сетки шага 2 м попадают ровно на границу региона, а
## `Terrain3DData.get_height` за границей возвращает NaN — одна такая точка
## отравляет всю сетку, и навмеш печётся пустым (0 полигонов).
const NAV_AREA: AABB = AABB(Vector3(1.0, 0.0, 1.0), Vector3(253.0, 0.0, 253.0))
const NAV_STEP: float = 2.0

var _terrain: Node = null
var _nav_region: NavigationRegion3D = null


func _ready() -> void:
	_terrain = get_node_or_null(^"Terrain3D")
	TerrainProbe.set_terrain(_terrain)
	_nav_region = get_node_or_null(^"NavigationRegion3D") as NavigationRegion3D
	_build_terrain_nav_collider()
	_check_navigation_bake()


func _exit_tree() -> void:
	TerrainProbe.clear()


## Навмеш печётся по статическим коллайдерам в группе `navmesh_source`
## (`geometry_parsed_geometry_type = 1`), а коллайдер Terrain3D в дерево сцены
## не входит. Поэтому строим `StaticBody3D` по той же сетке высот, что и `TerrainProbe`.
func _build_terrain_nav_collider() -> void:
	var mesh: ArrayMesh = TerrainProbe.build_nav_mesh(NAV_AREA, NAV_STEP)
	if mesh == null:
		push_warning("WW1Map: нет Terrain3D — навмеш останется пустым")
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
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"navmesh_source")
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.name = "Collision"
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


func _check_navigation_bake() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree() or _nav_region == null or _nav_region.navigation_mesh == null:
		return
	if _nav_region.navigation_mesh.get_polygon_count() == 0:
		_nav_region.bake_navigation_mesh(false)
		NavigationServer3D.map_force_update(get_world_3d().navigation_map)
