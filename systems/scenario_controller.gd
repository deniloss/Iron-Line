class_name ScenarioController
extends Node
## Условия победы и поражения M4: игрок побеждает, когда уничтожен весь противник,
## и проигрывает, когда не осталось своих юнитов. Считаются только юниты внутри
## `units_root` («свои» и «противник» — по явному `Unit.team`). Есть лимит времени:
## когда он истёк, а обе стороны живы, засчитывается поражение — матч не зависает
## в позиционном тупике. После исхода симуляция ставится на паузу, а `R` перезапускает сцену.

enum Result { NONE, VICTORY, DEFEAT }

const GROUP_SCENARIO: StringName = &"scenario_controller"

var result: Result = Result.NONE
@export var units_root: Node
## Секунд на матч; 0 — без лимита. По истечении при живых обеих сторонах — поражение.
@export var time_limit_seconds: float = 480.0

var _elapsed_seconds: float = 0.0
var _timed_out: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group(GROUP_SCENARIO)
	if units_root == null:
		units_root = get_parent()
	EventBus.unit_died.connect(_on_unit_died)
	_evaluate.call_deferred()


func _exit_tree() -> void:
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)


func _physics_process(delta: float) -> void:
	if result != Result.NONE:
		return
	_elapsed_seconds += delta
	if time_limit_seconds > 0.0 and _elapsed_seconds >= time_limit_seconds:
		_resolve(Result.DEFEAT, true)
		return
	_evaluate()


func get_elapsed_seconds() -> float:
	return _elapsed_seconds


func is_timed_out() -> bool:
	return _timed_out


func get_living_count(team: Unit.Team) -> int:
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not unit.is_alive() or unit.team != team:
			continue
		if _is_scoped(unit):
			count += 1
	return count


func _on_unit_died(unit: Unit) -> void:
	if not is_instance_valid(unit) or not _is_scoped(unit):
		return
	# Отложенная проверка собирает смерти, случившиеся в одном физическом кадре.
	_evaluate.call_deferred()


func _is_scoped(unit: Unit) -> bool:
	if units_root == null or not is_instance_valid(units_root):
		return true
	return units_root == unit or units_root.is_ancestor_of(unit)


func _evaluate() -> void:
	if result != Result.NONE or not is_inside_tree():
		return
	var players: int = get_living_count(Unit.Team.PLAYER)
	var enemies: int = get_living_count(Unit.Team.ENEMY)
	if players <= 0:
		_resolve(Result.DEFEAT)
	elif enemies <= 0:
		_resolve(Result.VICTORY)


func _resolve(next_result: Result, timed_out: bool = false) -> void:
	if result != Result.NONE:
		return
	result = next_result
	_timed_out = timed_out
	var victory: bool = result == Result.VICTORY
	EventBus.match_ended.emit(victory)
	GameState.set_paused(true)
