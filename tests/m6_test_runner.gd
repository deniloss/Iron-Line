extends Node
## Headless-проверки M6 / S1: ядро отрядов (Squad, SquadProfile), выделение отрядами,
## один маршрут якоря, стабильные слоты, HUD-карточка, сцена SquadArena.
## Запуск: godot --headless --path . res://tests/m6_test_runner.tscn

const ASSAULT_PROFILE_PATH: String = "res://data/squads/assault_squad.tres"
const RIFLE_PROFILE_PATH: String = "res://data/squads/rifle_squad.tres"
const MG_PROFILE_PATH: String = "res://data/squads/mg_squad.tres"
const TANK_PROFILE_PATH: String = "res://data/squads/light_tank_squad.tres"
const GUN_PROFILE_PATH: String = "res://data/squads/field_gun_squad.tres"
const ARENA_SCENE_PATH: String = "res://scenes/arenas/SquadArena.tscn"

var _checks: int = 0
var _failures: int = 0
var _roots: Array[Node] = []
var _squad_destroyed_events: Array[Squad] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	EventBus.squad_destroyed.connect(_on_squad_destroyed)
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _on_squad_destroyed(squad: Squad) -> void:
	_squad_destroyed_events.append(squad)


func _run() -> void:
	_check_data()
	await _check_squad_model()
	await _check_selection()
	await _check_squad_arena()


# --- Данные и экспорт -------------------------------------------------------


func _check_data() -> void:
	var defaults: SquadProfile = SquadProfile.new()
	_check(is_equal_approx(defaults.spacing, 1.8), "SquadProfile.spacing по умолчанию 1.8")
	_check(is_equal_approx(defaults.route_clearance, 1.6), "SquadProfile.route_clearance по умолчанию 1.6")
	_check(defaults.kind == SquadProfile.Kind.INFANTRY, "SquadProfile.kind по умолчанию INFANTRY")
	_check(
		SquadProfile.Kind.VEHICLE != SquadProfile.Kind.INFANTRY
		and SquadProfile.Kind.GUN != SquadProfile.Kind.INFANTRY,
		"В SquadProfile есть виды VEHICLE и GUN"
	)

	var expected_members: Dictionary = {
		ASSAULT_PROFILE_PATH: 4,
		RIFLE_PROFILE_PATH: 5,
		MG_PROFILE_PATH: 3,
		TANK_PROFILE_PATH: 1,
		GUN_PROFILE_PATH: 1,
	}
	for path: String in expected_members:
		var profile: SquadProfile = load(path) as SquadProfile
		_check(profile != null, "Профиль отряда загружается: %s" % path.get_file())
		if profile == null:
			continue
		_check(
			profile.members.size() == int(expected_members[path]),
			"Состав %s задан данными (%d бойца)" % [path.get_file(), int(expected_members[path])]
		)
		_check(not profile.display_name.is_empty(), "У %s есть имя" % path.get_file())
	_check((load(TANK_PROFILE_PATH) as SquadProfile).kind == SquadProfile.Kind.VEHICLE, "Танковый отряд — VEHICLE")
	_check((load(GUN_PROFILE_PATH) as SquadProfile).kind == SquadProfile.Kind.GUN, "Пушечный отряд — GUN")
	var assault: SquadProfile = load(ASSAULT_PROFILE_PATH) as SquadProfile
	_check(
		assault.members[0] != null and assault.members[0].display_name == "Гренадёр",
		"Члены SquadProfile — UnitProfile (Гренадёр)"
	)

	var squad_script: GDScript = load("res://systems/squad.gd") as GDScript
	_check(squad_script != null and squad_script.is_tool(), "Squad помечен @tool")
	var profile_script: GDScript = load("res://systems/squad_profile.gd") as GDScript
	_check(profile_script != null and profile_script.is_tool() == false, "SquadProfile — обычный Resource")
	_check(ClassDB.class_exists(&"Squad") or squad_script != null, "Класс Squad зарегистрирован")

	var squad: Squad = Squad.new()
	_check(squad is Node, "Squad — Node")
	var exported_fields: Array[String] = []
	for prop: Dictionary in squad.get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_EDITOR:
			exported_fields.append(String(prop["name"]))
	for field: String in ["team", "profile", "display_name", "spacing", "member_paths"]:
		_check(exported_fields.has(field), "Squad: экспортное поле в инспекторе — %s" % field)
	_check(squad.get("members") is Array, "Squad.members — массив бойцов (runtime)")
	_check(not exported_fields.has("members"), "Squad.members не экспортируется (ссылки не сериализуются)")
	squad.free()

	var unit: Unit = Unit.new()
	_check(unit.squad == null, "Unit.squad по умолчанию null")
	_check(unit.slot_index == -1, "Unit.slot_index по умолчанию -1")
	var unit_exported: Array[String] = []
	for prop: Dictionary in unit.get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_EDITOR:
			unit_exported.append(String(prop["name"]))
	_check(not unit_exported.has("squad"), "Unit.squad — runtime-поле, не @export")
	unit.free()

	_check(EventBus.has_signal(&"squad_selection_changed"), "EventBus: сигнал squad_selection_changed")
	_check(EventBus.has_signal(&"squad_destroyed"), "EventBus: сигнал squad_destroyed")
	_check(EventBus.has_signal(&"squad_orders_changed"), "EventBus: сигнал squad_orders_changed")
	var main_scene: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	_check(main_scene.ends_with("FrontlineArena.tscn") or main_scene.ends_with("scenes/main.tscn"), "Главная сцена всё ещё FrontlineArena")
	_check(not main_scene.ends_with("SquadArena.tscn"), "SquadArena не стала главной сценой")


