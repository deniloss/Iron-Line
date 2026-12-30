class_name FrontlineHUD
extends CanvasLayer
## Единый HUD M7: верхняя полоса (слева сценарий/пауза/скорость и счётчики, по центру
## таймер боя, справа мини-карта-заглушка), лента своих отрядов слева под полосой,
## карточка выделения справа под мини-картой, сообщение и подсказки снизу по центру,
## экран результата поверх всего HUD.
##
## Строится кодом, поэтому не требует ручной сборки узлов, и работает в `Always`:
## на тактической паузе HUD продолжает обновляться, но время берёт только у
## `ScenarioController` (Pausable), поэтому таймер на паузе стоит.
##
## Совместимость: `HUD/PauseLabel` и `HUD/SelectionBox` — прямые дети CanvasLayer
## (пути тестов M0/M4/M6), `get_status_text()` склеивает прежние строки M4/M6,
## `get_selection_text()` сохраняет прежний текст карточки. Карточки только
## отображаются: `mouse_filter = IGNORE`, ввод не меняется.

const GROUP_SELECTION: StringName = &"selection_controller"
const STATUS_REFRESH_INTERVAL: float = 0.25
const FEEDBACK_SECONDS: float = 2.8
const SELECTION_BOX_SCRIPT: GDScript = preload("res://ui/selection_box.gd")

## Сетка HUD при 1280×720 (минимум дизайна): поля 24 px, зазор между зонами 12 px.
const MARGIN: float = 24.0
const ZONE_GAP: float = 12.0
const BOTTOM_MARGIN: float = 20.0
const STATUS_WIDTH: float = 200.0
const STATUS_LINE_HEIGHT: float = 18.0
const TIMER_WIDTH: float = 320.0
const TIMER_HEIGHT: float = 44.0
## Мини-карта: 180×180 при 720p, 208×208 при 1080p, между ними — линейно.
const MINIMAP_MIN_SIZE: float = 180.0
const MINIMAP_MAX_SIZE: float = 208.0
const MINIMAP_CAPTION_TEXT: String = "КАРТА · ПОЗЖЕ"
const SELECTION_LINE_HEIGHT: float = 18.0
## Сколько строк карточки выделения резервирует сетка (2 отряда = имя+роли+итоги).
const SELECTION_MAX_LINES: int = 6
const ROSTER_MAX_ROWS: int = 6
const ROSTER_ROW_HEIGHT: float = 26.0
const ROSTER_HEADER_HEIGHT: float = 18.0
const ROSTER_PADDING: float = 8.0
const HINTS_HEIGHT: float = 64.0
const FEEDBACK_HEIGHT: float = 30.0
const FEEDBACK_WIDTH: float = 500.0
const LABEL_PADDING: float = 14.0
const BAR_HEIGHT: float = 3.0

const COLOR_TEXT: Color = Color(0.93, 0.9, 0.8, 1.0)
const COLOR_MUTED: Color = Color(0.7, 0.72, 0.65, 1.0)
const COLOR_ACCENT: Color = Color(0.96, 0.78, 0.45, 1.0)
const COLOR_WIN: Color = Color(0.99, 0.83, 0.42, 1.0)
const COLOR_LOSS: Color = Color(0.92, 0.4, 0.3, 1.0)
const COLOR_BAR_GOOD: Color = Color(0.56, 0.72, 0.43, 1.0)
const COLOR_BAR_WARN: Color = Color(0.86, 0.68, 0.32, 1.0)
const COLOR_BAR_BAD: Color = Color(0.8, 0.34, 0.28, 1.0)

