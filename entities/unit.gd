@tool
class_name Unit
extends CharacterBody3D
## Юнит M1–M4: сторона, выделение, движение по приказам, бой и ручные способности.
## `UnitProfile` задаёт здоровье, скорость, оружие, дальность видимости, броню, связки гранат
## дымовые гранаты и сектор обстрела. Расчёт брони — в `simulation/armor_facing.gd`.
## Без профиля юнит остаётся «кубиком» M1: ходит, но не стреляет.
## Тело, коллизия, кольца выделения/видимости и полоска здоровья — примитивы,
## создаются в `_ready`, если их нет в сцене.
## `@tool` нужен, чтобы редактор вызывал геттеры прокси-полей «Характеристики»
## и показывал значения профиля в инспекторе. Игровая логика в редакторе отключена.

enum Team { PLAYER, ENEMY }

const GROUP_UNITS: StringName = &"units"
const LAYER_TERRAIN: int = 1
const LAYER_UNITS_PLAYER: int = 2
const LAYER_UNITS_ENEMY: int = 3
const LAYER_COVER_HARD: int = 4
const LAYER_SELECTABLE: int = 6

const BODY_RADIUS: float = 0.4
const BODY_HEIGHT: float = 1.6
const EYE_HEIGHT: float = 1.3
const TARGET_HEIGHT: float = 1.0
const HEALTH_BAR_HEIGHT: float = 2.05
const TARGET_SCAN_INTERVAL: float = 0.2
const DEFAULT_SIGHT_RANGE: float = 18.0
const SIGHT_RING_TUBE: float = 0.045
## Порог «точка пути пройдена» для промежуточных точек маршрута.
const PATH_POINT_RADIUS: float = 0.25
## M8.5: гравитация и прилипание к полу на Terrain3D (на плоских аренах не действуют).
const GRAVITY: float = 9.8
const FLOOR_SNAP: float = 0.4
## Проверка застревания: как часто смотрим прогресс и сколько метров считаем движением.
const STUCK_CHECK_INTERVAL: float = 0.7
const STUCK_MIN_PROGRESS: float = 0.08

@export var team: Team = Team.PLAYER
## Автоматически применять связку к ближнему танку. В сценарии M4 у своих штурмовиков
## выключено: игрок применяет связку командой G. У противника и в тестах M3 — включено.
@export var auto_use_satchel: bool = true
@export var profile: UnitProfile:
	get:
		return _profile
	set(value):
		_profile = value
		_sync_profile_references()
		if Engine.is_editor_hint():
			notify_property_list_changed()

@export_group("Характеристики")
## Прокси-поля: значения берутся из UnitProfile, WeaponProfile, SatchelProfile и ArmorProfile,
## поэтому видны и правятся прямо в инспекторе Unit. При изменении значения у экземпляра
## создаётся личная копия профиля (copy-on-write) — остальные юниты с тем же .tres не меняются.
@export var max_health: float:
	get:
		return _profile.max_health if _profile != null else _fallback_max_health
	set(value):
		if _profile == null:
			_fallback_max_health = maxf(value, 1.0)
			return
		if is_equal_approx(_profile.max_health, value):
			return
		_ensure_unique_profile()
		_profile.max_health = maxf(value, 1.0)

@export var move_speed: float:
	get:
		return _profile.move_speed if _profile != null else _fallback_move_speed
	set(value):
		if _profile == null:
			_fallback_move_speed = maxf(value, 0.0)
			return
		if is_equal_approx(_profile.move_speed, value):
			return
		_ensure_unique_profile()
		_profile.move_speed = maxf(value, 0.0)

@export var sight_range: float:
	get:
		return _get_number(_profile, &"sight_range", DEFAULT_SIGHT_RANGE)
	set(value):
		_set_profile_number(&"sight_range", maxf(value, 0.0))

@export var weapon_damage: float:
	get:
		return _get_number(_get_weapon_profile(), &"damage", 0.0)
	set(value):
		_set_weapon_number(&"damage", maxf(value, 0.0))

@export var weapon_range: float:
	get:
		return _get_number(_get_weapon_profile(), &"fire_range", 0.0)
	set(value):
		_set_weapon_number(&"fire_range", maxf(value, 0.0))

@export var weapon_interval: float:
	get:
		return _get_number(_get_weapon_profile(), &"shot_interval", 0.0)
	set(value):
		_set_weapon_number(&"shot_interval", maxf(value, 0.01))

@export var weapon_hit_chance: float:
	get:
		return _get_number(_get_weapon_profile(), &"hit_chance", 0.0)
	set(value):
		_set_weapon_number(&"hit_chance", clampf(value, 0.0, 1.0))

@export var weapon_suppression: float:
	get:
		return _get_number(_get_weapon_profile(), &"suppression", 0.0)
	set(value):
		_set_weapon_number(&"suppression", maxf(value, 0.0))

@export var weapon_penetration: float:
	get:
		return _get_number(_get_weapon_profile(), &"penetration", 0.0)
	set(value):
		_set_weapon_number(&"penetration", maxf(value, 0.0))

@export var satchel_charges: int:
	get:
		var satchel: SatchelProfile = _get_satchel_profile()
		return satchel.charges if satchel != null else 0
	set(value):
		var satchel: SatchelProfile = _get_satchel_profile()
		if satchel == null:
			return
		var next_count: int = maxi(value, 0)
		if satchel.charges == next_count:
			return
		_ensure_unique_profile()
		_profile.satchel.charges = next_count

@export var satchel_range: float:
	get:
		return _get_number(_get_satchel_profile(), &"use_range", 0.0)
	set(value):
		_set_satchel_number(&"use_range", maxf(value, 0.0))

@export var front_armor: float:
	get:
		return _get_number(_get_armor_profile(), &"front_armor", 0.0)
	set(value):
		_set_armor_number(&"front_armor", maxf(value, 0.0))

@export var side_armor: float:
	get:
		return _get_number(_get_armor_profile(), &"side_armor", 0.0)
	set(value):
		_set_armor_number(&"side_armor", maxf(value, 0.0))

@export var rear_armor: float:
	get:
		return _get_number(_get_armor_profile(), &"rear_armor", 0.0)
	set(value):
		_set_armor_number(&"rear_armor", maxf(value, 0.0))

