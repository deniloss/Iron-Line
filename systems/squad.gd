@tool
class_name Squad
extends Node
## Отряд S1 — единица управления: ссылки на бойцов `Unit`, стабильные слоты строя,
## очередь приказов и один маршрут якоря для линии на земле.
## Бой, LOS и движение по-прежнему в `Unit`: Squad только раскладывает приказ
## по слотам и считает потери. В редакторе (DR-014) работают только экспортные
## поля/геттеры: игровые циклы и подписки при `Engine.is_editor_hint()` выключены.

const GROUP_SQUADS: StringName = &"squads"
const DEFAULT_SPACING: float = 1.8
const DEFAULT_ROUTE_CLEARANCE: float = 1.6
## Насколько якорь должен подойти к точке маршрута, чтобы она считалась пройденной.
const ROUTE_POINT_RADIUS: float = 1.0
## S3: как часто сторож отряда проверяет завершение и застревание, с.
const WATCHDOG_INTERVAL: float = 0.5
## S3: сколько секунд якорь не сдвигается, прежде чем отменить приказ, с.
const STUCK_TIMEOUT: float = 1.5
## S3: минимальный сдвиг якоря между проверками, который считается прогрессом, м.
const STUCK_PROGRESS_MIN: float = 0.1
## Текст команде, когда сторож отменил приказ застрявшего отряда.
const STUCK_FEEDBACK: String = "Отряд не может пройти — приказ отменён"
## Доля максимального здоровья, с которой боец остаётся после спасения медиком.
const MEDIC_SAVE_HEALTH_FRACTION: float = 0.25

@export var team: Unit.Team = Unit.Team.PLAYER
@export var profile: SquadProfile:
	get:
		return _profile
	set(value):
		_profile = value
		_bound = false
		if Engine.is_editor_hint():
			notify_property_list_changed()
@export var display_name: String = ""

@export_group("Построение")
## Шаг сетки строя, м. По умолчанию берётся из `SquadProfile.spacing`; правка
## в инспекторе делает личную копию профиля (copy-on-write, как у Unit).
@export_range(0.5, 10.0, 0.1) var spacing: float:
	get:
		return _profile.spacing if _profile != null else _fallback_spacing
	set(value):
		value = maxf(value, 0.1)
		if _profile == null:
			_fallback_spacing = value
			return
		if is_equal_approx(_profile.spacing, value):
			return
		_ensure_unique_profile()
		_profile.spacing = value

@export_group("Состав")
## Состав отряда — пути к бойцам относительно узла Squad. Движок не сохраняет
## массив ссылок на узлы в .tscn, поэтому в сцене лежат пути, а `members`
## разворачивается из них при первом обращении. Пути видны и правятся в инспекторе.
@export var member_paths: Array[NodePath] = []:
	set(value):
		var incoming: Array = value.duplicate()
		member_paths.clear()
		member_paths.assign(incoming)
		_members.clear()
		_bound = false
		if is_inside_tree():
			_resolve_member_paths()
			_bind_members()

## Очередь отряда: точки, по которым строится маршрут якоря.
var orders: Array[Vector3] = []

var _profile: SquadProfile = null
var _fallback_spacing: float = DEFAULT_SPACING
var _members: Array[Unit] = []
## Бойцы отряда (ссылки на Unit в сцене). Первый доступ разворачивает `member_paths`.
var members: Array[Unit]:
	get:
		_load_members_if_needed()
		return _members
	set(value):
		_members.clear()
		_members.assign(value)
		_bound = false
		if is_inside_tree() and not Engine.is_editor_hint():
			_bind_members()

## Центроид живых бойцов. Считается по запросу, поэтому всегда актуален после потерь.
var anchor: Vector3:
	get:
		return _compute_anchor()
var alive_count: int:
	get:
		return _count_alive()
var initial_count: int:
	get:
		_load_members_if_needed()
		return maxi(_members.size(), _profile_member_count())

