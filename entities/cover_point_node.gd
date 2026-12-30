@tool
class_name CoverPointNode
extends Node3D
## M8: авторская разметка укрытия в сцене (бруствер, воронка, окоп, завал).
## В _ready создаёт CoverPoint и регистрирует в CoverIndex, в _exit_tree снимает.
## В редакторе показывает кольцо и флаг нормали; в игре гизмо удаляется.

@export var kind: CoverPoint.Kind = CoverPoint.Kind.BREASTWORK
@export_range(0.0, 1.0, 0.01) var quality: float = 0.60
@export_range(1, 8, 1) var capacity: int = 2
@export_range(0.3, 3.0, 0.05) var radius: float = 0.90
@export_range(10.0, 180.0, 1.0) var half_angle_degrees: float = 60.0
## Поворот нормали вокруг Y относительно «вперёд» узла (−Z), градусы.
@export_range(-180.0, 180.0, 1.0) var normal_yaw_degrees: float = 0.0

var _point: CoverPoint = null


func _ready() -> void:
	if Engine.is_editor_hint():
		_build_gizmo()
		return
	for child: Node in get_children():
		if child.name == &"Gizmo" or child.name == &"GizmoArrow":
			child.queue_free()
	_register()


func _exit_tree() -> void:
	if _point != null:
		CoverIndex.unregister(_point)
		_point = null


## Нормаль укрытия в мире: «вперёд» узла (−Z), повёрнутый на normal_yaw_degrees.
func get_normal_world() -> Vector3:
	var forward: Vector3 = -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	return forward.normalized().rotated(Vector3.UP, deg_to_rad(normal_yaw_degrees))


func get_cover_point() -> CoverPoint:
	return _point


func _register() -> void:
	if _point != null:
		return
	_point = CoverPoint.new()
	_point.kind = kind
	_point.position = global_position
	_point.normal = get_normal_world()
	_point.quality = clampf(quality, 0.0, 1.0)
	_point.capacity = capacity
	_point.radius = radius
	_point.half_angle_degrees = half_angle_degrees
	_point.persistent = true
	CoverIndex.register(_point)


func _build_gizmo() -> void:
	if get_node_or_null(^"Gizmo") != null:
		return
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.03
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.name = "Gizmo"
	mesh.mesh = disc
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.8, 0.2, 0.35)
	mesh.material_override = material
	mesh.position = Vector3(0.0, 0.05, 0.0)
	add_child(mesh)

	var arrow: BoxMesh = BoxMesh.new()
	arrow.size = Vector3(0.12, 0.05, radius)
	var arrow_mesh: MeshInstance3D = MeshInstance3D.new()
	arrow_mesh.name = "GizmoArrow"
	arrow_mesh.mesh = arrow
	arrow_mesh.material_override = material
	# Нормаль — «вперёд» и поворот normal_yaw_degrees; меш тянется по оси Z.
	arrow_mesh.rotation = Vector3(0.0, deg_to_rad(normal_yaw_degrees), 0.0)
	arrow_mesh.position = -arrow_mesh.basis.z * (radius * 0.5) + Vector3(0.0, 0.08, 0.0)
	add_child(arrow_mesh)
