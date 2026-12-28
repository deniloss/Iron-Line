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
var target: Unit = null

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
var _agent: NavigationAgent3D
var _orders: Array[Vector3] = []
var _health_bar: HealthBar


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
	add_to_group(GROUP_UNITS)
	_apply_layers()
	_build_primitive_body()

	if profile != null:
		_weapon = profile.weapon
		if profile.satchel != null:
			satchel_charges_left = maxi(profile.satchel.charges, 0)
		if profile.smoke != null:
			smoke_charges_left = maxi(profile.smoke.charges, 0)
	health = max_health
	_rng.randomize()

	var body: MeshInstance3D = get_node_or_null(^"Body") as MeshInstance3D
	if body != null:
		body.material_override = _team_material()

	_ring = get_node_or_null(^"SelectionRing") as MeshInstance3D
	if _ring != null:
		_ring.material_override = _ring_material()
		_ring.visible = is_selected

	_agent = get_node_or_null(^"NavigationAgent3D") as NavigationAgent3D
	if _agent == null:
		_agent = NavigationAgent3D.new()
		_agent.name = "NavigationAgent3D"
		add_child(_agent)
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.6
	_agent.radius = BODY_RADIUS

	_build_health_bar()
	_build_sight_ring()
	_build_fire_arc()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _dead:
		return
	_tick_suppression(delta)
	_tick_movement()
	_tick_satchel()
	_tick_combat(delta)


func _tick_movement() -> void:
	if _orders.is_empty() or _agent == null:
		return

	if _agent.is_navigation_finished():
		_orders.pop_front()
		EventBus.orders_changed.emit(self)
		_advance_order()
		return

	var next_point: Vector3 = _agent.get_next_path_position()
	var direction: Vector3 = next_point - global_position
	direction.y = 0.0
	if direction.length() < 0.05:
		return

	var current_speed: float = get_current_move_speed()
	if current_speed <= 0.0:
		velocity = Vector3.ZERO
		return
	velocity = direction.normalized() * current_speed
	move_and_slide()


## Приказ движения. `queue = true` добавляет точку в очередь, иначе заменяет её.
func order_move(point: Vector3, queue: bool = false) -> void:
	if _dead:
		return
	if queue:
		_orders.append(point)
	else:
		_orders.clear()
		_orders.append(point)
	_advance_order()
	EventBus.orders_changed.emit(self)


func clear_orders() -> void:
	_orders.clear()
	velocity = Vector3.ZERO
	EventBus.orders_changed.emit(self)


func get_orders() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(_orders)
	return copy


## Маршрут для отрисовки: текущая позиция и все точки очереди.
func get_route_points() -> Array[Vector3]:
	var points: Array[Vector3] = [global_position]
	points.append_array(_orders)
	return points


func _advance_order() -> void:
	if _orders.is_empty():
		velocity = Vector3.ZERO
		return
	_agent.target_position = _orders[0]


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


# --- Бой и подавление (M2) -------------------------------------------------


## Точка глаз юнита — начало луча видимости и выстрела.
func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, EYE_HEIGHT, 0.0)


## Точка, в которую целится противник.
func get_target_point() -> Vector3:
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


## Текущая скорость движения с учётом подавления.
func get_current_move_speed() -> float:
	return (
		move_speed
		* SuppressionSystem.speed_factor(suppression)
		* clampf(mobility, 0.0, 1.0)
	)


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
	for node: Node in get_tree().get_nodes_in_group(GROUP_UNITS):
		var other: Unit = node as Unit
		if other == null or other == self:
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
func _tick_satchel() -> void:
	if not auto_use_satchel:
		return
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
	if target != null and (not is_instance_valid(target) or not _can_engage(target)):
		target = null
	if target == null and _target_scan_timer <= 0.0:
		_target_scan_timer = TARGET_SCAN_INTERVAL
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
	if _weapon == null or other == null or other == self or not other.is_alive():
		return false
	if other.team == team:
		return false
	if _flat_distance_to(other) > _weapon.fire_range:
		return false
	return can_see(other)


## Ближайший видимый противник в дальности оружия; `null`, если такого нет.
func _find_target() -> Unit:
	var best: Unit = null
	var best_distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(GROUP_UNITS):
		var other: Unit = node as Unit
		if other == null or other == self or not _can_engage(other):
			continue
		var distance: float = _flat_distance_to(other)
		if distance < best_distance:
			best_distance = distance
			best = other
	return best


func _flat_distance_to(other: Unit) -> float:
	return Vector2(
		global_position.x - other.global_position.x,
		global_position.z - other.global_position.z
	).length()


func _fire_at(enemy: Unit) -> void:
	_fire_cooldown = maxf(_weapon.shot_interval, 0.01)
	shots_fired += 1
	var hit: bool = _rng.randf() < get_hit_chance()
	last_shot_hit = hit
	EventBus.shot_fired.emit(self, enemy, get_eye_position(), enemy.get_target_point())
	if hit:
		enemy.take_damage(_weapon.damage, self)
	enemy.add_suppression(_weapon.suppression)


func _reveal_health_bar() -> void:
	if _health_bar == null:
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
	collision_layer = 0
	collision_mask = 0
	visible = false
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