## Последние выданные слоты по `slot_index`; слот погибшего/пустой — Vector3.ZERO.
var _slots: Array[Vector3] = []
## Маршрут якоря от точки приказа: `NavPath.build_route(..., clearance, 0.0)`.
var _route: PackedVector3Array = PackedVector3Array()
var _route_cursor: int = 0
var _route_revision: int = 0
var _bound: bool = false
var _destroyed: bool = false
var _watchdog_timer: float = WATCHDOG_INTERVAL
var _stuck_time: float = 0.0
var _last_progress_anchor: Vector3 = Vector3.ZERO
## S3: последний приказ разложен колонной (следующий снова пробует сетку).
var _formation_column: bool = false
## S3: счётчик ручных clear_orders — по нему OrderController отбрасывает
## отложенные задачи, устаревшие к моменту раздачи.
var _clear_serial: int = 0
## M7: провайдер тумана войны (BL-017). `null` — все отряды видимы (поведение M7).
var _visibility_provider: SquadVisibility = null
## M7: кеш видимости для игрока; меняется только в `refresh_visibility`.
var _visible_to_player: bool = true

## M8: мораль отряда — «держится / прижат / сломлен» (MoraleSystem.State).
signal morale_changed(state: MoraleSystem.State)
const MORALE_TICK: float = 0.5
## На сколько метров отходит сломленный отряд от ближайшего врага.
const BROKEN_RETREAT_DISTANCE: float = 25.0

var morale_state: MoraleSystem.State = MoraleSystem.State.HELD
var _morale_timer: float = 0.0
var _morale_recover_timer: float = 0.0
var _has_pending_order: bool = false
var _pending_order: Vector3 = Vector3.ZERO


func _ready() -> void:
	if Engine.is_editor_hint():
		_load_members_if_needed()
		_bind_members()
		return
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group(GROUP_SQUADS)
	_load_members_if_needed()
	_bind_members()
	refresh_visibility()
	if not EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.connect(_on_unit_died)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)


## S3: сторож отряда, раз в 0.5 с (на паузе не работает — Pausable).
## 1) Все живые сняли личные приказы, а очередь отряда ещё не пуста → очистить её.
## 2) Якорь не сдвигается ≥ 1.5 с при наличии приказов → отменить приказ отряда
##    и всех бойцов, сообщить `command_feedback`. Индивидуальный антизастревающий
##    механизм `Unit` не тронут — сторож только над ним.
func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	# M8: такт морали идёт ДО раннего выхода «приказов нет».
	_tick_morale(delta)
	if orders.is_empty():
		return
	_watchdog_timer -= delta
	if _watchdog_timer > 0.0:
		return
	_watchdog_timer = WATCHDOG_INTERVAL
	if not is_alive():
		_finish_orders()
		return
	var all_idle: bool = true
	for unit: Unit in get_alive_members():
		if not unit.get_orders().is_empty():
			all_idle = false
			break
	if all_idle:
		# Бойцы сняли личные приказы. Если кто-то закончил путь пропуском точки
		# (антизастревающий механизм Unit сдался раньше 1.5 с) — это провал:
		# отменяем очередь и сообщаем команде. Иначе все дошли — тихо завершаем.
		if _any_unit_skipped_last_order():
			_cancel_stuck_orders()
		else:
			_finish_orders()
		return
	var current_anchor: Vector3 = anchor
	if _flat_distance(current_anchor, _last_progress_anchor) >= STUCK_PROGRESS_MIN:
		_last_progress_anchor = current_anchor
		_stuck_time = 0.0
		return
	_stuck_time += WATCHDOG_INTERVAL
	if _stuck_time >= STUCK_TIMEOUT:
		_cancel_stuck_orders()


func is_alive() -> bool:
	return alive_count > 0


## M7 / BL-017: видимость отряда для игрока изменилась. Локальный сигнал (не EventBus):
## маркер, лента и карточка подписаны на свой отряд и не ищут ничего по группам.
signal visibility_changed(is_visible_to_player: bool)


