extends Node
## Headless-проверки M3: ArmorFacingTest, SmokeBlockTest, SatchelDisableTest,
## сектор обстрела полевой пушки, данные и сцены-заготовки M3.
## Запуск: godot --headless --path . res://tests/m3_test_runner.tscn

const ARMOR_PATH: String = "res://data/armors/tank.tres"
const SATCHEL_PATH: String = "res://data/satchels/assault.tres"
const TANK_PROFILE_PATH: String = "res://data/units/tank.tres"
const FIELD_GUN_PROFILE_PATH: String = "res://data/units/field_gun.tres"
const STORMTROOPER_PROFILE_PATH: String = "res://data/units/stormtrooper.tres"
const TANK_GUN_PATH: String = "res://data/weapons/tank_gun.tres"
const FIELD_GUN_WEAPON_PATH: String = "res://data/weapons/field_gun.tres"
const RIFLE_WEAPON_PATH: String = "res://data/weapons/rifle.tres"
const MG_WEAPON_PATH: String = "res://data/weapons/mg.tres"
const TANK_SCENE_PATH: String = "res://scenes/entities/Tank.tscn"
const FIELD_GUN_SCENE_PATH: String = "res://scenes/entities/FieldGun.tscn"
const SMOKE_CLOUD_SCENE_PATH: String = "res://scenes/entities/SmokeCloud.tscn"
const GROUP_UNITS: StringName = &"units"

var _checks: int = 0
var _failures: int = 0
var _units: Array[Unit] = []
var _extras: Array[Node] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	await _run()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


func _run() -> void:
	_check_data()
	_check_inspector_tool_scripts()
	await _check_unit_stat_proxies()
	_check_armor_math()
	await _check_armor_unit()
	await _check_armor_shot_pipeline()
	await _check_entity_scenes()
	await _check_field_gun_sector()
	await _check_smoke_los()
	await _check_smoke_combat()
	await _check_smoke_duration()
	await _check_satchel_explicit()
	await _check_satchel_auto_range()
	await _check_satchel_multiple_charges()
	await _check_satchel_no_charges()


# --- Данные ---------------------------------------------------------------


func _check_data() -> void:
	var armor: ArmorProfile = load(ARMOR_PATH) as ArmorProfile
	var satchel: SatchelProfile = load(SATCHEL_PATH) as SatchelProfile
	var tank_profile: UnitProfile = load(TANK_PROFILE_PATH) as UnitProfile
	var gun_profile: UnitProfile = load(FIELD_GUN_PROFILE_PATH) as UnitProfile
	var storm_profile: UnitProfile = load(STORMTROOPER_PROFILE_PATH) as UnitProfile
	var tank_gun: WeaponProfile = load(TANK_GUN_PATH) as WeaponProfile
	var gun_weapon: WeaponProfile = load(FIELD_GUN_WEAPON_PATH) as WeaponProfile
	var rifle_weapon: WeaponProfile = load(RIFLE_WEAPON_PATH) as WeaponProfile
	var mg_weapon: WeaponProfile = load(MG_WEAPON_PATH) as WeaponProfile

	_check(armor != null, "ArmorProfile танка загружается из .tres")
	_check(satchel != null, "SatchelProfile загружается из .tres")
	_check(tank_profile != null and gun_profile != null and storm_profile != null, "Профили M3 загружаются")
	_check(
		tank_gun != null and gun_weapon != null and rifle_weapon != null and mg_weapon != null,
		"Оружие M3 загружается"
	)
	if (
		armor == null or satchel == null or tank_profile == null or gun_profile == null
		or storm_profile == null or tank_gun == null or gun_weapon == null
		or rifle_weapon == null or mg_weapon == null
	):
		return

	_check(tank_profile.armor != null, "У профиля танка есть броня")
	_check(tank_profile.armor == armor, "Броня танка — ArmorProfile из .tres")
	_check(
		armor.front_armor > 0.0 and armor.side_armor > 0.0
		and armor.rear_armor > 0.0 and armor.tracks_armor > 0.0,
		"Запасы брони по зонам заданы положительными числами"
	)
	_check(
		armor.track_hit_chance >= 0.0 and armor.track_hit_chance <= 1.0,
		"Шанс задеть гусеницы в диапазоне 0..1"
	)
	_check(
		tank_gun.penetration > 0.0 and gun_weapon.penetration > 0.0
		and rifle_weapon.penetration > 0.0 and mg_weapon.penetration > 0.0,
		"У оружия задан уровень пробития penetration"
	)
	_check(tank_profile.weapon != null and tank_profile.weapon.id == &"tank_gun", "Профиль танка вооружён танковой пушкой")

	_check(satchel.charges >= 1, "У связки гранат есть счётчик зарядов (не одна связка)")
	_check(satchel.use_range > 0.0, "У связки гранат задана дистанция применения")
	_check(storm_profile.satchel != null, "У штурмовика есть свойство satchel")
	_check(storm_profile.satchel == satchel, "Связка штурмовика — SatchelProfile из .tres")
	_check(storm_profile.weapon != null, "У штурмовика есть оружие")

	_check(gun_profile.weapon != null and gun_profile.weapon.id == &"field_gun", "Профиль пушки вооружён полевым орудием")
	_check(gun_profile.turn_speed_degrees > 0.0, "У пушки задан доворот")
	_check(gun_profile.fire_arc_degrees > 0.0 and gun_profile.fire_arc_degrees < 360.0, "У пушки ограниченный сектор обстрела")
	_check(is_zero_approx(gun_profile.move_speed), "Полевая пушка статична")

	var tank_scene: PackedScene = load(TANK_SCENE_PATH) as PackedScene
	var gun_scene: PackedScene = load(FIELD_GUN_SCENE_PATH) as PackedScene
	var smoke_scene: PackedScene = load(SMOKE_CLOUD_SCENE_PATH) as PackedScene
	_check(tank_scene != null and gun_scene != null and smoke_scene != null, "Сцены-заготовки M3 загружаются")


