class_name SquadMarker
extends Node3D
## M7: маркер отряда — ровно два узла (Node3D + один Sprite3D) и один draw call.
## Плашка с знаком типа и полосой `alive_count / initial_count` (это не HP), висит над
## якорем отряда. `no_depth_test` рисует значок сквозь модели, поэтому при близком
## зуме маркер скрывается с гистерезисом (≤ 8 м скрыт, ≥ 9 м виден); без камеры
## (headless, тесты) он виден.
##
## Слой — `Always` (следует за камерой/зумом), сам маркер только читает `Squad`:
## ни поиска по группам, ни лучей, ни физики. Гибель отряда — `squad_destroyed`:
## `visible = false` и `queue_free`; конец матча — слой и маркеры скрыты.

## Высота знака над якорем: пехота и пушка.
const HEIGHT_INFANTRY: float = 2.8
## Высота знака над якорем: танк (крупная модель).
const HEIGHT_VEHICLE: float = 3.8
## Размер текстуры в метрах на пиксель. `fixed_size` масштабирует квад на глубину,
## поэтому 48×60 px держатся на экране: 60 px × 0,000933 м × 1,303 (FOV 75°) × 540 =
## ≈ 40 px при 1080p (в 1,5 раза меньше прежнего).
const PIXEL_SIZE: float = 0.000933
## Порог скрытия при близком зуме, м: на `≤ 8` маркер прячется.
const ZOOM_HIDE_AT: float = 8.0
## Порог возврата, м: на `≥ 9` маркер снова виден (гистерезис, чтобы не мигал).
const ZOOM_SHOW_AT: float = 9.0
## Приоритет отрисовки: эффекты (трассеры) — 0, HUD — CanvasLayer 10.
const RENDER_PRIORITY: int = 100

var squad: Squad = null

var _sprite: Sprite3D
var _atlas: SquadIconAtlas
var _camera_rig: CameraRig
var _initial_count: int = 1
var _last_alive: int = -1
var _zoom_hidden: bool = false
var _squad_hidden: bool = false
var _match_ended: bool = false
var _destroyed: bool = false
var _bound: bool = false


## Привязать маркер к отряду. Можно звать до `add_child`: спрайт соберётся в `_ready`.
func setup(p_squad: Squad, p_atlas: SquadIconAtlas = null) -> void:
	squad = p_squad
	_atlas = p_atlas if p_atlas != null else SquadIconAtlas.new()
	if is_inside_tree():
		_bind()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_sprite()
	_bind()


func _process(_delta: float) -> void:
	if _destroyed or not _bound:
		return
	refresh_now()


## Пересчитать всё состояние маркера вручную (тесты и подписки на события).
func refresh_now() -> void:
	if _destroyed or _sprite == null or not _bound:
		return
	_update_icon()
	_update_zoom()
	_apply_visibility()


## Высота знака над якорем по роду войск отряда.
func get_marker_height() -> float:
	if squad != null and is_instance_valid(squad) and squad.profile != null:
		if squad.profile.kind == SquadProfile.Kind.VEHICLE:
			return HEIGHT_VEHICLE
	return HEIGHT_INFANTRY


## Доля живых бойцов на полосе, 0–1 (не здоровье).
func get_bar_fraction() -> float:
	return float(maxi(_last_alive, 0)) / float(maxi(_initial_count, 1))


func get_sprite() -> Sprite3D:
	return _sprite


func get_texture() -> Texture2D:
	return _sprite.texture if _sprite != null else null


## Скрыт ли маркер именно порогом зума (для тестов гистерезиса).
func is_zoom_hidden() -> bool:
	return _zoom_hidden


func is_hidden_by_visibility() -> bool:
	return _squad_hidden


# --- Внутреннее -------------------------------------------------------------


func _build_sprite() -> void:
	if _sprite != null:
		return
	_sprite = Sprite3D.new()
	_sprite.name = "Icon"
	# Полный billboard: при взгляде сверху знак доворачивается к камере, а не встаёт ребром.
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.no_depth_test = true
	_sprite.shaded = false
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.render_priority = RENDER_PRIORITY
	_sprite.fixed_size = true
	_sprite.pixel_size = PIXEL_SIZE
	_sprite.centered = true
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	add_child(_sprite)


func _bind() -> void:
	if _bound or _sprite == null:
		return
	_bound = true
	if squad == null or not is_instance_valid(squad):
		visible = false
		return
	_initial_count = maxi(squad.initial_count, 1)
	_squad_hidden = not squad.is_visible_to_player()
	if not squad.visibility_changed.is_connected(_on_visibility_changed):
		squad.visibility_changed.connect(_on_visibility_changed)
	if not EventBus.squad_destroyed.is_connected(_on_squad_destroyed):
		EventBus.squad_destroyed.connect(_on_squad_destroyed)
	if not EventBus.match_ended.is_connected(_on_match_ended):
		EventBus.match_ended.connect(_on_match_ended)
	_camera_rig = _find_camera_rig()
	_last_alive = -1
	refresh_now()


## Центроид живых и полоса: один проход по составу, без промежуточных массивов.
func _update_icon() -> void:
	if squad == null or not is_instance_valid(squad):
		return
	var sum: Vector3 = Vector3.ZERO
	var alive: int = 0
	for member: Unit in squad.members:
		if member == null or not is_instance_valid(member) or not member.is_alive():
			continue
		sum += member.global_position
		alive += 1
	if alive > 0:
		position = sum / float(alive) + Vector3.UP * get_marker_height()
	if alive == _last_alive:
		return
	_last_alive = alive
	_refresh_texture(alive)


func _refresh_texture(alive: int) -> void:
	if _sprite == null or squad == null or not is_instance_valid(squad):
		return
	var type: int = SquadIconAtlas.resolve_type(squad.profile)
	var side: int = SquadIconAtlas.resolve_side(squad.team)
	_sprite.texture = _atlas.get_texture(type, side, alive, _initial_count)


## Порог зума с гистерезисом. Без камеры (headless) маркер видим.
func _update_zoom() -> void:
	if _camera_rig == null or not is_instance_valid(_camera_rig):
		_zoom_hidden = false
		return
	var distance: float = _camera_rig.zoom_distance
	if _zoom_hidden:
		if distance >= ZOOM_SHOW_AT:
			_zoom_hidden = false
	elif distance <= ZOOM_HIDE_AT:
		_zoom_hidden = true


func _apply_visibility() -> void:
	var has_squad: bool = squad != null and is_instance_valid(squad)
	visible = has_squad and not (_destroyed or _match_ended or _squad_hidden or _zoom_hidden)


## Камера своей арены: ближайший предок с прямым ребёнком `CameraRig`.
func _find_camera_rig() -> CameraRig:
	var node: Node = get_parent()
	while node != null:
		var rig: CameraRig = node.get_node_or_null(^"CameraRig") as CameraRig
		if rig != null:
			return rig
		node = node.get_parent()
	return null


func _on_visibility_changed(is_visible_to_player: bool) -> void:
	_squad_hidden = not is_visible_to_player
	_apply_visibility()


func _on_squad_destroyed(destroyed: Squad) -> void:
	if destroyed != squad:
		return
	_destroyed = true
	visible = false
	set_process(false)
	queue_free()


func _on_match_ended(_victory: bool) -> void:
	_match_ended = true
	_apply_visibility()
