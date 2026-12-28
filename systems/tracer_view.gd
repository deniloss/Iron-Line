class_name TracerView
extends MeshInstance3D
## Короткоживущие трассеры выстрелов. Только визуал: попадания считает `Unit`.
## Слушает `EventBus.shot_fired` и рисует отрезок от глаз стрелка до цели.
## Работает в `Pausable`, чтобы на тактической паузе симуляция и трассеры стояли.

const LIFETIME: float = 0.12
const PLAYER_COLOR: Color = Color(1.0, 0.86, 0.45)
const ENEMY_COLOR: Color = Color(1.0, 0.42, 0.25)

var _immediate: ImmediateMesh
var _material: StandardMaterial3D
var _tracers: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_immediate = ImmediateMesh.new()
	mesh = _immediate

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color.WHITE
	_material.vertex_color_use_as_albedo = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.no_depth_test = false

	EventBus.shot_fired.connect(_on_shot_fired)
	_rebuild()


func _exit_tree() -> void:
	if EventBus.shot_fired.is_connected(_on_shot_fired):
		EventBus.shot_fired.disconnect(_on_shot_fired)


func _physics_process(delta: float) -> void:
	if _tracers.is_empty():
		return
	for index: int in range(_tracers.size() - 1, -1, -1):
		var tracer: Dictionary = _tracers[index]
		tracer["time_left"] = float(tracer["time_left"]) - delta
		if float(tracer["time_left"]) <= 0.0:
			_tracers.remove_at(index)
	_rebuild()


## Сколько трассеров сейчас на экране — для тестов.
func get_active_count() -> int:
	return _tracers.size()


func _on_shot_fired(shooter: Unit, _target: Unit, from_position: Vector3, to_position: Vector3) -> void:
	if shooter == null:
		return
	var color: Color = PLAYER_COLOR if shooter.is_player() else ENEMY_COLOR
	_tracers.append({
		"from": from_position,
		"to": to_position,
		"color": color,
		"time_left": LIFETIME,
	})
	_rebuild()


func _rebuild() -> void:
	if _immediate == null:
		return
	_immediate.clear_surfaces()
	if _tracers.is_empty():
		return
	_immediate.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for tracer: Dictionary in _tracers:
		_immediate.surface_set_color(tracer["color"] as Color)
		_immediate.surface_add_vertex(tracer["from"] as Vector3)
		_immediate.surface_add_vertex(tracer["to"] as Vector3)
	_immediate.surface_end()