var _status_label: Label
var _counter_label: Label
var _squad_summary_label: Label
var _timer_label: Label
var _minimap: Panel
var _minimap_caption: Label
var _status_panel: Panel
var _selection_label: Label
var _selection_panel: Panel
var _roster_panel: Panel
var _roster_header: Label
var _roster_rows: Array[Panel] = []
var _roster_icons: Array[Panel] = []
var _roster_glyphs: Array[Label] = []
var _roster_names: Array[Label] = []
var _roster_counts: Array[Label] = []
var _roster_bars: Array[ColorRect] = []
var _hints_panel: Panel
var _hints_label: Label
var _feedback_label: Label
var _result_overlay: ColorRect
var _result_title: Label
var _result_detail: Label
var _restart_button: Button
var _arena: Node
var _refresh_timer: float = 0.0
var _feedback_timer: float = 0.0
var _roster_bar_width: float = 0.0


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
	EventBus.squad_destroyed.connect(_on_squad_destroyed)
	EventBus.match_ended.connect(_on_match_ended)
	EventBus.command_feedback.connect(_on_command_feedback)
	var viewport: Viewport = get_viewport()
	if viewport != null:
		viewport.size_changed.connect(_on_viewport_resized)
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
	if EventBus.squad_destroyed.is_connected(_on_squad_destroyed):
		EventBus.squad_destroyed.disconnect(_on_squad_destroyed)
	if EventBus.match_ended.is_connected(_on_match_ended):
		EventBus.match_ended.disconnect(_on_match_ended)
	if EventBus.command_feedback.is_connected(_on_command_feedback):
		EventBus.command_feedback.disconnect(_on_command_feedback)
	var viewport: Viewport = get_viewport()
	if viewport != null and viewport.size_changed.is_connected(_on_viewport_resized):
		viewport.size_changed.disconnect(_on_viewport_resized)


func _process(delta: float) -> void:
	if _feedback_timer > 0.0:
		_feedback_timer = maxf(_feedback_timer - delta, 0.0)
		if _feedback_timer <= 0.0 and _feedback_label != null:
			_feedback_label.text = ""
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = STATUS_REFRESH_INTERVAL
		_refresh()


func _on_pause_changed(_is_paused: bool) -> void:
	_refresh_status()
	_refresh_timer_label()


func _on_time_scale_changed(_scale: float) -> void:
	_refresh_status()
	_refresh_timer_label()


func _on_selection_changed(_units: Array[Unit]) -> void:
	_refresh_selection()
	_refresh_roster()
	_apply_layout()


func _on_squad_selection_changed(_squads: Array[Squad]) -> void:
	_refresh_selection()
	_refresh_roster()
	_apply_layout()


func _on_unit_died(_unit: Unit) -> void:
	_refresh()


func _on_squad_destroyed(_squad: Squad) -> void:
	_refresh()


func _on_command_feedback(message: String) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = message
	_feedback_timer = FEEDBACK_SECONDS


func _on_viewport_resized() -> void:
	_apply_layout()


func _on_match_ended(victory: bool) -> void:
	if _result_overlay == null:
		return
	_result_overlay.visible = true
	# Экран результата — всегда поверх остальных узлов HUD.
	move_child(_result_overlay, get_child_count() - 1)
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


# --- Данные сценария и матча -------------------------------------------------


func _get_scenario() -> Node:
	return get_tree().get_first_node_in_group(ScenarioController.GROUP_SCENARIO)


func _get_elapsed_seconds() -> float:
	var controller: Node = _get_scenario()
	if controller != null and controller.has_method("get_elapsed_seconds"):
		return float(controller.call("get_elapsed_seconds"))
	return 0.0


func _was_timeout() -> bool:
	var controller: Node = _get_scenario()
	return controller != null and controller.has_method("is_timed_out") and bool(
		controller.call("is_timed_out")
	)


# --- Обновление текстов ------------------------------------------------------


func _refresh() -> void:
	_refresh_status()
	_refresh_selection()
	_refresh_roster()
	_refresh_timer_label()
	_apply_layout()