# --- Модель отряда ----------------------------------------------------------


func _check_squad_model() -> void:
	var root: Node3D = Node3D.new()
	root.name = "SquadModelRoot"
	add_child(root)
	_roots.append(root)
	var profile: SquadProfile = load(ASSAULT_PROFILE_PATH) as SquadProfile
	var units: Array[Unit] = []
	for index: int in 4:
		var unit: Unit = Unit.new()
		unit.name = "ModelUnit%d" % (index + 1)
		unit.team = Unit.Team.PLAYER
		unit.profile = profile.members[index]
		unit.auto_use_satchel = false
		unit.position = Vector3(float(index) * 2.0, 0.0, 0.0)
		root.add_child(unit)
		units.append(unit)

	var squad: Squad = Squad.new()
	squad.name = "ModelSquad"
	squad.team = Unit.Team.PLAYER
	squad.profile = profile
	squad.display_name = "Модельный отряд"
	squad.members = units
	root.add_child(squad)
	await get_tree().process_frame

	_check(squad.is_in_group(Squad.GROUP_SQUADS), "Squad вступил в группу squads")
	_check(squad.initial_count == 4, "initial_count = 4 по составу")
	_check(squad.alive_count == 4 and squad.is_alive(), "alive_count = 4, отряд жив")
	_check(squad.get_alive_members().size() == 4, "get_alive_members возвращает четырёх")
	var bound_all: bool = true
	var slots_ok: bool = true
	for index: int in 4:
		bound_all = bound_all and units[index].squad == squad
		slots_ok = slots_ok and units[index].slot_index == index
	_check(bound_all, "Squad привязал бойцов: unit.squad = squad")
	_check(slots_ok, "slot_index закреплён по порядку состава (0..3)")
	_check(
		squad.anchor.distance_to(Vector3(3.0, 0.0, 0.0)) < 0.01,
		"anchor — центроид живых бойцов"
	)
	_check(squad.get_title() == "Модельный отряд", "get_title берёт display_name отряда")
	_check(
		squad.get_role_summary().contains("Гренадёр ×2/2")
		and squad.get_role_summary().contains("Стрелок ×2/2"),
		"Сводка состава: Гренадёр ×2/2 · Стрелок ×2/2"
	)
	_check(squad.get_role_rows().size() == 2, "Состав по ролям — две строки для двух ролей")
	_check(squad.get_satchel_charges() == 4, "Связки отряда — сумма зарядов бойцов (2×2)")
	_check(squad.get_smoke_charges() == 2, "Дым отряда — сумма зарядов бойцов (2×1)")
	_check(squad.get_slot_positions().size() == 4, "Слотов на всех бойцов initial_count")
	_check(
		squad.get_slot_positions()[0] == Vector3.ZERO and squad.get_slot_positions()[3] == Vector3.ZERO,
		"До первого приказа слоты пусты"
	)

	_squad_destroyed_events.clear()
	units[1].take_damage(100000.0)
	_check(not units[1].is_alive(), "Боец погибает от смертельного урона")
	_check(squad.alive_count == 3 and squad.initial_count == 4, "Потеря: alive_count 3, initial_count 4")
	_check(squad.is_alive(), "Отряд с тремя живыми бойцами жив")
	_check(not squad.get_alive_members().has(units[1]), "Погибшего нет в get_alive_members")
	_check(
		squad.anchor.distance_to(Vector3(10.0 / 3.0, 0.0, 0.0)) < 0.01,
		"anchor пересчитан по живым бойцам"
	)
	_check(units[0].slot_index == 0 and units[2].slot_index == 2 and units[3].slot_index == 3, "Слоты остальных бойцов не сдвинулись")
	_check(squad.get_role_summary().contains("Гренадёр ×1/2"), "Сводка после потери: Гренадёр ×1/2")
	_check(
		squad.get_satchel_charges() == 2 and squad.get_smoke_charges() == 1,
		"Заряды отряда считаются по живым бойцам"
	)
	_check(_squad_destroyed_events.is_empty(), "squad_destroyed не срабатывает, пока отряд жив")

	units[0].take_damage(100000.0)
	units[2].take_damage(100000.0)
	units[3].take_damage(100000.0)
	_check(squad.alive_count == 0 and not squad.is_alive(), "После гибели всех бойцов отряд мёртв")
	_check(
		_squad_destroyed_events.size() == 1 and _squad_destroyed_events[0] == squad,
		"squad_destroyed сработал ровно один раз"
	)
	_check(squad.get_alive_members().is_empty(), "У мёртвого отряда нет живых бойцов")
	_check(squad.get_display_route().is_empty(), "У мёртвого отряда пустой маршрут")
	_squad_destroyed_events.clear()

	await _cleanup_roots()