# --- Характеристики в инспекторе Unit --------------------------------------


## Без @tool редактор не вызывает геттеры прокси-полей и показывает нули.
func _check_inspector_tool_scripts() -> void:
	print("UnitInspectorToolTest")
	for path: String in [
		"res://entities/unit.gd",
		"res://entities/tank.gd",
		"res://entities/field_gun.gd",
	]:
		var script: Script = load(path) as Script
		_check(script != null and script.is_tool(), "%s — @tool для геттеров инспектора" % path)


func _check_unit_stat_proxies() -> void:
	print("UnitStatProxyTest")
	var storm_profile: UnitProfile = load(STORMTROOPER_PROFILE_PATH) as UnitProfile
	if storm_profile == null or storm_profile.weapon == null or storm_profile.satchel == null:
		_check(false, "Профиль штурмовика доступен для проверки прокси-полей")
		return

	# Инспектор читает поля до входа сцены в дерево, когда _ready ещё не выполнялся.
	var preview: Unit = (
		(load("res://scenes/entities/Unit.tscn") as PackedScene).instantiate() as Unit
	)
	preview.profile = storm_profile
	_check(
		is_equal_approx(preview.sight_range, storm_profile.sight_range)
		and is_equal_approx(preview.weapon_range, storm_profile.weapon.fire_range),
		"До _ready прокси-поля видят дальность из профиля, как в инспекторе"
	)
	_check(
		preview.satchel_charges == storm_profile.satchel.charges,
		"До _ready Satchel Charges виден из профиля"
	)
	preview.free()

	var unit: Unit = _spawn_unit(storm_profile, Unit.Team.PLAYER, Vector3(80, 0, 0))
	var other: Unit = _spawn_unit(storm_profile, Unit.Team.PLAYER, Vector3(100, 0, 0))
	unit.set_physics_process(false)
	other.set_physics_process(false)
	await get_tree().physics_frame

	_check(_has_editor_property(unit, "sight_range"), "В инспекторе Unit есть Sight Range")
	_check(_has_editor_property(unit, "weapon_range"), "В инспекторе Unit есть Weapon Range")
	_check(_has_editor_property(unit, "weapon_damage"), "В инспекторе Unit есть Weapon Damage")
	_check(_has_editor_property(unit, "weapon_penetration"), "В инспекторе Unit есть Weapon Penetration")
	_check(_has_editor_property(unit, "weapon_hit_chance"), "В инспекторе Unit есть Weapon Hit Chance")
	_check(_has_editor_property(unit, "satchel_charges"), "В инспекторе Unit есть Satchel Charges")
	_check(_has_editor_property(unit, "satchel_range"), "В инспекторе Unit есть Satchel Range")
	_check(_has_editor_property(unit, "max_health"), "В инспекторе Unit есть Max Health")
	_check(_has_editor_property(unit, "move_speed"), "В инспекторе Unit есть Move Speed")
	_check(_has_editor_property(unit, "front_armor"), "В инспекторе Unit есть Front Armor")

	_check(is_equal_approx(unit.sight_range, storm_profile.sight_range), "Sight Range берётся из профиля")
	_check(
		is_equal_approx(unit.weapon_range, storm_profile.weapon.fire_range),
		"Weapon Range берётся из WeaponProfile"
	)
	_check(
		is_equal_approx(unit.weapon_penetration, storm_profile.weapon.penetration),
		"Weapon Penetration берётся из WeaponProfile"
	)
	_check(unit.satchel_charges == storm_profile.satchel.charges, "Satchel Charges берутся из SatchelProfile")
	_check(is_equal_approx(unit.move_speed, storm_profile.move_speed), "Move Speed берётся из UnitProfile")

	var original_sight: float = storm_profile.sight_range
	unit.sight_range = original_sight + 3.0
	_check(is_equal_approx(unit.sight_range, original_sight + 3.0), "Правка Sight Range в Unit применяется")
	_check(is_equal_approx(storm_profile.sight_range, original_sight), "Общий профиль .tres не изменён")
	_check(is_equal_approx(other.sight_range, original_sight), "Другой юнит с тем же профилем не изменён")
	_check(unit.profile != storm_profile, "У изменённого юнита своя копия профиля")

	var original_penetration: float = storm_profile.weapon.penetration
	unit.weapon_penetration = original_penetration + 42.0
	_check(
		is_equal_approx(unit.weapon_penetration, original_penetration + 42.0),
		"Правка Weapon Penetration применяется"
	)
	_check(
		is_equal_approx(storm_profile.weapon.penetration, original_penetration),
		"Общий WeaponProfile не изменён"
	)
	_check(
		is_equal_approx(unit.get_penetration(), original_penetration + 42.0),
		"Боевой расчёт использует новое пробитие юнита"
	)

	var original_charges: int = storm_profile.satchel.charges
	unit.satchel_charges = original_charges + 1
	_check(unit.satchel_charges == original_charges + 1, "Правка Satchel Charges применяется")
	_check(storm_profile.satchel.charges == original_charges, "Общий SatchelProfile не изменён")

	var original_speed: float = unit.profile.move_speed
	unit.move_speed = original_speed + 1.0
	_check(
		is_equal_approx(unit.move_speed, original_speed + 1.0),
		"Правка Move Speed применяется (раньше значение из _ready её перезаписывало)"
	)
	_check(
		is_equal_approx(unit.get_current_move_speed(), original_speed + 1.0),
		"Move Speed влияет на расчёт скорости движения"
	)

	var tank_profile: UnitProfile = load(TANK_PROFILE_PATH) as UnitProfile
	var tank_armor: ArmorProfile = tank_profile.armor
	var tank: Tank = _spawn_tank(tank_profile, Unit.Team.PLAYER, Vector3(120, 0, 0))
	tank.set_physics_process(false)
	await get_tree().physics_frame
	_check(
		is_equal_approx(tank.front_armor, tank_armor.front_armor),
		"Front Armor танка берётся из ArmorProfile"
	)
	var original_front: float = tank_armor.front_armor
	tank.front_armor = original_front + 10.0
	_check(is_equal_approx(tank.front_armor, original_front + 10.0), "Правка Front Armor применяется")
	_check(is_equal_approx(tank_armor.front_armor, original_front), "Общий ArmorProfile не изменён")

	var charges_before: int = storm_profile.satchel.charges
	var fresh: Unit = Unit.new()
	fresh.profile = storm_profile
	fresh.team = Unit.Team.PLAYER
	fresh.position = Vector3(140, 0, 0)
	fresh.satchel_charges = charges_before + 1
	add_child(fresh)
	_units.append(fresh)
	fresh.set_physics_process(false)
	await get_tree().physics_frame
	_check(
		fresh.satchel_charges_left == charges_before + 1,
		"Изменённые до старта заряды попадают в satchel_charges_left"
	)
	await _cleanup_all()


