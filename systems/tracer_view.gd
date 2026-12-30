class_name TracerView
extends MeshInstance3D
## Короткоживущие трассеры выстрелов. Только визуал: попадания считает `Unit`.
##
## M7: слушает `EventBus.shot_visual_requested` и рисует полёт от `from` до `to`
## за `travel_time` секунд: движущийся стрик + послесвечение 0,07 с на месте прилёта.
## Старый `EventBus.shot_fired` остаётся legacy-путём (ручной emit в M2 рисует линию
## 0,12 с); если он пришёл вслед за visual-запросом того же выстрела — пропускается,
## чтобы на один выстрел не было двух трассеров.
##
## Производительность (M5): трассеры лежат в кольцевом буфере фиксированной ёмкости.
## Выстрел только пишет запись в буфер и ставит dirty-флаг, а `ImmediateMesh`
## пересобирается не чаще одного раза за физический кадр. O(1) на выстрел,
## O(CAPACITY) на кадр, без временных массивов и роста аллокаций.
## Работает в `Pausable`, чтобы на тактической паузе трассеры стояли.

## Время жизни legacy-линии (старый `shot_fired`).
const LIFETIME: float = 0.12
## Послесвечение на месте прилёта: хвост догоняет голову, альфа гаснет.
const AFTERGLOW: float = 0.07
const PLAYER_COLOR: Color = Color(1.0, 0.86, 0.45)
const ENEMY_COLOR: Color = Color(1.0, 0.42, 0.25)
## Ёмкость кольцевого буфера: одновременно рисуется не больше CAPACITY трассеров.
## При переполнении вытесняется самый старый.
const CAPACITY: int = 512
## Мировая ширина ленты; на дистанции расширяется примерно до двух пикселей.
const MIN_WIDTH: float = 0.035
const PIXEL_WIDTH: float = 2.0
## Доля длины трассера, которую занимает стрик (с ограничениями в метрах).
const STREAK_RATIO: float = 0.25
const STREAK_MIN: float = 1.0
const STREAK_MAX: float = 4.0

var _immediate: ImmediateMesh
var _material: StandardMaterial3D

## Кольцевой буфер: массивы создаются один раз, слоты переиспользуются.
## `_flight[i] <= 0` означает свободный слот; истёкшие записи не сдвигают массив.
var _from: PackedVector3Array = PackedVector3Array()
var _to: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()
var _age: PackedFloat32Array = PackedFloat32Array()
var _flight: PackedFloat32Array = PackedFloat32Array()
## 1 — legacy-линия на LIFETIME, 0 — летящий трассер с послесвечением.
var _static: PackedByteArray = PackedByteArray()
## Куда писать следующую запись; после переполнения указывает на самый старый слот.
var _write_index: int = 0
var _active_count: int = 0
## Меш нужно пересобрать: выстрелы только поднимают флаг, сборка — в `_physics_process`.
var _dirty: bool = true
## Сколько раз меш реально пересобирался — для тестов на батчинг.
var _rebuilds: int = 0
## Дедупликация: visual-запрос выстрела, для которого ждём парный legacy `shot_fired`.
var _pending_shooter_id: int = 0
var _pending_shot_index: int = -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_init_buffers()
	_immediate = ImmediateMesh.new()
	mesh = _immediate
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color.WHITE
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.no_depth_test = false

	EventBus.shot_visual_requested.connect(_on_shot_visual_requested)
	EventBus.shot_fired.connect(_on_shot_fired)
	_rebuild()


func _exit_tree() -> void:
	if EventBus.shot_visual_requested.is_connected(_on_shot_visual_requested):
		EventBus.shot_visual_requested.disconnect(_on_shot_visual_requested)
	if EventBus.shot_fired.is_connected(_on_shot_fired):
		EventBus.shot_fired.disconnect(_on_shot_fired)