# --- Выделение отрядов ------------------------------------------------------


func _check_selection() -> void:
	GameState.set_paused(false)
	var root: Node3D = Node3D.new()
	root.name = "SelectionRoot"
	add_child(root)
	_roots.append(root)

	var camera: Camera3D = Camera3D.new()
	camera.name = "TestCamera"
	root.add_child(camera)
	camera.position = Vector3(0.0, 26.0, 26.0)
	camera.look_at(Vector3(0.0, 0.0, 0.0))
	camera.current = true

	var profile: SquadProfile = load(ASSAULT_PROFILE_PATH) as SquadProfile
	var squad_a: Squad = _make_test_squad(root, profile, Unit.Team.PLAYER, Vector3(-7.0, 0.0, 0.0), "SelSquadA", "Отряд A")
	var squad_b: Squad = _make_test_squad(root, profile, Unit.Team.PLAYER, Vector3(7.0, 0.0, 0.0), "SelSquadB", "Отряд B")
	var squad_enemy: Squad = _make_test_squad(root, profile, Unit.Team.ENEMY, Vector3(0.0, 0.0, -16.0), "SelSquadE", "Враг")

	var selection: SelectionController = SelectionController.new()
	selection.name = "SelectionController"
	root.add_child(selection)
	GameState.set_paused(true)
	await get_tree().physics_frame
	await get_tree().physics_frame

	selection.select_units([squad_a.members[0]])
	_check(
		selection.get_selected_squads().size() == 1
		and selection.get_selected_squads()[0] == squad_a,
		"select_units(боец из отряда) выбирает отряд"
	)
	var picked: Array[Unit] = selection.get_selected()
	_check(picked.size() == 4, "get_selected = все живые бойцы выбранного отряда")
	var all_ring: bool = true
	for unit: Unit in squad_a.members:
		all_ring = all_ring and picked.has(unit) and unit.is_selected
	_check(all_ring, "Кольца выделения получили все четверо")
	_check(not squad_b.members[0].is_selected, "Другой отряд не выделен")

	selection.clear_selection()
	_check(
		selection.get_selected().is_empty() and selection.get_selected_squads().is_empty(),
		"clear_selection снимает и отряды, и бойцов"
	)
	_check(not squad_a.members[0].is_selected, "clear_selection снимает кольца")

	var screen_a0: Vector2 = camera.unproject_position(squad_a.members[0].get_target_point())
	selection.select_at(screen_a0)
	_check(
		selection.get_selected_squads().size() == 1
		and selection.get_selected_squads()[0] == squad_a,
		"Клик по бойцу выбирает весь отряд"
	)
	_check(selection.get_selected().size() == 4, "После клика выбраны все четыре бойца")

	selection.clear_selection()
	var screen_enemy: Vector2 = camera.unproject_position(squad_enemy.members[0].get_target_point())
	selection.select_at(screen_enemy)
	_check(
		selection.get_selected().is_empty() and selection.get_selected_squads().is_empty(),
		"Клик по врагу не выделяет его"
	)

	var screen_b0: Vector2 = camera.unproject_position(squad_b.members[0].get_target_point())
	selection.select_units([squad_a.members[1]])
	selection.select_at(screen_b0, true)
	_check(selection.get_selected_squads().size() == 2, "Shift+клик добавляет второй отряд")
	_check(selection.get_selected_squads().has(squad_a) and selection.get_selected_squads().has(squad_b), "Выбраны оба своих отряда")
	_check(selection.get_selected().size() == 8, "get_selected = 8 живых бойцов двух отрядов")

	selection.clear_selection()
	var screen_a1: Vector2 = camera.unproject_position(squad_a.members[1].global_position)
	var tiny_rect: Rect2 = Rect2(screen_a1 - Vector2(2.0, 2.0), Vector2(4.0, 4.0))
	selection.select_in_rect(tiny_rect)
	_check(
		selection.get_selected_squads().size() == 1
		and selection.get_selected_squads()[0] == squad_a,
		"Рамка, задевшая одного бойца, выбирает весь его отряд"
	)
	_check(selection.get_selected().size() == 4, "Рамка → все живые бойцы отряда")

	selection.clear_selection()
	selection.select_in_rect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size))
	_check(selection.get_selected_squads().size() == 2, "Рамка на весь экран выбирает два своих отряда")
	_check(not selection.get_selected_squads().has(squad_enemy), "Рамка не берёт вражеский отряд")
	_check(not squad_enemy.members[0].is_selected, "Вражеский юнит остался невыделенным")
	_check(selection.get_selected().size() == 8, "В рамке только свои: 8 бойцов")

	selection.clear_selection()
	selection.select_units([squad_a.members[0]])
	selection.select_units([squad_b.members[0]], true)
	_check(selection.get_selected_squads().size() == 2, "select_units(additive=true) добавляет отряд")
	squad_a.members[1].take_damage(100000.0)
	await get_tree().process_frame
	_check(squad_a.alive_count == 3, "Потеря в выбранном отряде: alive_count 3")
	_check(selection.get_selected_squads().has(squad_a), "Отряд остаётся выбранным после потери")
	_check(selection.get_selected().size() == 7, "get_selected после потери — только живые (7)")
	_check(not selection.get_selected().has(squad_a.members[1]), "Погибший боец исчез из get_selected")
	_check(not squad_a.members[1].is_selected, "С погибшего снято кольцо")

	for index: int in [0, 2, 3]:
		squad_a.members[index].take_damage(100000.0)
	await get_tree().process_frame
	_check(not squad_a.is_alive(), "Отряд A уничтожен")
	_check(not selection.get_selected_squads().has(squad_a), "Уничтоженный отряд убран из выделения")
	_check(
		selection.get_selected_squads().size() == 1 and selection.get_selected_squads()[0] == squad_b,
		"Второй отряд остался выбранным"
	)
	_check(selection.get_selected().size() == 4, "get_selected после гибели отряда A — 4 бойца отряда B")
	_check(squad_b.members[0].is_selected, "Кольца отряда B сохранились")

	selection.clear_selection()
	await _cleanup_roots()


