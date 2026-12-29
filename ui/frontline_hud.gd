class_name FrontlineHUD
extends CanvasLayer
## Минимальный HUD M4: цель, счётчики сторон, пауза/скорость, выделение и заряды,
## подсказки клавиш, сообщения команд и экран победы/поражения с кнопкой рестарта.
## Строится кодом, поэтому не требует ручной сборки узлов. Работает в `Always`.
## Узел `HUD/PauseLabel` — прямой потомок CanvasLayer: его путь используют тесты M0.

const GROUP_SELECTION: StringName = &"selection_controller"
const STATUS_REFRESH_INTERVAL: float = 0.25
const FEEDBACK_SECONDS: float = 2.8
const SELECTION_BOX_SCRIPT: GDScript = preload("res://ui/selection_box.gd")

const COLOR_TEXT: Color = Color(0.93, 0.9, 0.8, 1.0)
const COLOR_MUTED: Color = Color(0.7, 0.72, 0.65, 1.0)
const COLOR_ACCENT: Color = Color(0.96, 0.78, 0.45, 1.0)
const COLOR_WIN: Color = Color(0.99, 0.83, 0.42, 1.0)
const COLOR_LOSS: Color = Color(0.92, 0.4, 0.3, 1.0)

var _status_label: Label
var _selection_label: Label
var _status_panel: Panel
var _selection_panel: Panel
var _feedback_label: Label
var _result_overlay: ColorRect
var _result_title: Label
var _result_detail: Label
var _restart_button: Button
var _arena: Node
var _refresh_timer: float = 0.0
var _feedback_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_arena = get_parent()
	_build_ui()
	EventBus.pause_changed.connect(_on_pause_changed)
	EventBus.time_scale_changed.connect(_on_time_scale_changed)
	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.squad_selection_changed.connect(_on_squad_selection_changed)
	EventBus.unit_died.connect(_on_unit_died)
	EventBus.match_ended.connect(_on_match_ended)
	EventBus.command_feedback.connect(_on_command_feedback)
	_refresh()


func _exit_tree() -> void:
	if EventBus.pause_changed.is_connected(_on_pause_changed):
		EventBus.pause_changed.disconnect(_on_pause_changed)
	if EventBus.time_scale_changed.is_connected(_on_time_scale_changed):
		EventBus.time_scale_changed.disconnect(_on_time_scale_changed)
	if EventBus.selection_changed.is_connected(_on_selection_changed):
		EventBus.selection_changed.disconnect(_on_selection_changed)
	if EventBus.squad_selection_changed.is_connected(_on_squad_selection_changed):
		EventBus.squad_selection_changed.disconnect(_on_squad_selection_changed)
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)
	if EventBus.match_ended.is_connected(_on_match_ended):
		EventBus.match_ended.disconnect(_on_match_ended)
	if EventBus.command_feedback.is_connected(_on_command_feedback):
		EventBus.command_feedback.disconnect(_on_command_feedback)


func _process(delta: float) -> void:
	if _feedback_timer > 0.0:
		_feedback_timer = maxf(_feedback_timer - delta, 0.0)
		if _feedback_timer <= 0.0:
			_feedback_label.text = ""
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = STATUS_REFRESH_INTERVAL
		_refresh()


func _on_pause_changed(_is_paused: bool) -> void:
	_refresh_status()


func _on_time_scale_changed(_scale: float) -> void:
	_refresh_status()


func _on_selection_changed(_units: Array[Unit]) -> void:
	_refresh_selection()


func _on_squad_selection_changed(_squads: Array[Squad]) -> void:
	_refresh_selection()


func _on_unit_died(_unit: Unit) -> void:
	_refresh()


func _on_command_feedback(message: String) -> void:
	_feedback_label.text = message
	_feedback_timer = FEEDBACK_SECONDS


func _on_match_ended(victory: bool) -> void:
	_result_overlay.visible = true
	_result_title.text = "ПОБЕДА" if victory else "ПОРАЖЕНИЕ"
	_result_title.add_theme_color_override("font_color", COLOR_WIN if victory else COLOR_LOSS)
	var elapsed: int = int(_get_elapsed_seconds())
	var outcome: String = "Противник уничтожен." if victory else "Ваш отряд уничтожен."
	if not victory and _was_timeout():
		outcome = "Время вышло — противник удержал позиции."
	_result_detail.text = "%s\nВремя боя: %d:%02d\nR — начать заново" % [
		outcome, elapsed / 60, elapsed % 60
	]
	_refresh()


func _on_restart_pressed() -> void:
	GameState.restart_match()


func _get_elapsed_seconds() -> float:
	var controller: Node = get_tree().get_first_node_in_group(ScenarioController.GROUP_SCENARIO)
	if controller != null and controller.has_method("get_elapsed_seconds"):
		return float(controller.call("get_elapsed_seconds"))
	return 0.0