# --- ArmorFacingTest ------------------------------------------------------


func _check_armor_math() -> void:
	print("ArmorFacingTest")
	var armor: ArmorProfile = load(ARMOR_PATH) as ArmorProfile
	if armor == null:
		_check(false, "ArmorProfile доступен для ArmorFacingTest")
		return

	var forward: Vector3 = Vector3(0.0, 0.0, -1.0)
	_check(is_equal_approx(ArmorFacing.angle_from_front(forward, Vector3(0, 0, -1)), 0.0), "Спереди угол 0°")
	_check(is_equal_approx(ArmorFacing.angle_from_front(forward, Vector3(1, 0, 0)), 90.0), "Сбоку угол 90°")
	_check(is_equal_approx(ArmorFacing.angle_from_front(forward, Vector3(0, 0, 1)), 180.0), "Сзади угол 180°")
	_check(is_equal_approx(ArmorFacing.angle_from_front(forward, Vector3(0, 9, -1)), 0.0), "Высота не влияет на угол")

	_check(ArmorFacing.band_for_angle(0.0) == ArmorFacing.Zone.FRONT, "0° — лоб")
	_check(ArmorFacing.band_for_angle(60.0) == ArmorFacing.Zone.FRONT, "60° ещё лоб")
	_check(ArmorFacing.band_for_angle(61.0) == ArmorFacing.Zone.SIDE, "61° — уже борт")
	_check(ArmorFacing.band_for_angle(90.0) == ArmorFacing.Zone.SIDE, "90° — борт")
	_check(ArmorFacing.band_for_angle(119.0) == ArmorFacing.Zone.SIDE, "119° ещё борт")
	_check(ArmorFacing.band_for_angle(120.0) == ArmorFacing.Zone.REAR, "120° — уже корма")
	_check(ArmorFacing.band_for_angle(180.0) == ArmorFacing.Zone.REAR, "180° — корма")

	_check(
		ArmorFacing.resolve_zone(forward, Vector3(0, 0, -1), armor, 0.0) == ArmorFacing.Zone.FRONT,
		"Бросок 0 не превращает лоб в гусеницы"
	)
	_check(
		ArmorFacing.resolve_zone(forward, Vector3(1, 0, 0), armor, 1.0) == ArmorFacing.Zone.SIDE,
		"Борт без задевания гусениц — зона SIDE"
	)
	_check(
		ArmorFacing.resolve_zone(forward, Vector3(1, 0, 0), armor, 0.0) == ArmorFacing.Zone.TRACKS,
		"Борт с броском ниже шанса — гусеницы"
	)
	_check(
		ArmorFacing.resolve_zone(forward, Vector3(0, 0, 1), armor, 1.0) == ArmorFacing.Zone.REAR,
		"Зад без гусениц — зона REAR"
	)
	_check(
		ArmorFacing.resolve_zone(forward, Vector3(0, 0, 1), armor, 0.0) == ArmorFacing.Zone.TRACKS,
		"Корма с броском ниже шанса — гусеницы"
	)

	_check(is_equal_approx(ArmorFacing.armor_value(ArmorFacing.Zone.FRONT, armor), armor.front_armor), "Броня лба — из ArmorProfile")
	_check(is_equal_approx(ArmorFacing.armor_value(ArmorFacing.Zone.SIDE, armor), armor.side_armor), "Броня борта — из ArmorProfile")
	_check(is_equal_approx(ArmorFacing.armor_value(ArmorFacing.Zone.REAR, armor), armor.rear_armor), "Броня кормы — из ArmorProfile")
	_check(is_equal_approx(ArmorFacing.armor_value(ArmorFacing.Zone.TRACKS, armor), armor.tracks_armor), "Броня гусениц — из ArmorProfile")
	_check(ArmorFacing.is_penetrated(ArmorFacing.Zone.FRONT, armor, armor.front_armor), "Пробитие, равное броне, пробивает")
	_check(
		not ArmorFacing.is_penetrated(ArmorFacing.Zone.FRONT, armor, armor.front_armor - 1.0),
		"Пробитие ниже брони лба не пробивает"
	)
	_check(
		ArmorFacing.is_penetrated(ArmorFacing.Zone.SIDE, armor, armor.side_armor),
		"Пробитие уровня борта пробивает борт"
	)
	_check(
		is_equal_approx(ArmorFacing.FRONT_RICOCHET_CHANCE, 0.25),
		"Шанс рикошета при пробитии лба зафиксирован в коде: 25%"
	)
	_check(
		ArmorFacing.is_ricochet(ArmorFacing.Zone.FRONT, armor, armor.front_armor, 0.0),
		"При пробитии лба бросок 0 — рикошет"
	)
	_check(
		ArmorFacing.is_ricochet(ArmorFacing.Zone.FRONT, armor, armor.front_armor, 0.24),
		"При пробитии лба бросок 0.24 — ещё рикошет"
	)
	_check(
		not ArmorFacing.is_ricochet(ArmorFacing.Zone.FRONT, armor, armor.front_armor, 0.25),
		"При пробитии лба бросок 0.25 — рикошета нет (граница 25%)"
	)
	_check(
		not ArmorFacing.is_ricochet(ArmorFacing.Zone.FRONT, armor, armor.front_armor, 1.0),
		"При пробитии лба с броском 1.0 урона проходит"
	)
	_check(
		ArmorFacing.is_ricochet(ArmorFacing.Zone.FRONT, armor, armor.front_armor - 1.0, 1.0),
		"Недостаточное пробитие лба — рикошет без броска"
	)
	_check(
		not ArmorFacing.is_ricochet(ArmorFacing.Zone.SIDE, armor, armor.side_armor, 0.0),
		"В борт дополнительного шанса рикошета нет"
	)
	_check(
		ArmorFacing.is_ricochet(ArmorFacing.Zone.REAR, armor, armor.rear_armor - 1.0, 1.0),
		"Недостаточное пробитие кормы — рикошет"
	)


