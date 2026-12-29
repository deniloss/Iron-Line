extends Node
## Headless-проверки S2 «Состав и роли»: 4 пехотных типа, медик (2 комплекта),
## ПТ-ружьё против танка, G/F через отряд и HUD-карточка с лечением.
## Запуск: godot --headless --path . res://tests/s2_test_runner.tscn

const RIFLE_SQUAD_PATH: String = "res://data/squads/rifle_squad.tres"
const ASSAULT_SQUAD_PATH: String = "res://data/squads/assault_squad.tres"
const MG_SQUAD_PATH: String = "res://data/squads/mg_squad.tres"
const AT_SQUAD_PATH: String = "res://data/squads/at_rifle_squad.tres"
const RIFLEMAN_PATH: String = "res://data/units/rifleman.tres"
const MEDIC_PATH: String = "res://data/units/medic.tres"
const GRENADIER_PATH: String = "res://data/units/grenadier.tres"
const STORMTROOPER_PATH: String = "res://data/units/stormtrooper.tres"
const MG_TEAM_PATH: String = "res://data/units/mg_team.tres"
const AT_RIFLEMAN_PATH: String = "res://data/units/at_rifleman.tres"
const AT_RIFLE_PATH: String = "res://data/weapons/at_rifle.tres"
const TANK_PATH: String = "res://data/units/tank.tres"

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
	_check_roster()
	await _check_medic()
	await _check_at_rifle()
	await _check_ability()
	await _check_hud()


# --- SquadRosterTest ---------------------------------------------------------


func _check_roster() -> void:
	var defaults: UnitProfile = UnitProfile.new()
	_check(defaults.medic_charges == 0, "UnitProfile.medic_charges по умолчанию 0")
	var rifleman: UnitProfile = load(RIFLEMAN_PATH) as UnitProfile
	var medic: UnitProfile = load(MEDIC_PATH) as UnitProfile
	var grenadier: UnitProfile = load(GRENADIER_PATH) as UnitProfile
	var stormtrooper: UnitProfile = load(STORMTROOPER_PATH) as UnitProfile
	var mg_team: UnitProfile = load(MG_TEAM_PATH) as UnitProfile
	var at_rifleman: UnitProfile = load(AT_RIFLEMAN_PATH) as UnitProfile
	var at_rifle: WeaponProfile = load(AT_RIFLE_PATH) as WeaponProfile
	_check(rifleman != null and rifleman.medic_charges == 0, "Старый профиль валиден: medic_charges = 0")
	_check(medic != null and medic.id == &"medic" and medic.display_name == "Медик", "medic.tres — профиль «Медик»")
	_check(medic != null and medic.medic_charges == 2, "У медика 2 комплекта лечения")
	_check(
		medic != null and medic.weapon != null and rifleman != null
		and medic.weapon.id == rifleman.weapon.id,
		"Медик вооружён винтовкой, как стрелок"
	)
	_check(
		grenadier != null and grenadier.id == &"grenadier"
		and grenadier.display_name == "Гренадёр",
		"grenadier.tres — свой профиль «Гренадёр»"
	)
	_check(
		grenadier != null and stormtrooper != null
		and grenadier != stormtrooper
		and grenadier.weapon != null and grenadier.weapon.id == stormtrooper.weapon.id
		and grenadier.satchel != null and grenadier.satchel.id == stormtrooper.satchel.id
		and grenadier.smoke != null and grenadier.smoke.id == stormtrooper.smoke.id,
		"Гренадёр: винтовка, связка и дым — как у штурмовика"
	)
	_check(
		grenadier != null and is_equal_approx(grenadier.move_speed, 4.2),
		"Гренадёр сохраняет скорость штурмовика (4.2)"
	)
	_check(
		at_rifle != null and at_rifle.id == &"at_rifle"
		and is_equal_approx(at_rifle.damage, 40.0)
		and is_equal_approx(at_rifle.shot_interval, 3.0)
		and is_equal_approx(at_rifle.fire_range, 22.0)
		and is_equal_approx(at_rifle.hit_chance, 0.5)
		and is_equal_approx(at_rifle.suppression, 5.0)
		and is_equal_approx(at_rifle.penetration, 45.0),
		"at_rifle.tres: 40 / 3.0 / 22 / 0.5 / 5 / 45"
	)
	_check(
		at_rifleman != null and at_rifleman.id == &"at_rifleman"
		and is_equal_approx(at_rifleman.max_health, 80.0)
		and is_equal_approx(at_rifleman.move_speed, 3.6)
		and is_equal_approx(at_rifleman.sight_range, 24.0)
		and at_rifleman.weapon == at_rifle,
		"at_rifleman.tres: HP 80, скорость 3.6, обзор 24, оружие at_rifle"
	)
	_check(at_rifleman != null and at_rifleman.medic_charges == 0, "ПТ-стрелок не медик")

	var rifle: SquadProfile = load(RIFLE_SQUAD_PATH) as SquadProfile
	var assault: SquadProfile = load(ASSAULT_SQUAD_PATH) as SquadProfile
	var mg: SquadProfile = load(MG_SQUAD_PATH) as SquadProfile
	var at: SquadProfile = load(AT_SQUAD_PATH) as SquadProfile
	_check(
		rifle != null and _ids_match(rifle, [&"rifleman", &"rifleman", &"rifleman", &"rifleman", &"medic"]),
		"Стрелковый отряд: 4 стрелка + 1 медик (5)"
	)
	_check(
		assault != null and _ids_match(assault, [&"grenadier", &"grenadier", &"rifleman", &"rifleman"]),
		"Штурмовой отряд: 2 гренадёра + 2 стрелка (4)"
	)
	_check(
		mg != null and _ids_match(mg, [&"mg_team", &"rifleman", &"rifleman"]),
		"Пулемётный отряд: расчёт + 2 стрелка (3)"
	)
	_check(
		at != null and _ids_match(at, [&"at_rifleman", &"rifleman", &"rifleman", &"medic"]),
		"Противотанковый отряд: ПТ-стрелок + 2 стрелка + медик (4)"
	)
	_check(
		rifle != null and assault != null and mg != null and at != null
		and rifle.kind == SquadProfile.Kind.INFANTRY
		and assault.kind == SquadProfile.Kind.INFANTRY
		and mg.kind == SquadProfile.Kind.INFANTRY
		and at.kind == SquadProfile.Kind.INFANTRY,
		"Все четыре типа отрядов — INFANTRY"
	)
	_check(
		rifle != null and assault != null and mg != null and at != null
		and rifle.id != assault.id and assault.id != mg.id and mg.id != at.id,
		"У четырёх типов отрядов разные id"
	)
	_check(
		rifle != null and rifle.display_name == "Стрелковое отделение"
		and assault != null and assault.display_name == "Штурмовое отделение"
		and mg != null and mg.display_name == "Пулемётное отделение"
		and at != null and at.display_name == "Противотанковое отделение",
		"У четырёх типов отрядов утверждённые имена"
	)
	_check(
		medic != null and grenadier != null and at_rifleman != null and mg_team != null,
		"Все роли-профили загружаются"
	)