@export var tracks_armor: float:
	get:
		return _get_number(_get_armor_profile(), &"tracks_armor", 0.0)
	set(value):
		_set_armor_number(&"tracks_armor", maxf(value, 0.0))

@export var turn_speed_degrees: float:
	get:
		return _get_number(_profile, &"turn_speed_degrees", 0.0)
	set(value):
		_set_profile_number(&"turn_speed_degrees", maxf(value, 0.0))

@export var fire_arc_degrees: float:
	get:
		return _get_number(_profile, &"fire_arc_degrees", 360.0)
	set(value):
		_set_profile_number(&"fire_arc_degrees", clampf(value, 10.0, 360.0))

@export_group("Движение")
## Зазор от стены до линии маршрута: юнит объезжает препятствие, а не идёт вплотную.
@export var route_clearance: float = 1.6
## На каком расстоянии от последней точки юнит считается пришедшим.
@export var arrival_radius: float = 0.5

var is_selected: bool = false
var health: float = 100.0
var suppression: float = 0.0
var mobility: float = 1.0
var shots_fired: int = 0
var last_shot_hit: bool = false
var last_hit_zone: int = -1
var last_damage_taken: float = 0.0
var satchel_charges_left: int = 0
var smoke_charges_left: int = 0
## Остаток комплектов лечения медика. 0 — юнит не медик либо комплекты кончились.
var medic_charges_left: int = 0
var target: Unit = null
## Отряд юнита (runtime, не @export): его выставляет `Squad` при привязке состава.
## `null` — юнит без отряда, ведёт себя по-старому (M1–M5).
var squad: Squad = null
## Номер слота в строю отряда (закреплён за бойцом); -1 — юнит вне отряда.
var slot_index: int = -1
## Ограничение скорости отрядом (runtime, не @export): INF — без ограничения.
## Ставит `Squad` при приказе (темп по самому медленному), сбрасывает при снятии приказа.
var speed_cap: float = INF
## S3: последний путь закончился не прибытием, а пропуском точки антизастреванием.
## Нужен сторожу отряда, чтобы отличить «дошли» от «сдались» (runtime, не @export).
var last_order_skipped: bool = false

var _dead: bool = false
var _profile: UnitProfile = null
var _fallback_max_health: float = 100.0
var _fallback_move_speed: float = 4.0
var _weapon: WeaponProfile = null
var _suppression_idle: float = 0.0
var _fire_cooldown: float = 0.0
var _target_scan_timer: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _ring: MeshInstance3D
var _sight_ring: MeshInstance3D
var _fire_arc: MeshInstance3D
var _orders: Array[Vector3] = []
## Текущий маршрут: коридор по навмешу, отжатый от стен и скруглённый (`NavPath`).
var _path: PackedVector3Array = PackedVector3Array()
var _path_index: int = 0
## Индексы в `_path`, где лежат точки приказов: по ним снимается очередь.
var _order_markers: PackedInt32Array = PackedInt32Array()
var _progress_timer: float = 0.0
var _progress_anchor: Vector3 = Vector3.ZERO
var _stuck_strikes: int = 0
var _satchel_scan_timer: float = 0.0
var _health_bar: HealthBar
## M7: «летящие» выстрелы. Урон и подавление применяются по прилёту трассера,
## а не в момент выстрела. Параллельные массивы вместо словарей: запись выстрела
## не аллоцирует объекты, а тик раз в физкадр идёт по уже выделенным слотам.
var _flying_targets: Array[Unit] = []
var _flying_times: PackedFloat32Array = PackedFloat32Array()
var _flying_hits: PackedByteArray = PackedByteArray()
var _flying_points: PackedVector3Array = PackedVector3Array()
## M8: защита укрытия, зафиксированная в момент выстрела (0..MAX_PROTECTION).
var _flying_cover: PackedFloat32Array = PackedFloat32Array()

## M8: «лежа» — пехота без свободного укрытия под подавлением.
var is_prone: bool = false
## M8: прогресс окапывания 0..1 (HUD и TrenchLayer).
var entrench_progress: float = 0.0
var _prone_timer: float = 0.0
var _prone_scan_timer: float = 0.0
var _entrench_idle: float = 0.0
var _entrench_tick_timer: float = 0.0


func _sync_profile_references() -> void:
	_weapon = _profile.weapon if _profile != null else null


## Личная копия профиля для этого экземпляра: прокси-поля правятся через неё,
## а исходный общий .tres (и другие юниты с ним) остаётся неизменным.
func _ensure_unique_profile() -> void:
	if _profile == null:
		return
	# Внешние .tres (weapon/satchel/armor) не копируются вместе с профилем даже
	# через duplicate(true) — дублируем их явно, иначе правка задела бы общий ресурс.
	var copy: UnitProfile = _profile.duplicate() as UnitProfile
	if copy.weapon != null:
		copy.weapon = copy.weapon.duplicate() as WeaponProfile
	if copy.satchel != null:
		copy.satchel = copy.satchel.duplicate() as SatchelProfile
	if copy.smoke != null:
		copy.smoke = copy.smoke.duplicate() as SmokeProfile
	if copy.armor != null:
		copy.armor = copy.armor.duplicate() as ArmorProfile
	copy.resource_local_to_scene = true
	profile = copy


func _get_weapon_profile() -> WeaponProfile:
	return _profile.weapon if _profile != null else null


func _get_satchel_profile() -> SatchelProfile:
	return _profile.satchel if _profile != null else null


func _get_armor_profile() -> ArmorProfile:
	return _profile.armor if _profile != null else null


func _get_number(source: Resource, field: StringName, fallback: float) -> float:
	if source == null:
		return fallback
	return float(source.get(field))


func _set_profile_number(field: StringName, value: float) -> void:
	if _profile == null or is_equal_approx(float(_profile.get(field)), value):
		return
	_ensure_unique_profile()
	_profile.set(field, value)


func _set_weapon_number(field: StringName, value: float) -> void:
	var weapon: WeaponProfile = _get_weapon_profile()
	if weapon == null or is_equal_approx(float(weapon.get(field)), value):
		return
	_ensure_unique_profile()
	_profile.weapon.set(field, value)


