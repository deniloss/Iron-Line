class_name EnemyAIController
extends Node
## Простой ИИ M4: раз в `issue_interval` секунд двигает живых вражеских юнитов
## к центру сил игрока. Танк идёт в центр, пехота — на фланги с разнесёнными точками,
## неподвижные орудия и обездвиженные машины не получают приказов. Внутри дистанции
## своего оружия юнит останавливается и дальше воюет штатным автобоем `Unit`.
## Это не полноценный ИИ: путь считает сам юнит (`NavPath`), выбора целей здесь нет.

const FLANK_OFFSETS: Array[Vector3] = [
	Vector3(-7.0, 0.0, 2.0),
	Vector3(7.0, 0.0, 2.0),
	Vector3(-4.0, 0.0, 5.0),
	Vector3(4.0, 0.0, 5.0),
	Vector3(0.0, 0.0, 6.0),
]
const TANK_STOP_FRACTION: float = 0.65
const INFANTRY_STOP_FRACTION: float = 0.65

@export var team: Unit.Team = Unit.Team.ENEMY
@export var units_root: Node
@export var issue_interval: float = 1.5

var _timer: float = 0.45


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if units_root == null:
		units_root = get_parent()


func _physics_process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = maxf(issue_interval, 0.1)
	issue_orders()


## Один такт ИИ. Публичный метод, чтобы тесты могли проверить приказы без ожидания.
func issue_orders() -> void:
	if not is_inside_tree():
		return
	var opponents: Array[Unit] = _living_units(_opposing_team())
	if opponents.is_empty():
		return
	var anchor: Vector3 = _centroid(opponents)

	# S1: отряды противника получают по одному приказу на отряд (`Squad.order_move`)
	# и идут к центру/флангам строем. Бойцы без отряда (M4) идут прежним путём.
	var squad_members: Array[Unit] = []
	var squads: Array[Squad] = _living_squads()
	var squad_flank: int = 0
	for squad: Squad in squads:
		for member: Unit in squad.get_alive_members():
			squad_members.append(member)
		if not _squad_can_move(squad):
			continue
		var squad_destination: Vector3
		var squad_stop: float
		if _squad_is_armored(squad):
			squad_destination = anchor + Vector3(0.0, 0.0, 2.0)
			squad_stop = TANK_STOP_FRACTION
		else:
			squad_destination = anchor + FLANK_OFFSETS[squad_flank % FLANK_OFFSETS.size()]
			squad_stop = INFANTRY_STOP_FRACTION
		squad_flank += 1
		_send_squad_toward(squad, squad_destination, squad_stop)

	var tanks: Array[Unit] = []
	var infantry: Array[Unit] = []
	for unit: Unit in _living_units(team):
		if squad_members.has(unit):
			continue
		if unit.get_current_move_speed() <= 0.01:
			continue
		if unit.is_armored():
			tanks.append(unit)
		else:
			infantry.append(unit)

	for tank: Unit in tanks:
		_send_toward(tank, anchor + Vector3(0.0, 0.0, 2.0), TANK_STOP_FRACTION)
	for index: int in infantry.size():
		var offset: Vector3 = FLANK_OFFSETS[index % FLANK_OFFSETS.size()]
		_send_toward(infantry[index], anchor + offset, INFANTRY_STOP_FRACTION)


func _send_toward(unit: Unit, destination: Vector3, stop_fraction: float) -> void:
	destination.y = 0.0
	var distance: float = Vector2(
		unit.global_position.x - destination.x, unit.global_position.z - destination.z
	).length()
	var stop_distance: float = maxf(unit.weapon_range * stop_fraction, 3.0)
	if distance <= stop_distance:
		if not unit.get_orders().is_empty():
			unit.clear_orders()
		return
	var orders: Array[Vector3] = unit.get_orders()
	if not orders.is_empty() and orders[0].distance_to(destination) <= 2.0:
		return
	unit.order_move(destination, false)


## Живые отряды стороны ИИ внутри `units_root`.
func _living_squads() -> Array[Squad]:
	var found: Array[Squad] = []
	for node: Node in get_tree().get_nodes_in_group(Squad.GROUP_SQUADS):
		var squad: Squad = node as Squad
		if squad == null or not squad.is_alive() or squad.team != team:
			continue
		if units_root != null and is_instance_valid(units_root):
			if units_root != squad and not units_root.is_ancestor_of(squad):
				continue
		found.append(squad)
	return found


func _squad_can_move(squad: Squad) -> bool:
	for unit: Unit in squad.get_alive_members():
		if unit.get_current_move_speed() > 0.01:
			return true
	return false


func _squad_is_armored(squad: Squad) -> bool:
	for unit: Unit in squad.get_alive_members():
		if unit.is_armored():
			return true
	return false


## Один приказ на отряд: цель — якорь отряда, слоты раскладывает сам Squad.
func _send_squad_toward(squad: Squad, destination: Vector3, stop_fraction: float) -> void:
	destination.y = 0.0
	var anchor: Vector3 = squad.anchor
	var distance: float = Vector2(
		anchor.x - destination.x, anchor.z - destination.z
	).length()
	var stop_distance: float = 3.0
	for unit: Unit in squad.get_alive_members():
		stop_distance = maxf(stop_distance, unit.weapon_range * stop_fraction)
	if distance <= stop_distance:
		if not squad.get_orders().is_empty():
			squad.clear_orders()
		return
	var orders: Array[Vector3] = squad.get_orders()
	if not orders.is_empty():
		var first: Vector3 = orders[0]
		if Vector2(first.x - destination.x, first.z - destination.z).length() <= 2.0:
			return
	squad.order_move(destination, false)


func _centroid(units: Array[Unit]) -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	for unit: Unit in units:
		sum += unit.global_position
	var result: Vector3 = sum / float(units.size())
	result.y = 0.0
	return result


func _opposing_team() -> Unit.Team:
	return Unit.Team.PLAYER if team == Unit.Team.ENEMY else Unit.Team.ENEMY


func _living_units(team_filter: Unit.Team) -> Array[Unit]:
	var found: Array[Unit] = []
	for node: Node in get_tree().get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not unit.is_alive() or unit.team != team_filter:
			continue
		if units_root != null and is_instance_valid(units_root):
			if units_root != unit and not units_root.is_ancestor_of(unit):
				continue
		found.append(unit)
	return found