func _ids_match(profile: SquadProfile, expected: Array) -> bool:
	if profile == null or profile.members.size() != expected.size():
		return false
	for index: int in expected.size():
		var member: UnitProfile = profile.members[index]
		if member == null or member.id != StringName(expected[index]):
			return false
	return true


# --- MedicTest ---------------------------------------------------------------


func _check_medic() -> void:
	GameState.set_paused(true)
	var rifleman: UnitProfile = load(RIFLEMAN_PATH) as UnitProfile
	var medic_profile: UnitProfile = load(MEDIC_PATH) as UnitProfile

	var root: Node3D = _new_root("MedicRoot")
	var medic: Unit = _spawn(root, "Medic", medic_profile, Unit.Team.PLAYER, Vector3.ZERO)
	var grunt1: Unit = _spawn(root, "Grunt1", rifleman, Unit.Team.PLAYER, Vector3(2.0, 0.0, 0.0))
	var grunt2: Unit = _spawn(root, "Grunt2", rifleman, Unit.Team.PLAYER, Vector3(4.0, 0.0, 0.0))
	var grunt3: Unit = _spawn(root, "Grunt3", rifleman, Unit.Team.PLAYER, Vector3(6.0, 0.0, 0.0))
	var squad: Squad = _make_squad(root, "MedicSquad", [medic, grunt1, grunt2, grunt3])
	await get_tree().process_frame

	_check(medic.medic_charges_left == 2, "Unit._ready берёт medic_charges_left из профиля (2)")
	_check(squad.get_medic_charges() == 2, "Squad.get_medic_charges = 2 до спасений")
	_check(squad.get_role_summary().contains("Медик ×1/1"), "В составе отряда есть роль «Медик ×1/1»")

	grunt1.take_damage(100000.0)
	_check(
		grunt1.is_alive() and is_equal_approx(grunt1.health, grunt1.max_health * 0.25),
		"Первое спасение: боец жив с 25 % max_health"
	)
	_check(
		medic.medic_charges_left == 1 and squad.get_medic_charges() == 1,
		"Первое спасение тратит один комплект медика"
	)
	_check(squad.alive_count == 4, "После первого спасения в отряде всё ещё 4 живых")

	grunt2.take_damage(100000.0)
	_check(grunt2.is_alive() and is_equal_approx(grunt2.health, 25.0), "Второе спасение: боец жив с 25 HP")
	_check(medic.medic_charges_left == 0 and squad.get_medic_charges() == 0, "Второе спасение тратит последний комплект")

	grunt3.take_damage(100000.0)
	_check(not grunt3.is_alive(), "Когда комплекты кончились, смертельный урон убивает")
	_check(squad.alive_count == 3, "После обычной смерти alive_count уменьшается")

	grunt1.take_damage(100000.0)
	_check(not grunt1.is_alive(), "Без комплектов повторное смертельное ранение убивает спасённого")
	await _cleanup_roots()

	# Чужой отряд: медик рядом есть, но он не из этого отряда.
	GameState.set_paused(true)
	root = _new_root("MedicAlienRoot")
	var alien_medic: Unit = _spawn(root, "AlienMedic", medic_profile, Unit.Team.PLAYER, Vector3.ZERO)
	var sibling: Unit = _spawn(root, "Sibling", rifleman, Unit.Team.PLAYER, Vector3(2.0, 0.0, 0.0))
	var medic_squad: Squad = _make_squad(root, "MedicSquadA", [alien_medic, sibling])
	var outsider: Unit = _spawn(root, "Outsider", rifleman, Unit.Team.PLAYER, Vector3(4.0, 0.0, 0.0))
	var other_squad: Squad = _make_squad(root, "OtherSquad", [outsider])
	await get_tree().process_frame
	_check(not medic_squad.try_medic_save(outsider), "try_medic_save отвергает бойца чужого отряда")
	outsider.take_damage(100000.0)
	_check(not outsider.is_alive(), "Медик чужого отряда не спасает бойца")
	_check(alien_medic.medic_charges_left == 2, "Чужой инцидент не тратит комплекты медика")
	_check(other_squad.alive_count == 0, "Отряд без медика потерял бойца")
	await _cleanup_roots()

	# Мёртвый медик не лечит; медик не спасает сам себя.
	GameState.set_paused(true)
	root = _new_root("MedicDeadRoot")
	var self_medic: Unit = _spawn(root, "SelfMedic", medic_profile, Unit.Team.PLAYER, Vector3.ZERO)
	var ally: Unit = _spawn(root, "Ally", rifleman, Unit.Team.PLAYER, Vector3(2.0, 0.0, 0.0))
	var dead_squad: Squad = _make_squad(root, "DeadMedicSquad", [self_medic, ally])
	await get_tree().process_frame
	self_medic.take_damage(100000.0)
	_check(not self_medic.is_alive(), "Медик не спасает сам себя от смертельного урона")
	_check(self_medic.medic_charges_left == 2, "Комплекты не потрачены на попытку самоспасения")
	_check(dead_squad.get_medic_charges() == 0, "У мёртвого медика лечения не осталось")
	ally.take_damage(100000.0)
	_check(not ally.is_alive(), "Мёртвый медик не лечит товарища")
	_check(not dead_squad.is_alive(), "После гибели медика и бойца отряд уничтожен")
	await _cleanup_roots()


