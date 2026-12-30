extends Node
## Headless-проверки M4: данные дыма, ручные команды, контроллер матча, простой ИИ,
## сборка игровой арены, HUD, input map и сброс состояния матча.
## Запуск: godot --headless --path . res://tests/m4_test_runner.tscn

const STORMTROOPER_PROFILE_PATH: String = "res://data/units/stormtrooper.tres"
const TANK_PROFILE_PATH: String = "res://data/units/tank.tres"
const FIELD_GUN_PROFILE_PATH: String = "res://data/units/field_gun.tres"
const ARENA_SCENE_PATH: String = "res://scenes/arenas/FrontlineArena.tscn"
const MAIN_SCENE_PATH: String = "res://scenes/main.tscn"
const GROUP_UNITS: StringName = &"units"

var _checks: int = 0
var _failures: int = 0
var _roots: Array[Node] = []
var _match_events: Array[bool] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	EventBus.match_ended.connect(_on_match_ended)
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _on_match_ended(victory: bool) -> void:
	_match_events.append(victory)


func _run() -> void:
	_check_data_and_input()
	await _check_manual_satchel()
	await _check_manual_smoke()
	await _check_ability_controller()
	await _check_scenario_controller()
	await _check_ai_controller()
	await _check_arena_scene()
	await _check_tank_trench_passage()
	await _check_game_state_reset()


# --- Данные и ввод ---------------------------------------------------------


func _check_data_and_input() -> void:
	var storm_profile: UnitProfile = load(STORMTROOPER_PROFILE_PATH) as UnitProfile
	var smoke: SmokeProfile = storm_profile.smoke if storm_profile != null else null
	_check(smoke != null, "У штурмовика есть SmokeProfile")
	if smoke != null:
		_check(smoke.charges >= 1, "У дымовой гранаты есть заряд")
		_check(smoke.throw_range > 0.0, "У дымовой гранаты задана дальность броска")
		_check(smoke.radius > 0.0 and smoke.height > 0.0, "У дымовой гранаты заданы размеры облака")
		_check(smoke.duration > 0.0, "У дымовой гранаты задана длительность")
	_check(InputMap.has_action(&"use_satchel"), "В input map есть действие use_satchel (G)")
	_check(InputMap.has_action(&"deploy_smoke"), "В input map есть действие deploy_smoke (F)")
	_check(InputMap.has_action(&"restart_match"), "В input map есть действие restart_match (R)")
	_check(ResourceLoader.exists(ARENA_SCENE_PATH), "Сцена FrontlineArena существует")

	var main_scene: PackedScene = load(MAIN_SCENE_PATH) as PackedScene
	_check(main_scene != null, "Главная сцена загружается")
	if main_scene != null:
		var main_instance: Node = main_scene.instantiate()
		var arena: Node = main_instance.get_node_or_null(^"CombatArena")
		_check(
			arena != null and arena.scene_file_path == ARENA_SCENE_PATH,
			"Главная сцена запускает FrontlineArena"
		)
		main_instance.free()


# --- Ручные способности ----------------------------------------------------


func _check_manual_satchel() -> void:
	var root: Node3D = _make_root("SatchelRoot")
	var trooper: Unit = _spawn_unit(
		load(STORMTROOPER_PROFILE_PATH) as UnitProfile, Unit.Team.PLAYER,
		Vector3.ZERO, root, false, true
	)
	var tank: Tank = _spawn_tank(
		load(TANK_PROFILE_PATH) as UnitProfile, Unit.Team.ENEMY, Vector3(1.5, 0.0, 0.0),
		root, false
	)
	_check(trooper.auto_use_satchel == false, "У штурмовика игрока автоприменение связки выключено")
	await _wait_physics(3)
	_check(
		trooper.satchel_charges_left == 2 and is_equal_approx(tank.mobility, 1.0),
		"Без команды G связка не расходуется и танк не обездвижен"
	)
	var before: int = trooper.satchel_charges_left
	_check(trooper.use_satchel_nearby(), "Ручная команда связки находит ближний чужой танк")
	_check(trooper.satchel_charges_left == before - 1, "Ручная связка расходует один заряд")
	_check(is_zero_approx(tank.mobility), "Ручная связка обездвиживает танк")
	_check(not trooper.use_satchel_nearby(), "Повторная связка по обездвиженному танку недоступна")
	_check(trooper.find_satchel_target() == null, "У обездвиженного танка больше нет цели для связки")
	await _cleanup_all()