func _refresh_status() -> void:
	if _status_label == null or _counter_label == null:
		return
	# Короткий статус паузы: «M4 · пауза: ДА · ×1» (тесты M0/M4 ждут «пауза: …»).
	_status_label.text = "%s · пауза: %s · ×%d" % [
		"S1" if _has_squads() else "M4",
		"ДА" if GameState.is_paused else "нет",
		int(GameState.time_scale),
	]
	# Вердикт владельца 2026-12-30: «Противник: N» считает ВСЕХ живых врагов,
	# включая скрытых туманом, — фильтра видимости здесь нет и не должно быть.
	_counter_label.text = "Свои: %d · Противник: %d" % [
		_count_team(Unit.Team.PLAYER),
		_count_team(Unit.Team.ENEMY),
	]
	var summary: String = _squad_status_line()
	_squad_summary_label.text = summary
	_squad_summary_label.visible = not summary.is_empty()
	_hints_label.text = _hint_text()


## Таймер боя: «ДО КОНЦА mm:ss» при лимите, «В БОЮ mm:ss» без лимита.
## Источник — `ScenarioController`: на паузе его время стоит, поэтому стоит и подпись.
func _refresh_timer_label() -> void:
	if _timer_label == null:
		return
	var controller: Node = _get_scenario()
	var elapsed: float = 0.0
	var limit: float = 0.0
	if controller != null:
		if controller.has_method("get_elapsed_seconds"):
			elapsed = maxf(float(controller.call("get_elapsed_seconds")), 0.0)
		limit = maxf(float(controller.get("time_limit_seconds")), 0.0)
	var at_zero: bool = false
	var text: String = ""
	if limit > 0.0:
		var remaining: float = maxf(limit - elapsed, 0.0)
		at_zero = remaining <= 0.0 or _was_timeout()
		text = "ДО КОНЦА %s" % _format_time(int(ceil(remaining)))
	else:
		text = "В БОЮ %s" % _format_time(int(floor(elapsed)))
	_timer_label.text = text
	_timer_label.add_theme_color_override(
		"font_color", COLOR_ACCENT if at_zero else COLOR_TEXT
	)


func _format_time(total_seconds: int) -> String:
	var total: int = maxi(total_seconds, 0)
	return "%02d:%02d" % [total / 60, total % 60]


func _hint_text() -> String:
	var first: String = (
		"ЛКМ — выбор отряда · ПКМ — идти · Shift+ПКМ — очередь · WASD — камера · колесо — зум"
		if _has_squads()
		else "ЛКМ — выбор · ПКМ — идти · Shift+ПКМ — очередь · WASD — камера · колесо/тачпад — зум"
	)
	return first + "\n" + (
		"SPACE — пауза · 1/2/3 — скорость · G — связка · F — дым в точку курсора · R — заново"
	)


func _refresh_selection() -> void:
	if _selection_label == null:
		return
	var squads: Array[Squad] = _get_selected_squads()
	if not squads.is_empty():
		_selection_label.text = _format_squad_card(squads)
		return
	var selected: Array[Unit] = _get_selected_units()
	if selected.is_empty():
		_selection_label.text = "ВЫДЕЛЕНО: 0\nЛКМ — выбрать отряд\nG — связка  ·  F — дым"
		return
	var names: Dictionary = {}
	var order: Array[String] = []
	var satchels: int = 0
	var smokes: int = 0
	var healing: int = 0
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
		healing += maxi(unit.medic_charges_left, 0)
	var summary: String = ""
	for index: int in order.size():
		if index > 0:
			summary += " · "
		summary += "%s ×%d" % [order[index], int(names[order[index]])]
	var charges: String = "Связки: %d · Дым: %d" % [satchels, smokes]
	if healing > 0:
		charges += "\nЛечение: %d" % healing
	_selection_label.text = "ВЫДЕЛЕНО: %d\n%s\n%s" % [selected.size(), summary, charges]