func _was_timeout() -> bool:
	var controller: Node = get_tree().get_first_node_in_group(ScenarioController.GROUP_SCENARIO)
	return controller != null and controller.has_method("is_timed_out") and bool(controller.call("is_timed_out"))


func _get_remaining_seconds() -> float:
	var controller: Node = get_tree().get_first_node_in_group(ScenarioController.GROUP_SCENARIO)
	if controller == null or not controller.has_method("get_elapsed_seconds"):
		return 0.0
	var limit: float = float(controller.get("time_limit_seconds"))
	if limit <= 0.0:
		return 0.0
	return maxf(limit - float(controller.call("get_elapsed_seconds")), 0.0)


func _refresh() -> void:
	_refresh_status()
	_refresh_selection()


func _refresh_status() -> void:
	if _status_label == null:
		return
	var counters: String = "Свои: %d   ·   Противник: %d   ·   %d:%02d" % [
		_count_team(Unit.Team.PLAYER),
		_count_team(Unit.Team.ENEMY),
		int(_get_remaining_seconds()) / 60,
		int(_get_remaining_seconds()) % 60,
	]
	var pause_line: String = "SPACE — пауза: %s   ·   скорость ×%d" % [
		"ДА" if GameState.is_paused else "нет",
		int(GameState.time_scale),
	]
	var squad_line: String = _squad_status_line()
	if squad_line.is_empty():
		# Тексты M4 без отрядов не меняются: их ждут тесты FrontlineArena.
		_status_label.text = (
			"ЛИНИЯ ФРОНТА · M4\nУничтожьте противника. Лимит — 8:00.\n"
			+ counters + "\n" + pause_line
		)
	else:
		_status_label.text = (
			"ОТРЯДЫ · SQUAD ARENA\nУничтожьте противника. Лимит — 8:00.\n"
			+ counters + "\n" + squad_line + "\n" + pause_line
		)
	_fit_status_panel()


func _refresh_selection() -> void:
	if _selection_label == null:
		return
	var squads: Array[Squad] = _get_selected_squads()
	if not squads.is_empty():
		_selection_label.text = _format_squad_card(squads)
		_fit_selection_panel()
		return
	var selected: Array[Unit] = _get_selected_units()
	if selected.is_empty():
		_selection_label.text = "ВЫДЕЛЕНО: 0\nЛКМ — выбрать своих бойцов\nG — связка  ·  F — дым"
		_fit_selection_panel()
		return
	var names: Dictionary = {}
	var order: Array[String] = []
	var satchels: int = 0
	var smokes: int = 0
	for unit: Unit in selected:
		if unit == null or not is_instance_valid(unit):
			continue
		var unit_name: String = "Юнит"
		if unit.profile != null and not unit.profile.display_name.is_empty():
			unit_name = unit.profile.display_name
		if not names.has(unit_name):
			order.append(unit_name)
		names[unit_name] = int(names.get(unit_name, 0)) + 1
		satchels += unit.satchel_charges_left
		smokes += unit.smoke_charges_left
	var summary: String = ""
	for index: int in order.size():
		if index > 0:
			summary += " · "
		summary += "%s ×%d" % [order[index], int(names[order[index]])]
	_selection_label.text = "ВЫДЕЛЕНО: %d\n%s\nСвязки: %d  ·  Дым: %d" % [
		selected.size(), summary, satchels, smokes
	]
	_fit_selection_panel()


## S1: карточка отряда(ов) вместо списка отдельных бойцов.
func _format_squad_card(squads: Array[Squad]) -> String:
	var lines: Array[String] = []
	var total_alive: int = 0
	var total_initial: int = 0
	var satchels: int = 0
	var smokes: int = 0
	var healing: int = 0
	for squad: Squad in squads:
		total_alive += squad.alive_count
		total_initial += squad.initial_count
		satchels += squad.get_satchel_charges()
		smokes += squad.get_smoke_charges()
		healing += squad.get_medic_charges()
		lines.append("%s · %d/%d" % [squad.get_title(), squad.alive_count, squad.initial_count])
		var roles: String = squad.get_role_summary()
		if not roles.is_empty():
			lines.append(("  " + roles) if squads.size() > 1 else roles)
	if squads.size() > 1:
		lines.append("Бойцы: %d/%d" % [total_alive, total_initial])
	lines.append("Связки: %d  ·  Дым: %d  ·  Лечение: %d" % [satchels, smokes, healing])
	return "\n".join(lines)