func _check_manual_smoke() -> void:
	var root: Node3D = _make_root("SmokeRoot")
	var trooper: Unit = _spawn_unit(
		load(STORMTROOPER_PROFILE_PATH) as UnitProfile, Unit.Team.PLAYER,
		Vector3.ZERO, root, false, false
	)
	var smoke: SmokeProfile = trooper.profile.smoke
	_check(trooper.smoke_charges_left == smoke.charges, "Запас дыма на старте берётся из профиля")
	_check(
		trooper.can_throw_smoke_at(Vector3(0.0, 0.0, -10.0)),
		"Точка в пределах дальности броска доступна для дыма"
	)
	_check(
		not trooper.can_throw_smoke_at(Vector3(0.0, 0.0, -30.0)),
		"Точка за пределами дальности броска недоступна для дыма"
	)
	var sight_from: Vector3 = Vector3(0.0, 1.3, 0.0)
	var sight_to: Vector3 = Vector3(0.0, 1.3, -12.0)
	_check(
		LineOfSight.has_line_of_sight(root.get_world_3d(), sight_from, sight_to),
		"До броска дыма луч до цели свободен"
	)
	var before: int = trooper.smoke_charges_left
	_check(not trooper.throw_smoke(Vector3(0.0, 0.0, -30.0)), "Дым за пределы дальности не бросается")
	_check(trooper.smoke_charges_left == before, "Неудачный бросок не тратит заряд")
	_check(trooper.throw_smoke(Vector3(0.0, 0.0, -6.0)), "Дым бросается в точку в пределах дальности")
	_check(trooper.smoke_charges_left == before - 1, "Бросок дыма расходует один заряд")
	var cloud: SmokeCloud = null
	for child: Node in root.get_children():
		if child is SmokeCloud:
			cloud = child as SmokeCloud
	_check(cloud != null, "После броска на арене появляется SmokeCloud")
	if cloud != null:
		_check(cloud.collision_layer == 1 << 4, "Брошенный дым лежит на слое smoke_los_blocker")
		_check(cloud.process_mode == Node.PROCESS_MODE_PAUSABLE, "Брошенный дым работает в Pausable")
		_check(is_equal_approx(cloud.radius, smoke.radius), "Радиус облака берётся из SmokeProfile")
		_check(is_equal_approx(cloud.duration, smoke.duration), "Длительность облака берётся из SmokeProfile")
	# Новое тело попадает в broadphase физики только после шага; в игре это следующий кадр.
	await _wait_physics(2)
	_check(
		not LineOfSight.has_line_of_sight(root.get_world_3d(), sight_from, sight_to),
		"Брошенный дым обрывает луч до цели"
	)
	_check(
		not LineOfSight.has_line_of_sight(root.get_world_3d(), sight_to, sight_from),
		"Брошенный дым обрывает луч в обратную сторону"
	)
	_check(not trooper.can_throw_smoke_at(Vector3(0.0, 0.0, -6.0)), "Без заряда дым больше не бросается")
	await _cleanup_all()


func _check_ability_controller() -> void:
	var root: Node3D = _make_root("AbilityRoot")
	var trooper: Unit = _spawn_unit(
		load(STORMTROOPER_PROFILE_PATH) as UnitProfile, Unit.Team.PLAYER,
		Vector3.ZERO, root, false, false
	)
	var tank: Tank = _spawn_tank(
		load(TANK_PROFILE_PATH) as UnitProfile, Unit.Team.ENEMY, Vector3(1.6, 0.0, 0.0),
		root, false
	)
	var feedback: Array[String] = []
	var on_feedback: Callable = func(message: String) -> void: feedback.append(message)
	EventBus.command_feedback.connect(on_feedback)

	var controller: AbilityController = AbilityController.new()
	controller.name = "AbilityController"
	add_child(controller)
	_check(controller.use_satchel_for([trooper]), "AbilityController применяет связку по выделенному юниту")
	_check(is_zero_approx(tank.mobility), "Команда способности обездвиживает танк")
	_check(not feedback.is_empty(), "Успешная способность сообщает результат игроку")

	var empty: Array[Unit] = []
	var charges_before: int = trooper.smoke_charges_left
	_check(not controller.use_satchel_for(empty), "Без выделенных юнитов связка не применяется")
	_check(
		controller.deploy_smoke_from([trooper], Vector3(0.0, 0.0, -8.0)),
		"AbilityController ставит дым в точку в радиусе броска"
	)
	_check(trooper.smoke_charges_left == charges_before - 1, "Дым через контроллер расходует заряд")
	var has_cloud: bool = false
	for child: Node in root.get_children():
		if child is SmokeCloud:
			has_cloud = true
	_check(has_cloud, "Дым через контроллер создаёт облако на арене")
	_check(
		not controller.deploy_smoke_from([trooper], Vector3(0.0, 0.0, -8.0)),
		"Повторный дым без заряда отклоняется"
	)
	EventBus.command_feedback.disconnect(on_feedback)
	controller.queue_free()
	await _cleanup_all()