## M7: поставить провайдера тумана войны и сразу пересчитать кеш.
func set_visibility_provider(provider: SquadVisibility) -> void:
	_visibility_provider = provider
	refresh_visibility()


## M7: пересчитать видимость по провайдеру. Кеш меняется только по факту смены,
## сигнал уходит один раз на переход — опроса каждый кадр нет.
func refresh_visibility() -> void:
	var next: bool = _resolve_visibility()
	if next == _visible_to_player:
		return
	_visible_to_player = next
	visibility_changed.emit(_visible_to_player)


## M7: виден ли отряд игроку (кеш). Свои отряды видимы всегда.
func is_visible_to_player() -> bool:
	return _visible_to_player


## Имя для карточки HUD: `display_name` сцены, иначе имя из профиля.
func get_title() -> String:
	if not display_name.is_empty():
		return display_name
	if _profile != null and not _profile.display_name.is_empty():
		return _profile.display_name
	return name


## Зазор маршрута якоря от стен из профиля.
func get_route_clearance() -> float:
	if _profile != null:
		return maxf(_profile.route_clearance, 0.0)
	return DEFAULT_ROUTE_CLEARANCE


## Ширина строя по фронту, м: колонки сетки × шаг. Для сетки якорей нескольких отрядов.
func get_frontage() -> float:
	var count: int = maxi(initial_count, 1)
	var columns: int = int(ceil(sqrt(float(count))))
	return float(columns) * spacing


## Живые бойцы отряда в порядке состава (по `slot_index`).
func get_alive_members() -> Array[Unit]:
	var result: Array[Unit] = []
	for unit: Unit in members:
		if unit != null and is_instance_valid(unit) and unit.is_alive():
			result.append(unit)
	return result


## Последние выданные слоты. Копия; слот умершего/пустой — Vector3.ZERO.
func get_slot_positions() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(_slots)
	return copy


func get_slot_position(slot_index: int) -> Vector3:
	if slot_index < 0 or slot_index >= _slots.size():
		return Vector3.ZERO
	return _slots[slot_index]


func get_route_revision() -> int:
	return _route_revision


## S3: последний приказ разложен колонной? Следующий приказ снова пробует сетку.
func is_column_formation() -> bool:
	return _formation_column


## S3: номер поколения приказов для отбрасывания устаревших отложенных задач.
func get_clear_serial() -> int:
	return _clear_serial


func get_orders() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(orders)
	return copy


## S1-приказ отряду. `queue = true` добавляет точку в очередь (каждая точка сразу
## раскладывается по слотам бойцов). Маршрут якоря строится один раз от центроида
## живых до очереди; персональные маршруты бойцов считает их `Unit.order_move`.
func order_move(point: Vector3, queue: bool = false) -> void:
	if Engine.is_editor_hint():
		return
	if not is_alive():
		return
	# M8: прижатый не наступает, сломленный может только отходить.
	if morale_state != MoraleSystem.State.HELD:
		if _is_retreat_order(point):
			_has_pending_order = false
			_issue_order_internal(point, queue)
			return
		if morale_state == MoraleSystem.State.PINNED:
			_pending_order = point
			_has_pending_order = true
			EventBus.command_feedback.emit("Отряд прижат — не может наступать")
		else:
			EventBus.command_feedback.emit("Отряд сломлен — не может наступать")
		return
	_issue_order_internal(point, queue)


func _issue_order_internal(point: Vector3, queue: bool = false) -> void:
	if Engine.is_editor_hint():
		return
	_load_members_if_needed()
	_bind_members()
	if not is_alive():
		return
	if queue:
		orders.append(point)
	else:
		orders.clear()
		orders.append(point)
	var from_anchor: Vector3 = anchor
	_rebuild_route(from_anchor)
	_issue_slots(point, queue, from_anchor)
	_apply_pace()
	_watchdog_timer = WATCHDOG_INTERVAL
	_stuck_time = 0.0
	_last_progress_anchor = anchor
	EventBus.squad_orders_changed.emit(self)


