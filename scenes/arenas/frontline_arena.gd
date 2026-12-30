extends Node3D
## Играбельная арена M4 «Линия фронта»: туман, траншея, проволока, воронки,
## сценарий 6 на 6 (танк, четыре штурмовика и полевая пушка с каждой стороны),
## ручные команды игрока, простой ИИ противника, победа/поражение и рестарт.
## Геометрия и юниты собраны кодом из примитивов и готовых сцен M1–M3.

const UNIT_SCENE: PackedScene = preload("res://scenes/entities/Unit.tscn")
const TANK_SCENE: PackedScene = preload("res://scenes/entities/Tank.tscn")
const FIELD_GUN_SCENE: PackedScene = preload("res://scenes/entities/FieldGun.tscn")
const STORMTROOPER_PROFILE: UnitProfile = preload("res://data/units/stormtrooper.tres")
const TANK_PROFILE: UnitProfile = preload("res://data/units/tank.tres")
const FIELD_GUN_PROFILE: UnitProfile = preload("res://data/units/field_gun.tres")

const GROUND_SIZE: Vector2 = Vector2(104.0, 80.0)
const PLAYER_STORM_POSITIONS: Array[Vector3] = [
	Vector3(-9.5, 0.0, 12.8),
	Vector3(-1.5, 0.0, 12.8),
	Vector3(6.5, 0.0, 12.8),
	Vector3(12.4, 0.0, 12.3),
]
const ENEMY_STORM_POSITIONS: Array[Vector3] = [
	Vector3(-9.0, 0.0, -23.5),
	Vector3(-2.5, 0.0, -23.5),
	Vector3(4.0, 0.0, -23.5),
	Vector3(10.0, 0.0, -23.5),
]
const PLAYER_TANK_POSITION: Vector3 = Vector3(0.0, 0.0, 17.5)
const ENEMY_TANK_POSITION: Vector3 = Vector3(0.0, 0.0, -21.5)
## Пушка стоит чуть ближе к брустверу: её галерея открыта в центр поля,
## поэтому она может добить танк, остановившийся у траншеи.
const PLAYER_GUN_POSITION: Vector3 = Vector3(13.25, 0.0, 13.5)
## Пушка противника стоит на продолжении галереи между брустверами игрока.
## Так полевые пушки видят друг друга и дуэль не заканчивается вечным стоянием,
## если у обеих сторон не осталось подвижных юнитов.
const ENEMY_GUN_POSITION: Vector3 = Vector3(13.0, 0.0, -10.0)
const PLAYER_FACING: float = 0.0
const ENEMY_FACING: float = PI

const TRENCH_PARAPET_SPECS: Array[Vector3] = [
	Vector3(-14.0, 0.5, 9.5),
	Vector3(-6.0, 0.5, 9.5),
	Vector3(2.0, 0.5, 9.5),
	Vector3(9.5, 0.5, 9.5),
	Vector3(15.75, 0.5, 9.5),
]
const TRENCH_PARAPET_SIZES: Array[Vector3] = [
	Vector3(4.0, 1.0, 0.7),
	Vector3(4.0, 1.0, 0.7),
	Vector3(4.0, 1.0, 0.7),
	Vector3(3.0, 1.0, 0.7),
	Vector3(2.5, 1.0, 0.7),
]
const CRATER_POSITIONS: Array[Vector2] = [
	Vector2(-14.0, -8.0),
	Vector2(-5.0, -11.0),
	Vector2(9.0, -7.0),
	Vector2(-10.0, 0.0),
	Vector2(16.0, 1.0),
	Vector2(5.0, 5.5),
	Vector2(-17.0, 5.0),
]
const CRATER_RADII: Array[float] = [2.8, 2.2, 3.0, 2.4, 2.0, 2.6, 1.8]


func _ready() -> void:
	# Новый матч всегда начинается без паузы и на скорости ×1, даже после рестарта.
	GameState.reset_for_new_match()
	# Окружение и юниты лежат в FrontlineArena.tscn как обычные узлы — их видно и можно
	# двигать в редакторе. Сборка кодом остаётся запасным путём для пустого Node3D.
	if not (has_node(^"Ground") and has_node(^"PlayerForces") and has_node(^"EnemyForces")):
		_build_environment()
		_build_ground()
		_build_scenery()
		_spawn_forces()
	# Группы, добавленные во время сборки сцены, не сохраняются в .tscn;
	# восстанавливаем источники навмеша до автопечи.
	_mark_navmesh_sources(self)
	_build_controls_and_camera()
	_build_match_systems()
	_build_navigation()
	_build_hud()


func _mark_navmesh_sources(node: Node) -> void:
	if node is StaticBody3D:
		node.add_to_group(&"navmesh_source")
	for child: Node in node.get_children():
		_mark_navmesh_sources(child)


# --- Окружение --------------------------------------------------------------