# --- Матч, ИИ и арена ------------------------------------------------------


func _check_scenario_controller() -> void:
	var root: Node3D = _make_root("ScenarioVictoryRoot")
	var player: Unit = _spawn_unit(null, Unit.Team.PLAYER, Vector3.ZERO, root, true, false)
	var enemy: Unit = _spawn_unit(null, Unit.Team.ENEMY, Vector3(4.0, 0.0, 0.0), root, true, false)
	var scenario: ScenarioController = ScenarioController.new()
	scenario.name = "ScenarioController"
	scenario.units_root = root
	root.add_child(scenario)
	await _wait_physics(2)

	_check(scenario.result == ScenarioController.Result.NONE, "В начале матча результат ещё не определён")
	_check(scenario.get_living_count(Unit.Team.PLAYER) == 1, "Контроллер считает одного своего")
	_check(scenario.get_living_count(Unit.Team.ENEMY) == 1, "Контроллер считает одного чужого")

	var events_before: int = _match_events.size()
	enemy.take_damage(1000.0)
	await _wait_process(3)
	_check(scenario.result == ScenarioController.Result.VICTORY, "Уничтожение последнего врага даёт победу")
	_check(_match_events.size() == events_before + 1 and _match_events[-1], "Победа отправляет match_ended(true)")
	_check(GameState.is_paused, "После победы симуляция ставится на паузу")
	GameState.set_paused(false)
	await _cleanup_all()

	root = _make_root("ScenarioDefeatRoot")
	player = _spawn_unit(null, Unit.Team.PLAYER, Vector3.ZERO, root, true, false)
	enemy = _spawn_unit(null, Unit.Team.ENEMY, Vector3(4.0, 0.0, 0.0), root, true, false)
	scenario = ScenarioController.new()
	scenario.name = "ScenarioController"
	scenario.units_root = root
	root.add_child(scenario)
	await _wait_physics(2)
	events_before = _match_events.size()
	player.take_damage(1000.0)
	await _wait_process(3)
	_check(scenario.result == ScenarioController.Result.DEFEAT, "Гибель последнего своего юнита даёт поражение")
	_check(_match_events.size() == events_before + 1 and not _match_events[-1], "Поражение отправляет match_ended(false)")
	_check(GameState.is_paused, "После поражения симуляция ставится на паузу")
	await _cleanup_all()

	root = _make_root("ScenarioTimeoutRoot")
	player = _spawn_unit(null, Unit.Team.PLAYER, Vector3.ZERO, root, true, false)
	enemy = _spawn_unit(null, Unit.Team.ENEMY, Vector3(4.0, 0.0, 0.0), root, true, false)
	scenario = ScenarioController.new()
	scenario.name = "ScenarioController"
	scenario.units_root = root
	scenario.time_limit_seconds = 0.05
	root.add_child(scenario)
	await _wait_physics(8)
	_check(scenario.result == ScenarioController.Result.DEFEAT, "Истечение лимита времени при живых сторонах даёт поражение")
	_check(scenario.is_timed_out(), "Контроллер помечает поражение по времени")
	await _cleanup_all()