# --- Сцена SquadArena: статическая сцена, маршрут, слоты, HUD -------------


func _check_squad_arena() -> void:
	GameState.set_paused(false)
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	_check(packed != null, "SquadArena.tscn загружается")
	if packed == null:
		return

	# До добавления в дерево: всё лежит в .tscn и видно вьюпорту редактора.
	var raw: Node = packed.instantiate()
	_check(raw.get_node_or_null(^"Ground") != null, "SquadArena: в .tscn статически лежит Ground")
	_check(raw.get_node_or_null(^"WorldEnvironment") is WorldEnvironment, "SquadArena: WorldEnvironment в .tscn")
	_check(raw.get_node_or_null(^"Sun") is DirectionalLight3D, "SquadArena: Sun в .tscn")
	_check(raw.get_node_or_null(^"PlayerForces") != null and raw.get_node_or_null(^"EnemyForces") != null, "SquadArena: обе стороны в .tscn")
	_check(raw.get_node_or_null(^"PlayerForces/Squads") != null, "SquadArena: узел Squads у игрока в .tscn")
	_check(raw.get_node_or_null(^"EnemyForces/Squads") != null, "SquadArena: узел Squads у противника в .tscn")
	var obstacle_count: int = 0
	for child: Node in raw.get_children():
		if child is StaticBody3D and String(child.name).begins_with("Obstacle"):
			obstacle_count += 1
	_check(obstacle_count >= 4, "SquadArena: препятствия Obstacle* в .tscn (%d)" % obstacle_count)

	var player_forces: Node = raw.get_node(^"PlayerForces")
	var enemy_forces: Node = raw.get_node(^"EnemyForces")
	var player_units: Array[Unit] = []
	var enemy_units: Array[Unit] = []
	for child: Node in player_forces.get_children():
		var unit: Unit = child as Unit
		if unit != null:
			player_units.append(unit)
	for child: Node in enemy_forces.get_children():
		var unit: Unit = child as Unit
		if unit != null:
			enemy_units.append(unit)
	_check(player_units.size() == 19, "SquadArena: у игрока 19 юнитов в .tscn (добавлен второй танк)")
	_check(enemy_units.size() == 18, "SquadArena: у противника 18 юнитов в .tscn")
	var visible_ok: bool = true
	for unit: Unit in player_units + enemy_units:
		visible_ok = visible_ok and unit.visible and unit is CharacterBody3D
	_check(visible_ok, "SquadArena: все юниты .tscn видимы и являются CharacterBody3D")

	var raw_squads: Array[Squad] = []
	for squads_root_path: String in ["PlayerForces/Squads", "EnemyForces/Squads"]:
		for child: Node in raw.get_node(NodePath(squads_root_path)).get_children():
			var squad: Squad = child as Squad
			if squad != null:
				raw_squads.append(squad)
	_check(raw_squads.size() == 13, "SquadArena: 13 узлов Squad в .tscn (7 игрок + 6 противник)")
	var raw_squad_player: Squad = raw.get_node(^"PlayerForces/Squads/PlayerAssaultSquad") as Squad
	_check(raw_squad_player != null, "SquadArena: PlayerAssaultSquad — это Squad")
	_check(raw_squad_player.members.size() == 4, "SquadArena: members разрешаются из путей ещё до входа в дерево")
	_check(
		raw_squad_player.members[0] is Unit
		and raw_squad_player.members[0].name == &"PlayerGrenadier1",
		"SquadArena: members указывают на PlayerGrenadier1..2 и PlayerAssaultRifle1..2"
	)
	_check(raw_squad_player.initial_count == 4, "SquadArena: initial_count виден до _ready")
	_check(raw_squad_player.team == Unit.Team.PLAYER, "SquadArena: team Squad сохранён в .tscn")
	_check(
		raw_squad_player.profile != null
		and raw_squad_player.profile.id == &"assault_squad",
		"SquadArena: profile Squad сохранён в .tscn"
	)
	_check(
		not raw_squad_player.display_name.is_empty()
		and raw_squad_player.member_paths.size() == 4,
		"SquadArena: display_name и member_paths видны в инспекторе"
	)
	_check(is_equal_approx(raw_squad_player.spacing, 1.8), "SquadArena: spacing пехотного отряда 1.8 из профиля")
	var raw_tank_squad: Squad = raw.get_node(^"PlayerForces/Squads/PlayerTankSquad") as Squad
	_check(raw_tank_squad != null and is_equal_approx(raw_tank_squad.spacing, 4.0), "SquadArena: spacing танкового отряда 4.0 из профиля")
	var raw_exported: Array[String] = []
	for prop: Dictionary in raw_squad_player.get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_EDITOR:
			raw_exported.append(String(prop["name"]))
	var fields_ok: bool = true
	for field: String in ["team", "profile", "display_name", "spacing", "member_paths"]:
		fields_ok = fields_ok and raw_exported.has(field)
	_check(fields_ok, "SquadArena: у Squad в инспекторе видны team/profile/display_name/spacing/состав")
	_player_squad_teams_ok(raw_squads, raw)

	_check(raw.get_node_or_null(^"NavigationRegion3D") is NavigationBaker, "SquadArena: NavigationRegion3D с автопечью в .tscn")
	_check(raw.get_node_or_null(^"RTSCamera") is RTSCamera, "SquadArena: RTSCamera в .tscn")
	_check(raw.get_node_or_null(^"RTSCamera") is Camera3D, "SquadArena: камера — Camera3D в .tscn")
	_check(raw.get_node_or_null(^"SelectionController") is SelectionController, "SquadArena: SelectionController в .tscn")
	_check(raw.get_node_or_null(^"OrderController") is OrderController, "SquadArena: OrderController в .tscn")
	_check(raw.get_node_or_null(^"RouteView") is RouteView, "SquadArena: RouteView в .tscn")
	_check(raw.get_node_or_null(^"TracerView") is TracerView, "SquadArena: TracerView в .tscn")
	_check(raw.get_node_or_null(^"AbilityController") is AbilityController, "SquadArena: AbilityController в .tscn")
	_check(raw.get_node_or_null(^"ScenarioController") is ScenarioController, "SquadArena: ScenarioController в .tscn")
	_check(raw.get_node_or_null(^"EnemyAI") is EnemyAIController, "SquadArena: EnemyAI в .tscn")
	_check(raw.get_node_or_null(^"HUD") is FrontlineHUD, "SquadArena: HUD с FrontlineHUD в .tscn")

	raw.free()

	GameState.set_paused(false)
	var arena: Node3D = packed.instantiate() as Node3D
	add_child(arena)
	_roots.append(arena)
	await get_tree().process_frame

	var selection: SelectionController = arena.get_node(^"SelectionController") as SelectionController
	var orders: OrderController = arena.get_node(^"OrderController") as OrderController
	var route_view: RouteView = arena.get_node(^"RouteView") as RouteView
	var hud: FrontlineHUD = arena.get_node(^"HUD") as FrontlineHUD
	var ability: AbilityController = arena.get_node(^"AbilityController") as AbilityController

	# Навмеш печётся после process_frame, а карта навигации синхронизируется на
	# физических кадрах (≈11 кадров) — ждём путь, как M1, и только потом ставим паузу.
	var map: RID = arena.get_viewport().find_world_3d().navigation_map
	var nav_path: PackedVector3Array = NavigationServer3D.map_get_path(
		map, Vector3(-16.0, 0.0, 24.0), Vector3(-16.0, 0.0, 14.0), true
	)
	for _attempt: int in 60:
		if nav_path.size() >= 2:
			break
		await get_tree().physics_frame
		nav_path = NavigationServer3D.map_get_path(
			map, Vector3(-16.0, 0.0, 24.0), Vector3(-16.0, 0.0, 14.0), true
		)
	GameState.set_paused(true)
	await get_tree().physics_frame
	_check(nav_path.size() >= 2, "SquadArena: навигационная сетка испеклась")

	_check(arena.get_node_or_null(^"HUD/PauseLabel") is Label, "SquadArena: HUD/PauseLabel на месте")
	_check(arena.get_node_or_null(^"HUD/SelectionBox") is Control, "SquadArena: рамка выделения в HUD")
	_check(ability.order_controller == orders, "SquadArena: AbilityController связан с OrderController")

	var arena_player_squads: Array[Squad] = []
	var arena_enemy_squads: Array[Squad] = []
	for node: Node in get_tree().get_nodes_in_group(Squad.GROUP_SQUADS):
		var squad: Squad = node as Squad
		if squad == null or not arena.is_ancestor_of(squad):
			continue
		if squad.team == Unit.Team.PLAYER:
			arena_player_squads.append(squad)
		else:
			arena_enemy_squads.append(squad)
	_check(arena_player_squads.size() == 7, "SquadArena: 7 отрядов игрока в группе squads")
	_check(arena_enemy_squads.size() == 6, "SquadArena: 6 отрядов противника в группе squads")
	var bound: bool = true
	var slots_unique: bool = true
	for squad: Squad in arena_player_squads:
		for index: int in squad.members.size():
			bound = bound and squad.members[index].squad == squad
			slots_unique = slots_unique and squad.members[index].slot_index == index
	_check(bound, "SquadArena: все свои бойцы привязаны к своим Squad")
	_check(slots_unique, "SquadArena: slot_index уникальны внутри каждого отряда")
	var tank_squad: Squad = arena.get_node(^"PlayerForces/Squads/PlayerTankSquad") as Squad
	var gun_squad: Squad = arena.get_node(^"PlayerForces/Squads/PlayerGunSquad") as Squad
	_check(tank_squad.members.size() == 1 and tank_squad.members[0] is Tank, "SquadArena: танк — отряд из одной машины")
	_check(gun_squad.members.size() == 1 and gun_squad.members[0] is FieldGun, "SquadArena: пушка — отряд из одной машины")

	var status: String = hud.get_status_text()
	_check(status.contains("Свои: 19"), "SquadArena HUD: «Свои: 19»")
	_check(status.contains("Противник: 18"), "SquadArena HUD: «Противник: 18»")
	_check(status.contains("Отряды: 7/7"), "SquadArena HUD: строка «Отряды: 7/7»")
	_check(status.contains("Бойцы: 19/19"), "SquadArena HUD: строка «Бойцы: 19/19»")

	# --- Один приказ отряда, слоты, один маршрут якоря, пауза -------------
	var squad_a: Squad = arena.get_node(^"PlayerForces/Squads/PlayerAssaultSquad") as Squad
	var squad_b: Squad = arena.get_node(^"PlayerForces/Squads/PlayerRifleSquad") as Squad
	selection.select_units([squad_a.members[0]])
	_check(
		selection.get_selected_squads().size() == 1
		and selection.get_selected_squads()[0] == squad_a,
		"SquadArena: клик-выбор бойца раскрывает отряд"
	)
	_check(selection.get_selected().size() == 4, "SquadArena: get_selected = 4 живых бойца отряда")

	await get_tree().process_frame
	var card: String = hud.get_selection_text()
	_check(card.contains(squad_a.get_title()), "HUD-карточка: имя отряда")
	_check(card.contains("4/4"), "HUD-карточка: счётчик 4/4")
	_check(
		card.contains("Гренадёр ×2/2") and card.contains("Стрелок ×2/2"),
		"HUD-карточка: состав по ролям Гренадёр ×2/2 · Стрелок ×2/2"
	)
	_check(card.contains("Связки: 4") and card.contains("Дым: 2"), "HUD-карточка: суммарные заряды отряда")

	var target_one: Vector3 = Vector3(-8.0, 0.0, 15.0)
	squad_a.order_move(target_one, false)
	await get_tree().process_frame
	_check(squad_a.get_orders().size() == 1, "Приказ отряда: в очереди одна точка")
	_check(squad_a.orders[0] == target_one, "Приказ отряда: точка совпадает с целью")
	var slot_positions: Array[Vector3] = squad_a.get_slot_positions()
	_check(slot_positions.size() == 4, "Слоты построены на initial_count бойцов")
	var slot_orders_ok: bool = true
	var slot_bounds_ok: bool = true
	var min_gap: float = INF
	for index: int in 4:
		var unit: Unit = squad_a.members[index]
		slot_orders_ok = slot_orders_ok and unit.get_orders().size() == 1
		slot_orders_ok = slot_orders_ok and unit.get_orders()[0].is_equal_approx(slot_positions[index])
		slot_bounds_ok = slot_bounds_ok and _flat_distance(slot_positions[index], target_one) <= 6.0
		for other: int in range(index + 1, 4):
			min_gap = minf(min_gap, _flat_distance(slot_positions[index], slot_positions[other]))
	_check(slot_orders_ok, "Каждый живой боец получил приказ в свой слот")
	_check(slot_bounds_ok, "Слоты остаются рядом с точкой приказа (≤ 6 м)")
	_check(min_gap >= 1.2, "Слоты разнесены (минимум %0.2f м)" % min_gap)
	_check(slot_positions[0] != slot_positions[1], "Соседние слоты не совпадают")

	var display_one: Array[Vector3] = squad_a.get_display_route()
	_check(display_one.size() >= 2, "У отряда один маршрут якоря (есть точки)")
	_check(_flat_distance(display_one[0], squad_a.anchor) < 0.05, "Маршрут отряда начинается от текущего якоря")
	_check(
		_flat_distance(display_one[display_one.size() - 1], target_one) < 0.8,
		"Маршрут отряда заканчивается у точки приказа"
	)
	var line_points: Array[Vector3] = route_view.get_last_points()
	_check(
		line_points.size() == (display_one.size() - 1) * 2,
		"RouteView рисует ОДНУ линию отряда (не линии бойцов)"
	)
	_check(line_points.size() > 0 and _flat_distance(line_points[0], squad_a.anchor) < 0.05, "Линия отряда начинается от якоря")
	var member_starts_on_line: int = 0
	for member: Unit in squad_a.members:
		if not line_points.is_empty() and _flat_distance(line_points[0], member.global_position) < 0.05:
			member_starts_on_line += 1
	_check(member_starts_on_line == 0, "Линия отряда не начинается от позиции отдельного бойца")

	# На паузе приказ встаёт в очередь, но симуляция стоит.
	var paused_positions: Array[Vector3] = []
	for member: Unit in squad_a.members:
		paused_positions.append(member.global_position)
	for _i: int in 8:
		await get_tree().physics_frame
	var stayed: bool = true
	for index: int in 4:
		stayed = stayed and squad_a.members[index].global_position.distance_to(paused_positions[index]) < 0.01
	_check(stayed, "На паузе отряд стоит на месте после приказа")
	_check(squad_a.get_orders().size() == 1, "На паузе приказ отряда сохранён в очереди")

	# Снимаем паузу: бойцы идут к своим слотам, якорь двигается.
	var anchor_before_move: Vector3 = squad_a.anchor
	GameState.set_paused(false)
	for _i: int in 24:
		await get_tree().physics_frame
	GameState.set_paused(true)
	_check(
		_flat_distance(squad_a.anchor, anchor_before_move) > 0.05,
		"После снятия паузы отряд пошёл по маршруту (якорь сдвинулся)"
	)

	# --- Очередь отряда и стабильные слоты --------------------------------
	var first_slot_orders: Array[Vector3] = []
	for member: Unit in squad_a.members:
		first_slot_orders.append(member.get_orders()[0])
	var target_two: Vector3 = Vector3(4.0, 0.0, 15.0)
	squad_a.order_move(target_two, true)
	_check(squad_a.get_orders().size() == 2, "Shift-приказ добавляет точку в очередь отряда")
	var queue_ok: bool = true
	for index: int in 4:
		var unit: Unit = squad_a.members[index]
		queue_ok = queue_ok and unit.get_orders().size() == 2
		queue_ok = queue_ok and unit.get_orders()[0].is_equal_approx(first_slot_orders[index])
		queue_ok = queue_ok and unit.slot_index == index
	_check(queue_ok, "Очередь: у каждого бойца две точки, первый слот и slot_index не изменились")
	_check(
		squad_a.get_slot_positions()[0] != slot_positions[0],
		"Новая точка очереди раскладывается в новые слоты"
	)
	var display_two: Array[Vector3] = squad_a.get_display_route()
	_check(
		_flat_distance(display_two[display_two.size() - 1], target_two) < 0.8,
		"Маршрут якоря идёт до последней точки очереди"
	)

	# --- Слот погибшего остаётся пустым ------------------------------------
	var slots_before_death: Array[Vector3] = squad_a.get_slot_positions()
	squad_a.members[1].take_damage(100000.0)
	await get_tree().process_frame
	_check(squad_a.alive_count == 3, "SquadArena: потеря бойца — alive_count 3")
	var slots_after_death: Array[Vector3] = squad_a.get_slot_positions()
	_check(slots_after_death[1] == Vector3.ZERO, "Слот погибшего пуст (Vector3.ZERO)")
	_check(
		slots_after_death[0].is_equal_approx(slots_before_death[0])
		and slots_after_death[2].is_equal_approx(slots_before_death[2])
		and slots_after_death[3].is_equal_approx(slots_before_death[3]),
		"Слоты остальных бойцов не сдвинулись после потери"
	)
	_check(selection.get_selected().size() == 3, "SquadArena: get_selected после потери — 3 живых")
	_check(selection.get_selected_squads().has(squad_a), "SquadArena: отряд остаётся выбранным")
	await get_tree().process_frame
	card = hud.get_selection_text()
	_check(card.contains("3/4"), "HUD-карточка обновилась после потери: 3/4")
	_check(card.contains("Гренадёр ×1/2"), "HUD-карточка обновилась: Гренадёр ×1/2")

	var target_three: Vector3 = Vector3(-12.0, 0.0, 17.0)
	squad_a.order_move(target_three, false)
	var dead_orders_empty: bool = squad_a.members[1].get_orders().is_empty()
	var living_slots_ok: bool = dead_orders_empty and squad_a.get_slot_positions()[1] == Vector3.ZERO
	for index: int in [0, 2, 3]:
		var unit: Unit = squad_a.members[index]
		living_slots_ok = living_slots_ok and unit.get_orders().size() == 1
		living_slots_ok = living_slots_ok and unit.get_orders()[0].is_equal_approx(squad_a.get_slot_positions()[index])
	_check(living_slots_ok, "После нового приказа слот погибшего пуст, живые идут в свои слоты")
	_check(squad_a.get_slot_positions()[1] == Vector3.ZERO, "Повторный приказ не занимает слот погибшего")

	# --- Несколько отрядов: якоря простой сеткой + HUD-карточка ------------
	squad_a.clear_orders()
	squad_b.clear_orders()
	selection.clear_selection()
	selection.select_units([squad_a.members[0]])
	selection.select_units([squad_b.members[0]], true)
	_check(selection.get_selected_squads().size() == 2, "SquadArena: Shift-выделение двух отрядов")
	await get_tree().process_frame
	card = hud.get_selection_text()
	_check(card.contains(squad_a.get_title()) and card.contains(squad_b.get_title()), "HUD: карточка показывает оба отряда")
	_check(card.contains("Бойцы: 8/9"), "HUD: общий счёт бойцов двух отрядов 8/9")
	orders.issue_squad_order(Vector3(0.0, 0.0, 16.0), false)
	# S3: приказ нескольким отрядам раздаётся порциями по `SQUADS_PER_FRAME`
	# за физический кадр (OrderController — Always, поэтому и на паузе).
	for _wait_dispatch: int in 8:
		if squad_a.orders.size() == 1 and squad_b.orders.size() == 1:
			break
		await get_tree().physics_frame
	var anchor_a: Vector3 = squad_a.orders[0] if not squad_a.orders.is_empty() else Vector3.ZERO
	var anchor_b: Vector3 = squad_b.orders[0] if not squad_b.orders.is_empty() else Vector3.ZERO
	_check(not squad_a.orders.is_empty() and not squad_b.orders.is_empty(), "Приказ нескольким отрядам дошёл до обоих")
	_check(_flat_distance(anchor_a, anchor_b) >= 4.0, "Якоря нескольких отрядов разнесены (шаг ≥ 4 м)")
	_check(_flat_distance(anchor_a, anchor_b) >= 0.1, "Отряды не идут в одну точку")
	var multi_units_ok: bool = true
	for member: Unit in squad_b.get_alive_members():
		multi_units_ok = multi_units_ok and member.get_orders().size() == 1
	_check(multi_units_ok, "Второй отряд тоже получил приказы каждому бойцу")

	# --- ИИ противника: отрядные приказы, а не приказы отдельным юнитам ---
	squad_a.clear_orders()
	squad_b.clear_orders()
	selection.clear_selection()
	var ai: EnemyAIController = arena.get_node(^"EnemyAI") as EnemyAIController
	ai.issue_orders()
	var enemy_assault: Squad = arena.get_node(^"EnemyForces/Squads/EnemyAssaultSquad") as Squad
	var enemy_gun: Squad = arena.get_node(^"EnemyForces/Squads/EnemyGunSquad") as Squad
	_check(not enemy_assault.get_orders().is_empty(), "EnemyAI: отряд противника получил приказ Squad.order_move")
	var enemy_units_ordered: bool = true
	for member: Unit in enemy_assault.get_alive_members():
		enemy_units_ordered = enemy_units_ordered and member.get_orders().size() == 1
	_check(enemy_units_ordered, "EnemyAI: приказ отряда разложился по слотам бойцов")
	_check(enemy_gun.get_orders().is_empty(), "EnemyAI: неподвижная пушка не получает приказ")
	for squad: Squad in arena_enemy_squads:
		squad.clear_orders()

	await _cleanup_roots()