# --- AtRifleTest -------------------------------------------------------------


func _check_at_rifle() -> void:
	GameState.set_paused(true)
	var at_weapon: WeaponProfile = load(AT_RIFLE_PATH) as WeaponProfile
	var at_man: UnitProfile = load(AT_RIFLEMAN_PATH) as UnitProfile
	var tank_profile: UnitProfile = load(TANK_PATH) as UnitProfile
	var armor: ArmorProfile = tank_profile.armor if tank_profile != null else null
	_check(
		armor != null
		and is_equal_approx(armor.front_armor, 80.0)
		and is_equal_approx(armor.side_armor, 35.0)
		and is_equal_approx(armor.rear_armor, 20.0)
		and is_equal_approx(armor.tracks_armor, 15.0),
		"Броня танка в данных: лоб 80, борт 35, корма 20, гусеницы 15"
	)
	_check(
		not ArmorFacing.is_penetrated(ArmorFacing.Zone.FRONT, armor, 45.0)
		and ArmorFacing.is_penetrated(ArmorFacing.Zone.SIDE, armor, 45.0)
		and ArmorFacing.is_penetrated(ArmorFacing.Zone.REAR, armor, 45.0)
		and ArmorFacing.is_penetrated(ArmorFacing.Zone.TRACKS, armor, 45.0),
		"ПТ-ружьё (45) не берёт лоб 80, но берёт борт 35, корму 20 и гусеницы 15"
	)

	var root: Node3D = _new_root("AtRifleRoot")
	var tank: Tank = Tank.new()
	tank.name = "TargetTank"
	tank.team = Unit.Team.ENEMY
	tank.profile = tank_profile
	tank.position = Vector3.ZERO
	root.add_child(tank)
	var shooter: Unit = _spawn(root, "ATShooter", at_man, Unit.Team.PLAYER, Vector3(0.0, 0.0, -5.0))
	await get_tree().process_frame
	_check(shooter.get_penetration() == 45.0, "get_penetration ПТ-стрелка = 45")
	_check(is_equal_approx(tank.health, 400.0), "Танк начинает бой с 400 HP")

	shooter.position = Vector3(0.0, 0.0, -5.0)
	tank.take_damage(at_weapon.damage, shooter, 1.0)
	_check(
		tank.last_hit_zone == ArmorFacing.Zone.FRONT
		and is_equal_approx(tank.health, 400.0),
		"ПТ в лоб: зона FRONT, урона нет (45 < 80)"
	)

	shooter.position = Vector3(5.0, 0.0, 0.0)
	tank.take_damage(at_weapon.damage, shooter, 1.0)
	_check(
		tank.last_hit_zone == ArmorFacing.Zone.SIDE
		and is_equal_approx(tank.health, 360.0)
		and is_equal_approx(tank.last_damage_taken, 40.0),
		"ПТ в борт: 40 урона, HP 400 → 360"
	)

	shooter.position = Vector3(0.0, 0.0, 5.0)
	tank.take_damage(at_weapon.damage, shooter, 1.0)
	_check(
		tank.last_hit_zone == ArmorFacing.Zone.REAR
		and is_equal_approx(tank.health, 320.0),
		"ПТ в корму: 40 урона, HP 360 → 320"
	)

	shooter.position = Vector3(5.0, 0.0, 0.0)
	tank.take_damage(at_weapon.damage, shooter, 0.0)
	_check(
		tank.last_hit_zone == ArmorFacing.Zone.TRACKS
		and is_equal_approx(tank.health, 320.0)
		and is_zero_approx(tank.mobility),
		"ПТ по гусеницам (бросок 0.0): зона TRACKS, танк обездвижен, HP не меняется"
	)
	await _cleanup_roots()