func _check_ai_controller() -> void:
	var root: Node3D = _make_root("AIRoot")
	var player: Unit = _spawn_unit(null, Unit.Team.PLAYER, Vector3.ZERO, root, true, false)
	var tank: Tank = _spawn_tank(
		load(TANK_PROFILE_PATH) as UnitProfile, Unit.Team.ENEMY, Vector3(0.0, 0.0, 28.0),
		root, false
	)
	var enemy_infantry: Unit = _spawn_unit(
		load(STORMTROOPER_PROFILE_PATH) as UnitProfile, Unit.Team.ENEMY,
		Vector3(4.0, 0.0, 28.0), root, true, false
	)
	var gun: FieldGun = _spawn_field_gun(
		load(FIELD_GUN_PROFILE_PATH) as UnitProfile, Unit.Team.ENEMY,
		Vector3(-5.0, 0.0, 28.0), root, false
	)
	var player_other: Unit = _spawn_unit(null, Unit.Team.PLAYER, Vector3(3.0, 0.0, 0.0), root, true, false)

	var ai: EnemyAIController = EnemyAIController.new()
	ai.name = "EnemyAI"
	ai.units_root = root
	ai.team = Unit.Team.ENEMY
	root.add_child(ai)
	ai.set_physics_process(false)
	ai.issue_orders()

	_check(not tank.get_orders().is_empty(), "ИИ отдаёт приказ танку противника")
	_check(not enemy_infantry.get_orders().is_empty(), "ИИ отдаёт приказ пехоте противника")
	_check(gun.get_orders().is_empty(), "ИИ не приказывает двигаться неподвижной пушке")
	_check(player.get_orders().is_empty() and player_other.get_orders().is_empty(), "ИИ не управляет своими юнитами")
	_check(tank.get_orders()[0].y == 0.0, "Точка приказа ИИ лежит на земле")

	tank.clear_orders()
	tank.disable_mobility()
	enemy_infantry.clear_orders()
	ai.issue_orders()
	_check(tank.get_orders().is_empty(), "ИИ не двигает обездвиженный танк")
	_check(not enemy_infantry.get_orders().is_empty(), "Остальная пехота продолжает получать приказы")

	enemy_infantry.clear_orders()
	player.take_damage(1000.0)
	player_other.take_damage(1000.0)
	await _wait_physics(2)
	ai.issue_orders()
	_check(enemy_infantry.get_orders().is_empty(), "Без живых противников ИИ не отдаёт приказов")
	await _cleanup_all()