func _set_satchel_number(field: StringName, value: float) -> void:
	var satchel: SatchelProfile = _get_satchel_profile()
	if satchel == null or is_equal_approx(float(satchel.get(field)), value):
		return
	_ensure_unique_profile()
	_profile.satchel.set(field, value)


func _set_armor_number(field: StringName, value: float) -> void:
	var armor: ArmorProfile = _get_armor_profile()
	if armor == null or is_equal_approx(float(armor.get(field)), value):
		return
	_ensure_unique_profile()
	_profile.armor.set(field, value)


func _ready() -> void:
	# В редакторе выполняются только геттеры/сеттеры «Характеристик» (нужен @tool),
	# но не игровая инициализация сцены.
	if Engine.is_editor_hint():
		return
	process_mode = Node.PROCESS_MODE_PAUSABLE
	floor_max_angle = deg_to_rad(45.0)
	floor_snap_length = FLOOR_SNAP
	add_to_group(GROUP_UNITS)
	UnitIndex.invalidate()
	_apply_layers()
	_build_primitive_body()

	if profile != null:
		_weapon = profile.weapon
		if profile.satchel != null:
			satchel_charges_left = maxi(profile.satchel.charges, 0)
		if profile.smoke != null:
			smoke_charges_left = maxi(profile.smoke.charges, 0)
		medic_charges_left = maxi(profile.medic_charges, 0)
	health = max_health
	_rng.randomize()
	# Фаза скана цели у каждого юнита своя: иначе все 200 сканируют в одном
	# физическом шаге и кадр получает пик в десятки миллисекунд.
	_target_scan_timer = _rng.randf() * TARGET_SCAN_INTERVAL
	_satchel_scan_timer = _rng.randf() * TARGET_SCAN_INTERVAL

	var body: MeshInstance3D = get_node_or_null(^"Body") as MeshInstance3D
	if body != null:
		body.material_override = _team_material()
		# Пехота не отбрасывает тень: на 400 юнитах теневой проход — половина
		# стоимости кадра в 1080p (замер M5: 46 → 60 FPS). Танки и пушки тень
		# сохраняют: они крупные и её читают.
		if not is_armored():
			body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_ring = get_node_or_null(^"SelectionRing") as MeshInstance3D
	if _ring != null:
		_ring.material_override = _ring_material()
		_ring.visible = is_selected

	_build_health_bar()
	_build_sight_ring()
	_build_fire_arc()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	# Прилёты тикают даже у погибшего стрелка: пуля, выпущенная до смерти, ещё летит.
	if not _flying_times.is_empty():
		_tick_flying_shots(delta)
	if _dead:
		return
	_tick_suppression(delta)
	_tick_movement(delta)
	_tick_satchel(delta)
	_tick_combat(delta)
	_tick_prone(delta)
	_tick_entrench(delta)


## Движение по собственному маршруту: юнит идёт по точкам `_path`, которые уже
## отжаты от стен и скруглены, поэтому линия маршрута совпадает с реальным путём.
func _tick_movement(delta: float) -> void:
	# M8.5: на Terrain3D юнит следует за высотой. На плоских аренах (террейн не
	# задан) поведение прежнее — velocity.y = 0, ни одного лишнего move_and_slide.
	var on_terrain: bool = TerrainProbe.has_terrain()
	var vertical: float = 0.0
	if on_terrain:
		vertical = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	if _path.is_empty() or _orders.is_empty():
		velocity = Vector3(0.0, vertical, 0.0)
		if on_terrain and (not is_on_floor() or active_vertical(vertical)):
			move_and_slide()
		return

	var target: Vector3 = _path[_path_index]
	var to_target: Vector3 = target - global_position
	to_target.y = 0.0
	var is_last_point: bool = _path_index >= _path.size() - 1
	var arrive: float = arrival_radius if is_last_point else PATH_POINT_RADIUS
	if to_target.length() <= arrive:
		_advance_path_point()
		if _path.is_empty() or _orders.is_empty():
			return
		target = _path[_path_index]
		to_target = target - global_position
		to_target.y = 0.0

	var current_speed: float = get_current_move_speed()
	if current_speed <= 0.0 or to_target.length() < 0.001:
		velocity = Vector3(0.0, vertical, 0.0)
		if on_terrain and active_vertical(vertical):
			move_and_slide()
		return
	velocity = to_target.normalized() * current_speed + Vector3.UP * vertical
	move_and_slide()
	_track_progress(delta)


func active_vertical(vertical: float) -> bool:
	return absf(vertical) > 0.001


## Приказ движения. `queue = true` добавляет точку в очередь, иначе заменяет её.
## Маршрут пересчитывается сразу: на паузе это только чтение навигации.
func order_move(point: Vector3, queue: bool = false) -> void:
	if _dead:
		return
	# M8: приказ игрока важнее авто-состояния — боец встаёт сразу.
	set_prone(false)
	if queue:
		_orders.append(point)
	else:
		_orders.clear()
		_orders.append(point)
	_rebuild_path()
	EventBus.orders_changed.emit(self)


func clear_orders() -> void:
	_orders.clear()
	_path.clear()
	_order_markers.clear()
	_path_index = 0
	_stuck_strikes = 0
	speed_cap = INF
	last_order_skipped = false
	velocity = Vector3.ZERO
	EventBus.orders_changed.emit(self)


func get_orders() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(_orders)
	return copy


## Точки приказов без пути: используются для совместимости и отладки.
func get_route_points() -> Array[Vector3]:
	var points: Array[Vector3] = [global_position]
	points.append_array(_orders)
	return points


## Реальный маршрут для отрисовки: текущая позиция и оставшаяся часть `_path`.
## Первая точка — всегда позиция юнита, поэтому пройденный участок исчезает.
func get_display_path() -> Array[Vector3]:
	var points: Array[Vector3] = [global_position]
	if _path.is_empty():
		points.append_array(_orders)
		return points
	for index: int in range(_path_index, _path.size()):
		points.append(_path[index])
	return points


## Радиус тела для проверки свободного места; танк переопределяет под свой корпус.
func get_body_radius() -> float:
	return BODY_RADIUS