## S1: карточка отряда(ов) вместо списка отдельных бойцов. Текст прежний (тесты M6).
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
		lines.append("Мораль: %s" % MoraleSystem.label(squad.morale_state))
		var prone_count: int = 0
		var digging: float = 0.0
		for member: Unit in squad.get_alive_members():
			if member.is_prone:
				prone_count += 1
			digging = maxf(digging, member.entrench_progress)
		if prone_count > 0:
			lines.append("Лежит: %d" % prone_count)
		if digging > 0.0 and digging < 0.999:
			lines.append("Окапывается: %d %%" % roundi(digging * 100.0))
		var roles: String = squad.get_role_summary()
		if not roles.is_empty():
			# Владелец 2026-12-30: роли — каждая с новой строки, карточка шириной с мини-карту.
			var role_lines: String = roles.replace(" · ", "\n")
			lines.append(("  " + role_lines.replace("\n", "\n  ")) if squads.size() > 1 else role_lines)
	if squads.size() > 1:
		lines.append("Бойцы: %d/%d" % [total_alive, total_initial])
	lines.append("Связки: %d · Дым: %d" % [satchels, smokes])
	if healing > 0:
		lines.append("Лечение: %d" % healing)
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
	return "Отряды: %d/%d · Бойцы: %d/%d" % [
		squads_alive, squads_total, units_alive, units_total
	]


# --- Лента своих отрядов -----------------------------------------------------


func _refresh_roster() -> void:
	if _roster_panel == null:
		return
	var squads: Array[Squad] = _get_player_squads()
	var selected: Array[Squad] = _get_selected_squads()
	_roster_panel.visible = not squads.is_empty()
	_roster_header.visible = not squads.is_empty()
	var visible_rows: int = mini(squads.size(), ROSTER_MAX_ROWS)
	for index: int in _roster_rows.size():
		var row: Panel = _roster_rows[index]
		row.visible = index < visible_rows
		if not row.visible:
			continue
		var squad: Squad = squads[index]
		var is_selected: bool = selected.has(squad)
		row.set_meta(&"squad", squad)
		row.set_meta(&"selected", is_selected)
		row.add_theme_stylebox_override("panel", _row_style(is_selected))
		_roster_icons[index].add_theme_stylebox_override("panel", _icon_style(squad))
		_roster_glyphs[index].text = _squad_kind_glyph(squad)
		# Узкая лента (по ширине окна паузы): в строке — короткое имя без «отделение».
		_roster_names[index].text = squad.get_title().replace(" отделение", "")
		_roster_counts[index].text = "%d/%d" % [squad.alive_count, squad.initial_count]
		var fraction: float = 0.0
		if squad.initial_count > 0:
			fraction = clampf(
				float(squad.alive_count) / float(squad.initial_count), 0.0, 1.0
			)
		var fill: ColorRect = _roster_bars[index]
		fill.color = _bar_color(fraction)
		fill.size = Vector2(maxf(_roster_bar_width * fraction, 0.0), BAR_HEIGHT)


func _squad_kind_glyph(squad: Squad) -> String:
	if squad.profile == null:
		return "П"
	match squad.profile.kind:
		SquadProfile.Kind.VEHICLE:
			return "Т"
		SquadProfile.Kind.GUN:
			return "О"
		_:
			return "П"


func _bar_color(fraction: float) -> Color:
	if fraction >= 0.5:
		return COLOR_BAR_GOOD
	if fraction >= 0.25:
		return COLOR_BAR_WARN
	return COLOR_BAR_BAD


# --- Сборка интерфейса -------------------------------------------------------


func _build_ui() -> void:
	# Рамка выделения: M4 собирает интерфейс кодом, поэтому в .tscn её нет.
	# Первым потомком — чтобы рисовалась под панелями HUD.
	var selection_box: Control = Control.new()
	selection_box.name = "SelectionBox"
	selection_box.set_script(SELECTION_BOX_SCRIPT)
	selection_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	selection_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(selection_box)

	_build_status_panel()
	_build_timer()
	_build_minimap()
	_build_roster()
	_build_selection_card()
	_build_hints()
	_build_feedback()
	_build_result_overlay()