func _check_arena_scene() -> void:
	GameState.reset_for_new_match()
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	_check(packed != null, "FrontlineArena.tscn загружается")
	if packed == null:
		return
	# Вьюпорт редактора не должен быть пустым: окружение и юниты лежат в самом .tscn,
	# а не создаются только в _ready. Проверяем до добавления сцены в дерево.
	var raw_arena: Node = packed.instantiate()
	_check(
		raw_arena.get_node_or_null(^"Ground") != null
		and raw_arena.get_node_or_null(^"PlayerForces/PlayerTank") != null
		and raw_arena.get_node_or_null(^"EnemyForces/EnemyTank") != null,
		"В FrontlineArena.tscn есть видимые в редакторе земля и юниты"
	)
	_check(
		raw_arena.get_node_or_null(^"PlayerTrench") != null
		and raw_arena.get_node_or_null(^"WireBelt") != null
		and raw_arena.get_node_or_null(^"Craters") != null,
		"В FrontlineArena.tscn есть траншея, проволока и воронки"
	)
	var authored_units: Array[Node] = (
		raw_arena.get_node(^"PlayerForces").get_children()
		+ raw_arena.get_node(^"EnemyForces").get_children()
	)
	var all_authored_visible: bool = authored_units.size() == 12
	for authored_unit: Node in authored_units:
		var body: CollisionObject3D = authored_unit as CollisionObject3D
		all_authored_visible = (
			all_authored_visible
			and (authored_unit as Node3D).visible
			and body != null
			and body.collision_layer != 0
		)
	_check(
		all_authored_visible,
		"Все 12 юнитов в .tscn сохранены живыми, видимыми и на своих слоях"
	)
	raw_arena.free()
	var arena: Node3D = packed.instantiate() as Node3D
	_check(arena != null, "FrontlineArena создаёт Node3D")
	if arena == null:
		return
	_roots.append(arena)
	add_child(arena)
	# Проверяем состав и HUD на тактической паузе: симуляция стоит, навигация
	# продолжает печься по process_frame, а случайные выстрелы не меняют счётчики.
	GameState.set_paused(true)
	await _wait_process(3)
	await _wait_physics(3)

	var environment: WorldEnvironment = arena.get_node_or_null(^"WorldEnvironment") as WorldEnvironment
	_check(environment != null and environment.environment != null, "На арене есть WorldEnvironment")
	_check(
		environment != null and environment.environment != null and environment.environment.fog_enabled,
		"На арене включён туман"
	)
	_check(arena.get_node_or_null(^"Sun") is DirectionalLight3D, "На арене есть направленное освещение")
	_check(arena.get_node_or_null(^"Ground/MeshInstance3D") is MeshInstance3D, "На арене есть земля")
	_check(arena.get_node_or_null(^"PlayerTrench") != null, "На арене есть траншея")
	_check(arena.get_node_or_null(^"PlayerTrench/Parapet0") != null, "У траншеи есть бруствер-укрытие")
	_check(arena.get_node_or_null(^"WireBelt") != null, "На арене есть полоса проволоки")
	_check(arena.get_node_or_null(^"Craters") != null, "На арене есть воронки")

	var player_units: Array[Unit] = _living_units(arena, Unit.Team.PLAYER)
	var enemy_units: Array[Unit] = _living_units(arena, Unit.Team.ENEMY)
	_check(player_units.size() == 6, "У игрока в сценарии шесть юнитов")
	_check(enemy_units.size() == 6, "У противника в сценарии шесть юнитов")
	_check(arena.get_node_or_null(^"PlayerForces/PlayerTank") is Tank, "У игрока есть танк")
	_check(arena.get_node_or_null(^"PlayerForces/PlayerFieldGun") is FieldGun, "У игрока есть полевая пушка")
	_check(arena.get_node_or_null(^"EnemyForces/EnemyTank") is Tank, "У противника есть танк")
	_check(arena.get_node_or_null(^"EnemyForces/EnemyFieldGun") is FieldGun, "У противника есть полевая пушка")

	var player_storms: Array[Unit] = []
	var enemy_storms: Array[Unit] = []
	for unit: Unit in player_units:
		if unit is Tank or unit is FieldGun:
			continue
		player_storms.append(unit)
	for unit: Unit in enemy_units:
		if unit is Tank or unit is FieldGun:
			continue
		enemy_storms.append(unit)
	_check(player_storms.size() == 4, "У игрока отряд из четырёх штурмовиков")
	_check(enemy_storms.size() == 4, "У противника отряд из четырёх штурмовиков")
	var all_manual: bool = true
	var all_have_smoke: bool = true
	for unit: Unit in player_storms:
		all_manual = all_manual and not unit.auto_use_satchel
		all_have_smoke = all_have_smoke and unit.smoke_charges_left >= 1 and unit.satchel_charges_left >= 1
	_check(all_manual, "У штурмовиков игрока выключено автоприменение связок")
	_check(all_have_smoke, "У штурмовиков игрока есть заряды связок и дыма")
	_check(enemy_storms[0].auto_use_satchel, "У штурмовиков противника связки остаются автоматическими")

	var scenario: ScenarioController = arena.get_node_or_null(^"ScenarioController") as ScenarioController
	_check(scenario != null, "На арене есть ScenarioController")
	_check(scenario != null and scenario.result == ScenarioController.Result.NONE, "В начале сценария матч не завершён")
	_check(scenario != null and scenario.get_living_count(Unit.Team.PLAYER) == 6, "Контроллер видит шесть своих")
	_check(scenario != null and scenario.get_living_count(Unit.Team.ENEMY) == 6, "Контроллер видит шесть чужих")
	_check(arena.get_node_or_null(^"EnemyAI") is EnemyAIController, "На арене есть простой ИИ противника")
	var ai: EnemyAIController = arena.get_node_or_null(^"EnemyAI") as EnemyAIController
	_check(ai != null and ai.team == Unit.Team.ENEMY, "ИИ управляет только стороной противника")
	if ai != null:
		ai.issue_orders()
		var enemy_tank: Unit = arena.get_node_or_null(^"EnemyForces/EnemyTank") as Unit
		_check(enemy_tank != null and not enemy_tank.get_orders().is_empty(), "ИИ на арене отдаёт приказ вражескому танку")

	var navigation: NavigationRegion3D = arena.get_node_or_null(^"NavigationRegion3D") as NavigationRegion3D
	_check(navigation != null and navigation is NavigationBaker, "На арене есть NavigationRegion3D с автопечью")
	_check(
		navigation != null and navigation.navigation_mesh != null
		and navigation.navigation_mesh.get_vertices().size() > 0,
		"Навигационная сетка арены испеклась"
	)
	_check(
		arena.get_node_or_null(^"RTSCamera") is RTSCamera
		and arena.get_node_or_null(^"RTSCamera").process_mode == Node.PROCESS_MODE_ALWAYS,
		"На арене есть RTSCamera в режиме Always"
	)
	_check(arena.get_node_or_null(^"SelectionController") is SelectionController, "На арене есть выделение")
	_check(arena.get_node_or_null(^"OrderController") is OrderController, "На арене есть приказы движения")
	_check(arena.get_node_or_null(^"RouteView") is RouteView, "На арене есть линия маршрута")
	_check(arena.get_node_or_null(^"TracerView") is TracerView, "На арене есть трассеры")
	_check(arena.get_node_or_null(^"AbilityController") is AbilityController, "На арене есть ручные способности")

	var hud: FrontlineHUD = arena.get_node_or_null(^"HUD") as FrontlineHUD
	_check(hud != null, "На арене есть HUD M4")
	_check(hud != null and hud.get_node_or_null(^"PauseLabel") is Label, "HUD хранит PauseLabel по прежнему пути")
	var selection_box: Control = arena.get_node_or_null(^"HUD/SelectionBox") as Control
	_check(selection_box != null, "В HUD есть рамка выделения")
	_check(
		selection_box != null and selection_box.is_in_group(&"selection_box"),
		"Рамка выделения зарегистрирована в группе selection_box"
	)
	if selection_box != null:
		selection_box.call("show_rect", Vector2(10.0, 10.0), Vector2(110.0, 80.0))
		_check(selection_box.visible, "Рамка выделения показывается по протяжке")
		selection_box.call("hide_rect")
		_check(not selection_box.visible, "Рамка выделения скрывается")
	_check(hud != null and "пауза: ДА" in hud.get_status_text(), "HUD показывает тактическую паузу")
	_check(hud != null and "Свои: 6" in hud.get_status_text(), "HUD показывает счётчик своих")
	_check(hud != null and "Противник: 6" in hud.get_status_text(), "HUD показывает счётчик противника")

	var selection: SelectionController = arena.get_node_or_null(^"SelectionController") as SelectionController
	if selection != null and hud != null and not player_storms.is_empty():
		selection.select_units([player_storms[0]])
	_check(
		hud != null and "Штурмовик ×1" in hud.get_selection_text(),
		"HUD показывает состав выделения"
	)
	_check(hud != null and "Связки: 2" in hud.get_selection_text(), "HUD показывает запас связок")
	_check(hud != null and "Дым: 1" in hud.get_selection_text(), "HUD показывает запас дыма")
	if selection != null:
		selection.clear_selection()

	if hud != null:
		EventBus.match_ended.emit(true)
		_check(hud.is_result_visible(), "HUD показывает экран победы/поражения")
		_check(hud.get_result_title_text() == "ПОБЕДА", "Экран результата подписан «ПОБЕДА»")
	await _cleanup_all()


