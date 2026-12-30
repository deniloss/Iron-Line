extends Node
## Headless-проверки M7 (кусок «иконки отрядов + архитектура тумана»):
## IconTest (процедурные знаки, стороны, кеш), SquadMarkerTest (2 узла/1 спрайт,
## billboard/no_depth_test/fixed_size, позиция над якорем, полоса 100/50/0,
## гибель, match_ended, порог зума 8/9), SquadVisibilityTest (подменный провайдер),
## HealthBarTest (индивидуальная шкала у бойца отряда скрыта).
## Запуск: godot --headless --path . res://tests/m7_icons_test_runner.tscn

const RIFLE_PROFILE_PATH: String = "res://data/squads/rifle_squad.tres"
const ASSAULT_PROFILE_PATH: String = "res://data/squads/assault_squad.tres"
const MG_PROFILE_PATH: String = "res://data/squads/mg_squad.tres"
const AT_RIFLE_PROFILE_PATH: String = "res://data/squads/at_rifle_squad.tres"
const TANK_PROFILE_PATH: String = "res://data/squads/light_tank_squad.tres"
const GUN_PROFILE_PATH: String = "res://data/squads/field_gun_squad.tres"

var _checks: int = 0
var _failures: int = 0
var _roots: Array[Node] = []


## Подменный провайдер тумана: скрывает только перечисленные отряды.
class StubVisibility extends SquadVisibility:
	var hidden: Array[Squad] = []

	func is_visible(squad: Squad) -> bool:
		return not hidden.has(squad)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	_check_icons()
	await _check_markers()
	await _check_visibility()
	await _check_health_bars()
	await _cleanup_all()
	await get_tree().process_frame
	_print_summary()
	get_tree().paused = false
	get_tree().quit(1 if _failures > 0 else 0)


# --- IconTest ---------------------------------------------------------------