func _check_armor_unit() -> void:
	# Синтетическая броня: тест логики не зависит от чисел, которые владелец тюнит в .tres.
	var armor: ArmorProfile = _make_test_armor()

	var heavy_weapon: WeaponProfile = _make_weapon(100.0, 10.0, 40.0, 1.0, 0.0, 100.0)
	var heavy_attacker: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, heavy_weapon), Unit.Team.ENEMY, Vector3(0, 0, -5)
	)
	heavy_attacker.set_physics_process(false)
	var tank: Tank = _spawn_tank(_make_armored_profile(armor), Unit.Team.PLAYER, Vector3.ZERO)
	tank.set_physics_process(false)
	await get_tree().physics_frame

	_check(tank.is_armored(), "Танк считается бронированным")
	_check(tank.get_forward_direction().is_equal_approx(Vector3(0, 0, -1)), "Танк без поворота смотрит в -Z")
	_check(is_equal_approx(tank.mobility, 1.0), "Танк начинает боеспособным")

	var before: float = tank.health
	tank.take_damage(100.0, heavy_attacker, 1.0)
	_check(tank.last_hit_zone == ArmorFacing.Zone.FRONT, "Огонь спереди определяется как FRONT")
	_check(is_equal_approx(before - tank.health, 100.0), "Пробитый лоб без рикошета получает полный урон")

	before = tank.health
	tank.take_damage(100.0, heavy_attacker, 0.1)
	_check(tank.last_hit_zone == ArmorFacing.Zone.FRONT, "Рикошет лба остаётся зоной FRONT")
	_check(
		is_equal_approx(tank.health, before) and is_zero_approx(tank.last_damage_taken),
		"При пробитии лба бросок 0.1 (ниже 25%) — рикошет, урона нет"
	)

	heavy_attacker.global_position = Vector3(5, 0, 0)
	before = tank.health
	tank.take_damage(100.0, heavy_attacker, 1.0)
	_check(tank.last_hit_zone == ArmorFacing.Zone.SIDE, "Огонь сбоку определяется как SIDE")
	_check(is_equal_approx(before - tank.health, 100.0), "Пробитый борт получает полный урон")

	heavy_attacker.global_position = Vector3(0, 0, 5)
	before = tank.health
	tank.take_damage(100.0, heavy_attacker, 1.0)
	_check(tank.last_hit_zone == ArmorFacing.Zone.REAR, "Огонь сзади определяется как REAR")
	_check(is_equal_approx(before - tank.health, 100.0), "Пробитая корма получает полный урон")

	var tank_gun_weapon: WeaponProfile = load(TANK_GUN_PATH) as WeaponProfile
	var medium_attacker: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, tank_gun_weapon), Unit.Team.ENEMY, Vector3(0, 0, -5)
	)
	medium_attacker.set_physics_process(false)
	before = tank.health
	tank.take_damage(100.0, medium_attacker, 1.0)
	_check(tank.last_hit_zone == ArmorFacing.Zone.FRONT, "Танковая пушка смотрит в лоб")
	_check(
		is_equal_approx(tank.health, before),
		"Танковая пушка (пробитие 70) не пробивает лоб (броня 80)"
	)

	var rifle_weapon: WeaponProfile = load(RIFLE_WEAPON_PATH) as WeaponProfile
	var rifleman_attacker: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, rifle_weapon), Unit.Team.ENEMY, Vector3(0, 0, 5)
	)
	rifleman_attacker.set_physics_process(false)
	before = tank.health
	tank.take_damage(rifle_weapon.damage, rifleman_attacker, 1.0)
	_check(tank.last_hit_zone == ArmorFacing.Zone.REAR, "Стрелок сзади — зона REAR")
	_check(
		is_equal_approx(tank.health, before),
		"Винтовка не пробивает корму танка: 8 < 20, урона нет"
	)

	var tracked: Tank = _spawn_tank(_make_armored_profile(armor), Unit.Team.ENEMY, Vector3(20, 0, 0))
	tracked.set_physics_process(false)
	var side_attacker: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, tank_gun_weapon), Unit.Team.PLAYER, Vector3(25, 0, 0)
	)
	side_attacker.set_physics_process(false)
	before = tracked.health
	tracked.take_damage(100.0, side_attacker, 0.0)
	_check(tracked.last_hit_zone == ArmorFacing.Zone.TRACKS, "Попадание в борт с броском 0 задевает гусеницы")
	_check(is_zero_approx(tracked.mobility), "Пробитие гусениц обнуляет mobility")
	_check(is_zero_approx(tracked.get_current_move_speed()), "С mobility = 0 танк не двигается")
	_check(is_equal_approx(tracked.health, before), "Попадание в гусеницы не снимает здоровье корпуса")

	var tracked_low: Tank = _spawn_tank(_make_armored_profile(armor), Unit.Team.ENEMY, Vector3(40, 0, 0))
	tracked_low.set_physics_process(false)
	rifleman_attacker.global_position = Vector3(45, 0, 0)
	before = tracked_low.health
	tracked_low.take_damage(rifle_weapon.damage, rifleman_attacker, 0.0)
	_check(tracked_low.last_hit_zone == ArmorFacing.Zone.TRACKS, "Винтовка попала в гусеницы по броску")
	_check(
		is_equal_approx(tracked_low.mobility, 1.0) and is_equal_approx(tracked_low.health, before),
		"Винтовка (8) не пробивает гусеницы (15): mobility не теряется, урона нет"
	)
	await _cleanup_all()