## Регрессия запаса маршрута: танк с зазором 2,1 м всё равно проходит в проход 4 м
## между брустверами, а не упирается в них.
func _check_tank_trench_passage() -> void:
	GameState.reset_for_new_match()
	var packed: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	if packed == null:
		_check(false, "FrontlineArena загружается для проверки прохода танка")
		return
	var arena: Node3D = packed.instantiate() as Node3D
	if arena == null:
		_check(false, "FrontlineArena создаёт сцену для проверки прохода танка")
		return
	_roots.append(arena)
	add_child(arena)
	await _wait_process(3)
	await _wait_physics(5)

	# На время проверки бой не нужен: ИИ и противники стоят, танк просто идёт.
	var ai: EnemyAIController = arena.get_node_or_null(^"EnemyAI") as EnemyAIController
	if ai != null:
		ai.set_physics_process(false)
	var scenario: ScenarioController = arena.get_node_or_null(^"ScenarioController") as ScenarioController
	if scenario != null:
		scenario.set_physics_process(false)
	for enemy: Unit in _living_units(arena, Unit.Team.ENEMY):
		enemy.set_physics_process(false)
	# Свою пехоту уводим с дороги: иначе танк упирается в стоящего штурмовика,
	# а проверяем мы проход через бруствер, а не расталкивание своих.
	var escort_index: int = 0
	for escort: Unit in _living_units(arena, Unit.Team.PLAYER):
		if escort is Tank or escort is FieldGun:
			continue
		escort.global_position = Vector3(-16.0 + float(escort_index) * 2.0, 0.0, 16.0)
		escort.clear_orders()
		escort_index += 1

	var tank: Tank = arena.get_node_or_null(^"PlayerForces/PlayerTank") as Tank
	_check(tank != null, "Танк игрока доступен для проверки прохода")
	if tank == null:
		await _cleanup_all()
		return
	_check(is_equal_approx(tank.route_clearance, 2.1), "У танка запас маршрута 2,1 м")

	tank.global_position = Vector3(0.0, 0.0, 17.5)
	tank.clear_orders()
	tank.order_move(Vector3(-2.0, 0.0, 2.0))
	GameState.set_time_scale(2.0)
	await _wait_physics(300)
	GameState.set_time_scale(1.0)

	_check(
		tank.global_position.z < 9.0,
		"Танк прошёл через проход в траншее (z=%0.2f)" % tank.global_position.z
	)
	_check(
		tank.global_position.x > -4.5 and tank.global_position.x < 0.5,
		"Танк прошёл через проход, а не сквозь бруствер (x=%0.2f)" % tank.global_position.x
	)
	await _cleanup_all()