func _build_environment() -> void:
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.075, 0.083, 0.078, 1.0)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.56, 0.5, 1.0)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.42, 0.43, 0.36, 1.0)
	environment.fog_light_energy = 0.8
	environment.fog_density = 0.006
	environment.fog_sun_scatter = 0.25
	environment.fog_sky_affect = 0.45

	var world_environment: WorldEnvironment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-38.0, -42.0, 0.0)
	sun.light_color = Color(1.0, 0.82, 0.62, 1.0)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	add_child(sun)


func _build_ground() -> void:
	var ground: StaticBody3D = StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1 << (Unit.LAYER_TERRAIN - 1)
	ground.collision_mask = 0
	ground.add_to_group(&"navmesh_source")

	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = GROUND_SIZE
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = "MeshInstance3D"
	mesh_instance.mesh = plane
	mesh_instance.material_override = _solid_material(Color(0.2, 0.21, 0.16, 1.0))
	ground.add_child(mesh_instance)

	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.position = Vector3(0.0, -0.5, 0.0)
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(GROUND_SIZE.x, 1.0, GROUND_SIZE.y)
	collision.shape = box
	ground.add_child(collision)
	add_child(ground)


func _build_scenery() -> void:
	_build_trench()
	_build_wire_belt()
	_build_craters()


func _build_trench() -> void:
	var trench: Node3D = Node3D.new()
	trench.name = "PlayerTrench"
	add_child(trench)

	var floor_mesh: BoxMesh = BoxMesh.new()
	floor_mesh.size = Vector3(33.0, 0.04, 3.2)
	_add_mesh(
		trench, "Floor", floor_mesh, Vector3(0.0, 0.02, 11.8),
		_solid_material(Color(0.105, 0.085, 0.065, 1.0))
	)

	for index: int in TRENCH_PARAPET_SPECS.size():
		_add_cover_block(
			trench, "Parapet%d" % index, TRENCH_PARAPET_SPECS[index],
			TRENCH_PARAPET_SIZES[index]
		)


func _add_cover_block(
	parent: Node, block_name: String, center: Vector3, size: Vector3
) -> void:
	var block: StaticBody3D = StaticBody3D.new()
	block.name = block_name
	block.position = center
	block.collision_layer = 1 << (Unit.LAYER_COVER_HARD - 1)
	block.collision_mask = 0
	block.add_to_group(&"navmesh_source")
	parent.add_child(block)

	var box: BoxMesh = BoxMesh.new()
	box.size = size
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = "Mesh"
	mesh_instance.mesh = box
	mesh_instance.material_override = _solid_material(Color(0.26, 0.23, 0.17, 1.0))
	block.add_child(mesh_instance)

	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.name = "Collision"
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	block.add_child(collision)


func _build_wire_belt() -> void:
	var belt: Node3D = Node3D.new()
	belt.name = "WireBelt"
	add_child(belt)
	var metal: StandardMaterial3D = _solid_material(Color(0.11, 0.12, 0.11, 1.0))
	metal.metallic = 0.35
	var wood: StandardMaterial3D = _solid_material(Color(0.18, 0.14, 0.1, 1.0))

	for row: int in 2:
		var z: float = -4.4 + float(row) * 0.6
		for index: int in 11:
			var x: float = -17.0 + float(index) * 3.4
			var post_mesh: CylinderMesh = CylinderMesh.new()
			post_mesh.top_radius = 0.045
			post_mesh.bottom_radius = 0.065
			post_mesh.height = 1.05
			post_mesh.radial_segments = 6
			_add_mesh(belt, "Post_%d_%d" % [row, index], post_mesh, Vector3(x, 0.525, z), wood)
		for height: float in [0.34, 0.68, 0.98]:
			var wire_mesh: BoxMesh = BoxMesh.new()
			wire_mesh.size = Vector3(34.0, 0.025, 0.025)
			_add_mesh(
				belt, "Wire_%d_%d" % [row, int(height * 100.0)], wire_mesh,
				Vector3(0.0, height, z), metal
			)


func _build_craters() -> void:
	var craters: Node3D = Node3D.new()
	craters.name = "Craters"
	add_child(craters)
	var earth_dark: StandardMaterial3D = _solid_material(Color(0.09, 0.075, 0.058, 1.0))
	var earth_light: StandardMaterial3D = _solid_material(Color(0.22, 0.185, 0.135, 1.0))

	for index: int in CRATER_POSITIONS.size():
		var point: Vector2 = CRATER_POSITIONS[index]
		var radius: float = CRATER_RADII[index]
		var disc_mesh: CylinderMesh = CylinderMesh.new()
		disc_mesh.top_radius = radius
		disc_mesh.bottom_radius = radius * 0.9
		disc_mesh.height = 0.05
		disc_mesh.radial_segments = 24
		_add_mesh(
			craters, "Crater%d" % index, disc_mesh,
			Vector3(point.x, 0.025, point.y), earth_dark
		)
		var rim_mesh: TorusMesh = TorusMesh.new()
		rim_mesh.inner_radius = radius * 0.86
		rim_mesh.outer_radius = radius * 1.06
		rim_mesh.rings = 24
		rim_mesh.ring_segments = 6
		_add_mesh(
			craters, "CraterRim%d" % index, rim_mesh,
			Vector3(point.x, 0.04, point.y), earth_light
		)