func _check_armor_shot_pipeline() -> void:
	# Синтетическая броня без случайного попадания в гусеницы — выстрел детерминированный.
	var armor: ArmorProfile = _make_test_armor()
	armor.track_hit_chance = 0.0

	var tank: Tank = _spawn_tank(_make_armored_profile(armor), Unit.Team.ENEMY, Vector3.ZERO)
	tank.set_physics_process(false)
	var heavy_weapon: WeaponProfile = _make_weapon(100.0, 0.5, 40.0, 1.0, 0.0, 100.0)
	var heavy_shooter: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, heavy_weapon), Unit.Team.PLAYER, Vector3(5, 0, 0)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var fired: bool = false
	for _i: int in 120:
		await get_tree().physics_frame
		if heavy_shooter.shots_fired > 0:
			fired = true
			break
	_check(fired, "Стрелок открывает огонь по борту танка в зоне видимости")
	# M7: бронепроверка и урон приходят по прилёту трассера (5 м → 0,031 с).
	for _i: int in 8:
		await get_tree().physics_frame
	_check(tank.last_hit_zone == ArmorFacing.Zone.SIDE, "Выстрел сбоку проходит броневую проверку SIDE")
	_check(
		is_equal_approx(tank.health, tank.max_health - 100.0),
		"Пробитие 100 снимает полный урон 100 по борту"
	)
	_check(heavy_shooter.last_shot_hit, "Попадание в борт засчитано")
	await _cleanup_all()

	var low_armor: ArmorProfile = _make_test_armor()
	low_armor.track_hit_chance = 0.0
	var low_tank: Tank = _spawn_tank(_make_armored_profile(low_armor), Unit.Team.ENEMY, Vector3.ZERO)
	low_tank.set_physics_process(false)
	var low_weapon: WeaponProfile = _make_weapon(100.0, 0.5, 40.0, 1.0, 0.0, 8.0)
	var low_shooter: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, low_weapon), Unit.Team.PLAYER, Vector3(5, 0, 0)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var low_fired: bool = false
	for _i: int in 120:
		await get_tree().physics_frame
		if low_shooter.shots_fired > 0:
			low_fired = true
			break
	_check(low_fired, "Слабое оружие всё же стреляет по бронированной цели")
	for _i: int in 8:
		await get_tree().physics_frame
	_check(low_tank.last_hit_zone == ArmorFacing.Zone.SIDE, "Слабый выстрел сбоку определён как SIDE")
	_check(
		is_equal_approx(low_tank.health, low_tank.max_health)
		and is_zero_approx(low_tank.last_damage_taken),
		"Пробитие 8 ниже брони борта 35 — урона нет"
	)
	await _cleanup_all()


# --- Сцены-заготовки и полевая пушка ---------------------------------------