func _check_game_state_reset() -> void:
	GameState.set_time_scale(3.0)
	GameState.set_paused(true)
	_check(is_equal_approx(GameState.time_scale, 3.0) and GameState.is_paused, "Перед сбросом пауза и скорость изменены")
	GameState.reset_for_new_match()
	_check(not GameState.is_paused, "Сброс матча снимает паузу")
	_check(is_equal_approx(GameState.time_scale, 1.0), "Сброс матча возвращает скорость ×1")
	_check(is_equal_approx(Engine.time_scale, 1.0), "Сброс матча возвращает Engine.time_scale = 1")
	_check(not get_tree().paused, "Сброс матча снимает SceneTree.paused")


# --- Вспомогательные -------------------------------------------------------


func _make_root(root_name: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = root_name
	add_child(root)
	_roots.append(root)
	return root


func _spawn_unit(
	profile: UnitProfile, team: Unit.Team, spawn_position: Vector3, root: Node3D,
	auto_satchel: bool, physics_enabled: bool
) -> Unit:
	var unit: Unit = Unit.new()
	unit.profile = profile
	unit.team = team
	unit.auto_use_satchel = auto_satchel
	unit.position = spawn_position
	root.add_child(unit)
	unit.set_physics_process(physics_enabled)
	return unit


func _spawn_tank(
	profile: UnitProfile, team: Unit.Team, spawn_position: Vector3, root: Node3D,
	physics_enabled: bool
) -> Tank:
	var tank: Tank = Tank.new()
	tank.profile = profile
	tank.team = team
	tank.position = spawn_position
	root.add_child(tank)
	tank.set_physics_process(physics_enabled)
	return tank


func _spawn_field_gun(
	profile: UnitProfile, team: Unit.Team, spawn_position: Vector3, root: Node3D,
	physics_enabled: bool
) -> FieldGun:
	var gun: FieldGun = FieldGun.new()
	gun.profile = profile
	gun.team = team
	gun.position = spawn_position
	root.add_child(gun)
	gun.set_physics_process(physics_enabled)
	return gun


func _living_units(root: Node, team: Unit.Team) -> Array[Unit]:
	var result: Array[Unit] = []
	for node: Node in get_tree().get_nodes_in_group(GROUP_UNITS):
		var unit: Unit = node as Unit
		if unit == null or not unit.is_alive() or unit.team != team:
			continue
		if root != unit and not root.is_ancestor_of(unit):
			continue
		result.append(unit)
	return result


func _wait_physics(count: int) -> void:
	for _index: int in count:
		await get_tree().physics_frame


func _wait_process(count: int) -> void:
	for _index: int in count:
		await get_tree().process_frame


func _cleanup_all() -> void:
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
	print("M4 tests: %d checks, %d failed" % [_checks, _failures])