## Строка «Отряды: N/M · Бойцы: A/B» для арен с отрядами; для M4 — пусто.
func _squad_status_line() -> String:
	var all_squads: Array[Squad] = _get_all_squads()
	if all_squads.is_empty():
		return ""
	var squads_alive: int = 0
	var squads_total: int = 0
	var units_alive: int = 0
	var units_total: int = 0
	for squad: Squad in all_squads:
		if squad.team != Unit.Team.PLAYER:
			continue
		squads_total += 1
		if squad.is_alive():
			squads_alive += 1
		units_alive += squad.alive_count
		units_total += squad.initial_count
	return "Отряды: %d/%d   ·   Бойцы: %d/%d" % [
		squads_alive, squads_total, units_alive, units_total
	]


func _fit_status_panel() -> void:
	if _status_panel == null or _status_label == null:
		return
	var lines: int = _status_label.text.count("\n") + 1
	var height: float = maxf(126.0, 24.0 + float(lines) * 25.0 + 14.0)
	_status_panel.size = Vector2(500.0, height)
	_status_label.size = Vector2(466.0, height - 24.0)


func _fit_selection_panel() -> void:
	if _selection_panel == null or _selection_label == null:
		return
	var lines: int = _selection_label.text.count("\n") + 1
	var height: float = maxf(132.0, 24.0 + float(lines) * 23.0 + 16.0)
	_selection_panel.offset_bottom = _selection_panel.offset_top + height
	_selection_label.offset_bottom = _selection_label.offset_top + height - 24.0


func _get_selected_squads() -> Array[Squad]:
	var result: Array[Squad] = []
	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null or not selection.has_method("get_selected_squads"):
		return result
	var raw: Variant = selection.call("get_selected_squads")
	if not (raw is Array):
		return result
	for node: Variant in raw:
		var squad: Squad = node as Squad
		if squad != null and is_instance_valid(squad):
			result.append(squad)
	return result


func _get_all_squads() -> Array[Squad]:
	var result: Array[Squad] = []
	for node: Node in get_tree().get_nodes_in_group(Squad.GROUP_SQUADS):
		var squad: Squad = node as Squad
		if squad == null or not is_instance_valid(squad):
			continue
		if _arena != null and is_instance_valid(_arena):
			if _arena != squad and not _arena.is_ancestor_of(squad):
				continue
		result.append(squad)
	return result


func _get_selected_units() -> Array[Unit]:
	var result: Array[Unit] = []
	var selection: Node = get_tree().get_first_node_in_group(GROUP_SELECTION)
	if selection == null:
		return result
	var raw: Variant = selection.call("get_selected")
	if not (raw is Array):
		return result
	for node: Variant in raw:
		var unit: Unit = node as Unit
		if unit != null and is_instance_valid(unit):
			result.append(unit)
	return result