func _add_mesh(
	parent: Node, mesh_name: String, mesh: Mesh, mesh_position: Vector3, material: Material
) -> MeshInstance3D:
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = mesh_name
	mesh_instance.mesh = mesh
	mesh_instance.position = mesh_position
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	return mesh_instance


func _solid_material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


# --- Камера, управление и системы -------------------------------------------


func _build_controls_and_camera() -> void:
	var camera: RTSCamera = RTSCamera.new()
	camera.name = "RTSCamera"
	camera.position = Vector3(0.0, 29.489, 20.649)
	camera.default_rotation_x = -55.0
	camera.max_zoom_backward = 49.0
	add_child(camera)

	var selection: SelectionController = SelectionController.new()
	selection.name = "SelectionController"
	add_child(selection)

	var orders: OrderController = OrderController.new()
	orders.name = "OrderController"
	add_child(orders)

	var route_view: RouteView = RouteView.new()
	route_view.name = "RouteView"
	add_child(route_view)

	var tracer_view: TracerView = TracerView.new()
	tracer_view.name = "TracerView"
	add_child(tracer_view)

	var abilities: AbilityController = AbilityController.new()
	abilities.name = "AbilityController"
	abilities.order_controller = orders
	add_child(abilities)


func _spawn_forces() -> void:
	var player: Node3D = Node3D.new()
	player.name = "PlayerForces"
	add_child(player)
	var enemy: Node3D = Node3D.new()
	enemy.name = "EnemyForces"
	add_child(enemy)

	for index: int in PLAYER_STORM_POSITIONS.size():
		_spawn(
			UNIT_SCENE, STORMTROOPER_PROFILE, Unit.Team.PLAYER, PLAYER_STORM_POSITIONS[index],
			PLAYER_FACING, player, "PlayerStormtrooper%d" % (index + 1)
		)
	for index: int in ENEMY_STORM_POSITIONS.size():
		_spawn(
			UNIT_SCENE, STORMTROOPER_PROFILE, Unit.Team.ENEMY, ENEMY_STORM_POSITIONS[index],
			ENEMY_FACING, enemy, "EnemyStormtrooper%d" % (index + 1)
		)

	_spawn(
		TANK_SCENE, TANK_PROFILE, Unit.Team.PLAYER, PLAYER_TANK_POSITION,
		PLAYER_FACING, player, "PlayerTank"
	)
	_spawn(
		TANK_SCENE, TANK_PROFILE, Unit.Team.ENEMY, ENEMY_TANK_POSITION,
		ENEMY_FACING, enemy, "EnemyTank"
	)
	_spawn(
		FIELD_GUN_SCENE, FIELD_GUN_PROFILE, Unit.Team.PLAYER, PLAYER_GUN_POSITION,
		PLAYER_FACING, player, "PlayerFieldGun"
	)
	_spawn(
		FIELD_GUN_SCENE, FIELD_GUN_PROFILE, Unit.Team.ENEMY, ENEMY_GUN_POSITION,
		ENEMY_FACING, enemy, "EnemyFieldGun"
	)


func _spawn(
	scene: PackedScene, profile: UnitProfile, team: Unit.Team, spawn_position: Vector3,
	facing: float, parent: Node3D, unit_name: String
) -> Unit:
	var unit: Unit = scene.instantiate() as Unit
	unit.name = unit_name
	unit.team = team
	if profile != null:
		unit.profile = profile
	unit.position = spawn_position
	unit.rotation.y = facing
	if team == Unit.Team.PLAYER:
		# Ручная команда G: автоматические связки выключены только у игрока.
		unit.auto_use_satchel = false
	parent.add_child(unit)
	return unit


func _build_match_systems() -> void:
	var scenario: ScenarioController = ScenarioController.new()
	scenario.name = "ScenarioController"
	scenario.units_root = self
	add_child(scenario)

	var ai: EnemyAIController = EnemyAIController.new()
	ai.name = "EnemyAI"
	ai.units_root = self
	ai.team = Unit.Team.ENEMY
	add_child(ai)


func _build_navigation() -> void:
	var navigation: NavigationBaker = NavigationBaker.new()
	navigation.name = "NavigationRegion3D"
	var navigation_mesh: NavigationMesh = NavigationMesh.new()
	navigation_mesh.cell_size = 0.5
	# Запас шире корпуса танка: иначе маршрут через 4-метровый проход в бруствере
	# проходит вплотную к стене, и танк упирается бортом.
	navigation_mesh.agent_radius = 1.1
	navigation_mesh.set("geometry_parsed_geometry_type", 1)
	navigation_mesh.set("geometry_source_geometry_mode", 1)
	navigation_mesh.set("geometry_source_group_name", &"navmesh_source")
	navigation.navigation_mesh = navigation_mesh
	add_child(navigation)


func _build_hud() -> void:
	var hud: FrontlineHUD = FrontlineHUD.new()
	hud.name = "HUD"
	add_child(hud)