func _check_entity_scenes() -> void:
	var tank_scene: PackedScene = load(TANK_SCENE_PATH) as PackedScene
	var gun_scene: PackedScene = load(FIELD_GUN_SCENE_PATH) as PackedScene
	var smoke_scene: PackedScene = load(SMOKE_CLOUD_SCENE_PATH) as PackedScene
	if tank_scene == null or gun_scene == null or smoke_scene == null:
		_check(false, "Сцены-заготовки загружаются для проверки")
		return

	var tank: Tank = tank_scene.instantiate() as Tank
	_check(tank != null, "Tank.tscn создаёт Tank")
	if tank != null:
		_check(
			tank.get_node_or_null(^"Body") is MeshInstance3D,
			"Танк виден в редакторе: корпус уже лежит в сцене"
		)
		_check(
			tank.get_node_or_null(^"Turret") is MeshInstance3D
			and tank.get_node_or_null(^"TrackLeft") != null
			and tank.get_node_or_null(^"TrackRight") != null,
			"Танк виден в редакторе: башня и гусеницы уже в сцене"
		)
		add_child(tank)
		_units.append(tank)
		tank.set_physics_process(false)
		_check(tank.profile != null and tank.is_armored(), "У Tank.tscn назначен бронированный профиль")
		_check(tank.get_node_or_null(^"Body") is MeshInstance3D, "У танка есть корпус")
		_check(tank.get_node_or_null(^"Turret") is MeshInstance3D, "У танка есть башня")
		_check(tank.get_node_or_null(^"CollisionShape3D") is CollisionShape3D, "У танка есть коллизия")
		var ring: MeshInstance3D = tank.get_node_or_null(^"SelectionRing") as MeshInstance3D
		_check(ring != null and (ring.mesh as TorusMesh) != null, "У танка есть кольцо выделения")
		_check(tank.get_node_or_null(^"SightRangeRing") != null, "У танка есть круг видимости")
		_check(tank.get_node_or_null(^"FireArc") == null, "У танка нет сектора пушки — обзор круговой")

	var gun: FieldGun = gun_scene.instantiate() as FieldGun
	_check(gun != null, "FieldGun.tscn создаёт FieldGun")
	if gun != null:
		_check(
			gun.get_node_or_null(^"Body") is MeshInstance3D
			and gun.get_node_or_null(^"Barrel") is MeshInstance3D,
			"Пушка видна в редакторе: корпус и ствол уже в сцене"
		)
		gun.position = Vector3(30, 0, 0)
		add_child(gun)
		_units.append(gun)
		gun.set_physics_process(false)
		_check(gun.profile != null and gun.profile.id == &"field_gun", "У FieldGun.tscn профиль полевой пушки")
		_check(gun.get_node_or_null(^"Body") is MeshInstance3D, "У пушки есть корпус")
		_check(gun.get_node_or_null(^"Barrel") is MeshInstance3D, "У пушки есть ствол")
		var arc_node: MeshInstance3D = gun.get_node_or_null(^"FireArc") as MeshInstance3D
		_check(arc_node != null and arc_node.visible, "У пушки виден сектор обстрела")
		var arc_mesh: ImmediateMesh = null
		if arc_node != null:
			arc_mesh = arc_node.mesh as ImmediateMesh
		_check(arc_mesh != null and arc_mesh.get_surface_count() > 0, "Сектор обстрела нарисован")
		_check(is_zero_approx(gun.get_current_move_speed()), "Пушка на арене не ходит")

	var smoke: SmokeCloud = smoke_scene.instantiate() as SmokeCloud
	_check(smoke != null, "SmokeCloud.tscn создаёт SmokeCloud")
	if smoke != null:
		_check(
			smoke.get_node_or_null(^"SmokeMesh") is MeshInstance3D
			and smoke.get_node_or_null(^"CollisionShape3D") is CollisionShape3D,
			"Дым виден в редакторе: меш и коллизия уже в сцене"
		)
		smoke.queue_free()
	await _cleanup_all()


func _check_field_gun_sector() -> void:
	print("FieldGunSectorTest")
	var gun_scene: PackedScene = load(FIELD_GUN_SCENE_PATH) as PackedScene
	if gun_scene == null:
		_check(false, "FieldGun.tscn доступна для проверки сектора")
		return

	# Синтетический профиль: тайминги теста не зависят от тюнинга полевой пушки.
	var test_profile: UnitProfile = UnitProfile.new()
	test_profile.id = &"test_field_gun"
	test_profile.max_health = 80.0
	test_profile.move_speed = 0.0
	test_profile.sight_range = 30.0
	test_profile.weapon = _make_weapon(10.0, 1.0, 30.0, 1.0, 0.0)
	test_profile.turn_speed_degrees = 90.0
	test_profile.fire_arc_degrees = 90.0
	var gun: FieldGun = gun_scene.instantiate() as FieldGun
	gun.profile = test_profile
	gun.position = Vector3.ZERO
	add_child(gun)
	_units.append(gun)
	var target: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, null), Unit.Team.ENEMY, Vector3(0, 0, 6)
	)
	await get_tree().physics_frame
	await get_tree().physics_frame

	for _i: int in 30:
		await get_tree().physics_frame
	_check(gun.shots_fired == 0, "Пушка не стреляет сразу в цель за кормой")
	_check(absf(gun.rotation.y) > 0.01, "Пушка начала медленно доворачивать ствол")

	var fired: bool = false
	for _i: int in 420:
		await get_tree().physics_frame
		if gun.shots_fired > 0:
			fired = true
			break
	_check(fired, "Довернувшись, пушка открывает огонь")
	_check(
		ArmorFacing.angle_from_front(gun.get_forward_direction(), target.global_position - gun.global_position)
		<= gun.profile.fire_arc_degrees * 0.5 + 0.01,
		"Выстрел происходит внутри сектора обстрела"
	)
	await _cleanup_all()


# --- SmokeBlockTest --------------------------------------------------------


func _check_smoke_los() -> void:
	print("SmokeBlockTest")
	var world: World3D = get_viewport().find_world_3d()
	var smoke_scene: PackedScene = load(SMOKE_CLOUD_SCENE_PATH) as PackedScene
	var smoke: SmokeCloud = null
	if smoke_scene != null:
		smoke = smoke_scene.instantiate() as SmokeCloud
	_check(smoke != null, "SmokeCloud создаётся для SmokeBlockTest")
	if smoke == null or world == null:
		return

	smoke.position = Vector3.ZERO
	smoke.radius = 2.5
	smoke.height = 4.0
	smoke.duration = 0.0
	add_child(smoke)
	_extras.append(smoke)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_check(smoke.collision_layer == (1 << 4), "Дым — на слое smoke_los_blocker (5)")
	_check(smoke.process_mode == Node.PROCESS_MODE_PAUSABLE, "Дым живёт в Pausable")
	_check(
		not LineOfSight.has_line_of_sight(world, Vector3(-5, 1.3, 0), Vector3(5, 1.3, 0)),
		"Дым блокирует линию видимости слева направо"
	)
	_check(
		not LineOfSight.has_line_of_sight(world, Vector3(5, 1.3, 0), Vector3(-5, 1.3, 0)),
		"Дым блокирует линию видимости справа налево"
	)
	_check(
		LineOfSight.has_line_of_sight(world, Vector3(-5, 1.3, 4), Vector3(5, 1.3, 4)),
		"Луч в обход дымового облака проходит"
	)
	await _cleanup_all()