func _check_icons() -> void:
	print("IconTest")
	var atlas: SquadIconAtlas = SquadIconAtlas.new()
	var types: Array[int] = [
		SquadIconAtlas.Type.RIFLE,
		SquadIconAtlas.Type.ASSAULT,
		SquadIconAtlas.Type.MG,
		SquadIconAtlas.Type.AT_RIFLE,
		SquadIconAtlas.Type.TANK,
		SquadIconAtlas.Type.GUN,
	]
	var images: Array[Image] = []
	for type: int in types:
		var image: Image = atlas.get_image(type, SquadIconAtlas.Side.PLAYER, 4, 4)
		images.append(image)
		_check(image != null, "Знак типа %d собирается" % type)
		if image == null:
			continue
		_check(
			image.get_width() == 48 and image.get_height() == 60,
			"Плашка типа %d — 48×60" % type
		)
		_check(_opaque_pixels(image) > 1000, "Знак типа %d непустой" % type)
	var distinct: bool = true
	for first: int in images.size():
		for second: int in range(first + 1, images.size()):
			if images[first].get_data() == images[second].get_data():
				distinct = false
	_check(distinct, "6 знаков дают разные текстуры")

	var generic: Image = atlas.get_image(SquadIconAtlas.Type.GENERIC, SquadIconAtlas.Side.PLAYER, 4, 4)
	var generic_distinct: bool = true
	for image: Image in images:
		if image.get_data() == generic.get_data():
			generic_distinct = false
	_check(generic_distinct, "Общий знак не совпадает ни с одним из шести")

	var player_base: Image = atlas.get_base_image(
		SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER
	)
	var enemy_base: Image = atlas.get_base_image(
		SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.ENEMY
	)
	_check(player_base.get_data() != enemy_base.get_data(), "Стороны различаются плашкой")
	_check(player_base.get_pixel(0, 0).a > 0.5, "Своя плашка прямоугольная (угол закрашен)")
	_check(enemy_base.get_pixel(0, 0).a <= 0.5, "Вражеская плашка со срезанным углом")
	_check(
		enemy_base.get_pixel(SquadIconAtlas.WIDTH - 1, SquadIconAtlas.HEIGHT - 1).a <= 0.5,
		"У вражеской плашки срезаны все углы"
	)

	# Кеш: повторный запрос — тот же объект и ни одной новой сборки.
	atlas.clear()
	var first_texture: Texture2D = atlas.get_texture(
		SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER, 4, 4
	)
	var second_texture: Texture2D = atlas.get_texture(
		SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER, 4, 4
	)
	_check(first_texture == second_texture, "Кеш итоговой текстуры — один и тот же объект")
	_check(atlas.get_base_build_count() == 1, "Базовая плашка собрана один раз")
	_check(atlas.get_image_build_count() == 1, "Картинка с полосой собрана один раз")
	_check(atlas.get_texture_build_count() == 1, "Текстура собрана один раз")
	atlas.get_texture(SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER, 2, 4)
	_check(
		atlas.get_texture_build_count() == 2,
		"Смена числа живых пересобирает итог (вторая сборка)"
	)
	_check(
		atlas.get_base_build_count() == 1,
		"Смена числа живых не перерисовывает базовую плашку"
	)

	# Тип по profile.id, затем по profile.kind, иначе общий знак.
	var rifle: SquadProfile = load(RIFLE_PROFILE_PATH) as SquadProfile
	var assault: SquadProfile = load(ASSAULT_PROFILE_PATH) as SquadProfile
	var mg: SquadProfile = load(MG_PROFILE_PATH) as SquadProfile
	var at_rifle: SquadProfile = load(AT_RIFLE_PROFILE_PATH) as SquadProfile
	var tank: SquadProfile = load(TANK_PROFILE_PATH) as SquadProfile
	var gun: SquadProfile = load(GUN_PROFILE_PATH) as SquadProfile
	_check(SquadIconAtlas.resolve_type(rifle) == SquadIconAtlas.Type.RIFLE, "rifle_squad — перекрестие")
	_check(SquadIconAtlas.resolve_type(assault) == SquadIconAtlas.Type.ASSAULT, "assault_squad — галочки")
	_check(SquadIconAtlas.resolve_type(mg) == SquadIconAtlas.Type.MG, "mg_squad — три точки")
	_check(
		SquadIconAtlas.resolve_type(at_rifle) == SquadIconAtlas.Type.AT_RIFLE,
		"at_rifle_squad — стрелка сквозь преграду"
	)
	_check(SquadIconAtlas.resolve_type(tank) == SquadIconAtlas.Type.TANK, "kind VEHICLE — танк")
	_check(SquadIconAtlas.resolve_type(gun) == SquadIconAtlas.Type.GUN, "kind GUN — пушка")
	var unknown: SquadProfile = SquadProfile.new()
	unknown.id = &"mystery_squad"
	_check(
		SquadIconAtlas.resolve_type(unknown) == SquadIconAtlas.Type.GENERIC,
		"Неизвестный id и INFANTRY — общий знак"
	)
	unknown.kind = SquadProfile.Kind.VEHICLE
	_check(
		SquadIconAtlas.resolve_type(unknown) == SquadIconAtlas.Type.TANK,
		"Неизвестный id, но kind VEHICLE — танк"
	)
	_check(
		SquadIconAtlas.resolve_type(null) == SquadIconAtlas.Type.GENERIC,
		"Без профиля — общий знак"
	)
	_check(
		SquadIconAtlas.resolve_side(Unit.Team.PLAYER) == SquadIconAtlas.Side.PLAYER
		and SquadIconAtlas.resolve_side(Unit.Team.ENEMY) == SquadIconAtlas.Side.ENEMY,
		"Сторона плашки по team"
	)

	# Полоса: длина и цвет по доле живых.
	_check(SquadIconAtlas.get_bar_fill_width(4, 4) == 40, "Полоса 4/4 — 40 px")
	_check(SquadIconAtlas.get_bar_fill_width(2, 4) == 20, "Полоса 2/4 — 20 px")
	_check(SquadIconAtlas.get_bar_fill_width(0, 4) == 0, "Полоса 0/4 — 0 px")
	_check(
		SquadIconAtlas.get_bar_color(4, 4) == SquadIconAtlas.BAR_HEALTHY,
		"Полоса ≥50 % — костяная/зелёная"
	)
	_check(
		SquadIconAtlas.get_bar_color(2, 4) == SquadIconAtlas.BAR_HEALTHY,
		"Ровно 50 % — ещё костяная"
	)
	_check(
		SquadIconAtlas.get_bar_color(1, 4) == SquadIconAtlas.BAR_WORN,
		"Полоса 25–50 % — янтарная"
	)
	_check(
		SquadIconAtlas.get_bar_color(0, 4) == SquadIconAtlas.BAR_CRITICAL,
		"Полоса <25 % — красная"
	)
	var bar_atlas: SquadIconAtlas = SquadIconAtlas.new()
	_check(
		_bar_pixels(bar_atlas.get_image(SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER, 4, 4))
		== 40 * SquadIconAtlas.BAR_HEIGHT,
		"Заливка 100 % — вся полоса 40×6"
	)
	_check(
		_bar_pixels(bar_atlas.get_image(SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER, 2, 4))
		== 20 * SquadIconAtlas.BAR_HEIGHT,
		"Заливка 50 % — половина полосы"
	)
	_check(
		_bar_pixels(bar_atlas.get_image(SquadIconAtlas.Type.RIFLE, SquadIconAtlas.Side.PLAYER, 0, 4))
		== 0,
		"Заливка 0 % — полоса пустая"
	)