func _physics_process(delta: float) -> void:
	if _flight.size() != CAPACITY:
		return
	# Тикаем только занятые слоты; истёкшие освобождаются на месте, без новых массивов.
	var expired: bool = false
	for index: int in CAPACITY:
		if _flight[index] <= 0.0:
			continue
		_age[index] += delta
		var lifetime: float = _flight[index]
		if _static[index] == 0:
			lifetime += AFTERGLOW
		if _age[index] >= lifetime:
			_flight[index] = 0.0
			_active_count -= 1
			expired = true
	# Одна пересборка на кадр: либо пришли новые выстрелы, либо кто-то истёк.
	if _dirty or expired:
		_rebuild()


## Сколько трассеров сейчас на экране — для тестов.
func get_active_count() -> int:
	return _active_count


## Первый занятый слот с летящим (не legacy) трассером; -1, если такого нет.
func find_flight_slot() -> int:
	for index: int in CAPACITY:
		if _flight[index] > 0.0 and _static[index] == 0:
			return index
	return -1


## Позиция головы трассера в слоте — для тестов скорости полёта.
func get_head_position(slot: int) -> Vector3:
	if slot < 0 or slot >= CAPACITY or _flight[slot] <= 0.0:
		return Vector3.ZERO
	return _head_at(slot)


## Позиция хвоста стрика в слоте — для тестов длины стрика.
func get_tail_position(slot: int) -> Vector3:
	if slot < 0 or slot >= CAPACITY or _flight[slot] <= 0.0:
		return Vector3.ZERO
	return _tail_at(slot)


func _init_buffers() -> void:
	if _flight.size() == CAPACITY:
		return
	_from.resize(CAPACITY)
	_to.resize(CAPACITY)
	_colors.resize(CAPACITY)
	_age.resize(CAPACITY)
	_flight.resize(CAPACITY)
	_static.resize(CAPACITY)
	_write_index = 0
	_active_count = 0


## M7: полёт трассера. Точку прилёта уже посчитал `ShotGeometry` в `Unit._fire_at`.
func _on_shot_visual_requested(
	shooter: Unit,
	_target: Unit,
	from_position: Vector3,
	to_position: Vector3,
	_hit: bool,
	travel_time: float
) -> void:
	if shooter == null or _flight.size() != CAPACITY:
		return
	# Парный legacy `shot_fired` этого же выстрела рисовать не нужно.
	_pending_shooter_id = shooter.get_instance_id()
	_pending_shot_index = shooter.shots_fired
	_write_slot(shooter, from_position, to_position, maxf(travel_time, 0.001), false)


## Legacy M2: ручной emit рисует прежнюю линию на LIFETIME.
func _on_shot_fired(
	shooter: Unit, _target: Unit, from_position: Vector3, to_position: Vector3
) -> void:
	if shooter == null or _flight.size() != CAPACITY:
		return
	if (
		_pending_shot_index >= 0
		and shooter.get_instance_id() == _pending_shooter_id
		and shooter.shots_fired == _pending_shot_index
	):
		_pending_shot_index = -1
		_pending_shooter_id = 0
		return
	_write_slot(shooter, from_position, to_position, LIFETIME, true)


func _write_slot(
	shooter: Unit,
	from_position: Vector3,
	to_position: Vector3,
	flight_time: float,
	static_line: bool
) -> void:
	var slot: int = _write_index
	if _flight[slot] <= 0.0:
		_active_count += 1
	_from[slot] = from_position
	_to[slot] = to_position
	_colors[slot] = PLAYER_COLOR if shooter.is_player() else ENEMY_COLOR
	_age[slot] = 0.0
	_flight[slot] = flight_time
	_static[slot] = 1 if static_line else 0
	_write_index = (slot + 1) % CAPACITY
	# Меш не трогаем: сборка одна на кадр в `_physics_process`.
	_dirty = true


func _progress(index: int) -> float:
	if _flight[index] <= 0.0:
		return 0.0
	return clampf(_age[index] / _flight[index], 0.0, 1.0)