func _count_team(team: int) -> int:
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group(Unit.GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not unit.is_alive() or unit.team != team:
			continue
		if _arena != null and is_instance_valid(_arena):
			if _arena != unit and not _arena.is_ancestor_of(unit):
				continue
		count += 1
	return count


func get_status_text() -> String:
	return _status_label.text if _status_label != null else ""


func get_selection_text() -> String:
	return _selection_label.text if _selection_label != null else ""


func is_result_visible() -> bool:
	return _result_overlay != null and _result_overlay.visible


func get_result_title_text() -> String:
	return _result_title.text if _result_title != null else ""


# --- Сборка интерфейса -----------------------------------------------------


func _build_ui() -> void:
	# Рамка выделения: M4 собирает интерфейс кодом, поэтому в .tscn её нет.
	# Первым потомком — чтобы рисовалась под панелями HUD.
	var selection_box: Control = Control.new()
	selection_box.name = "SelectionBox"
	selection_box.set_script(SELECTION_BOX_SCRIPT)
	selection_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	selection_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(selection_box)

	var status_panel: Panel = Panel.new()
	status_panel.name = "StatusPanel"
	status_panel.position = Vector2(24.0, 24.0)
	status_panel.size = Vector2(500.0, 126.0)
	status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(status_panel)
	_status_panel = status_panel

	_status_label = Label.new()
	_status_label.name = "PauseLabel"
	_status_label.position = Vector2(42.0, 36.0)
	_status_label.size = Vector2(466.0, 102.0)
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", COLOR_TEXT)
	_status_label.add_theme_constant_override("line_spacing", 3)
	add_child(_status_label)

	var selection_panel: Panel = Panel.new()
	selection_panel.name = "SelectionPanel"
	selection_panel.anchor_left = 1.0
	selection_panel.anchor_right = 1.0
	selection_panel.offset_left = -484.0
	selection_panel.offset_right = -24.0
	selection_panel.offset_top = 24.0
	selection_panel.offset_bottom = 156.0
	selection_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(selection_panel)
	_selection_panel = selection_panel

	_selection_label = Label.new()
	_selection_label.name = "SelectionLabel"
	_selection_label.anchor_left = 1.0
	_selection_label.anchor_right = 1.0
	_selection_label.offset_left = -466.0
	_selection_label.offset_right = -42.0
	_selection_label.offset_top = 36.0
	_selection_label.offset_bottom = 144.0
	_selection_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_selection_label.add_theme_font_size_override("font_size", 16)
	_selection_label.add_theme_color_override("font_color", COLOR_TEXT)
	_selection_label.add_theme_constant_override("line_spacing", 3)
	add_child(_selection_label)

	var hints_panel: Panel = Panel.new()
	hints_panel.name = "HintsPanel"
	hints_panel.anchor_left = 0.0
	hints_panel.anchor_right = 1.0
	hints_panel.anchor_top = 1.0
	hints_panel.anchor_bottom = 1.0
	hints_panel.offset_left = 24.0
	hints_panel.offset_right = -24.0
	hints_panel.offset_top = -108.0
	hints_panel.offset_bottom = -20.0
	hints_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(hints_panel)

	var hints_label: Label = Label.new()
	hints_label.name = "HintLabel"
	hints_label.anchor_left = 0.0
	hints_label.anchor_right = 1.0
	hints_label.anchor_top = 1.0
	hints_label.anchor_bottom = 1.0
	hints_label.offset_left = 40.0
	hints_label.offset_right = -40.0
	hints_label.offset_top = -100.0
	hints_label.offset_bottom = -24.0
	hints_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hints_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hints_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hints_label.add_theme_font_size_override("font_size", 15)
	hints_label.add_theme_color_override("font_color", COLOR_MUTED)
	hints_label.text = "ЛКМ — выбор  ·  ПКМ — идти  ·  Shift+ПКМ — очередь  ·  WASD — камера  ·  колесо/тачпад — зум\nSPACE — пауза  ·  1/2/3 — скорость  ·  G — связка  ·  F — дым в точку курсора  ·  R — заново\nТанк не пробить в лоб: зайдите в борт или корму, либо примените связку G."
	add_child(hints_label)

	_feedback_label = Label.new()
	_feedback_label.name = "FeedbackLabel"
	_feedback_label.anchor_left = 0.0
	_feedback_label.anchor_right = 1.0
	_feedback_label.anchor_top = 1.0
	_feedback_label.anchor_bottom = 1.0
	_feedback_label.offset_top = -148.0
	_feedback_label.offset_bottom = -116.0
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feedback_label.add_theme_font_size_override("font_size", 18)
	_feedback_label.add_theme_color_override("font_color", COLOR_ACCENT)
	add_child(_feedback_label)

	_build_result_overlay()


func _build_result_overlay() -> void:
	_result_overlay = ColorRect.new()
	_result_overlay.name = "ResultOverlay"
	_result_overlay.color = Color(0.015, 0.02, 0.018, 0.78)
	_result_overlay.anchor_right = 1.0
	_result_overlay.anchor_bottom = 1.0
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_overlay.visible = false
	add_child(_result_overlay)

	var center: CenterContainer = CenterContainer.new()
	center.name = "ResultCenter"
	center.anchor_right = 1.0
	center.anchor_bottom = 1.0
	_result_overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "ResultPanel"
	panel.custom_minimum_size = Vector2(500.0, 260.0)
	panel.add_theme_stylebox_override("panel", _panel_style(0.97))
	center.add_child(panel)

	var margin: MarginContainer = MarginContainer.new()
	margin.name = "ResultMargin"
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var box: VBoxContainer = VBoxContainer.new()
	box.name = "ResultBox"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)

	_result_title = Label.new()
	_result_title.name = "ResultTitle"
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 46)
	_result_title.add_theme_color_override("font_color", COLOR_WIN)
	box.add_child(_result_title)

	_result_detail = Label.new()
	_result_detail.name = "ResultDetail"
	_result_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_detail.custom_minimum_size = Vector2(420.0, 0.0)
	_result_detail.add_theme_font_size_override("font_size", 19)
	_result_detail.add_theme_color_override("font_color", COLOR_TEXT)
	box.add_child(_result_detail)

	_restart_button = Button.new()
	_restart_button.name = "RestartButton"
	_restart_button.text = "Начать заново  (R)"
	_restart_button.custom_minimum_size = Vector2(280.0, 46.0)
	_restart_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_restart_button.add_theme_font_size_override("font_size", 19)
	_restart_button.pressed.connect(_on_restart_pressed)
	box.add_child(_restart_button)


func _panel_style(alpha: float = 0.8) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.064, 0.06, alpha)
	style.border_color = Color(0.6, 0.53, 0.35, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	return style