# --- SquadMarkerTest --------------------------------------------------------


func _set_rt_s_camera_distance(camera: RTSCamera, marker: SquadMarker, distance: float) -> void:
	camera.global_position = marker.global_position + Vector3(0.0, 0.0, distance)


func _check_markers() -> void:
	print("SquadMarkerTest")
	var root: Node3D = _make_root("MarkerRoot")
	var camera: RTSCamera = RTSCamera.new()
	camera.name = "RTSCamera"
	camera.pan_on_screen_edge = false
	camera.position = Vector3(0.0, 0.0, 14.0)
	root.add_child(camera)
	var profile: SquadProfile = load(ASSAULT_PROFILE_PATH) as SquadProfile
	var squad: Squad = _make_squad(root, profile, Unit.Team.PLAYER, Vector3.ZERO, "MarkerSquad")
	var layer: SquadMarkerLayer = SquadMarkerLayer.new()
	layer.name = "SquadMarkerLayer"
	root.add_child(layer)
	await _wait_frames()

	_check(layer.get_marker_count() == 1, "Слой создаёт один маркер на живой отряд")
	var marker: SquadMarker = layer.get_marker(squad)
	_check(marker != null, "Слой находит свой отряд в группе squads")
	if marker == null:
		await _cleanup(root)
		return

	var sprite: Sprite3D = marker.get_sprite()
	_check(marker.get_child_count() == 1, "У маркера один дочерний узел")
	_check(sprite != null and marker.get_child(0) == sprite, "Маркер = Node3D + один Sprite3D")
	_check(marker.get_child_count() + 1 == 2, "На отряд два узла")
	# Владелец 2026-12-30: при взгляде сверху знак должен доворачиваться к камере.
	_check(sprite.billboard == BaseMaterial3D.BILLBOARD_ENABLED, "Спрайт — полный billboard")
	_check(sprite.no_depth_test, "Спрайт рисуется сквозь модели (no_depth_test)")
	_check(not sprite.shaded, "Спрайт без освещения (shaded = false)")
	_check(sprite.fixed_size, "Спрайт постоянного экранного размера (fixed_size)")
	_check(
		sprite.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST,
		"Фильтр текстуры — NEAREST"
	)
	_check(sprite.render_priority == 100, "render_priority = 100")
	_check(
		sprite.texture != null
		and sprite.texture.get_width() == 48
		and sprite.texture.get_height() == 60,
		"Текстура маркера 48×60"
	)
	_check(marker.process_mode == Node.PROCESS_MODE_ALWAYS, "Маркер работает в Always")

	var expected: Vector3 = squad.anchor + Vector3.UP * SquadMarker.HEIGHT_INFANTRY
	_check(marker.position.is_equal_approx(expected), "Маркер стоит над якорем на 2,8 м")
	_check(marker.is_visible_in_tree(), "При камере примерно в 14 м маркер виден")
	_check(is_equal_approx(marker.get_bar_fraction(), 1.0), "Полоса 4/4 — 100 %")

	# Порог близости камеры с гистерезисом: ≤ 8 м скрыт, ≥ 9 м виден.
	_set_rt_s_camera_distance(camera, marker, 8.0)
	marker.refresh_now()
	_check(marker.is_zoom_hidden() and not marker.visible, "Камера ≤ 8 м — маркер скрыт")
	_set_rt_s_camera_distance(camera, marker, 8.5)
	marker.refresh_now()
	_check(marker.is_zoom_hidden(), "8,5 м после скрытия — гистерезис держит скрытым")
	_set_rt_s_camera_distance(camera, marker, 9.0)
	marker.refresh_now()
	_check(not marker.is_zoom_hidden() and marker.visible, "Камера ≥ 9 м — маркер снова виден")
	_set_rt_s_camera_distance(camera, marker, 8.5)
	marker.refresh_now()
	_check(not marker.is_zoom_hidden(), "8,5 м после возврата — гистерезис держит видимым")
	_set_rt_s_camera_distance(camera, marker, 14.0)
	marker.refresh_now()

	# Полоса по потерям и освобождение по гибели отряда.
	var full_texture: Texture2D = marker.get_texture()
	squad.members[0].take_damage(1000.0)
	squad.members[1].take_damage(1000.0)
	await _wait_frames()
	_check(squad.alive_count == 2, "После потери двух бойцов живых 2")
	_check(is_equal_approx(marker.get_bar_fraction(), 0.5), "Полоса 2/4 — 50 %")
	_check(marker.get_texture() != full_texture, "Текстура пересобрана при смене числа живых")
	_check(
		marker.get_texture() != null and marker.get_texture().get_width() == 48,
		"После пересборки текстура на месте"
	)
	squad.members[2].take_damage(1000.0)
	squad.members[3].take_damage(1000.0)
	await _wait_frames()
	_check(not is_instance_valid(marker), "Гибель отряда освобождает маркер")
	_check(layer.get_marker_count() == 0, "Слой забыл погибший отряд")

	# Маркер без отряда не падает и остаётся скрытым (защита от гонки при рестарте).
	var orphan: SquadMarker = SquadMarker.new()
	orphan.name = "OrphanMarker"
	root.add_child(orphan)
	await _wait_frames(1)
	orphan.refresh_now()
	_check(orphan.get_sprite() != null and not orphan.visible, "Маркер без отряда скрыт и не падает")
	orphan.queue_free()
	await _cleanup(root)

	# Танк: знак на 3,8 м над якорем.
	var tank_root: Node3D = _make_root("TankMarkerRoot")
	var tank_profile: SquadProfile = load(TANK_PROFILE_PATH) as SquadProfile
	var tank_squad: Squad = _make_squad(
		tank_root, tank_profile, Unit.Team.PLAYER, Vector3(0.0, 0.0, 10.0), "TankSquad"
	)
	var tank_layer: SquadMarkerLayer = SquadMarkerLayer.new()
	tank_root.add_child(tank_layer)
	await _wait_frames()
	var tank_marker: SquadMarker = tank_layer.get_marker(tank_squad)
	_check(tank_marker != null, "Танковый отряд получает маркер")
	if tank_marker != null:
		var expected_tank: Vector3 = tank_squad.anchor + Vector3.UP * SquadMarker.HEIGHT_VEHICLE
		_check(
			tank_marker.position.is_equal_approx(expected_tank),
			"Танк — знак на 3,8 м над якорем"
		)
		_check(
			SquadIconAtlas.resolve_type(tank_squad.profile) == SquadIconAtlas.Type.TANK,
			"У танкового маркера знак танка"
		)
	await _cleanup(tank_root)

	# match_ended скрывает слой и маркер целиком.
	var end_root: Node3D = _make_root("MatchEndRoot")
	var end_squad: Squad = _make_squad(
		end_root, profile, Unit.Team.ENEMY, Vector3(0.0, 0.0, -10.0), "EndSquad"
	)
	var end_layer: SquadMarkerLayer = SquadMarkerLayer.new()
	end_root.add_child(end_layer)
	await _wait_frames()
	var end_marker: SquadMarker = end_layer.get_marker(end_squad)
	_check(end_layer.visible and end_marker != null and end_marker.visible, "До конца матча слой виден")
	EventBus.match_ended.emit(true)
	await _wait_frames()
	_check(not end_layer.visible, "match_ended скрывает слой маркеров")
	_check(end_marker != null and not end_marker.visible, "match_ended скрывает маркер")
	await _cleanup(end_root)