## Маршрут через все точки очереди: каждая нога считается от конца предыдущей.
func _rebuild_path() -> void:
	_path.clear()
	_order_markers.clear()
	_path_index = 0
	last_order_skipped = false
	if _orders.is_empty():
		return
	var world: World3D = get_world_3d()
	var from_point: Vector3 = global_position
	for index: int in _orders.size():
		var leg: PackedVector3Array = NavPath.build_route(
			world, from_point, _orders[index], route_clearance, get_body_radius()
		)
		# Первая точка ноги — конец предыдущей, второй раз её не добавляем.
		var start: int = 0 if _path.is_empty() else 1
		for point_index: int in range(start, leg.size()):
			_path.append(leg[point_index])
		_order_markers.append(_path.size() - 1)
		from_point = _orders[index]
	_progress_anchor = global_position
	_progress_timer = 0.0
	_stuck_strikes = 0


## Шаг по маршруту: снимаем пройденные приказы, в конце пути останавливаемся.
func _advance_path_point(skipped: bool = false) -> void:
	_path_index += 1
	var orders_changed: bool = false
	while not _order_markers.is_empty() and _path_index > _order_markers[0]:
		_orders.pop_front()
		_order_markers.remove_at(0)
		orders_changed = true
	if _path_index >= _path.size():
		_finish_path(skipped)
		return
	if orders_changed:
		EventBus.orders_changed.emit(self)


func _finish_path(skipped: bool = false) -> void:
	_path.clear()
	_order_markers.clear()
	_path_index = 0
	_stuck_strikes = 0
	speed_cap = INF
	last_order_skipped = skipped
	velocity = Vector3.ZERO
	if not _orders.is_empty():
		_orders.clear()
		EventBus.orders_changed.emit(self)


## Застревание: юнит упёрся в угол или его оттолкнули. Сначала пропускаем точку,
## затем пересчитываем путь от текущего места, в крайнем случае снимаем приказы.
func _track_progress(delta: float) -> void:
	_progress_timer += delta
	if _progress_timer < STUCK_CHECK_INTERVAL:
		return
	var moved: float = Vector2(
		global_position.x - _progress_anchor.x,
		global_position.z - _progress_anchor.z
	).length()
	_progress_timer = 0.0
	_progress_anchor = global_position
	if moved >= STUCK_MIN_PROGRESS:
		_stuck_strikes = 0
		return
	_stuck_strikes += 1
	if _stuck_strikes == 1:
		_advance_path_point(true)
	elif _stuck_strikes == 2:
		_rebuild_path()
	else:
		_stuck_strikes = 0
		clear_orders()


func is_player() -> bool:
	return team == Team.PLAYER


func is_alive() -> bool:
	return not _dead


func is_armored() -> bool:
	return profile != null and profile.armor != null


## Направление «вперёд» юнита по его повороту (в Godot вперёд — это -Z).
func get_forward_direction() -> Vector3:
	return -global_transform.basis.z


## Обездвижить юнита: скорость становится нулевой до конца боя (ремонта пока нет).
func disable_mobility() -> void:
	mobility = 0.0


func set_selected(value: bool) -> void:
	if is_selected == value:
		return
	is_selected = value
	if _ring != null:
		_ring.visible = value
	if _sight_ring != null:
		_sight_ring.visible = value


# --- M8: укрытие, «лежа», окапывание ---------------------------------------


## Защита этого юнита от огня `shooter`: max() автоматического «низкого луча»
## (геометрия terrain|cover_hard, уточнённая CoverSource) и авторских CoverPoint.
func get_cover_protection(shooter: Unit) -> float:
	if _dead or shooter == null or not is_instance_valid(shooter):
		return 0.0
	var from_points: float = CoverIndex.best_protection(global_position, shooter.global_position)
	var low_quality: float = 0.0
	if from_points < CoverSystem.MAX_PROTECTION:
		var direction: Vector3 = shooter.global_position - global_position
		direction.y = 0.0
		if direction.length_squared() < 0.0001:
			direction = Vector3.FORWARD
		direction = direction.normalized()
		var body_point: Vector3 = (
			global_position
			+ Vector3.UP * CoverSystem.LOW_RAY_HEIGHT
			+ direction * CoverSystem.LOW_RAY_OFFSET
		)
		var low: Dictionary = CoverSystem.low_ray(
			get_world_3d(), body_point, shooter.get_eye_position()
		)
		low_quality = float(low.get("quality", 0.0))
		if low_quality > 0.0:
			var collider: Object = low.get("collider") as Object
			low_quality = CoverSource.quality_of(collider, low_quality, shooter.global_position)
	return clampf(maxf(low_quality, from_points), 0.0, CoverSystem.MAX_PROTECTION)


func get_prone_hit_factor() -> float:
	return ProneState.HIT_FACTOR if is_prone else 1.0


func get_prone_damage_factor() -> float:
	return ProneState.DAMAGE_FACTOR if is_prone else 1.0


func get_prone_suppression_factor() -> float:
	return ProneState.SUPPRESSION_FACTOR if is_prone else 1.0


func get_prone_speed_factor() -> float:
	return ProneState.SPEED_FACTOR if is_prone else 1.0


## Лечь/встать. Приказ движения поднимает бойца сразу (см. order_move).
func set_prone(value: bool) -> void:
	if is_armored() or _dead:
		return
	if is_prone == value:
		return
	is_prone = value
	_prone_timer = 0.0
	_prone_scan_timer = ProneState.SCAN_INTERVAL
	_apply_prone_visual()


## Визуал без скелета: поворачиваем капсулу Body, коллизия остаётся вертикальной.
func _apply_prone_visual() -> void:
	var body: MeshInstance3D = get_node_or_null(^"Body") as MeshInstance3D
	if body == null:
		return
	if is_prone:
		body.rotation.x = deg_to_rad(78.0)
		body.position.y = 0.28
	else:
		body.rotation.x = 0.0
		body.position.y = BODY_HEIGHT * 0.5


func _tick_prone(delta: float) -> void:
	if is_armored():
		return
	if is_prone:
		_prone_timer += delta
	_prone_scan_timer -= delta
	if _prone_scan_timer > 0.0:
		return
	_prone_scan_timer = ProneState.SCAN_INTERVAL
	var threat: Vector3 = _prone_threat_point()
	var has_cover: bool = CoverIndex.has_free_cover(
		global_position, ProneState.SEARCH_RADIUS, threat, self
	)
	if is_prone:
		if not ProneState.should_stay(suppression, _prone_timer, has_cover):
			set_prone(false)
		return
	if ProneState.should_enter(suppression, has_cover, not _orders.is_empty()):
		set_prone(true)


