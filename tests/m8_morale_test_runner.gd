extends Node
## Headless-проверки M8.4: мораль отряда — пороги, гистерезис, отказ наступления,
## автоотход «сломлен», восстановление и текст состояния.

var _checks: int = 0
var _failures: int = 0
var _feedback: Array[String] = []
var _morale_signals: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_test_pure()
	EventBus.command_feedback.connect(_on_feedback)
	await _test_squad()
	if EventBus.command_feedback.is_connected(_on_feedback):
		EventBus.command_feedback.disconnect(_on_feedback)


func _test_pure() -> void:
	print("MoraleSystemTest")
	_check(MoraleSystem.evaluate(MoraleSystem.State.HELD, 44.9, 0.0, 0.0) == MoraleSystem.State.HELD, "HELD при 44.9")
	_check(MoraleSystem.evaluate(MoraleSystem.State.HELD, 45.0, 0.0, 0.0) == MoraleSystem.State.PINNED, "HELD→PINNED на 45")
	_check(MoraleSystem.evaluate(MoraleSystem.State.PINNED, 30.1, 0.0, 0.0) == MoraleSystem.State.PINNED, "PINNED при 30.1 (гистерезис)")
	_check(MoraleSystem.evaluate(MoraleSystem.State.PINNED, 30.0, 0.0, 0.0) == MoraleSystem.State.HELD, "PINNED→HELD на 30")
	_check(MoraleSystem.evaluate(MoraleSystem.State.PINNED, 100.0, 0.0, 0.0) == MoraleSystem.State.BROKEN, "PINNED→BROKEN на 100")
	_check(MoraleSystem.evaluate(MoraleSystem.State.BROKEN, 10.0, 0.0, 7.9) == MoraleSystem.State.BROKEN, "BROKEN: 8 с ещё не прошло")
	_check(MoraleSystem.evaluate(MoraleSystem.State.BROKEN, 10.0, 0.0, 8.0) == MoraleSystem.State.PINNED, "BROKEN→PINNED: 8 с без подавления")
	_check(MoraleSystem.evaluate(MoraleSystem.State.BROKEN, 50.0, 0.0, 20.0) == MoraleSystem.State.BROKEN, "BROKEN при давлении 50 не выходит")
	_check(absf(MoraleSystem.pressure(30.0, 0.5) - 45.0) < 0.0001, "Потери усиливают давление: 30 при потере 50% → 45")
	_check(MoraleSystem.label(MoraleSystem.State.HELD) == "держится", "Подпись HELD — держится")
	_check(MoraleSystem.label(MoraleSystem.State.PINNED) == "прижат", "Подпись PINNED — прижат")
	_check(MoraleSystem.label(MoraleSystem.State.BROKEN) == "сломлен", "Подпись BROKEN — сломлен")


func _test_squad() -> void:
	print("SquadMoraleTest")
	var root: Node3D = Node3D.new()
	add_child(root)
	var units: Array[Unit] = []
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"morale_test"
	profile.max_health = 100.0
	profile.move_speed = 4.0
	profile.sight_range = 30.0
	for index: int in 3:
		var unit: Unit = Unit.new()
		unit.profile = profile
		unit.team = Unit.Team.PLAYER
		unit.position = Vector3(float(index) * 1.8, 0.0, 0.0)
		unit.auto_use_satchel = false
		root.add_child(unit)
		units.append(unit)
	var enemy: Unit = Unit.new()
	enemy.profile = profile
	enemy.team = Unit.Team.ENEMY
	enemy.position = Vector3(0.0, 0.0, 30.0)
	enemy.auto_use_satchel = false
	root.add_child(enemy)

	var squad: Squad = Squad.new()
	squad.team = Unit.Team.PLAYER
	squad.members = units
	root.add_child(squad)
	await get_tree().process_frame
	squad.morale_changed.connect(_on_morale_changed)

	squad._tick_morale(0.6)
	_check(squad.morale_state == MoraleSystem.State.HELD, "Новый отряд — HELD")

	_set_suppression(units, 50.0)
	squad._tick_morale(0.6)
	_check(squad.morale_state == MoraleSystem.State.PINNED, "Среднее подавление 50 → отряд прижат")
	_check(_morale_signals == 1, "Сигнал morale_changed отправлен")
	_check(_feedback.has("Отряд прижат — не может наступать"), "Сообщение о прижатом отряде")
	_check(squad.get_orders().is_empty(), "Прижатый отряд не наступает")
	var hud: Node = (load("res://ui/frontline_hud.gd") as GDScript).new()
	var squad_list: Array[Squad] = [squad]
	var card: String = str(hud.call("_format_squad_card", squad_list))
	_check("Мораль: прижат" in card, "Карточка отряда показывает «Мораль: прижат»")
	hud.free()

	_feedback.clear()
	squad.order_move(Vector3(0.0, 0.0, 5.0))
	_check(squad.get_orders().is_empty(), "Приказ наступления прижатому отклонён")
	_check(squad._has_pending_order, "Приказ прижатого отложен")
	_check(_feedback.has("Отряд прижат — не может наступать"), "Игроку сообщено об отказе")

	_set_suppression(units, 0.0)
	squad._tick_morale(0.6)
	_check(squad.morale_state == MoraleSystem.State.HELD, "Подавление снято → снова держится")
	_check(not squad._has_pending_order, "Отложенный приказ снят")
	_check(squad.get_orders().size() == 1 and squad.get_orders()[0].is_equal_approx(Vector3(0.0, 0.0, 5.0)), "Отложенный приказ выполнен при возврате в HELD")

	squad._tick_morale(0.6)
	_feedback.clear()
	_set_suppression(units, 100.0)
	squad._tick_morale(0.6)
	_check(squad.morale_state == MoraleSystem.State.BROKEN, "Среднее подавление 100 → отряд сломлен")
	_check(_feedback.has("Отряд сломлен — отходит"), "Сообщение об отходе")
	var retreat_orders: Array[Vector3] = squad.get_orders()
	_check(retreat_orders.size() == 1, "Сломленный отряд получил приказ отхода")
	if retreat_orders.size() == 1:
		_check(retreat_orders[0].z < -10.0, "Отход на 25 м от врага (в сторону от него)")

	# Наступательный приказ в BROKEN отклоняется, отход — можно.
	squad.order_move(Vector3(0.0, 0.0, 20.0))
	_check(squad.get_orders().size() == 1, "В BROKEN наступательный приказ отклонён")
	squad.order_move(Vector3(0.0, 0.0, -40.0))
	_check(squad.get_orders().size() == 1 and squad.get_orders()[0].z < -30.0, "В BROKEN приказ на отход выполняется")

	# Восстановление: 8 с без подавления → PINNED → HELD.
	_set_suppression(units, 0.0)
	for _i: int in 16:
		squad._tick_morale(0.5)
	_check(squad.morale_state == MoraleSystem.State.PINNED, "Через 8 с без подавления сломленный → прижат")
	squad._tick_morale(0.5)
	_check(squad.morale_state == MoraleSystem.State.HELD, "Подавление 0 → прижатый восстанавливается до «держится»")

	root.queue_free()
	await get_tree().process_frame


func _set_suppression(units: Array[Unit], value: float) -> void:
	for unit: Unit in units:
		unit.suppression = value


func _on_feedback(message: String) -> void:
	_feedback.append(message)


func _on_morale_changed(_state: MoraleSystem.State) -> void:
	_morale_signals += 1


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M8 morale tests: %d checks, %d failed" % [_checks, _failures])