# --- M8: мораль отряда ------------------------------------------------------


## Такт морали (0.5 с): среднее подавление живых + потери → состояние с гистерезисом.
func _tick_morale(delta: float) -> void:
	_morale_timer -= delta
	if _morale_timer > 0.0:
		return
	_morale_timer = MORALE_TICK
	if not is_alive():
		return
	var alive: Array[Unit] = get_alive_members()
	if alive.is_empty():
		return
	var total_suppression: float = 0.0
	for unit: Unit in alive:
		total_suppression += unit.suppression
	var avg_suppression: float = total_suppression / float(alive.size())
	if avg_suppression <= MoraleSystem.RECOVERY_SUPPRESSION:
		_morale_recover_timer += MORALE_TICK
	else:
		_morale_recover_timer = 0.0
	var loss_fraction: float = 0.0
	if initial_count > 0:
		loss_fraction = clampf(1.0 - float(alive_count) / float(initial_count), 0.0, 1.0)
	var next_state: MoraleSystem.State = MoraleSystem.evaluate(
		morale_state, avg_suppression, loss_fraction, _morale_recover_timer
	)
	if next_state == morale_state:
		return
	morale_state = next_state
	_on_morale_changed_state()
	morale_changed.emit(morale_state)


func _on_morale_changed_state() -> void:
	match morale_state:
		MoraleSystem.State.PINNED:
			if not orders.is_empty():
				clear_orders()
			EventBus.command_feedback.emit("Отряд прижат — не может наступать")
		MoraleSystem.State.BROKEN:
			_morale_recover_timer = 0.0
			clear_orders()
			_retreat_from_enemy()
			EventBus.command_feedback.emit("Отряд сломлен — отходит")
		MoraleSystem.State.HELD:
			if _has_pending_order:
				var point: Vector3 = _pending_order
				_has_pending_order = false
				_issue_order_internal(point, false)


func _retreat_from_enemy() -> void:
	var enemy: Unit = _nearest_enemy_to(anchor)
	if enemy == null:
		return
	var away: Vector3 = anchor - enemy.global_position
	away.y = 0.0
	if away.length_squared() < 0.0001:
		away = Vector3.FORWARD
	var target: Vector3 = anchor + away.normalized() * BROKEN_RETREAT_DISTANCE
	_issue_order_internal(target, false)


func _is_retreat_order(point: Vector3) -> bool:
	var enemy: Unit = _nearest_enemy_to(anchor)
	if enemy == null:
		return true
	var here: Vector3 = anchor - enemy.global_position
	here.y = 0.0
	var there: Vector3 = point - enemy.global_position
	there.y = 0.0
	return there.length() > here.length() + 1.0


func _nearest_enemy_to(point: Vector3) -> Unit:
	var best: Unit = null
	var best_distance: float = INF
	for node: Node in get_tree().get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not is_instance_valid(unit) or not unit.is_alive():
			continue
		if unit.team == team:
			continue
		var offset: Vector3 = unit.global_position - point
		offset.y = 0.0
		if offset.length() < best_distance:
			best_distance = offset.length()
			best = unit
	return best


## Снять приказы отряда и всех живых бойцов.
func clear_orders() -> void:
	var had_orders: bool = not orders.is_empty() or not _route.is_empty()
	orders.clear()
	_route = PackedVector3Array()
	_route_cursor = 0
	_slots.fill(Vector3.ZERO)
	_route_revision += 1
	_formation_column = false
	_clear_serial += 1
	_reset_watchdog()
	for unit: Unit in get_alive_members():
		unit.clear_orders()
	if had_orders and is_inside_tree() and not Engine.is_editor_hint():
		EventBus.squad_orders_changed.emit(self)