## 1 — трассер ещё летит/только прилетел, 0 — послесвечение погасло.
func _fade(index: int) -> float:
	if _static[index] == 1 or _flight[index] <= 0.0:
		return 1.0
	if _age[index] <= _flight[index]:
		return 1.0
	return 1.0 - clampf((_age[index] - _flight[index]) / AFTERGLOW, 0.0, 1.0)


func _head_at(index: int) -> Vector3:
	if _static[index] == 1:
		return _to[index]
	return _from[index].lerp(_to[index], _progress(index))


## Хвост стрика: отстаёт на длину стрика, после прилёта догоняет голову.
func _tail_at(index: int) -> Vector3:
	if _static[index] == 1:
		return _from[index]
	var length: float = _from[index].distance_to(_to[index])
	if length < 0.0001:
		return _from[index]
	var streak: float = clampf(STREAK_RATIO * length, STREAK_MIN, STREAK_MAX)
	var traveled: float = _progress(index) * length
	var tail_traveled: float = maxf(traveled - streak, 0.0)
	if _age[index] > _flight[index]:
		tail_traveled = lerpf(maxf(length - streak, 0.0), length, 1.0 - _fade(index))
	return _from[index].lerp(_to[index], tail_traveled / length)


func _rebuild() -> void:
	_dirty = false
	_rebuilds += 1
	if _immediate == null:
		return
	_immediate.clear_surfaces()
	if _active_count <= 0:
		return

	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var camera_position: Vector3 = camera.global_position if camera != null else Vector3.ZERO
	# Мировой размер одного пикселя на дистанции: ширина ленты не тоньше ~2 px.
	var pixel_scale: float = 0.0
	if camera != null:
		var viewport_height: float = get_viewport().get_visible_rect().size.y
		if viewport_height > 1.0:
			pixel_scale = 2.0 * tan(deg_to_rad(camera.fov) * 0.5) / viewport_height

	_immediate.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	for index: int in CAPACITY:
		if _flight[index] <= 0.0:
			continue
		var head: Vector3 = _head_at(index)
		var tail: Vector3 = _tail_at(index)
		var axis: Vector3 = head - tail
		if axis.length_squared() < 0.000001:
			continue
		var middle: Vector3 = (head + tail) * 0.5
		var width: float = MIN_WIDTH
		if pixel_scale > 0.0:
			width = maxf(MIN_WIDTH, PIXEL_WIDTH * middle.distance_to(camera_position) * pixel_scale)
		var to_camera: Vector3 = camera_position - middle
		var side: Vector3 = axis.cross(to_camera)
		if side.length_squared() < 0.000001:
			side = axis.cross(Vector3.UP)
		if side.length_squared() < 0.000001:
			side = Vector3.RIGHT
		side = side.normalized() * (width * 0.5)

		var fade: float = _fade(index)
		var base: Color = _colors[index]
		var head_color: Color = Color(base.r, base.g, base.b, fade)
		var tail_color: Color = Color(base.r * 0.3, base.g * 0.25, base.b * 0.2, fade * 0.2)
		if _static[index] == 1:
			# Legacy-линия: ровный цвет, как в M2/M5.
			head_color = base
			tail_color = Color(base.r * 0.7, base.g * 0.7, base.b * 0.7, 0.7)
		var tail_left: Vector3 = tail - side
		var tail_right: Vector3 = tail + side
		var head_right: Vector3 = head + side
		var head_left: Vector3 = head - side
		_immediate.surface_set_color(tail_color)
		_immediate.surface_add_vertex(tail_left)
		_immediate.surface_set_color(tail_color)
		_immediate.surface_add_vertex(tail_right)
		_immediate.surface_set_color(head_color)
		_immediate.surface_add_vertex(head_right)
		_immediate.surface_set_color(tail_color)
		_immediate.surface_add_vertex(tail_left)
		_immediate.surface_set_color(head_color)
		_immediate.surface_add_vertex(head_right)
		_immediate.surface_set_color(head_color)
		_immediate.surface_add_vertex(head_left)
	_immediate.surface_end()