func _check_smoke_combat() -> void:
	var world: World3D = get_viewport().find_world_3d()
	var smoke: SmokeCloud = _spawn_smoke(Vector3.ZERO, 2.5, 4.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var weapon: WeaponProfile = _make_weapon(10.0, 0.2, 30.0, 1.0, 0.0)
	var profile: UnitProfile = _make_profile(100.0, 4.0, weapon)
	var first: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3(-5, 0, 0))
	var second: Unit = _spawn_unit(profile, Unit.Team.ENEMY, Vector3(5, 0, 0))
	await get_tree().physics_frame
	await get_tree().physics_frame

	_check(not first.can_see(second) and not second.can_see(first), "В дыму обе стороны не видят друг друга")
	for _i: int in 30:
		await get_tree().physics_frame
	_check(first.shots_fired == 0 and second.shots_fired == 0, "Сквозь дым не стреляет ни одна сторона")
	_check(
		is_equal_approx(first.health, first.max_health) and is_equal_approx(second.health, second.max_health),
		"Сквозь дым урон не проходит"
	)

	smoke.dissipate()
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(world != null, "Мир доступен после рассеивания дыма")
	_check(first.can_see(second) and second.can_see(first), "После дыма обе стороны снова видят друг друга")

	var both_fired: bool = false
	for _i: int in 90:
		await get_tree().physics_frame
		if first.shots_fired > 0 and second.shots_fired > 0:
			both_fired = true
			break
	_check(both_fired, "После дыма огонь открывает каждая сторона")
	await _cleanup_all()


func _check_smoke_duration() -> void:
	var smoke: SmokeCloud = _spawn_smoke(Vector3(40, 0, 0), 2.0, 3.0, 0.05)
	await get_tree().physics_frame
	_check(smoke.is_in_group(SmokeCloud.GROUP_SMOKE), "Созданный дым зарегистрирован в группе")
	var frames: int = 0
	while is_instance_valid(smoke) and frames < 90:
		await get_tree().physics_frame
		frames += 1
	_check(not is_instance_valid(smoke), "Дым исчезает по истечении duration")
	_check(get_tree().get_nodes_in_group(SmokeCloud.GROUP_SMOKE).is_empty(), "Истёкший дым убран из группы")
	await _cleanup_all()


# --- SatchelDisableTest ----------------------------------------------------


func _check_satchel_explicit() -> void:
	print("SatchelDisableTest")
	# Синтетическая связка: тест логики не зависит от чисел, которые владелец тюнит в .tres.
	var profile: UnitProfile = _make_satchel_profile(2, 2.5)
	var charges: int = 2
	var trooper: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3.ZERO)
	trooper.set_physics_process(false)
	var tank: Tank = _spawn_tank(_make_armored_profile(), Unit.Team.ENEMY, Vector3(2, 0, 0))
	tank.set_physics_process(false)
	await get_tree().physics_frame

	_check(trooper.satchel_charges_left == charges, "Запас связок на старте берётся из UnitProfile")
	_check(trooper.can_use_satchel(tank), "Танк в пределах короткой дистанции доступен для связки")
	_check(not trooper.can_use_satchel(null), "Нет цели — нет применения")

	var used: Array = []
	var record: Callable = func(user: Unit, target: Unit) -> void: used.append([user, target])
	EventBus.satchel_used.connect(record)
	_check(trooper.use_satchel(tank), "Связка применяется по танку")
	_check(
		trooper.satchel_charges_left == charges - 1,
		"Связка расходует ровно один заряд из запаса"
	)
	_check(is_zero_approx(tank.mobility), "Связка обездвиживает танк")
	_check(is_zero_approx(tank.get_current_move_speed()), "Обездвиженный связкой танк не двигается")
	_check(used.size() == 1 and used[0][0] == trooper and used[0][1] == tank, "satchel_used сообщает пользователя и цель")
	_check(
		not trooper.use_satchel(tank) and trooper.satchel_charges_left == charges - 1,
		"Уже обездвиженный танк не тратит второй заряд"
	)
	EventBus.satchel_used.disconnect(record)

	var infantry: Unit = _spawn_unit(
		_make_profile(100.0, 4.0, null), Unit.Team.ENEMY, Vector3(-1, 0, 0)
	)
	_check(not trooper.can_use_satchel(infantry), "Связка не применяется к небронированной пехоте")
	var far_tank: Tank = _spawn_tank(_make_armored_profile(), Unit.Team.ENEMY, Vector3(40, 0, 0))
	far_tank.set_physics_process(false)
	_check(not trooper.can_use_satchel(far_tank), "За пределами use_range связка недоступна")
	await _cleanup_all()


func _check_satchel_auto_range() -> void:
	var profile: UnitProfile = _make_satchel_profile(1, 3.0)
	var trooper: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3.ZERO)
	var tank: Tank = _spawn_tank(_make_armored_profile(), Unit.Team.ENEMY, Vector3(4, 0, 0))
	tank.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame

	for _i: int in 15:
		await get_tree().physics_frame
	_check(
		trooper.satchel_charges_left == 1 and is_equal_approx(tank.mobility, 1.0),
		"Вне use_range автосвязка не расходуется"
	)

	tank.global_position = Vector3(2.5, 0, 0)
	await get_tree().physics_frame
	var auto_used: bool = false
	for _i: int in 30:
		await get_tree().physics_frame
		if is_zero_approx(tank.mobility):
			auto_used = true
			break
	_check(auto_used, "В пределах use_range связка применяется автоматически")
	_check(trooper.satchel_charges_left == 0, "Автоприменение расходует заряд")
	await _cleanup_all()