## Линия для RouteView: текущий якорь и оставшаяся часть маршрута якоря.
## Первая точка всегда актуальная позиция центроида (как `Unit.get_display_path`).
func get_display_route() -> Array[Vector3]:
	var points: Array[Vector3] = []
	if not is_alive():
		return points
	var current: Vector3 = anchor
	points.append(current)
	if _route.is_empty():
		# Маршрута ещё нет (например, до первого приказа) — не рисуем ничего лишнего.
		return points
	if _route.size() > 1:
		while (
			_route_cursor < _route.size() - 1
			and _flat_distance(current, _route[_route_cursor]) <= ROUTE_POINT_RADIUS
		):
			_route_cursor += 1
	for index: int in range(_route_cursor, _route.size()):
		var point: Vector3 = _route[index]
		if _flat_distance(points[points.size() - 1], point) < 0.05:
			continue
		points.append(point)
	if points.size() > 1 and _flat_distance(points[points.size() - 1], current) < 0.05:
		points.remove_at(points.size() - 1)
	return points


## Строки состава для HUD: [{name, alive, total}]. Итоги ролей — из `profile.members`
## (данные состава), выжившие — по живым бойцам с тем же display_name профиля.
func get_role_rows() -> Array[Dictionary]:
	var names: Array[String] = []
	var total_counts: Array[int] = []
	var alive_counts: Array[int] = []
	var source: Array[UnitProfile] = []
	if _profile != null and not _profile.members.is_empty():
		for member_profile: UnitProfile in _profile.members:
			source.append(member_profile)
	else:
		for unit: Unit in members:
			if unit != null and is_instance_valid(unit):
				source.append(unit.profile)
	for member_profile: UnitProfile in source:
		_add_role(names, total_counts, alive_counts, _role_name(member_profile), true)
	for unit: Unit in get_alive_members():
		_add_role(names, total_counts, alive_counts, _role_name(unit.profile), false)
	var rows: Array[Dictionary] = []
	for index: int in names.size():
		rows.append({
			"name": names[index],
			"alive": alive_counts[index],
			"total": total_counts[index],
		})
	return rows


## «Штурмовик ×3/4 · Стрелок ×1/1» — состав отряда с потерями.
func get_role_summary() -> String:
	var parts: Array[String] = []
	for row: Dictionary in get_role_rows():
		parts.append("%s ×%d/%d" % [
			String(row["name"]), int(row["alive"]), int(row["total"])
		])
	return " · ".join(parts)


func get_satchel_charges() -> int:
	var total: int = 0
	for unit: Unit in get_alive_members():
		total += unit.satchel_charges_left
	return total


func get_smoke_charges() -> int:
	var total: int = 0
	for unit: Unit in get_alive_members():
		total += unit.smoke_charges_left
	return total


## Остаток лечения у живых медиков отряда (сумма комплектов).
func get_medic_charges() -> int:
	var total: int = 0
	for unit: Unit in get_alive_members():
		total += maxi(unit.medic_charges_left, 0)
	return total


## Спасение бойца от смертельного урона (S2). Живой медик этого же отряда
## с зарядом > 0 и не сам пациент тратит один комплект; пациент остаётся жив
## с 25 % max_health. Возвращает true, если спасение удалось.
func try_medic_save(patient: Unit) -> bool:
	if patient == null or not is_instance_valid(patient):
		return false
	if not members.has(patient) or not patient.is_alive():
		return false
	var best: Unit = null
	var best_distance: float = INF
	for candidate: Unit in members:
		if candidate == null or not is_instance_valid(candidate):
			continue
		if candidate == patient or not candidate.is_alive():
			continue
		if candidate.medic_charges_left <= 0:
			continue
		var distance: float = _flat_distance(candidate.global_position, patient.global_position)
		if distance < best_distance:
			best_distance = distance
			best = candidate
	if best == null:
		return false
	best.medic_charges_left -= 1
	patient.health = patient.max_health * MEDIC_SAVE_HEALTH_FRACTION
	return true


# --- Внутреннее -------------------------------------------------------------


func _load_members_if_needed() -> void:
	if _members.is_empty() and not member_paths.is_empty():
		_resolve_member_paths()


