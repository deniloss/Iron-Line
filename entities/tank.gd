@tool
class_name Tank
extends Unit
## Танк M3. Броня и здоровье — из `UnitProfile` (`.tres`), подвижность — `mobility`.
## Корпус и катки — простые примитивы; корпус медленно поворачивается по ходу движения.
## Сцена не обязательна: достаточно CharacterBody3D со скриптом tank.gd и профилем tank.tres.

const HULL_SIZE: Vector3 = Vector3(2.1, 0.95, 3.1)
const HULL_CENTER: Vector3 = Vector3(0.0, 0.55, 0.0)
const TURRET_SIZE: Vector3 = Vector3(1.15, 0.55, 1.35)
const TURRET_CENTER: Vector3 = Vector3(0.0, 1.25, -0.1)
const TRACK_SIZE: Vector3 = Vector3(0.38, 0.5, 3.3)
const TRACK_OFFSET_X: float = 1.16
const TRACK_CENTER_Y: float = 0.3
const TURN_RATE_DEGREES: float = 70.0
## Полуширина корпуса с гусеницами (2,1 / 2 + 0,38): по ней считается запас от стен.
const HULL_HALF_WIDTH: float = 1.35


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	super._ready()
	# Башня лежит в Tank.tscn для редактора; в бою красим её в цвет стороны.
	var turret: MeshInstance3D = get_node_or_null(^"Turret") as MeshInstance3D
	if turret != null:
		turret.material_override = _team_material()


## Танк шире пехоты: запас от стен и слот построения считаются по полуширине корпуса.
func get_body_radius() -> float:
	return HULL_HALF_WIDTH


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	super._physics_process(delta)
	if is_alive():
		_face_travel_direction(delta)


## Корпус следует за направлением движения; стоящий танк сохраняет поворот.
func _face_travel_direction(delta: float) -> void:
	var flat_velocity: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if flat_velocity.length_squared() < 0.04:
		return
	var desired_yaw: float = atan2(-flat_velocity.x, -flat_velocity.z)
	rotation.y = rotate_toward(
		rotation.y, desired_yaw, deg_to_rad(TURN_RATE_DEGREES) * delta
	)


func _build_primitive_body() -> void:
	if get_node_or_null(^"Body") == null:
		add_child(_box("Body", HULL_SIZE, HULL_CENTER, _team_material()))
	if get_node_or_null(^"Turret") == null:
		add_child(_box("Turret", TURRET_SIZE, TURRET_CENTER, _team_material()))
	if get_node_or_null(^"TrackLeft") == null:
		add_child(_box(
			"TrackLeft", TRACK_SIZE, Vector3(-TRACK_OFFSET_X, TRACK_CENTER_Y, 0.0), _track_material()
		))
	if get_node_or_null(^"TrackRight") == null:
		add_child(_box(
			"TrackRight", TRACK_SIZE, Vector3(TRACK_OFFSET_X, TRACK_CENTER_Y, 0.0), _track_material()
		))

	if get_node_or_null(^"CollisionShape3D") == null:
		var hull_shape: BoxShape3D = BoxShape3D.new()
		hull_shape.size = Vector3(2.1, 1.1, 3.1)
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = "CollisionShape3D"
		shape.shape = hull_shape
		shape.position = Vector3(0.0, 0.55, 0.0)
		add_child(shape)

	if get_node_or_null(^"SelectionRing") == null:
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 1.85
		torus.outer_radius = 2.05
		torus.rings = 32
		torus.ring_segments = 4
		torus.material = _ring_material()
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.name = "SelectionRing"
		ring.mesh = torus
		ring.position = Vector3(0.0, 0.05, 0.0)
		ring.visible = false
		add_child(ring)


func _box(node_name: String, size: Vector3, center: Vector3, material: Material) -> MeshInstance3D:
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = material
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = box_mesh
	instance.position = center
	return instance


func _track_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.12, 0.11)
	material.roughness = 1.0
	return material