# --- SquadVisibilityTest ----------------------------------------------------


func _check_visibility() -> void:
	print("SquadVisibilityTest")
	var root: Node3D = _make_root("VisibilityRoot")
	var profile: SquadProfile = load(ASSAULT_PROFILE_PATH) as SquadProfile
	var own: Squad = _make_squad(root, profile, Unit.Team.PLAYER, Vector3.ZERO, "OwnSquad")
	var enemy: Squad = _make_squad(
		root, profile, Unit.Team.ENEMY, Vector3(0.0, 0.0, 20.0), "EnemySquad"
	)
	var layer: SquadMarkerLayer = SquadMarkerLayer.new()
	root.add_child(layer)
	await _wait_frames()
	var own_marker: SquadMarker = layer.get_marker(own)
	var enemy_marker: SquadMarker = layer.get_marker(enemy)
	_check(own_marker != null and enemy_marker != null, "Маркеры есть у своих и врагов")
	_check(
		own.is_visible_to_player() and enemy.is_visible_to_player(),
		"Провайдер по умолчанию — все отряды видимы"
	)

	var stub: StubVisibility = StubVisibility.new()
	stub.hidden.append(enemy)
	var signals: Array[bool] = []
	enemy.visibility_changed.connect(func(value: bool) -> void: signals.append(value))
	own.visibility_changed.connect(func(value: bool) -> void: signals.append(value))
	enemy.set_visibility_provider(stub)
	own.set_visibility_provider(stub)
	await _wait_frames()
	_check(not enemy.is_visible_to_player(), "Подменный провайдер скрывает врага")
	_check(own.is_visible_to_player(), "Свой отряд видим всегда")
	_check(signals.size() == 1, "Сигнал ушёл один раз и только врагу")
	_check(enemy_marker != null and enemy_marker.is_hidden_by_visibility(), "Маркер врага скрыт по видимости")
	_check(enemy_marker != null and not enemy_marker.visible, "Скрытый маркер врага невидим")
	_check(own_marker != null and own_marker.visible, "Маркер своего отряда остался виден")
	enemy.refresh_visibility()
	_check(signals.size() == 1, "Повторный refresh без смены сигнал не шлёт")

	stub.hidden.clear()
	enemy.refresh_visibility()
	await _wait_frames()
	_check(enemy.is_visible_to_player(), "Возврат true — отряд снова видим")
	_check(signals.size() == 2, "На возврат ушёл второй сигнал")
	_check(enemy_marker != null and enemy_marker.visible, "Маркер снова виден")
	await _cleanup(root)