func _build_status_panel() -> void:
	_status_panel = Panel.new()
	_status_panel.name = "StatusPanel"
	_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_status_panel)

	_status_label = _make_label("PauseLabel", 12, COLOR_TEXT)
	add_child(_status_label)

	_counter_label = _make_label("CounterLabel", 12, COLOR_TEXT)
	add_child(_counter_label)

	_squad_summary_label = _make_label("SquadSummaryLabel", 12, COLOR_MUTED)
	_squad_summary_label.visible = false
	add_child(_squad_summary_label)


func _build_timer() -> void:
	_timer_label = _make_label("TimerLabel", 20, COLOR_TEXT)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_timer_label)


func _build_minimap() -> void:
	_minimap = Panel.new()
	_minimap.name = "MinimapPlaceholder"
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap.add_theme_stylebox_override("panel", _minimap_style())
	add_child(_minimap)

	_minimap_caption = _make_label("MinimapCaption", 11, COLOR_MUTED)
	_minimap_caption.text = MINIMAP_CAPTION_TEXT
	_minimap_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_minimap_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_minimap.add_child(_minimap_caption)


func _build_roster() -> void:
	_roster_panel = Panel.new()
	_roster_panel.name = "Roster"
	_roster_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_roster_panel.add_theme_stylebox_override("panel", _panel_style())
	_roster_panel.visible = false
	add_child(_roster_panel)

	_roster_header = _make_label("RosterHeader", 11, COLOR_MUTED)
	_roster_header.text = "СВОИ ОТРЯДЫ"
	_roster_panel.add_child(_roster_header)

	for index: int in ROSTER_MAX_ROWS:
		_build_roster_row(index)


func _build_roster_row(index: int) -> void:
	var row: Panel = Panel.new()
	row.name = "SquadRow%d" % index
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", _row_style(false))
	_roster_panel.add_child(row)
	_roster_rows.append(row)

	var icon: Panel = Panel.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.add_theme_stylebox_override("panel", _icon_style(null))
	row.add_child(icon)
	_roster_icons.append(icon)

	var glyph: Label = _make_label("IconGlyph", 10, Color(0.12, 0.1, 0.07, 1.0))
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.add_child(glyph)
	_roster_glyphs.append(glyph)

	var name_label: Label = _make_label("NameLabel", 12, COLOR_TEXT)
	name_label.clip_text = true
	row.add_child(name_label)
	_roster_names.append(name_label)

	var count_label: Label = _make_label("CountLabel", 12, COLOR_TEXT)
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count_label)
	_roster_counts.append(count_label)

	var bar_back: ColorRect = ColorRect.new()
	bar_back.name = "BarBack"
	bar_back.color = Color(0.17, 0.18, 0.15, 0.9)
	bar_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar_back)

	var bar_fill: ColorRect = ColorRect.new()
	bar_fill.name = "BarFill"
	bar_fill.color = COLOR_BAR_GOOD
	bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar_fill)
	_roster_bars.append(bar_fill)


func _build_selection_card() -> void:
	_selection_panel = Panel.new()
	_selection_panel.name = "SelectionPanel"
	_selection_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_selection_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_selection_panel)

	_selection_label = _make_label("SelectionLabel", 12, COLOR_TEXT)
	add_child(_selection_label)


func _build_hints() -> void:
	_hints_panel = Panel.new()
	_hints_panel.name = "HintsPanel"
	_hints_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints_panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(_hints_panel)

	_hints_label = _make_label("HintLabel", 14, COLOR_MUTED)
	_hints_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hints_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hints_panel.add_child(_hints_label)


func _build_feedback() -> void:
	_feedback_label = _make_label("FeedbackLabel", 18, COLOR_ACCENT)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_feedback_label)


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


