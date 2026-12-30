class_name SquadMarkerLayer
extends Node3D
## M7: слой маркеров отрядов своей арены. Один `SquadMarker` на живой отряд;
## слой сам находит отряды в группе `Squad.GROUP_SQUADS` (только свои — по
## принадлежности арене) и не ищет ничего каждый кадр.
##
## `Always` — маркеры следуют за камерой и зумом и на паузе. Слой только читает
## `Squad` и подписан на `unit_died` (обновить полосу), `squad_destroyed`
## (маркер освобождается сам) и `match_ended` (скрыть весь слой). Скрытие по
## `Squad.is_visible_to_player()` — внутри маркера, через `visibility_changed`.

var _atlas: SquadIconAtlas
var _markers: Dictionary = {}
var _arena: Node = null
var _match_ended: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_atlas = SquadIconAtlas.new()
	_arena = _resolve_arena()
	if not EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.connect(_on_unit_died)
	if not EventBus.squad_destroyed.is_connected(_on_squad_destroyed):
		EventBus.squad_destroyed.connect(_on_squad_destroyed)
	if not EventBus.match_ended.is_connected(_on_match_ended):
		EventBus.match_ended.connect(_on_match_ended)
	refresh_squads()


func _exit_tree() -> void:
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)
	if EventBus.squad_destroyed.is_connected(_on_squad_destroyed):
		EventBus.squad_destroyed.disconnect(_on_squad_destroyed)
	if EventBus.match_ended.is_connected(_on_match_ended):
		EventBus.match_ended.disconnect(_on_match_ended)


## Создать недостающие маркеры и убрать записи об освобождённых. Отряды статичны
## в сцене, поэтому вызов нужен только после ручной сборки арены (тесты, рестарт).
func refresh_squads() -> void:
	if _atlas == null:
		_atlas = SquadIconAtlas.new()
	if _arena == null or not is_instance_valid(_arena):
		_arena = _resolve_arena()
	for squad: Squad in _arena_squads():
		if _markers.has(squad) or not squad.is_alive():
			continue
		var marker: SquadMarker = SquadMarker.new()
		marker.name = "Marker_%s" % squad.name
		marker.setup(squad, _atlas)
		add_child(marker)
		_markers[squad] = marker
	for squad: Squad in _markers.keys():
		var marker: SquadMarker = _markers[squad] as SquadMarker
		if (
			squad == null
			or not is_instance_valid(squad)
			or marker == null
			or not is_instance_valid(marker)
			or marker.is_queued_for_deletion()
		):
			_markers.erase(squad)


func get_marker(squad: Squad) -> SquadMarker:
	return _markers.get(squad, null) as SquadMarker


func get_marker_count() -> int:
	return _markers.size()


func get_atlas() -> SquadIconAtlas:
	return _atlas


# --- Внутреннее -------------------------------------------------------------


## Арена — ближайший предок, внутри которого есть отряды (обычно это родитель слоя).
func _resolve_arena() -> Node:
	var node: Node = get_parent()
	var fallback: Node = get_parent()
	while node != null:
		for squad: Squad in _all_squads():
			if node.is_ancestor_of(squad):
				return node
		node = node.get_parent()
	return fallback


func _all_squads() -> Array[Squad]:
	var result: Array[Squad] = []
	if not is_inside_tree():
		return result
	for node: Node in get_tree().get_nodes_in_group(Squad.GROUP_SQUADS):
		var squad: Squad = node as Squad
		if squad != null and is_instance_valid(squad):
			result.append(squad)
	return result


## Отряды своей арены в порядке группы.
func _arena_squads() -> Array[Squad]:
	var result: Array[Squad] = []
	if _arena == null or not is_instance_valid(_arena):
		return result
	for squad: Squad in _all_squads():
		if _arena.is_ancestor_of(squad):
			result.append(squad)
	return result


func _on_unit_died(unit: Unit) -> void:
	if _match_ended or unit == null or not is_instance_valid(unit):
		return
	var squad: Squad = unit.squad
	if squad == null or not _markers.has(squad):
		return
	var marker: SquadMarker = _markers[squad] as SquadMarker
	if marker != null and is_instance_valid(marker):
		marker.refresh_now()


func _on_squad_destroyed(squad: Squad) -> void:
	# Маркер скрывается и освобождается сам; слой только забывает запись.
	if _markers.has(squad):
		_markers.erase(squad)


func _on_match_ended(_victory: bool) -> void:
	_match_ended = true
	visible = false
