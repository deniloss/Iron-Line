class_name HealthBar
extends Node3D
## Полоска здоровья над юнитом. Создаётся и показывается только после первого урона.
## Квады смотрят на камеру через billboard-материал; сам юнит её не ищет.

const BAR_WIDTH: float = 0.9
const BAR_HEIGHT: float = 0.1
const FILL_HEIGHT: float = 0.065

var _fill: MeshInstance3D
var _fill_mesh: QuadMesh
var _ratio: float = 1.0


func _ready() -> void:
	_build()
	visible = false


## Доля здоровья 0–1. Полоска растёт от левого края и меняет цвет на красный.
func set_ratio(value: float) -> void:
	_ratio = clampf(value, 0.0, 1.0)
	if _fill == null:
		return
	_fill_mesh.size = Vector2(maxf(BAR_WIDTH * _ratio, 0.001), FILL_HEIGHT)
	_fill.position.x = -BAR_WIDTH * 0.5 + BAR_WIDTH * _ratio * 0.5
	var color: Color = Color(0.4, 0.82, 0.38).lerp(Color(0.93, 0.24, 0.18), 1.0 - _ratio)
	(_fill.material_override as StandardMaterial3D).albedo_color = color


func get_ratio() -> float:
	return _ratio


func _build() -> void:
	var background_mesh: QuadMesh = QuadMesh.new()
	background_mesh.size = Vector2(BAR_WIDTH, BAR_HEIGHT)
	var background: MeshInstance3D = _quad(background_mesh, Color(0.04, 0.04, 0.04))
	background.name = "Background"
	add_child(background)

	_fill_mesh = QuadMesh.new()
	_fill_mesh.size = Vector2(BAR_WIDTH * _ratio, FILL_HEIGHT)
	_fill = _quad(_fill_mesh, Color(0.4, 0.82, 0.38))
	_fill.name = "Fill"
	_fill.position = Vector3(0.0, 0.0, 0.002)
	add_child(_fill)


func _quad(mesh: QuadMesh, color: Color) -> MeshInstance3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance
