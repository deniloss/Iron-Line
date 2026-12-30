extends Node
## Headless-проверки M7 HUD: единый HUD (пути и тип узлов, мини-карта-заглушка,
## таймер и остановка на паузе, строки M4/M6, лента отрядов, экран результата,
## сетка без перекрытий при 1280×720) и лента своих отрядов (состав, потери,
## выделение, гибель). Запуск:
## godot --headless --path . res://tests/m7_hud_test_runner.tscn

const FRONTLINE_SCENE_PATH: String = "res://scenes/arenas/FrontlineArena.tscn"
const SQUAD_ARENA_SCENE_PATH: String = "res://scenes/arenas/SquadArena.tscn"
const SCREEN_720: Vector2 = Vector2(1280.0, 720.0)
const SCREEN_1080: Vector2 = Vector2(1920.0, 1080.0)
const ZONE_NAMES: Array[String] = [
	"status", "timer", "minimap", "roster", "selection", "feedback", "hints",
]

var _checks: int = 0
var _failures: int = 0
var _roots: Array[Node] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	await _check_hud_contract()
	await _check_timer()
	await _check_squad_hud()
	await _check_roster()


# --- HudTest: единый HUD на FrontlineArena -----------------------------------


func _check_hud_contract() -> void:
	var arena: Node3D = await _spawn_arena(FRONTLINE_SCENE_PATH, false)
	if arena == null:
		return
	var hud: FrontlineHUD = arena.get_node_or_null(^"HUD") as FrontlineHUD
	_check(hud != null, "FrontlineArena: узел HUD — FrontlineHUD")
	if hud == null:
		await _cleanup()
		return
	_check(hud.name == &"HUD" and hud.get_parent() == arena, "HUD остаётся узлом HUD арены")
	_check(hud.process_mode == Node.PROCESS_MODE_ALWAYS, "HUD работает в Always (виден на паузе)")
	_check(hud.layer == 10, "HUD на слое 10 (выше 3D и маркеров)")
	_check("пауза: нет" in hud.get_status_text(), "HUD: «пауза: нет» до паузы")
	_check("Свои: 6" in hud.get_status_text(), "HUD: «Свои: 6» (строка M4)")
	_check("Противник: 6" in hud.get_status_text(), "HUD: «Противник: 6» (строка M4)")
	GameState.set_paused(true)
	hud.refresh_now()
	_check("пауза: ДА" in hud.get_status_text(), "HUD: «пауза: ДА» после включения паузы")
	var pause_label: Label = hud.get_node_or_null(^"PauseLabel") as Label
	_check(pause_label != null and "M4" in pause_label.text, "PauseLabel: сценарий M4")
	_check(
		hud.get_node_or_null(^"PauseLabel") is Label
		and hud.get_node(^"PauseLabel").get_parent() == hud,
		"HUD/PauseLabel — прямой ребёнок HUD"
	)
	_check(
		hud.get_node_or_null(^"SelectionBox") is Control
		and hud.get_node(^"SelectionBox").get_parent() == hud,
		"HUD/SelectionBox — прямой ребёнок HUD"
	)
	_check(hud.get_child(0).name == &"SelectionBox", "SelectionBox — первый ребёнок HUD")
	for node_name: String in [
		"SelectionLabel", "TimerLabel", "CounterLabel", "SquadSummaryLabel",
		"Roster", "FeedbackLabel", "MinimapPlaceholder", "ResultOverlay",
	]:
		var node: Node = hud.get_node_or_null(NodePath(node_name))
		_check(node != null and node.get_parent() == hud, "HUD/%s — прямой ребёнок" % node_name)

	# Мини-карта-заглушка: тёмное поле, рамка, подпись, не кликабельна.
	var minimap: Control = hud.get_node_or_null(^"MinimapPlaceholder") as Control
	_check(minimap != null, "HUD/MinimapPlaceholder — Control")
	if minimap != null:
		_check(minimap.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Мини-карта не перехватывает мышь")
		_check(minimap is Panel, "Мини-карта — панель с полем и рамкой")
	var caption: Label = hud.get_node_or_null(^"MinimapPlaceholder/MinimapCaption") as Label
	_check(
		caption != null and "КАРТА · ПОЗЖЕ" in caption.text,
		"Мини-карта подписана «КАРТА · ПОЗЖЕ»"
	)
	var rects_720: Dictionary = hud.get_layout_rects(SCREEN_720)
	var rects_1080: Dictionary = hud.get_layout_rects(SCREEN_1080)
	var minimap_720: Rect2 = rects_720["minimap"]
	var minimap_1080: Rect2 = rects_1080["minimap"]
	_check(
		is_equal_approx(minimap_720.size.x, 180.0)
		and is_equal_approx(minimap_720.size.y, 180.0),
		"Мини-карта 180×180 при 720p"
	)
	_check(
		is_equal_approx(minimap_1080.size.x, 208.0)
		and is_equal_approx(minimap_1080.size.y, 208.0),
		"Мини-карта 208×208 при 1080p"
	)
	var timer_rect: Rect2 = rects_720["timer"]
	_check(
		absf(timer_rect.get_center().x - SCREEN_720.x * 0.5) <= 1.0,
		"Таймер стоит по центру верхней полосы"
	)

	# Карточка выделения: прежний формат M4.
	var selection: SelectionController = (
		arena.get_node_or_null(^"SelectionController") as SelectionController
	)
	var storm: Unit = _first_player_stormtrooper(arena)
	_check(storm != null, "FrontlineArena: найден свой штурмовик")
	if selection != null and storm != null:
		selection.select_units([storm])
		hud.refresh_now()
		var card: String = hud.get_selection_text()
		_check("Штурмовик ×1" in card, "Карточка: «Штурмовик ×1»")
		_check("Связки: 2" in card, "Карточка: «Связки: 2»")
		_check("Дым: 1" in card, "Карточка: «Дым: 1»")
		selection.clear_selection()
		hud.refresh_now()

	# FrontlineArena без отрядов не показывает ленту.
	_check(not hud.is_roster_visible(), "FrontlineArena: лента отрядов скрыта")
	_check(hud.get_roster_row_count() == 0, "FrontlineArena: в ленте 0 строк")

	# Сетка 1280×720: зоны внутри экрана и без перекрытий.
	_check_zones_720(rects_720, "FrontlineArena")
	var rects_720_squad_status: Dictionary = hud.get_layout_rects(SCREEN_720)
	var status_rect: Rect2 = rects_720_squad_status["status"]
	_check(status_rect.size.y < 100.0, "Статус M4 занимает две строки без сводки отрядов")

	# Экран результата — поверх всего HUD.
	var overlay: ColorRect = hud.get_node_or_null(^"ResultOverlay") as ColorRect
	_check(overlay != null and not overlay.visible, "Экран результата скрыт до исхода")
	_check(
		overlay != null and hud.get_child(hud.get_child_count() - 1) == overlay,
		"ResultOverlay — верхний ребёнок HUD"
	)
	EventBus.match_ended.emit(true)
	_check(overlay != null and overlay.visible, "Экран результата показывается по match_ended")
	_check(hud.get_result_title_text() == "ПОБЕДА", "Экран результата подписан «ПОБЕДА»")
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	_check(
		overlay != null
		and overlay.size.x >= viewport_size.x - 1.0
		and overlay.size.y >= viewport_size.y - 1.0,
		"Экран результата закрывает весь экран"
	)
	_check(
		overlay != null and hud.get_child(hud.get_child_count() - 1) == overlay,
		"Экран результата остаётся поверх после показа"
	)
	await _cleanup()


# --- HudTest: таймер боя -----------------------------------------------------


func _check_timer() -> void:
	var arena: Node3D = await _spawn_arena(FRONTLINE_SCENE_PATH, true)
	if arena == null:
		return
	var hud: FrontlineHUD = arena.get_node_or_null(^"HUD") as FrontlineHUD
	var scenario: ScenarioController = (
		arena.get_node_or_null(^"ScenarioController") as ScenarioController
	)
	_check(hud != null and scenario != null, "Таймер: есть HUD и ScenarioController")
	if hud == null or scenario == null:
		await _cleanup()
		return
	var timer_label: Label = hud.get_node_or_null(^"TimerLabel") as Label
	_check(timer_label != null, "Таймер: узел HUD/TimerLabel на месте")
	scenario.set("_elapsed_seconds", 0.0)
	hud.refresh_now()
	_check(hud.get_timer_text() == "ДО КОНЦА 08:00", "Таймер: «ДО КОНЦА 08:00» при лимите 8:00")
	scenario.set("_elapsed_seconds", 65.0)
	hud.refresh_now()
	_check(
		hud.get_timer_text() == "ДО КОНЦА 06:55",
		"Таймер: остаток считается от времени ScenarioController (06:55)"
	)

	# Пауза: время сценария стоит, подпись не меняется.
	var before: float = scenario.get_elapsed_seconds()
	var text_before: String = hud.get_timer_text()
	for _index: int in 8:
		await get_tree().physics_frame
	await get_tree().process_frame
	hud.refresh_now()
	_check(
		is_equal_approx(scenario.get_elapsed_seconds(), before),
		"Таймер: время сценария на паузе стоит"
	)
	_check(hud.get_timer_text() == text_before, "Таймер: подпись на паузе не меняется")

	# Снятие паузы: время снова идёт.
	GameState.set_paused(false)
	for _index: int in 20:
		await get_tree().physics_frame
	hud.refresh_now()
	_check(scenario.get_elapsed_seconds() > before, "Таймер: после снятия паузы время идёт")
	GameState.set_paused(true)
	hud.refresh_now()

	# Без лимита — «В БОЮ mm:ss».
	scenario.time_limit_seconds = 0.0
	hud.refresh_now()
	_check(hud.get_timer_text() == "В БОЮ 01:05", "Таймер без лимита: «В БОЮ 01:05»")
	scenario.time_limit_seconds = 480.0

	# Ноль лимита — акцентный цвет.
	scenario.set("_elapsed_seconds", 480.0)
	hud.refresh_now()
	_check(hud.get_timer_text() == "ДО КОНЦА 00:00", "Таймер: «ДО КОНЦА 00:00» при исчерпанном лимите")
	_check(
		timer_label != null
		and timer_label.get_theme_color("font_color") == FrontlineHUD.COLOR_ACCENT,
		"Таймер: при нуле акцентный цвет"
	)
	scenario.set("_elapsed_seconds", 0.0)
	hud.refresh_now()
	_check(
		timer_label != null
		and timer_label.get_theme_color("font_color") != FrontlineHUD.COLOR_ACCENT,
		"Таймер: обычный цвет при запасе времени"
	)
	await _cleanup()


# --- HudTest: HUD арены с отрядами ------------------------------------------


func _check_squad_hud() -> void:
	var arena: Node3D = await _spawn_arena(SQUAD_ARENA_SCENE_PATH, true)
	if arena == null:
		return
	var hud: FrontlineHUD = arena.get_node_or_null(^"HUD") as FrontlineHUD
	_check(hud != null, "SquadArena: HUD — FrontlineHUD")
	if hud == null:
		await _cleanup()
		return
	hud.refresh_now()
	var status: String = hud.get_status_text()
	_check("Свои: 19" in status, "SquadArena HUD: «Свои: 19»")
	_check("Противник: 18" in status, "SquadArena HUD: «Противник: 18»")
	_check("Отряды: 7/7" in status, "SquadArena HUD: «Отряды: 7/7»")
	_check("Бойцы: 19/19" in status, "SquadArena HUD: «Бойцы: 19/19»")

	# Лента своих отрядов.
	_check(hud.is_roster_visible(), "SquadArena: лента отрядов показана")
	_check(hud.get_roster_row_count() == 6, "SquadArena: в ленте 6 строк")
	var rows: Array[String] = hud.get_roster_rows_text()
	_check(rows.size() == 6, "SquadArena: 6 текстов строк ленты")
	var joined: String = " | ".join(rows)
	_check("Штурмовое 4/4" in joined, "Лента: «Штурмовое 4/4» (короткое имя)")
	_check("Лёгкий танк 1/1" in joined, "Лента: «Лёгкий танк 1/1»")
	var row_zero: Panel = hud.get_node_or_null(^"Roster/SquadRow0") as Panel
	_check(row_zero != null, "Лента: строка HUD/Roster/SquadRow0")
	_check(
		row_zero != null and row_zero.get_node_or_null(^"Icon") is Panel,
		"Лента: иконка-заглушка типа в строке"
	)
	_check(
		row_zero != null and row_zero.get_node_or_null(^"NameLabel") is Label,
		"Лента: имя отряда в строке"
	)
	_check(
		row_zero != null and row_zero.get_node_or_null(^"CountLabel") is Label,
		"Лента: alive/initial в строке"
	)
	var bar_fill: ColorRect = null
	if row_zero != null:
		bar_fill = row_zero.get_node_or_null(^"BarFill") as ColorRect
	_check(bar_fill != null and bar_fill.size.x > 0.0, "Лента: микрополоса заполнена")

	# Карточка отряда: имя, 4/4, роли, заряды и лечение.
	var selection: SelectionController = (
		arena.get_node_or_null(^"SelectionController") as SelectionController
	)
	var squad_a: Squad = (
		arena.get_node_or_null(^"PlayerForces/Squads/PlayerAssaultSquad") as Squad
	)
	_check(selection != null and squad_a != null, "SquadArena: есть выделение и штурмовой отряд")
	if selection != null and squad_a != null:
		selection.select_units([squad_a.members[0]])
		hud.refresh_now()
		var card: String = hud.get_selection_text()
		_check(squad_a.get_title() in card, "Карточка отряда: имя")
		_check("4/4" in card, "Карточка отряда: счётчик 4/4")
		_check(
			"Гренадёр ×2/2" in card and "Стрелок ×2/2" in card,
			"Карточка отряда: состав по ролям"
		)
		_check("Связки: 4" in card and "Дым: 2" in card, "Карточка отряда: заряды")
		# Карточка узкая (по ширине мини-карты): нулевое лечение не показываем.
		_check(not ("Лечение:" in card), "Карточка отряда: нулевое лечение скрыто")
		selection.clear_selection()
		hud.refresh_now()

	# Сетка арены с отрядами (статус в три строки) — без перекрытий.
	_check_zones_720(hud.get_layout_rects(SCREEN_720), "SquadArena")
	await _cleanup()


# --- HudRosterTest: лента своих отрядов -------------------------------------


func _check_roster() -> void:
	var arena: Node3D = await _spawn_arena(SQUAD_ARENA_SCENE_PATH, true)
	if arena == null:
		return
	var hud: FrontlineHUD = arena.get_node_or_null(^"HUD") as FrontlineHUD
	var selection: SelectionController = (
		arena.get_node_or_null(^"SelectionController") as SelectionController
	)
	var squad_a: Squad = (
		arena.get_node_or_null(^"PlayerForces/Squads/PlayerAssaultSquad") as Squad
	)
	var squad_b: Squad = (
		arena.get_node_or_null(^"PlayerForces/Squads/PlayerRifleSquad") as Squad
	)
	_check(
		hud != null and selection != null and squad_a != null and squad_b != null,
		"Лента: HUD, выделение и два своих отряда найдены"
	)
	if hud == null or selection == null or squad_a == null or squad_b == null:
		await _cleanup()
		return
	hud.refresh_now()
	_check(hud.get_roster_row_count() == 6, "Лента: 6 строк до потерь")

	# Выделение: строка выделенного отряда подсвечена, остальные — нет.
	selection.select_units([squad_a.members[0]])
	hud.refresh_now()
	var row_index: int = hud.get_roster_row_index(squad_a)
	var other_index: int = hud.get_roster_row_index(squad_b)
	_check(row_index >= 0, "Лента: строка выделенного отряда найдена")
	_check(hud.is_roster_row_selected(row_index), "Лента: выделенный отряд подсвечен")
	_check(
		other_index >= 0 and not hud.is_roster_row_selected(other_index),
		"Лента: остальные строки без подсветки"
	)
	_check(
		"4/4" in hud.get_roster_rows_text()[row_index],
		"Лента: у выделенной строки свой счётчик 4/4"
	)

	# Потери: строка отряда и сводка обновляются.
	squad_a.members[1].take_damage(100000.0)
	await get_tree().process_frame
	hud.refresh_now()
	var rows: Array[String] = hud.get_roster_rows_text()
	_check(_has_row(rows, "Штурмовое 3/4"), "Лента: потери обновили строку (3/4)")
	_check("Бойцы: 18/19" in hud.get_status_text(), "Статус: сводка учитывает потерю (18/19)")
	_check("Свои: 18" in hud.get_status_text(), "Статус: счётчик своих 18")

	# Гибель отряда: строка убирается, сводка считает 5/6.
	for member: Unit in squad_a.get_alive_members():
		member.take_damage(100000.0)
	await get_tree().process_frame
	hud.refresh_now()
	_check(hud.get_roster_row_count() == 6, "Лента: погибший отряд убран (6 строк из 6 живых)")
	rows = hud.get_roster_rows_text()
	_check(not _has_row_prefix(rows, "Штурмовое"), "Лента: имени погибшего отряда нет")
	_check("Отряды: 6/7" in hud.get_status_text(), "Статус: «Отряды: 6/7» после гибели")
	_check("Бойцы: 15/19" in hud.get_status_text(), "Статус: «Бойцы: 15/19» после гибели")
	_check(not hud.is_roster_row_selected(hud.get_roster_row_index(squad_a)), "Лента: у погибшего нет строки")
	await _cleanup()


# --- Вспомогательное ---------------------------------------------------------


func _spawn_arena(scene_path: String, pause_now: bool) -> Node3D:
	GameState.set_paused(false)
	var packed: PackedScene = load(scene_path) as PackedScene
	_check(packed != null, "Загружается %s" % scene_path.get_file())
	if packed == null:
		return null
	var arena: Node3D = packed.instantiate() as Node3D
	_roots.append(arena)
	add_child(arena)
	if pause_now:
		GameState.set_paused(true)
	await get_tree().process_frame
	return arena


func _first_player_stormtrooper(arena: Node) -> Unit:
	for node: Node in get_tree().get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not is_instance_valid(unit) or not unit.is_alive():
			continue
		if unit.team != Unit.Team.PLAYER:
			continue
		if not arena.is_ancestor_of(unit):
			continue
		if unit is Tank or unit is FieldGun:
			continue
		return unit
	return null


func _check_zones_720(rects: Dictionary, arena_name: String) -> void:
	var inside: bool = true
	for zone: String in ZONE_NAMES:
		var rect: Rect2 = rects[zone]
		if (
			rect.position.x < 0.0
			or rect.position.y < 0.0
			or rect.end.x > SCREEN_720.x + 0.01
			or rect.end.y > SCREEN_720.y + 0.01
		):
			inside = false
	_check(inside, "Зоны HUD внутри 1280×720 (%s)" % arena_name)
	var overlaps: Array[String] = []
	for first: int in ZONE_NAMES.size():
		for second: int in range(first + 1, ZONE_NAMES.size()):
			var a: Rect2 = rects[ZONE_NAMES[first]]
			var b: Rect2 = rects[ZONE_NAMES[second]]
			if a.intersects(b):
				overlaps.append("%s/%s" % [ZONE_NAMES[first], ZONE_NAMES[second]])
	_check(
		overlaps.is_empty(),
		"Зоны HUD не перекрываются при 1280×720 (%s)%s" % [
			arena_name, "" if overlaps.is_empty() else ": " + ", ".join(overlaps)
		]
	)


func _has_row(rows: Array[String], expected: String) -> bool:
	for row: String in rows:
		if row == expected:
			return true
	return false


func _has_row_prefix(rows: Array[String], prefix: String) -> bool:
	for row: String in rows:
		if row.begins_with(prefix):
			return true
	return false


func _cleanup() -> void:
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	for root: Node in _roots:
		if is_instance_valid(root) and not root.is_queued_for_deletion():
			root.queue_free()
	_roots.clear()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	GameState.set_paused(false)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M7 HUD tests: %d checks, %d failed" % [_checks, _failures])