func _prone_threat_point() -> Vector3:
	if target != null and is_instance_valid(target) and target.is_alive():
		return target.global_position
	return global_position + get_forward_direction() * 10.0


## Окапывание: пехота с лопатой, без приказа, на склоне ≤ 15°. Прогресс идёт
## в Unit, визуал и CoverPoint — TrenchLayer (сигнал `trench_progressed`).
func _tick_entrench(delta: float) -> void:
	if profile == null or not profile.has_shovel or is_armored():
		return
	if not _orders.is_empty() or not _path.is_empty():
		_entrench_idle = 0.0
		if entrench_progress > 0.0:
			entrench_progress = 0.0
		return
	_entrench_idle += delta
	if _entrench_idle < Entrenchment.IDLE_BEFORE_DIG:
		return
	var slope: float = TerrainProbe.slope_degrees_at(global_position)
	if not Entrenchment.can_dig(slope):
		return
	if entrench_progress <= 0.0:
		var layer: Node = get_tree().get_first_node_in_group(&"trench_layer")
		if layer != null and layer.has_method("get_progress_near"):
			entrench_progress = float(layer.call("get_progress_near", global_position, 1.5))
	var rate: float = Entrenchment.rate_per_second(
		profile.entrench_rate, slope, suppression
	)
	if rate <= 0.0:
		return
	var before: float = entrench_progress
	entrench_progress = clampf(entrench_progress + rate * delta, 0.0, 1.0)
	if floori(entrench_progress * 10.0) > floori(before * 10.0) or (
		entrench_progress >= 1.0 and before < 1.0
	):
		EventBus.trench_progressed.emit(self, entrench_progress)


# --- Бой и подавление (M2) -------------------------------------------------


## Точка глаз юнита — начало луча видимости и выстрела.
func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, EYE_HEIGHT, 0.0)


## Точка, в которую целится противник. Лежащий ниже (M8).
func get_target_point() -> Vector3:
	if is_prone:
		return global_position + Vector3(0.0, ProneState.TARGET_HEIGHT, 0.0)
	return global_position + Vector3(0.0, TARGET_HEIGHT, 0.0)


## Дальность видимости вражеских юнитов из UnitProfile; без профиля — базовая.
func get_sight_range() -> float:
	if profile != null:
		return maxf(profile.sight_range, 0.0)
	return DEFAULT_SIGHT_RANGE


## Виден ли противник: он жив, не дальше дальности видимости и не за укрытием.
func can_see(other: Unit) -> bool:
	if other == null or not other.is_alive():
		return false
	if _flat_distance_to(other) > get_sight_range():
		return false
	return LineOfSight.has_line_of_sight(
		get_world_3d(), get_eye_position(), other.get_target_point()
	)


## Итоговая вероятность попадания с учётом подавления (0–1).
func get_hit_chance() -> float:
	if _weapon == null:
		return 0.0
	return clampf(_weapon.hit_chance * SuppressionSystem.accuracy_factor(suppression), 0.0, 1.0)


## Уровень пробития оружия этого юнита (для расчёта урона по цели).
func get_penetration() -> float:
	if _weapon == null:
		return 0.0
	return maxf(_weapon.penetration, 0.0)


## Текущая скорость движения с учётом подавления и ограничения темпа отряда.
func get_current_move_speed() -> float:
	var current_speed: float = (
		move_speed
		* SuppressionSystem.speed_factor(suppression)
		* clampf(mobility, 0.0, 1.0)
	)
	current_speed *= get_prone_speed_factor()
	return minf(current_speed, speed_cap)


## Скорость для темпа отряда: `move_speed` с учётом обездвиживания, но без
## подавления. Иначе один подавленный боец застопорил бы весь отряд.
func get_pace_speed() -> float:
	return move_speed * clampf(mobility, 0.0, 1.0)


func add_suppression(amount: float) -> void:
	if _dead:
		return
	suppression = SuppressionSystem.add(suppression, amount)
	_suppression_idle = 0.0


## Есть ли у юнита заряд связки для этой цели: короткая дистанция, чужой танк, ещё на ходу.
func can_use_satchel(other: Unit) -> bool:
	if _dead or profile == null or profile.satchel == null:
		return false
	if satchel_charges_left <= 0:
		return false
	if other == null or not is_instance_valid(other) or not other.is_alive():
		return false
	if other == self or other.team == team:
		return false
	if not other.is_armored() or other.mobility <= 0.0:
		return false
	return _flat_distance_to(other) <= profile.satchel.use_range


## Потратить одну связку: цель теряет мобильность. Возвращает false, если применять нечего.
func use_satchel(other: Unit) -> bool:
	if not can_use_satchel(other):
		return false
	satchel_charges_left -= 1
	other.disable_mobility()
	EventBus.satchel_used.emit(self, other)
	return true


## Ближайший подходящий для связки чужой танк; `null`, если цели нет.
func find_satchel_target() -> Unit:
	if _dead or profile == null or profile.satchel == null or satchel_charges_left <= 0:
		return null
	var nearest: Unit = null
	var best_distance: float = INF
	var reach: float = profile.satchel.use_range
	for other: Unit in UnitIndex.query(global_position, reach, _opposing_team()):
		if other == self:
			continue
		if not can_use_satchel(other):
			continue
		var distance: float = _flat_distance_to(other)
		if distance < best_distance:
			best_distance = distance
			nearest = other
	return nearest


## Ручная команда G: потратить связку на ближайший подходящий танк.
func use_satchel_nearby() -> bool:
	var nearest: Unit = find_satchel_target()
	if nearest == null:
		return false
	return use_satchel(nearest)


## Автоприменение связки: рядом есть чужой танк на ходу в пределах короткой дистанции.
## Скан идёт тактом `TARGET_SCAN_INTERVAL`, а не каждый кадр: это главный
## горячий путь при 100–200 юнитах.
func _tick_satchel(delta: float) -> void:
	if not auto_use_satchel:
		return
	_satchel_scan_timer -= delta
	if _satchel_scan_timer > 0.0:
		return
	_satchel_scan_timer = TARGET_SCAN_INTERVAL
	use_satchel_nearby()