# --- SquadAbilityTest: G/F через выделенный отряд ----------------------------


func _check_ability() -> void:
	GameState.set_paused(true)
	var root: Node3D = _new_root("SquadAbilityRoot")
	var assault: SquadProfile = load(ASSAULT_SQUAD_PATH) as SquadProfile
	var tank_profile: UnitProfile = load(TANK_PATH) as UnitProfile
	var units: Array[Unit] = []
	for index: int in assault.members.size():
		var positions: Array[Vector3] = [
			Vector3(0.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0),
			Vector3(-2.0, 0.0, 0.0), Vector3(4.0, 0.0, 0.0),
		]
		units.append(_spawn(root, "AbUnit%d" % index, assault.members[index], Unit.Team.PLAYER, positions[index]))
	var squad: Squad = _make_squad(root, "AbilitySquad", units)
	var tank: Tank = Tank.new()
	tank.name = "AbilityTank"
	tank.team = Unit.Team.ENEMY
	tank.profile = tank_profile
	tank.position = Vector3(5.0, 0.0, 0.0)
	root.add_child(tank)
	var selection: SelectionController = SelectionController.new()
	selection.name = "SelectionController"
	root.add_child(selection)
	var ability: AbilityController = AbilityController.new()
	ability.name = "AbilityController"
	root.add_child(ability)
	await get_tree().process_frame

	selection.select_units([units[0]])
	_check(
		selection.get_selected_squads().size() == 1
		and selection.get_selected_squads()[0] == squad,
		"SquadAbilityTest: выбор одного бойца выбирает отряд"
	)
	_check(selection.get_selected().size() == 4, "SquadAbilityTest: get_selected — все 4 бойца отряда")

	var satchels_before: int = squad.get_satchel_charges()
	_check(satchels_before == 4, "До G: у отряда 4 связки (2 гренадёра × 2)")
	var g_ok: bool = ability.use_satchel_for(selection.get_selected())
	_check(g_ok, "G через AbilityController срабатывает по get_selected() отряда")
	_check(
		squad.get_satchel_charges() == satchels_before - 1 and units[0].satchel_charges_left == 1,
		"G тратит ровно одну связку выбранного отряда"
	)
	_check(is_zero_approx(tank.mobility), "G обездвиживает вражеский танк")
	_check(
		not ability.use_satchel_for(selection.get_selected())
		and squad.get_satchel_charges() == satchels_before - 1,
		"Повторный G по обездвиженному танку не тратит заряд впустую"
	)

	var smokes_before: int = squad.get_smoke_charges()
	_check(smokes_before == 2, "До F: у отряда 2 дымовые гранаты")
	var smoke_point: Vector3 = Vector3(0.0, 0.0, 2.0)
	var f_ok: bool = ability.deploy_smoke_from(selection.get_selected(), smoke_point)
	_check(f_ok, "F через AbilityController срабатывает по get_selected() отряда")
	_check(
		squad.get_smoke_charges() == smokes_before - 1 and units[0].smoke_charges_left == 0,
		"F тратит ровно один заряд дыма выбранного отряда"
	)
	var cloud: SmokeCloud = root.get_node_or_null(^"SmokeCloud") as SmokeCloud
	_check(cloud != null, "F создаёт облако дыма на арене")
	_check(
		cloud != null and cloud.global_position.distance_to(Vector3(0.0, 0.0, 2.0)) < 0.01,
		"Облако дыма стоит в заданной точке"
	)
	await _cleanup_roots()


