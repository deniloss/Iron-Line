@tool
class_name FieldGun
extends Unit
## Полевая пушка M3. Статична (move_speed = 0 в профиле), медленно доворачивает орудие
## (turn_speed_degrees), стреляет только в секторе fire_arc_degrees.
## Сектор и ствол — простые примитивы; сцена не обязательна.

const BODY_SIZE: Vector3 = Vector3(0.95, 0.55, 1.1)
const BODY_CENTER: Vector3 = Vector3(0.0, 0.3, 0.2)
const BARREL_LENGTH: float = 1.8
const BARREL_RADIUS: float = 0.11
const BARREL_CENTER: Vector3 = Vector3(0.0, 0.66, -0.8)


func _build_primitive_body() -> void:
	if get_node_or_null(^"Body") == null:
		var body_mesh: BoxMesh = BoxMesh.new()
		body_mesh.size = BODY_SIZE
		body_mesh.material = _team_material()
		var body: MeshInstance3D = MeshInstance3D.new()
		body.name = "Body"
		body.mesh = body_mesh
		body.position = BODY_CENTER
		add_child(body)
	if get_node_or_null(^"Barrel") == null:
		var barrel_mesh: CylinderMesh = CylinderMesh.new()
		barrel_mesh.top_radius = BARREL_RADIUS
		barrel_mesh.bottom_radius = BARREL_RADIUS
		barrel_mesh.height = BARREL_LENGTH
		barrel_mesh.radial_segments = 12
		var barrel_material: StandardMaterial3D = StandardMaterial3D.new()
		barrel_material.albedo_color = Color(0.3, 0.32, 0.3)
		barrel_material.roughness = 1.0
		barrel_mesh.material = barrel_material
		var barrel: MeshInstance3D = MeshInstance3D.new()
		barrel.name = "Barrel"
		barrel.mesh = barrel_mesh
		barrel.position = BARREL_CENTER
		barrel.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		add_child(barrel)

	if get_node_or_null(^"CollisionShape3D") == null:
		var body_shape: BoxShape3D = BoxShape3D.new()
		body_shape.size = Vector3(0.95, 0.8, 1.1)
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = "CollisionShape3D"
		shape.shape = body_shape
		shape.position = Vector3(0.0, 0.4, 0.2)
		add_child(shape)

	if get_node_or_null(^"SelectionRing") == null:
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 0.9
		torus.outer_radius = 1.05
		torus.rings = 24
		torus.ring_segments = 5
		torus.material = _ring_material()
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.name = "SelectionRing"
		ring.mesh = torus
		ring.position = Vector3(0.0, 0.05, 0.0)
		ring.visible = false
		add_child(ring)
