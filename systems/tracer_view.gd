class_name TracerView
extends MeshInstance3D
## Короткоживущие трассеры выстрелов. Только визуал: попадания считает `Unit`.
## Слушает `EventBus.shot_fired` и рисует отрезок от глаз стрелка до цели.
## Работает в `Pausable`, чтобы на тактической паузе симуляция и трассеры стояли.
##
## Производительность (M5): трассеры лежат в кольцевом буфере фиксированной ёмкости.
## Выстрел только пишет запись в буфер и ставит dirty-флаг, а `ImmediateMesh`
## пересобирается не чаще одного раза за физический кадр. Так 300 выстрелов/с
## стоят примерно столько же, сколько один: O(1) на выстрел и O(CAPACITY) на кадр,
## без роста аллокаций и без пересборки меша несколько раз за кадр.

const LIFETIME: float = 0.12
const PLAYER_COLOR: Color = Color(1.0, 0.86, 0.45)
const ENEMY_COLOR: Color = Color(1.0, 0.42, 0.25)
## Ёмкость кольцевого буфера: одновременно рисуется не больше CAPACITY трассеров.
## При переполнении вытесняется самый старый (при LIFETIME 0.12 с этого хватает
## с большим запасом: 512 трассеров — это ~4200 выстрелов/с).
const CAPACITY: int = 512

var _immediate: ImmediateMesh
var _material: StandardMaterial3D

## Кольцевой буфер: массивы создаются один раз, слоты переиспользуются.
## `_time_left[i] <= 0` означает свободный слот; истёкшие записи не удаляются
## сдвигом массива, а просто освобождают свой слот под следующую запись.
var _from: PackedVector3Array = PackedVector3Array()
var _to: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()
var _time_left: PackedFloat32Array = PackedFloat32Array()
## Куда писать следующую запись; после переполнения указывает на самый старый слот.
var _write_index: int = 0
var _active_count: int = 0
## Меш нужно пересобрать: выстрелы только поднимают флаг, сборка — в `_physics_process`.
var _dirty: bool = true
## Сколько раз меш реально пересобирался — для тестов на батчинг.
var _rebuilds: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_init_buffers()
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
	if _time_left.size() != CAPACITY:
		return
	# Тикаем только занятые слоты; истёкшие освобождаются на месте, без новых массивов.
	var expired: bool = false
	for index: int in CAPACITY:
		var time_left: float = _time_left[index]
		if time_left <= 0.0:
			continue
		time_left -= delta
		_time_left[index] = time_left
		if time_left <= 0.0:
			expired = true
			_active_count -= 1
	# Одна пересборка на кадр: либо пришли новые выстрелы, либо кто-то истёк.
	if _dirty or expired:
		_rebuild()


## Сколько трассеров сейчас на экране — для тестов.
func get_active_count() -> int:
	return _active_count


func _init_buffers() -> void:
	if _time_left.size() == CAPACITY:
		return
	_from.resize(CAPACITY)
	_to.resize(CAPACITY)
	_colors.resize(CAPACITY)
	_time_left.resize(CAPACITY)
	_write_index = 0
	_active_count = 0


func _on_shot_fired(shooter: Unit, _target: Unit, from_position: Vector3, to_position: Vector3) -> void:
	if shooter == null or _time_left.size() != CAPACITY:
		return
	var color: Color = PLAYER_COLOR if shooter.is_player() else ENEMY_COLOR
	# Кольцевая запись: при переполнении слот самого старого трассера переиспользуется.
	var slot: int = _write_index
	if _time_left[slot] <= 0.0:
		_active_count += 1
	_from[slot] = from_position
	_to[slot] = to_position
	_colors[slot] = color
	_time_left[slot] = LIFETIME
	_write_index = (slot + 1) % CAPACITY
	# Меш не трогаем: сборка одна на кадр в `_physics_process`.
	_dirty = true


func _rebuild() -> void:
	_dirty = false
	_rebuilds += 1
	if _immediate == null:
		return
	_immediate.clear_surfaces()
	if _active_count <= 0:
		return
	_immediate.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for index: int in CAPACITY:
		if _time_left[index] <= 0.0:
			continue
		_immediate.surface_set_color(_colors[index])
		_immediate.surface_add_vertex(_from[index])
		_immediate.surface_add_vertex(_to[index])
	_immediate.surface_end()