# --- HUD: состав и остаток лечения -------------------------------------------


func _check_hud() -> void:
	GameState.set_paused(true)
	var root: Node3D = _new_root("SquadHudRoot")
	var rifle: SquadProfile = load(RIFLE_SQUAD_PATH) as SquadProfile
	var units: Array[Unit] = []
	for index: int in rifle.members.size():
		units.append(_spawn(
			root, "HudUnit%d" % index, rifle.members[index], Unit.Team.PLAYER,
			Vector3(float(index) * 2.0, 0.0, 0.0)
		))
	_make_squad(root, "HudSquad", units)
	var selection: SelectionController = SelectionController.new()
	selection.name = "SelectionController"
	root.add_child(selection)
	var hud: FrontlineHUD = FrontlineHUD.new()
	hud.name = "HUD"
	root.add_child(hud)
	await get_tree().process_frame

	selection.select_units([units[0]])
	await get_tree().process_frame
	var card: String = hud.get_selection_text()
	_check(card.contains("Стрелок ×4/4"), "HUD: состав показывает «Стрелок ×4/4»")
	_check(card.contains("Медик ×1/1"), "HUD: состав показывает «Медик ×1/1»")
	_check(card.contains("Лечение: 2"), "HUD: карточка показывает остаток лечения 2")

	units[0].take_damage(100000.0)
	hud._refresh_selection()
	card = hud.get_selection_text()
	_check(card.contains("Лечение: 1"), "HUD: после спасения остаток лечения обновился до 1")
	_check(units[0].is_alive() and card.contains("Стрелок ×4/4"), "HUD: спасённый боец остаётся в составе живым")
	await _cleanup_roots()


# --- Вспомогательное ---------------------------------------------------------


func _new_root(root_name: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = root_name
	add_child(root)
	_roots.append(root)
	return root


func _spawn(
	root: Node3D,
	unit_name: String,
	unit_profile: UnitProfile,
	team: Unit.Team,
	position: Vector3
) -> Unit:
	var unit: Unit = Unit.new()
	unit.name = unit_name
	unit.team = team
	unit.profile = unit_profile
	unit.auto_use_satchel = false
	unit.position = position
	root.add_child(unit)
	return unit


func _make_squad(root: Node3D, squad_name: String, units: Array[Unit]) -> Squad:
	var profile: SquadProfile = SquadProfile.new()
	profile.id = &"test_squad"
	profile.display_name = squad_name
	for unit: Unit in units:
		profile.members.append(unit.profile)
	var squad: Squad = Squad.new()
	squad.name = squad_name
	squad.profile = profile
	squad.members = units
	squad.team = units[0].team
	root.add_child(squad)
	return squad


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
	print("S2 tests: %d checks, %d failed" % [_checks, _failures])