# --- HealthBarTest ----------------------------------------------------------


func _check_health_bars() -> void:
	print("HealthBarTest")
	var root: Node3D = _make_root("HealthBarRoot")
	var profile: SquadProfile = load(RIFLE_PROFILE_PATH) as SquadProfile
	var squad: Squad = _make_squad(root, profile, Unit.Team.PLAYER, Vector3.ZERO, "BarSquad")
	var lone: Unit = Unit.new()
	lone.name = "LoneUnit"
	lone.team = Unit.Team.PLAYER
	lone.profile = profile.members[0]
	lone.auto_use_satchel = false
	lone.position = Vector3(0.0, 0.0, 20.0)
	root.add_child(lone)
	await _wait_frames()

	var member: Unit = squad.members[0]
	_check(member.squad == squad, "Боец привязан к отряду")
	member.take_damage(10.0)
	await _wait_frames()
	var squad_bar: HealthBar = member.get_node_or_null(^"HealthBar") as HealthBar
	_check(squad_bar != null, "У бойца отряда есть узел HealthBar")
	_check(
		squad_bar != null and not squad_bar.visible,
		"У бойца с squad индивидуальный HealthBar не показывается"
	)

	lone.take_damage(10.0)
	await _wait_frames()
	var lone_bar: HealthBar = lone.get_node_or_null(^"HealthBar") as HealthBar
	_check(lone_bar != null and lone_bar.visible, "У юнита без squad HealthBar появляется после урона")
	_check(lone_bar != null and lone_bar.get_ratio() < 1.0, "Полоска показывает полученный урон")
	await _cleanup(root)