func _make_label(node_name: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.name = node_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("line_spacing", 2)
	return label


# --- Сетка и раскладка -------------------------------------------------------


## Прямоугольники зон HUD для размера экрана. Зависит только от размера и наличия
## отрядов в арене (высота статуса); тесты проверяют по ней отсутствие перекрытий
## при 1280×720.
func get_layout_rects(size: Vector2) -> Dictionary:
	var width: float = maxf(size.x, 1.0)
	var height: float = maxf(size.y, 1.0)
	var left_width: float = minf(STATUS_WIDTH, width * 0.3125)
	var timer_width: float = minf(TIMER_WIDTH, width * 0.25)
	var minimap_size: float = _minimap_size_for_height(height)
	var status_lines: int = 3 if _has_squads() else 2
	var status_height: float = _status_height(status_lines)
	# Карточка выделения — по ширине мини-карты (вердикт владельца 2026-12-30).
	var selection_width: float = minimap_size
	var hints_top: float = height - BOTTOM_MARGIN - HINTS_HEIGHT
	var feedback_width: float = minf(FEEDBACK_WIDTH, width - MARGIN * 2.0)
	return {
		"status": Rect2(MARGIN, MARGIN, left_width, status_height),
		"timer": Rect2((width - timer_width) * 0.5, MARGIN, timer_width, TIMER_HEIGHT),
		"minimap": Rect2(
			width - MARGIN - minimap_size, MARGIN, minimap_size, minimap_size
		),
		"roster": Rect2(
			MARGIN, MARGIN + status_height + ZONE_GAP, left_width,
			_roster_height(ROSTER_MAX_ROWS)
		),
		"selection": Rect2(
			width - MARGIN - selection_width,
			MARGIN + minimap_size + ZONE_GAP,
			selection_width,
			_selection_height(SELECTION_MAX_LINES)
		),
		"feedback": Rect2(
			(width - feedback_width) * 0.5,
			hints_top - 8.0 - FEEDBACK_HEIGHT,
			feedback_width,
			FEEDBACK_HEIGHT
		),
		"hints": Rect2(MARGIN, hints_top, width - MARGIN * 2.0, HINTS_HEIGHT),
	}


func _status_height(lines: int) -> float:
	return 16.0 + float(lines) * STATUS_LINE_HEIGHT + 8.0


func _selection_height(lines: int) -> float:
	return 24.0 + float(lines) * SELECTION_LINE_HEIGHT


func _roster_height(rows: int) -> float:
	return ROSTER_PADDING + ROSTER_HEADER_HEIGHT + float(rows) * ROSTER_ROW_HEIGHT + 4.0


## 180×180 при 720p, 208×208 при 1080p; ниже 720p остаётся минимум 180.
func _minimap_size_for_height(height: float) -> float:
	if height <= 720.0:
		return MINIMAP_MIN_SIZE
	var factor: float = clampf((height - 720.0) / 360.0, 0.0, 1.0)
	return lerpf(MINIMAP_MIN_SIZE, MINIMAP_MAX_SIZE, factor)


func _viewport_size() -> Vector2:
	if not is_inside_tree():
		return Vector2.ZERO
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return Vector2.ZERO
	return viewport.get_visible_rect().size


func _apply_layout() -> void:
	if _status_panel == null:
		return
	var size: Vector2 = _viewport_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var rects: Dictionary = get_layout_rects(size)

	var status_rect: Rect2 = rects["status"]
	_status_panel.position = status_rect.position
	_status_panel.size = status_rect.size
	var status_label_width: float = status_rect.size.x - LABEL_PADDING * 2.0
	_status_label.position = status_rect.position + Vector2(LABEL_PADDING, 12.0)
	_status_label.size = Vector2(status_label_width, STATUS_LINE_HEIGHT)
	_counter_label.position = _status_label.position + Vector2(0.0, STATUS_LINE_HEIGHT)
	_counter_label.size = _status_label.size
	_squad_summary_label.position = (
		_counter_label.position + Vector2(0.0, STATUS_LINE_HEIGHT)
	)
	_squad_summary_label.size = _status_label.size
	_squad_summary_label.visible = _has_squads()

	var timer_rect: Rect2 = rects["timer"]
	_timer_label.position = timer_rect.position
	_timer_label.size = timer_rect.size

	var minimap_rect: Rect2 = rects["minimap"]
	_minimap.position = minimap_rect.position
	_minimap.size = minimap_rect.size
	_minimap_caption.position = Vector2(0.0, minimap_rect.size.y - 26.0)
	_minimap_caption.size = Vector2(minimap_rect.size.x, 18.0)

	var roster_rect: Rect2 = rects["roster"]
	_roster_panel.position = roster_rect.position
	_layout_roster(roster_rect.size.x)

	var selection_rect: Rect2 = rects["selection"]
	var selection_height: float = _selection_panel_height()
	_selection_panel.position = selection_rect.position
	_selection_panel.size = Vector2(selection_rect.size.x, selection_height)
	_selection_label.position = selection_rect.position + Vector2(LABEL_PADDING, 12.0)
	_selection_label.size = Vector2(
		selection_rect.size.x - LABEL_PADDING * 2.0, selection_height - 24.0
	)

	var hints_rect: Rect2 = rects["hints"]
	_hints_panel.position = hints_rect.position
	_hints_panel.size = hints_rect.size
	_hints_label.position = Vector2(16.0, 6.0)
	_hints_label.size = hints_rect.size - Vector2(32.0, 12.0)

	var feedback_rect: Rect2 = rects["feedback"]
	_feedback_label.position = feedback_rect.position
	_feedback_label.size = feedback_rect.size


func _layout_roster(width: float) -> void:
	if _roster_panel == null:
		return
	var inner_width: float = width - ROSTER_PADDING * 2.0
	_roster_header.position = Vector2(ROSTER_PADDING, 6.0)
	_roster_header.size = Vector2(inner_width, 18.0)
	var row_width: float = maxf(inner_width, 120.0)
	_roster_bar_width = maxf(row_width - 30.0, 20.0)
	for index: int in _roster_rows.size():
		var row: Panel = _roster_rows[index]
		row.position = Vector2(
			ROSTER_PADDING,
			ROSTER_PADDING + ROSTER_HEADER_HEIGHT + float(index) * ROSTER_ROW_HEIGHT
		)
		row.size = Vector2(row_width, ROSTER_ROW_HEIGHT - 4.0)
		var icon: Panel = _roster_icons[index]
		icon.position = Vector2(6.0, 4.0)
		icon.size = Vector2(14.0, 14.0)
		_roster_glyphs[index].position = Vector2.ZERO
		_roster_glyphs[index].size = Vector2(14.0, 14.0)
		_roster_names[index].position = Vector2(24.0, 2.0)
		_roster_names[index].size = Vector2(maxf(row_width - 66.0, 40.0), 20.0)
		_roster_counts[index].position = Vector2(row_width - 44.0, 2.0)
		_roster_counts[index].size = Vector2(40.0, 20.0)
		var bar_back: ColorRect = row.get_node(^"BarBack") as ColorRect
		bar_back.position = Vector2(24.0, 19.0)
		bar_back.size = Vector2(_roster_bar_width, BAR_HEIGHT)
		_roster_bars[index].position = Vector2(24.0, 19.0)
		# Ширина микрополосы зависит от ширины строки: пересчитываем и её.
		var squad: Squad = row.get_meta(&"squad") as Squad if row.has_meta(&"squad") else null
		if squad != null and is_instance_valid(squad):
			var fraction: float = 0.0
			if squad.initial_count > 0:
				fraction = clampf(
					float(squad.alive_count) / float(squad.initial_count), 0.0, 1.0
				)
			_roster_bars[index].size = Vector2(
				maxf(_roster_bar_width * fraction, 0.0), BAR_HEIGHT
			)
	var visible_rows: int = 0
	for row: Panel in _roster_rows:
		if row.visible:
			visible_rows += 1
	_roster_panel.size = Vector2(width, _roster_height(visible_rows))


func _selection_panel_height() -> float:
	var lines: int = 3
	if _selection_label != null and not _selection_label.text.is_empty():
		lines = maxi(_selection_label.text.count("\n") + 1, 1)
	return _selection_height(lines)


# --- Поиск данных арены ------------------------------------------------------


func _has_squads() -> bool:
	return not _get_all_squads().is_empty()


func _get_player_squads() -> Array[Squad]:
	var result: Array[Squad] = []
	for squad: Squad in _get_all_squads():
		if squad.team != Unit.Team.PLAYER:
			continue
		if not squad.is_alive():
			continue
		result.append(squad)
	return result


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


# --- Публичный API (тесты и внешние потребители) -----------------------------


## Склейка трёх строк верхней полосы: статус паузы, счётчики, сводка отрядов.
## Строки M4 («Свои: 6», «Противник: 6») и M6 («Отряды: 6/6», «Бойцы: 18/18»)
## остаются подстроками.
func get_status_text() -> String:
	var lines: Array[String] = []
	if _status_label != null:
		lines.append(_status_label.text)
	if _counter_label != null:
		lines.append(_counter_label.text)
	if (
		_squad_summary_label != null
		and _squad_summary_label.visible
		and not _squad_summary_label.text.is_empty()
	):
		lines.append(_squad_summary_label.text)
	return "\n".join(lines)


func get_selection_text() -> String:
	return _selection_label.text if _selection_label != null else ""


func get_timer_text() -> String:
	return _timer_label.text if _timer_label != null else ""


func is_roster_visible() -> bool:
	return _roster_panel != null and _roster_panel.visible


func get_roster_row_count() -> int:
	var count: int = 0
	for row: Panel in _roster_rows:
		if row.visible:
			count += 1
	return count


## Тексты видимых строк ленты: «Имя N/M».
func get_roster_rows_text() -> Array[String]:
	var result: Array[String] = []
	for index: int in _roster_rows.size():
		if not _roster_rows[index].visible:
			continue
		result.append("%s %s" % [_roster_names[index].text, _roster_counts[index].text])
	return result


## Номер видимой строки отряда или -1.
func get_roster_row_index(squad: Squad) -> int:
	for index: int in _roster_rows.size():
		var row: Panel = _roster_rows[index]
		if not row.visible:
			continue
		if row.has_meta(&"squad") and row.get_meta(&"squad") == squad:
			return index
	return -1


func is_roster_row_selected(index: int) -> bool:
	if index < 0 or index >= _roster_rows.size():
		return false
	return bool(_roster_rows[index].get_meta(&"selected", false))


func is_result_visible() -> bool:
	return _result_overlay != null and _result_overlay.visible


func get_result_title_text() -> String:
	return _result_title.text if _result_title != null else ""


## Немедленное обновление всех текстов (тесты и смена данных без ожидания тика).
func refresh_now() -> void:
	_refresh()


# --- Стили -------------------------------------------------------------------


func _panel_style(alpha: float = 0.8) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.064, 0.06, alpha)
	style.border_color = Color(0.6, 0.53, 0.35, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	return style


func _minimap_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.045, 0.04, 0.92)
	style.border_color = Color(0.62, 0.55, 0.37, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	return style


func _row_style(selected: bool) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = (
		Color(0.18, 0.17, 0.13, 0.95) if selected else Color(0.0, 0.0, 0.0, 0.0)
	)
	style.border_color = COLOR_ACCENT if selected else Color(0.0, 0.0, 0.0, 0.0)
	style.border_width_left = 2 if selected else 0
	style.set_corner_radius_all(2)
	return style


func _icon_style(squad: Squad) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	var kind: SquadProfile.Kind = SquadProfile.Kind.INFANTRY
	if squad != null and squad.profile != null:
		kind = squad.profile.kind
	match kind:
		SquadProfile.Kind.VEHICLE:
			style.bg_color = Color(0.55, 0.62, 0.5, 1.0)
		SquadProfile.Kind.GUN:
			style.bg_color = Color(0.66, 0.55, 0.38, 1.0)
		_:
			style.bg_color = Color(0.72, 0.68, 0.52, 1.0)
	style.border_color = Color(0.5, 0.43, 0.28, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(2)
	return style