func _check_satchel_multiple_charges() -> void:
	var profile: UnitProfile = _make_satchel_profile(2, 3.0)
	var trooper: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3.ZERO)
	var tank_a: Tank = _spawn_tank(_make_armored_profile(), Unit.Team.ENEMY, Vector3(2, 0, 0))
	var tank_b: Tank = _spawn_tank(_make_armored_profile(), Unit.Team.ENEMY, Vector3(-2, 0, 0))
	tank_a.set_physics_process(false)
	tank_b.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var both_disabled: bool = false
	for _i: int in 30:
		await get_tree().physics_frame
		if is_zero_approx(tank_a.mobility) and is_zero_approx(tank_b.mobility):
			both_disabled = true
			break
	_check(both_disabled, "Два заряда обездвиживают два разных танка")
	_check(trooper.satchel_charges_left == 0, "После двух применений запас израсходован")
	_check(profile.satchel.charges == 2, "Счётчик зарядов хранится в свойстве satchel профиля")
	await _cleanup_all()


func _check_satchel_no_charges() -> void:
	var profile: UnitProfile = _make_satchel_profile(0, 3.0)
	var trooper: Unit = _spawn_unit(profile, Unit.Team.PLAYER, Vector3.ZERO)
	var tank: Tank = _spawn_tank(_make_armored_profile(), Unit.Team.ENEMY, Vector3(1.5, 0, 0))
	tank.set_physics_process(false)
	await get_tree().physics_frame
	_check(trooper.satchel_charges_left == 0, "Ноль зарядов в профиле — ноль на старте")
	_check(not trooper.can_use_satchel(tank), "Без зарядов связка недоступна")
	for _i: int in 15:
		await get_tree().physics_frame
	_check(is_equal_approx(tank.mobility, 1.0), "Без зарядов танк не обездвиживается")
	await _cleanup_all()


# --- Вспомогательные -------------------------------------------------------


func _make_weapon(
	damage: float,
	shot_interval: float,
	fire_range: float,
	hit_chance: float,
	suppression: float,
	penetration: float = 0.0
) -> WeaponProfile:
	var weapon: WeaponProfile = WeaponProfile.new()
	weapon.id = &"test"
	weapon.damage = damage
	weapon.shot_interval = shot_interval
	weapon.fire_range = fire_range
	weapon.hit_chance = hit_chance
	weapon.suppression = suppression
	weapon.penetration = penetration
	return weapon


func _make_profile(
	max_health: float, speed: float, weapon: WeaponProfile
) -> UnitProfile:
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"test"
	profile.max_health = max_health
	profile.move_speed = speed
	profile.sight_range = 30.0
	profile.weapon = weapon
	profile.suppression_recovery_delay = 10.0
	profile.suppression_recovery_rate = 8.0
	return profile


func _make_satchel_profile(charges: int, use_range: float) -> UnitProfile:
	var satchel: SatchelProfile = SatchelProfile.new()
	satchel.charges = charges
	satchel.use_range = use_range
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"test_satchel"
	profile.max_health = 100.0
	profile.move_speed = 4.0
	profile.sight_range = 18.0
	profile.satchel = satchel
	return profile


func _make_armored_profile(armor: ArmorProfile = null) -> UnitProfile:
	if armor == null:
		armor = load(ARMOR_PATH) as ArmorProfile
	var profile: UnitProfile = UnitProfile.new()
	profile.id = &"test_tank"
	profile.max_health = 400.0
	profile.move_speed = 2.4
	profile.sight_range = 22.0
	profile.armor = armor
	return profile


## Синтетическая броня для проверки логики (числа не зависят от тюнинга .tres).
func _make_test_armor() -> ArmorProfile:
	var armor: ArmorProfile = ArmorProfile.new()
	armor.front_armor = 80.0
	armor.side_armor = 35.0
	armor.rear_armor = 20.0
	armor.tracks_armor = 15.0
	armor.track_hit_chance = 0.35
	return armor


func _spawn_unit(profile: UnitProfile, team: Unit.Team, position: Vector3) -> Unit:
	var unit: Unit = Unit.new()
	unit.profile = profile
	unit.team = team
	unit.position = position
	add_child(unit)
	_units.append(unit)
	return unit


func _spawn_tank(profile: UnitProfile, team: Unit.Team, position: Vector3) -> Tank:
	var tank: Tank = Tank.new()
	tank.profile = profile
	tank.team = team
	tank.position = position
	add_child(tank)
	_units.append(tank)
	return tank


func _spawn_smoke(center: Vector3, radius: float, height: float, duration: float) -> SmokeCloud:
	var smoke: SmokeCloud = SmokeCloud.new()
	smoke.radius = radius
	smoke.height = height
	smoke.duration = duration
	smoke.position = center
	add_child(smoke)
	_extras.append(smoke)
	return smoke


func _cleanup_all() -> void:
	for unit: Unit in _units:
		if is_instance_valid(unit) and not unit.is_queued_for_deletion():
			unit.queue_free()
	_units.clear()
	for node: Node in _extras:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.queue_free()
	_extras.clear()
	await get_tree().process_frame
	await get_tree().process_frame


func _has_editor_property(object: Object, property_name: String) -> bool:
	for entry: Dictionary in object.get_property_list():
		if String(entry["name"]) == property_name and (int(entry["usage"]) & PROPERTY_USAGE_EDITOR) != 0:
			return true
	return false


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M3 tests: %d checks, %d failed" % [_checks, _failures])