func _resolve_member_paths() -> void:
	var resolved: Array[Unit] = []
	for path: NodePath in member_paths:
		var unit: Unit = get_node_or_null(path) as Unit
		if unit != null:
			resolved.append(unit)
	_members.clear()
	_members.assign(resolved)
	_bound = false


func _profile_member_count() -> int:
	if _profile != null:
		return _profile.members.size()
	return 0


## Привязать бойцов: `unit.squad = self` и стабильный `slot_index` по порядку состава.
func _bind_members() -> void:
	if _bound:
		return
	_bound = true
	for index: int in _members.size():
		var unit: Unit = _members[index]
		if unit == null or not is_instance_valid(unit):
			continue
		unit.squad = self
		unit.slot_index = index
	if _slots.size() != initial_count:
		_slots.resize(initial_count)
		_slots.fill(Vector3.ZERO)


func _ensure_unique_profile() -> void:
	if _profile == null:
		return
	var copy: SquadProfile = _profile.duplicate() as SquadProfile
	copy.resource_local_to_scene = true
	_profile = copy


func _compute_anchor() -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	var count: int = 0
	for unit: Unit in get_alive_members():
		sum += unit.global_position
		count += 1
	if count == 0:
		return Vector3.ZERO
	return sum / float(count)


func _count_alive() -> int:
	_load_members_if_needed()
	var count: int = 0
	for unit: Unit in _members:
		if unit != null and is_instance_valid(unit) and unit.is_alive():
			count += 1
	return count


## M7: свои отряды не скрываются никогда; чужие решает провайдер (по умолчанию видимы).
func _resolve_visibility() -> bool:
	if team == Unit.Team.PLAYER:
		return true
	if _visibility_provider == null:
		return true
	return _visibility_provider.is_visible(self)


## Один маршрут якоря по всей очереди: каждая нога — от конца предыдущей.
func _rebuild_route(from_anchor: Vector3) -> void:
	_route = PackedVector3Array()
	_route_cursor = 0
	if orders.is_empty():
		_route_revision += 1
		return
	var world: World3D = _get_world()
	var from_point: Vector3 = from_anchor
	var clearance: float = get_route_clearance()
	for index: int in orders.size():
		var leg: PackedVector3Array = NavPath.build_route(
			world, from_point, orders[index], clearance, 0.0
		)
		var start: int = 0 if _route.is_empty() else 1
		for leg_index: int in range(start, leg.size()):
			_route.append(leg[leg_index])
		from_point = orders[index]
	_route_revision += 1


## Разложить точку приказа по стабильным слотам и отдать приказ каждому живому бойцу.
## S3: выбор «сетка или колонна» — в `Formation.build_squad_formation`.
func _issue_slots(point: Vector3, queue: bool, centroid: Vector3) -> void:
	if _slots.size() != initial_count:
		_slots.resize(initial_count)
		_slots.fill(Vector3.ZERO)
	var living: Array[Unit] = get_alive_members()
	if living.is_empty():
		return
	var body_radius: float = 0.0
	for unit: Unit in living:
		body_radius = maxf(body_radius, unit.get_body_radius())
	var formation: Formation.SquadFormation = Formation.build_squad_formation(
		_get_world(), _route, centroid, point, initial_count, spacing, body_radius
	)
	var slots: Array[Vector3] = formation.slots
	if slots.size() != initial_count:
		return
	_formation_column = formation.is_column
	for unit: Unit in living:
		var index: int = unit.slot_index
		if index < 0 or index >= _slots.size():
			continue
		_slots[index] = slots[index]
		unit.order_move(slots[index], queue)
	# Слоты погибших и незанятые остаются пустыми (Vector3.ZERO).
	for index: int in _slots.size():
		if not _slot_has_living_owner(index):
			_slots[index] = Vector3.ZERO


func _slot_has_living_owner(slot_index: int) -> bool:
	for unit: Unit in get_alive_members():
		if unit.slot_index == slot_index:
			return true
	return false


