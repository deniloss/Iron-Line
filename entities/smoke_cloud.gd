class_name SmokeCloud
extends StaticBody3D
## Облако дыма M3: физически блокирует LOS-луч в обе стороны через слой 5 `smoke_los_blocker`.
## Строит цилиндр радиуса `radius` и высоты `height`; через `duration` секунд исчезает
## (`duration <= 0` — дым не рассеивается). Работает в `Pausable` и не блокирует движение.

const LAYER_SMOKE: int = 5
const GROUP_SMOKE: StringName = &"smoke_clouds"

@export var radius: float = 4.0
@export var height: float = 5.0
## Секунд до рассеивания; 0 — дым остаётся до удаления узла.
@export var duration: float = 20.0

var _life_left: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group(GROUP_SMOKE)
	collision_layer = 1 << (LAYER_SMOKE - 1)
	collision_mask = 0
	_life_left = duration
	_build_cloud()


func _physics_process(delta: float) -> void:
	if duration <= 0.0:
		return
	_life_left -= delta
	if _life_left <= 0.0:
		dissipate()


## Погасить дым сейчас: коллизия снимается сразу, узел удаляется в конце кадра.
func dissipate() -> void:
	if is_queued_for_deletion():
		return
	collision_layer = 0
	visible = false
	remove_from_group(GROUP_SMOKE)
	queue_free()


func _build_cloud() -> void:
	# Меши и коллизия уже лежат в SmokeCloud.tscn, чтобы дым был виден в редакторе.
	# При запуске переиспользуем их и обновляем по экспортируемым radius/height.
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var shape_node: CollisionShape3D = get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if shape_node == null:
		shape_node = CollisionShape3D.new()
		shape_node.name = "CollisionShape3D"
		add_child(shape_node)
	shape_node.shape = shape
	shape_node.position = Vector3(0.0, height * 0.5, 0.0)

	var cloud_mesh: CylinderMesh = CylinderMesh.new()
	cloud_mesh.top_radius = radius
	cloud_mesh.bottom_radius = radius
	cloud_mesh.height = height
	cloud_mesh.radial_segments = 24
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.74, 0.77, 0.8, 0.3)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloud_mesh.material = material
	var cloud: MeshInstance3D = get_node_or_null(^"SmokeMesh") as MeshInstance3D
	if cloud == null:
		cloud = MeshInstance3D.new()
		cloud.name = "SmokeMesh"
		add_child(cloud)
	cloud.mesh = cloud_mesh
	cloud.position = Vector3(0.0, height * 0.5, 0.0)
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