# --- Вспомогательное --------------------------------------------------------


func _make_root(root_name: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = root_name
	add_child(root)
	_roots.append(root)
	return root


func _make_squad(
	root: Node3D,
	profile: SquadProfile,
	team: Unit.Team,
	center: Vector3,
	squad_name: String
) -> Squad:
	var units: Array[Unit] = []
	var count: int = maxi(profile.members.size(), 1)
	for index: int in count:
		var unit: Unit = Unit.new()
		unit.name = "%sUnit%d" % [squad_name, index + 1]
		unit.team = team
		if not profile.members.is_empty():
			unit.profile = profile.members[index % profile.members.size()]
		unit.auto_use_satchel = false
		unit.position = center + Vector3(float(index) * 1.6, 0.0, 0.0)
		root.add_child(unit)
		units.append(unit)
	var squad: Squad = Squad.new()
	squad.name = squad_name
	squad.team = team
	squad.profile = profile
	squad.display_name = squad_name
	squad.members = units
	root.add_child(squad)
	return squad


func _opaque_pixels(image: Image) -> int:
	var count: int = 0
	for y: int in image.get_height():
		for x: int in image.get_width():
			if image.get_pixel(x, y).a > 0.5:
				count += 1
	return count


## Яркие пиксели внутри прямоугольника полосы: тёмный фон не считается.
func _bar_pixels(image: Image) -> int:
	var count: int = 0
	for y: int in range(
		SquadIconAtlas.BAR_Y, SquadIconAtlas.BAR_Y + SquadIconAtlas.BAR_HEIGHT
	):
		for x: int in range(
			SquadIconAtlas.BAR_X, SquadIconAtlas.BAR_X + SquadIconAtlas.BAR_WIDTH
		):
			var color: Color = image.get_pixel(x, y)
			if color.a > 0.5 and color.get_luminance() > 0.2:
				count += 1
	return count


func _wait_frames(count: int = 2) -> void:
	for _index: int in count:
		await get_tree().process_frame


func _cleanup(root: Node) -> void:
	if root != null and is_instance_valid(root) and not root.is_queued_for_deletion():
		root.queue_free()
	await _wait_frames(2)
	await get_tree().physics_frame


func _cleanup_all() -> void:
	for root: Node in _roots:
		if root != null and is_instance_valid(root) and not root.is_queued_for_deletion():
			root.queue_free()
	_roots.clear()
	await _wait_frames(2)
	await get_tree().physics_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("[PASS] %s" % description)
		return
	_failures += 1
	print("[FAIL] %s" % description)


func _print_summary() -> void:
	print("M7 icons tests: %d checks, %d failed" % [_checks, _failures])