# --- Вспомогательное --------------------------------------------------------


func _player_squad_teams_ok(raw_squads: Array[Squad], raw: Node) -> void:
	var ok: bool = true
	for squad: Squad in raw_squads:
		if raw.is_ancestor_of(squad) == false:
			ok = false
		if String(raw.get_path_to(squad)).begins_with("PlayerForces") and squad.team != Unit.Team.PLAYER:
			ok = false
		if String(raw.get_path_to(squad)).begins_with("EnemyForces") and squad.team != Unit.Team.ENEMY:
			ok = false
	_check(ok, "SquadArena: стороны соответствуют team у всех Squad")


func _make_test_squad(
	root: Node3D,
	profile: SquadProfile,
	team: Unit.Team,
	center: Vector3,
	squad_name: String,
	display: String
) -> Squad:
	var offsets: Array[Vector3] = [
		Vector3(-1.25, 0.0, -1.25), Vector3(1.25, 0.0, -1.25),
		Vector3(-1.25, 0.0, 1.25), Vector3(1.25, 0.0, 1.25),
	]
	var units: Array[Unit] = []
	for index: int in 4:
		var unit: Unit = Unit.new()
		unit.name = "%sUnit%d" % [squad_name, index + 1]
		unit.team = team
		unit.profile = profile.members[index]
		unit.auto_use_satchel = false
		unit.position = center + offsets[index]
		root.add_child(unit)
		units.append(unit)
	var squad: Squad = Squad.new()
	squad.name = squad_name
	squad.team = team
	squad.profile = profile
	squad.display_name = display
	squad.members = units
	root.add_child(squad)
	return squad


func _flat_distance(from_point: Vector3, to_point: Vector3) -> float:
	return Vector2(from_point.x - to_point.x, from_point.z - to_point.z).length()


func _cleanup_roots() -> void:
	GameState.set_paused(false)
	GameState.set_time_scale(1.0)
	for root: Node in _roots:
		if is_instance_valid(root) and not root.is_queued_for_deletion():
			root.queue_free()
	_roots.clear()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M6 tests: %d checks, %d failed" % [_checks, _failures])