## Можно ли бросить дым в точку: есть заряд, профиль дыма и точка в радиусе броска.
func can_throw_smoke_at(point: Vector3) -> bool:
	if _dead or profile == null or profile.smoke == null or smoke_charges_left <= 0:
		return false
	var offset: Vector2 = Vector2(global_position.x - point.x, global_position.z - point.z)
	return offset.length() <= profile.smoke.throw_range


## Ручная команда F: потратить дымовую гранату и поставить облако в точке на земле.
## Облако добавляется соседом юнита (на той же арене) и живёт в Pausable.
func throw_smoke(point: Vector3) -> bool:
	if not can_throw_smoke_at(point) or not is_inside_tree():
		return false
	var parent: Node = get_parent()
	if parent == null:
		return false
	smoke_charges_left -= 1
	var cloud: SmokeCloud = SmokeCloud.new()
	cloud.name = "SmokeCloud"
	cloud.radius = profile.smoke.radius
	cloud.height = profile.smoke.height
	cloud.duration = profile.smoke.duration
	parent.add_child(cloud)
	cloud.global_position = Vector3(point.x, 0.0, point.z)
	EventBus.smoke_deployed.emit(self, cloud)
	return true


## Урон. Для бронированного юнита зона считается по направлению на источник
## (`source`), затем проверяются броня и рикошет. `armor_roll` — необязательный бросок
## 0..1 для тестов (-1 — случайный); он же используется для шанса гусениц и рикошета лба.
func take_damage(amount: float, source: Unit = null, armor_roll: float = -1.0) -> void:
	if _dead or amount <= 0.0:
		return
	var final_amount: float = amount
	last_hit_zone = -1
	if profile != null and profile.armor != null:
		if source != null and is_instance_valid(source) and source != self:
			var roll: float = armor_roll if armor_roll >= 0.0 else _rng.randf()
			last_hit_zone = ArmorFacing.resolve_zone(
				get_forward_direction(),
				source.global_position - global_position,
				profile.armor,
				roll
			)
			# is_ricochet: не пробита броня зоны или пробитый лоб попал под
			# жёсткий 25%-шанс рикошета FRONT_RICOCHET_CHANCE (см. armor_facing.gd).
			if ArmorFacing.is_ricochet(
				last_hit_zone, profile.armor, source.get_penetration(), roll
			):
				final_amount = 0.0
			elif last_hit_zone == ArmorFacing.Zone.TRACKS:
				disable_mobility()
				final_amount = 0.0
			else:
				final_amount = amount
	last_damage_taken = final_amount
	if final_amount <= 0.0:
		return
	health = maxf(health - final_amount, 0.0)
	_reveal_health_bar()
	EventBus.unit_damaged.emit(self, final_amount)
	if health <= 0.0:
		# Медик своего отряда тратит комплект и поднимает бойца на 25 % здоровья.
		# Себя медик не спасает: Squad.try_medic_save исключает самого пациента.
		if squad != null and is_instance_valid(squad) and squad.try_medic_save(self):
			_reveal_health_bar()
			return
		_die()


func _tick_suppression(delta: float) -> void:
	if suppression <= 0.0:
		return
	_suppression_idle += delta
	if _suppression_idle < _recovery_delay():
		return
	suppression = SuppressionSystem.recover(suppression, delta, _recovery_rate())


func _recovery_delay() -> float:
	if profile != null:
		return profile.suppression_recovery_delay
	return SuppressionSystem.DEFAULT_RECOVERY_DELAY


func _recovery_rate() -> float:
	if profile != null:
		return profile.suppression_recovery_rate
	return SuppressionSystem.DEFAULT_RECOVERY_RATE


func _tick_combat(delta: float) -> void:
	if _weapon == null:
		return
	_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
	_target_scan_timer -= delta
	if target != null and not is_instance_valid(target):
		target = null
	if _target_scan_timer <= 0.0:
		_target_scan_timer = TARGET_SCAN_INTERVAL
		# Пригодность цели (дальность, видимость, сектор) перепроверяем тактом,
		# а не каждый физический кадр: иначе один луч LOS на юнита в кадре.
		if target != null and not _can_engage(target):
			target = null
		if target == null:
			target = _find_target()
	if target == null:
		return
	_traverse_toward(target, delta)
	if _fire_cooldown <= 0.0 and _in_fire_arc(target):
		_fire_at(target)


## Медленный доворот орудия на цель: скорость из `UnitProfile.turn_speed_degrees`.
func _traverse_toward(other: Unit, delta: float) -> void:
	if profile == null or profile.turn_speed_degrees <= 0.0:
		return
	var direction: Vector3 = other.global_position - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		return
	var desired_yaw: float = atan2(-direction.x, -direction.z)
	var max_step: float = deg_to_rad(profile.turn_speed_degrees) * delta
	rotation.y = rotate_toward(rotation.y, desired_yaw, max_step)


## Цель в секторе обстрела? Для профилей с `fire_arc_degrees = 360` — всегда да.
func _in_fire_arc(other: Unit) -> bool:
	if profile == null or profile.fire_arc_degrees >= 360.0:
		return true
	var angle_degrees: float = ArmorFacing.angle_from_front(
		get_forward_direction(), other.global_position - global_position
	)
	return angle_degrees <= profile.fire_arc_degrees * 0.5 + 0.001


## Цель годна, если она жива, чужой стороны, видна и в дальности оружия.
func _can_engage(other: Unit) -> bool:
	PerfCounters.engage_checks += 1
	if _weapon == null or other == null or other == self or not other.is_alive():
		return false
	if other.team == team:
		return false
	if _flat_distance_to(other) > _weapon.fire_range:
		return false
	return can_see(other)


## Ближайший видимый противник в дальности оружия; `null`, если такого нет.
func _find_target() -> Unit:
	PerfCounters.target_scans += 1
	var best: Unit = null
	var best_distance_squared: float = INF
	var reach: float = minf(_weapon.fire_range, get_sight_range())
	var reach_squared: float = reach * reach
	var origin: Vector3 = global_position
	for other: Unit in UnitIndex.query(origin, reach, _opposing_team()):
		PerfCounters.candidate_checks += 1
		if other == self:
			continue
		var dx: float = other.global_position.x - origin.x
		var dz: float = other.global_position.z - origin.z
		var distance_squared: float = dx * dx + dz * dz
		if distance_squared > reach_squared or distance_squared >= best_distance_squared:
			continue
		if not other.is_alive() or not can_see(other):
			continue
		best = other
		best_distance_squared = distance_squared
	return best