## S3: кто-то из живых бросил последний приказ через пропуск точки (не дошёл).
func _any_unit_skipped_last_order() -> bool:
	for unit: Unit in get_alive_members():
		if unit.last_order_skipped:
			return true
	return false


func _finish_orders() -> void:
	orders.clear()
	_route = PackedVector3Array()
	_route_cursor = 0
	_slots.fill(Vector3.ZERO)
	_route_revision += 1
	_formation_column = false
	_reset_watchdog()
	# Бойцы, дошедшие до своих слотов, уже вернули speed_cap в INF; страхуемся
	# на случай, если очередь отряда очищена сторожем раньше их собственного пути.
	for unit: Unit in get_alive_members():
		unit.speed_cap = INF
	if is_inside_tree() and not Engine.is_editor_hint():
		EventBus.squad_orders_changed.emit(self)


## S3: сторож отменил приказ, который отряд не может выполнить.
func _cancel_stuck_orders() -> void:
	orders.clear()
	_route = PackedVector3Array()
	_route_cursor = 0
	_slots.fill(Vector3.ZERO)
	_route_revision += 1
	_formation_column = false
	_reset_watchdog()
	for unit: Unit in get_alive_members():
		unit.clear_orders()
	EventBus.squad_orders_changed.emit(self)
	EventBus.command_feedback.emit(STUCK_FEEDBACK)


func _reset_watchdog() -> void:
	_watchdog_timer = WATCHDOG_INTERVAL
	_stuck_time = 0.0
	_last_progress_anchor = anchor


## S3: темп отряда. Всем живым — минимальная скорость живых (базовая с учётом
## обездвиживания, но без подавления). Обездвиженные (скорость 0) в минимум не
## входят, иначе отряд заклинило бы; если таких нет — pace = INF.
func _apply_pace() -> void:
	var pace: float = INF
	for unit: Unit in get_alive_members():
		var speed: float = unit.get_pace_speed()
		if speed > 0.01:
			pace = minf(pace, speed)
	for unit: Unit in get_alive_members():
		unit.speed_cap = pace


func _on_unit_died(unit: Unit) -> void:
	if Engine.is_editor_hint():
		return
	if not members.has(unit):
		return
	if unit.slot_index >= 0 and unit.slot_index < _slots.size():
		_slots[unit.slot_index] = Vector3.ZERO
	if alive_count == 0 and not _destroyed:
		_destroyed = true
		orders.clear()
		_route = PackedVector3Array()
		_route_cursor = 0
		_slots.fill(Vector3.ZERO)
		_route_revision += 1
		EventBus.squad_orders_changed.emit(self)
		EventBus.squad_destroyed.emit(self)
		return
	# S3: после потери пересчитываем темп по оставшимся живым (медленный погиб —
	# отряд больше не тащится на его скорости).
	if not orders.is_empty():
		_apply_pace()


func _add_role(
	names: Array[String],
	total_counts: Array[int],
	alive_counts: Array[int],
	role_name: String,
	initial: bool
) -> void:
	var index: int = names.find(role_name)
	if index < 0:
		names.append(role_name)
		total_counts.append(0)
		alive_counts.append(0)
		index = names.size() - 1
	if initial:
		total_counts[index] += 1
	else:
		alive_counts[index] += 1
		total_counts[index] = maxi(total_counts[index], alive_counts[index])


func _role_name(unit_profile: UnitProfile) -> String:
	if unit_profile == null:
		return "Боец"
	if not unit_profile.display_name.is_empty():
		return unit_profile.display_name
	if not unit_profile.id.is_empty():
		return String(unit_profile.id)
	return "Боец"


func _flat_distance(from_point: Vector3, to_point: Vector3) -> float:
	return Vector2(from_point.x - to_point.x, from_point.z - to_point.z).length()


## Мир для навигации. Squad — Node (не Node3D), поэтому берём мир через вьюпорт.
func _get_world() -> World3D:
	if not is_inside_tree():
		return null
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return null
	return viewport.find_world_3d()