## Сторона противника для запросов к индексу: `Unit.Team` — 0 и 1.
func _opposing_team() -> int:
	return 1 - int(team)


func _flat_distance_to(other: Unit) -> float:
	return Vector2(
		global_position.x - other.global_position.x,
		global_position.z - other.global_position.z
	).length()


func _fire_at(enemy: Unit) -> void:
	_fire_cooldown = maxf(_weapon.shot_interval, 0.01)
	shots_fired += 1
	# M8: защита укрытия и «лежа» фиксируются в момент выстрела вместе с броском.
	var cover: float = enemy.get_cover_protection(self)
	var hit_chance: float = (
		get_hit_chance()
		* CoverSystem.hit_factor(cover)
		* enemy.get_prone_hit_factor()
	)
	# Бросок попадания остаётся единственным и в момент выстрела — это источник истины.
	var hit: bool = _rng.randf() < hit_chance
	last_shot_hit = hit
	var from_position: Vector3 = get_eye_position()
	var aim: Vector3 = enemy.get_target_point()
	var impact: Vector3 = ShotGeometry.resolve_impact(
		get_world_3d(), from_position, aim, enemy.global_position, hit, shots_fired
	)
	var flight_time: float = ShotGeometry.travel_time(from_position, impact)
	EventBus.shot_visual_requested.emit(
		self, enemy, from_position, impact, hit, flight_time
	)
	# Legacy-сигнал M2: те же 4 аргумента, что и раньше; `to` — снимок прицела.
	EventBus.shot_fired.emit(self, enemy, from_position, aim)
	_queue_flying_shot(enemy, flight_time, hit, impact, cover)


## Кладёт выстрел в очередь «летящих»: урон/подавление ждут прилёта.
## `cover` — защита цели в момент выстрела (M8), летит вместе с пулей.
func _queue_flying_shot(
	victim: Unit, flight_time: float, hit: bool, point: Vector3, cover: float = 0.0
) -> void:
	_flying_targets.append(victim)
	_flying_times.append(flight_time)
	_flying_hits.append(1 if hit else 0)
	_flying_points.append(point)
	_flying_cover.append(clampf(cover, 0.0, CoverSystem.MAX_PROTECTION))


## Тик прилётов. Цель могла умереть/исчезнуть — тогда урон не применяется,
## но событие прилёта публикуется: на точку позже лягут эффекты на земле.
func _tick_flying_shots(delta: float) -> void:
	var index: int = 0
	while index < _flying_times.size():
		var time_left: float = _flying_times[index] - delta
		if time_left > 0.0:
			_flying_times[index] = time_left
			index += 1
			continue
		var victim: Unit = _flying_targets[index]
		var hit: bool = _flying_hits[index] != 0
		var point: Vector3 = _flying_points[index]
		var damage: float = _weapon.damage if _weapon != null else 0.0
		var suppression: float = _weapon.suppression if _weapon != null else 0.0
		var cover: float = _flying_cover[index] if index < _flying_cover.size() else 0.0
		_remove_flying_shot(index)
		if is_instance_valid(victim) and victim.is_alive():
			if hit:
				damage *= (
					CoverSystem.damage_factor(cover, victim.is_armored())
					* victim.get_prone_damage_factor()
				)
				victim.take_damage(damage, self)
			suppression *= (
				CoverSystem.suppression_factor(cover)
				* victim.get_prone_suppression_factor()
			)
			victim.add_suppression(suppression)
		EventBus.shot_impacted.emit(
			self, victim if is_instance_valid(victim) else null, point, hit
		)
	if _dead and _flying_times.is_empty():
		set_physics_process(false)


## Удаление из параллельных массивов перестановкой последнего элемента: O(1), без сдвигов.
func _remove_flying_shot(index: int) -> void:
	var last: int = _flying_times.size() - 1
	if index != last:
		_flying_targets[index] = _flying_targets[last]
		_flying_times[index] = _flying_times[last]
		_flying_hits[index] = _flying_hits[last]
		_flying_points[index] = _flying_points[last]
		_flying_cover[index] = _flying_cover[last]
	_flying_targets.resize(last)
	_flying_times.resize(last)
	_flying_hits.resize(last)
	_flying_points.resize(last)
	_flying_cover.resize(last)


func _reveal_health_bar() -> void:
	if _health_bar == null:
		return
	# M7: у бойца отряда своя шкала — полоса маркера отряда (живые/состав).
	# Индивидуальный HealthBar ему не показываем, иначе на экране две шкалы
	# разного смысла. В FrontlineArena (юниты без squad) поведение M2/M4 прежнее.
	if squad != null and is_instance_valid(squad):
		return
	_health_bar.visible = true
	_health_bar.set_ratio(health / max_health if max_health > 0.0 else 0.0)


func _die() -> void:
	if _dead:
		return
	_dead = true
	health = 0.0
	target = null
	velocity = Vector3.ZERO
	clear_orders()
	set_selected(false)
	if _health_bar != null:
		_health_bar.visible = false
	remove_from_group(GROUP_UNITS)
	UnitIndex.invalidate()
	collision_layer = 0
	collision_mask = 0
	visible = false
	# Если в воздухе ещё есть свои выстрелы, тик прилётов продолжается (см. `_physics_process`).
	if _flying_times.is_empty():
		set_physics_process(false)
	EventBus.unit_died.emit(self)


func _build_health_bar() -> void:
	_health_bar = get_node_or_null(^"HealthBar") as HealthBar
	if _health_bar == null:
		_health_bar = HealthBar.new()
		_health_bar.name = "HealthBar"
		add_child(_health_bar)
	_health_bar.position = Vector3(0.0, HEALTH_BAR_HEIGHT, 0.0)
	_health_bar.set_ratio(1.0)
	_health_bar.visible = false


## Круг радиуса видимости вокруг юнита. Виден только у выбранного юнита.
func _build_sight_ring() -> void:
	_sight_ring = get_node_or_null(^"SightRangeRing") as MeshInstance3D
	if _sight_ring == null:
		_sight_ring = MeshInstance3D.new()
		_sight_ring.name = "SightRangeRing"
		_sight_ring.position = Vector3(0.0, 0.06, 0.0)
		add_child(_sight_ring)
	_sight_ring.mesh = _make_sight_ring_mesh(get_sight_range())
	_sight_ring.material_override = _sight_ring_material()
	_sight_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sight_ring.visible = is_selected


func _make_sight_ring_mesh(radius: float) -> TorusMesh:
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = maxf(radius - SIGHT_RING_TUBE, 0.01)
	torus.outer_radius = maxf(radius + SIGHT_RING_TUBE, torus.inner_radius + 0.01)
	torus.rings = 128
	torus.ring_segments = 3
	return torus


func _sight_ring_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.68, 0.86, 1.0, 0.42)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	return material


## Видимый сектор обстрела на земле: строится для профилей с `fire_arc_degrees < 360`.
## Сектор — дочерний узел юнита, поэтому поворачивается вместе с ним.
func _build_fire_arc() -> void:
	if profile == null or _weapon == null or profile.fire_arc_degrees >= 360.0:
		return
	var arc: MeshInstance3D = get_node_or_null(^"FireArc") as MeshInstance3D
	if arc == null:
		arc = MeshInstance3D.new()
		arc.name = "FireArc"
		add_child(arc)
	arc.position = Vector3(0.0, 0.07, 0.0)
	arc.mesh = _make_fire_arc_mesh(
		profile.fire_arc_degrees,
		_weapon.fire_range,
		_fire_arc_material(Color(1.0, 0.62, 0.3, 0.09)),
		_fire_arc_material(Color(1.0, 0.7, 0.38, 0.65))
	)
	arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire_arc = arc


func _make_fire_arc_mesh(
	arc_degrees: float, radius: float, fill_material: Material, line_material: Material
) -> ImmediateMesh:
	var mesh: ImmediateMesh = ImmediateMesh.new()
	var half_angle: float = deg_to_rad(clampf(arc_degrees, 1.0, 359.0) * 0.5)
	var segments: int = maxi(2, int(ceil(arc_degrees / 5.0)))
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fill_material)
	var previous: Vector3 = _fire_arc_point(-half_angle, radius)
	for index: int in range(1, segments + 1):
		var angle: float = -half_angle + 2.0 * half_angle * float(index) / float(segments)
		var next_point: Vector3 = _fire_arc_point(angle, radius)
		mesh.surface_add_vertex(Vector3.ZERO)
		mesh.surface_add_vertex(previous)
		mesh.surface_add_vertex(next_point)
		previous = next_point
	mesh.surface_end()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, line_material)
	mesh.surface_add_vertex(Vector3.ZERO)
	mesh.surface_add_vertex(_fire_arc_point(-half_angle, radius))
	mesh.surface_add_vertex(Vector3.ZERO)
	mesh.surface_add_vertex(_fire_arc_point(half_angle, radius))
	var arc_previous: Vector3 = _fire_arc_point(-half_angle, radius)
	for index: int in range(1, segments + 1):
		var angle: float = -half_angle + 2.0 * half_angle * float(index) / float(segments)
		var arc_next: Vector3 = _fire_arc_point(angle, radius)
		mesh.surface_add_vertex(arc_previous)
		mesh.surface_add_vertex(arc_next)
		arc_previous = arc_next
	mesh.surface_end()
	return mesh


func _fire_arc_point(angle: float, radius: float) -> Vector3:
	return Vector3(sin(angle) * radius, 0.0, -cos(angle) * radius)


func _fire_arc_material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = false
	return material


func _apply_layers() -> void:
	var unit_layer: int = LAYER_UNITS_PLAYER if team == Team.PLAYER else LAYER_UNITS_ENEMY
	collision_layer = (1 << (unit_layer - 1)) | (1 << (LAYER_SELECTABLE - 1))
	# Юнит упирается в землю, препятствия и других юнитов. Дым (слой 5) и `selectable` (слой 6)
	# физически не блокируют: дым режет только линию видимости, `selectable` нужен для луча выбора.
	collision_mask = (
		(1 << (LAYER_TERRAIN - 1))
		| (1 << (LAYER_UNITS_PLAYER - 1))
		| (1 << (LAYER_UNITS_ENEMY - 1))
		| (1 << (LAYER_COVER_HARD - 1))
	)


func _build_primitive_body() -> void:
	if get_node_or_null(^"Body") == null:
		var body_mesh: CapsuleMesh = CapsuleMesh.new()
		body_mesh.radius = BODY_RADIUS
		body_mesh.height = BODY_HEIGHT
		# Низкополигональная капсула: юнит с высоты камеры мелкий, а дефолтные
		# 64 сегмента дают около тысячи треугольников на пехотинца (замер M5).
		body_mesh.radial_segments = 16
		body_mesh.rings = 4
		body_mesh.material = _team_material()
		var body_instance: MeshInstance3D = MeshInstance3D.new()
		body_instance.name = "Body"
		body_instance.mesh = body_mesh
		body_instance.position = Vector3(0.0, BODY_HEIGHT * 0.5, 0.0)
		add_child(body_instance)

	if get_node_or_null(^"CollisionShape3D") == null:
		var capsule: CapsuleShape3D = CapsuleShape3D.new()
		capsule.radius = BODY_RADIUS
		capsule.height = BODY_HEIGHT
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = "CollisionShape3D"
		shape.shape = capsule
		shape.position = Vector3(0.0, BODY_HEIGHT * 0.5, 0.0)
		add_child(shape)

	if get_node_or_null(^"SelectionRing") == null:
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 0.55
		torus.outer_radius = 0.72
		torus.rings = 24
		torus.ring_segments = 6
		torus.material = _ring_material()
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.name = "SelectionRing"
		ring.mesh = torus
		ring.position = Vector3(0.0, 0.05, 0.0)
		ring.visible = false
		add_child(ring)


func _team_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.5, 0.58) if is_player() else Color(0.55, 0.3, 0.28)
	material.roughness = 1.0
	return material


func _ring_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.98, 0.86, 0.45)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = false
	return material
