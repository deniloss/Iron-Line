class_name SquadIconAtlas
extends RefCounted
## M7: процедурные иконки отрядов без внешних ассетов и шрифтов.
## Одна текстура 48×60 на отряд: плашка со знаком 40×40, зазор 2 px, полоса 40×6 px
## на тёмном фоне. Сторона: свой — песочная прямоугольная плашка, враг — кирпичная
## со срезанными углами (цвет не единственный признак).
##
## Кеш: базовые плашки — по «тип × сторона», итог с полосой — по «тип × сторона ×
## живые × состав». Полоса пересобирается только когда меняется `alive_count`
## (маркер сам сравнивает счётчик), знак и плашка не перерисовываются вовсе.
## Тип: сначала по `profile.id` (4 пехотных), затем по `profile.kind` (танк/пушка),
## иначе общий знак пехоты.

enum Type { RIFLE, ASSAULT, MG, AT_RIFLE, TANK, GUN, GENERIC }
enum Side { PLAYER, ENEMY }

const WIDTH: int = 48
const HEIGHT: int = 60
const GLYPH_SIZE: int = 40
const GLYPH_X: int = 4
const GLYPH_Y: int = 6
const GAP: int = 2
const BAR_WIDTH: int = 40
const BAR_HEIGHT: int = 6
const BAR_X: int = 4
const BAR_Y: int = 48
## Срез угла вражеской плашки, px.
const CORNER_CUT: int = 8

const PLAYER_PLATE: Color = Color(0.78, 0.72, 0.55, 1.0)
const PLAYER_EDGE: Color = Color(0.33, 0.30, 0.22, 1.0)
const PLAYER_INK: Color = Color(0.12, 0.11, 0.08, 1.0)
const ENEMY_PLATE: Color = Color(0.64, 0.27, 0.21, 1.0)
const ENEMY_EDGE: Color = Color(0.26, 0.09, 0.07, 1.0)
const ENEMY_INK: Color = Color(0.96, 0.92, 0.84, 1.0)
const BAR_BG: Color = Color(0.06, 0.06, 0.07, 1.0)
const BAR_HEALTHY: Color = Color(0.62, 0.80, 0.48, 1.0)
const BAR_WORN: Color = Color(0.93, 0.70, 0.24, 1.0)
const BAR_CRITICAL: Color = Color(0.86, 0.26, 0.19, 1.0)
const CLEAR: Color = Color(0.0, 0.0, 0.0, 0.0)

## Базовые плашки: «тип:сторона» → Image.
var _base_images: Dictionary = {}
var _base_textures: Dictionary = {}
## Итог с полосой: «тип:сторона:живые:состав» → Image и ImageTexture.
var _final_images: Dictionary = {}
var _final_textures: Dictionary = {}
var _base_builds: int = 0
var _image_builds: int = 0
var _texture_builds: int = 0


## Тип знака по данным отряда: id пехотного типа, затем род войск, иначе общий знак.
static func resolve_type(profile: SquadProfile) -> int:
	if profile == null:
		return Type.GENERIC
	match profile.id:
		&"rifle_squad":
			return Type.RIFLE
		&"assault_squad":
			return Type.ASSAULT
		&"mg_squad":
			return Type.MG
		&"at_rifle_squad":
			return Type.AT_RIFLE
	match profile.kind:
		SquadProfile.Kind.VEHICLE:
			return Type.TANK
		SquadProfile.Kind.GUN:
			return Type.GUN
	return Type.GENERIC


## Сторона плашки: свой — песочная прямоугольная, враг — кирпичная со срезами.
static func resolve_side(team: int) -> int:
	return Side.PLAYER if team == Unit.Team.PLAYER else Side.ENEMY


## Длина заливки полосы, px: `alive_count / max(initial_count, 1)` от 40 px.
static func get_bar_fill_width(alive_count: int, initial_count: int) -> int:
	var total: int = maxi(initial_count, 1)
	var fraction: float = clampf(float(alive_count) / float(total), 0.0, 1.0)
	return int(round(float(BAR_WIDTH) * fraction))


## Цвет полосы: ≥50 % — зелёный/костяной, 25–50 % — янтарный, <25 % — красный.
static func get_bar_color(alive_count: int, initial_count: int) -> Color:
	var total: int = maxi(initial_count, 1)
	var fraction: float = clampf(float(alive_count) / float(total), 0.0, 1.0)
	if fraction >= 0.5:
		return BAR_HEALTHY
	if fraction >= 0.25:
		return BAR_WORN
	return BAR_CRITICAL


## Базовая плашка со знаком без полосы (кеш «тип × сторона»).
func get_base_image(type: int, side: int) -> Image:
	var key: String = _key(type, side)
	var cached: Image = _base_images.get(key, null) as Image
	if cached != null:
		return cached
	var image: Image = _build_base_image(type, side)
	_base_images[key] = image
	_base_builds += 1
	return image


## Текстура базовой плашки (кеш «тип × сторона»).
func get_base_texture(type: int, side: int) -> Texture2D:
	var key: String = _key(type, side)
	var cached: Texture2D = _base_textures.get(key, null) as Texture2D
	if cached != null:
		return cached
	var texture: ImageTexture = ImageTexture.create_from_image(get_base_image(type, side))
	_base_textures[key] = texture
	return texture


## Итоговая картинка с полосой (кеш по типу, стороне, живым и составу).
func get_image(type: int, side: int, alive_count: int, initial_count: int) -> Image:
	var key: String = _final_key(type, side, alive_count, initial_count)
	var cached: Image = _final_images.get(key, null) as Image
	if cached != null:
		return cached
	var image: Image = get_base_image(type, side).duplicate() as Image
	_draw_bar(image, alive_count, initial_count)
	_final_images[key] = image
	_image_builds += 1
	return image


## Итоговая текстура маркера (кеш; пересборка — только при смене живых/состава).
func get_texture(type: int, side: int, alive_count: int, initial_count: int) -> Texture2D:
	var key: String = _final_key(type, side, alive_count, initial_count)
	var cached: Texture2D = _final_textures.get(key, null) as Texture2D
	if cached != null:
		return cached
	var texture: ImageTexture = ImageTexture.create_from_image(
		get_image(type, side, alive_count, initial_count)
	)
	_final_textures[key] = texture
	_texture_builds += 1
	return texture


## Картинка по отряду: тип из профиля, сторона из team, полоса из живых.
func get_squad_image(squad: Squad) -> Image:
	if squad == null or not is_instance_valid(squad):
		return null
	return get_image(
		resolve_type(squad.profile),
		resolve_side(squad.team),
		squad.alive_count,
		maxi(squad.initial_count, 1)
	)


## Текстура по отряду: тип из профиля, сторона из team, полоса из живых.
func get_squad_texture(squad: Squad) -> Texture2D:
	if squad == null or not is_instance_valid(squad):
		return null
	return get_texture(
		resolve_type(squad.profile),
		resolve_side(squad.team),
		squad.alive_count,
		maxi(squad.initial_count, 1)
	)


## Сколько раз рисовалась базовая плашка (для тестов кеша).
func get_base_build_count() -> int:
	return _base_builds


## Сколько раз собиралась картинка с полосой.
func get_image_build_count() -> int:
	return _image_builds


## Сколько раз создавалась текстура маркера.
func get_texture_build_count() -> int:
	return _texture_builds


func clear() -> void:
	_base_images.clear()
	_base_textures.clear()
	_final_images.clear()
	_final_textures.clear()
	_base_builds = 0
	_image_builds = 0
	_texture_builds = 0


# --- Внутреннее: композиция ------------------------------------------------


func _key(type: int, side: int) -> String:
	return "%d:%d" % [type, side]


func _final_key(type: int, side: int, alive_count: int, initial_count: int) -> String:
	return "%d:%d:%d:%d" % [type, side, alive_count, initial_count]


func _build_base_image(type: int, side: int) -> Image:
	var image: Image = Image.create_empty(WIDTH, HEIGHT, false, Image.FORMAT_RGBA8)
	image.fill(CLEAR)
	var plate: Color = PLAYER_PLATE if side == Side.PLAYER else ENEMY_PLATE
	var edge: Color = PLAYER_EDGE if side == Side.PLAYER else ENEMY_EDGE
	var ink: Color = PLAYER_INK if side == Side.PLAYER else ENEMY_INK
	_rect(image, 0, 0, WIDTH, HEIGHT, plate)
	_rect_outline(image, 0, 0, WIDTH, HEIGHT, 2, edge)
	_draw_glyph(image, type, ink)
	if side == Side.ENEMY:
		_cut_corners(image, CORNER_CUT)
		_draw_cut_edges(image, CORNER_CUT, edge)
	return image


func _draw_bar(image: Image, alive_count: int, initial_count: int) -> void:
	_rect(image, BAR_X, BAR_Y, BAR_WIDTH, BAR_HEIGHT, BAR_BG)
	var width: int = get_bar_fill_width(alive_count, initial_count)
	if width <= 0:
		return
	_rect(image, BAR_X, BAR_Y, width, BAR_HEIGHT, get_bar_color(alive_count, initial_count))


## Срез углов вражеской плашки: цвет — не единственный признак стороны.
func _cut_corners(image: Image, size: int) -> void:
	var width: float = float(WIDTH)
	var height: float = float(HEIGHT)
	_triangle(image, Vector2(0.0, 0.0), Vector2(float(size), 0.0), Vector2(0.0, float(size)), CLEAR)
	_triangle(
		image, Vector2(width, 0.0), Vector2(width - float(size), 0.0),
		Vector2(width, float(size)), CLEAR
	)
	_triangle(
		image, Vector2(0.0, height), Vector2(float(size), height),
		Vector2(0.0, height - float(size)), CLEAR
	)
	_triangle(
		image, Vector2(width, height), Vector2(width - float(size), height),
		Vector2(width, height - float(size)), CLEAR
	)


func _draw_cut_edges(image: Image, size: int, color: Color) -> void:
	var width: float = float(WIDTH)
	var height: float = float(HEIGHT)
	var cut: float = float(size)
	_line(image, Vector2(0.5, cut), Vector2(cut, 0.5), 1, color)
	_line(image, Vector2(width - cut, 0.5), Vector2(width - 0.5, cut), 1, color)
	_line(image, Vector2(0.5, height - cut), Vector2(cut, height - 0.5), 1, color)
	_line(image, Vector2(width - cut, height - 0.5), Vector2(width - 0.5, height - cut), 1, color)


# --- Внутреннее: знаки (40×40 внутри плашки) --------------------------------


func _draw_glyph(image: Image, type: int, ink: Color) -> void:
	match type:
		Type.ASSAULT:
			_draw_assault(image, ink)
		Type.MG:
			_draw_mg(image, ink)
		Type.AT_RIFLE:
			_draw_at_rifle(image, ink)
		Type.TANK:
			_draw_tank(image, ink)
		Type.GUN:
			_draw_gun(image, ink)
		Type.GENERIC:
			_draw_generic(image, ink)
		_:
			_draw_rifle(image, ink)


## Стрелки — перекрестие.
func _draw_rifle(image: Image, ink: Color) -> void:
	_glyph_rect(image, 5, 18, 30, 4, ink)
	_glyph_rect(image, 18, 5, 4, 30, ink)


## Штурмовики — двойная галочка вверх.
func _draw_assault(image: Image, ink: Color) -> void:
	_glyph_line(image, Vector2(7.0, 21.0), Vector2(20.0, 8.0), 4, ink)
	_glyph_line(image, Vector2(20.0, 8.0), Vector2(33.0, 21.0), 4, ink)
	_glyph_line(image, Vector2(7.0, 33.0), Vector2(20.0, 20.0), 4, ink)
	_glyph_line(image, Vector2(20.0, 20.0), Vector2(33.0, 33.0), 4, ink)


## Пулемёт — три точки над чертой.
func _draw_mg(image: Image, ink: Color) -> void:
	_glyph_rect(image, 9, 8, 6, 6, ink)
	_glyph_rect(image, 17, 8, 6, 6, ink)
	_glyph_rect(image, 25, 8, 6, 6, ink)
	_glyph_rect(image, 6, 24, 28, 5, ink)


## ПТ-ружьё — стрелка сквозь преграду (преграда двумя сегментами, стрелка в зазор).
func _draw_at_rifle(image: Image, ink: Color) -> void:
	_glyph_rect(image, 16, 4, 6, 12, ink)
	_glyph_rect(image, 16, 24, 6, 12, ink)
	_glyph_rect(image, 5, 17, 22, 6, ink)
	_triangle(
		image,
		Vector2(float(GLYPH_X + 27), float(GLYPH_Y + 10)),
		Vector2(float(GLYPH_X + 35), float(GLYPH_Y + 20)),
		Vector2(float(GLYPH_X + 27), float(GLYPH_Y + 30)),
		ink
	)


## Танк — контур гусеницы, башня и ствол.
func _draw_tank(image: Image, ink: Color) -> void:
	_glyph_rect_outline(image, 4, 24, 32, 10, 2, ink)
	_glyph_rect(image, 13, 12, 14, 12, ink)
	_glyph_rect(image, 27, 15, 9, 4, ink)


## Пушка — колесо и ствол.
func _draw_gun(image: Image, ink: Color) -> void:
	_ring(image, Vector2(float(GLYPH_X + 13), float(GLYPH_Y + 27)), 9.0, 3, ink)
	_glyph_rect(image, 11, 25, 5, 5, ink)
	_glyph_line(image, Vector2(17.0, 24.0), Vector2(34.0, 7.0), 4, ink)


## Общий знак пехоты — вертикаль на основании (не совпадает ни с одним из шести).
func _draw_generic(image: Image, ink: Color) -> void:
	_glyph_rect(image, 18, 6, 5, 24, ink)
	_glyph_rect(image, 10, 30, 21, 5, ink)


# --- Внутреннее: пиксельные примитивы --------------------------------------


func _glyph_rect(image: Image, x: int, y: int, width: int, height: int, color: Color) -> void:
	_rect(image, GLYPH_X + x, GLYPH_Y + y, width, height, color)


func _glyph_rect_outline(
	image: Image, x: int, y: int, width: int, height: int, thickness: int, color: Color
) -> void:
	_rect_outline(image, GLYPH_X + x, GLYPH_Y + y, width, height, thickness, color)


func _glyph_line(
	image: Image, from: Vector2, to: Vector2, thickness: int, color: Color
) -> void:
	_line(image, from + Vector2(float(GLYPH_X), float(GLYPH_Y)),
		to + Vector2(float(GLYPH_X), float(GLYPH_Y)), thickness, color)


func _rect(image: Image, x: int, y: int, width: int, height: int, color: Color) -> void:
	var x0: int = maxi(x, 0)
	var y0: int = maxi(y, 0)
	var x1: int = mini(x + width, image.get_width())
	var y1: int = mini(y + height, image.get_height())
	for py: int in range(y0, y1):
		for px: int in range(x0, x1):
			image.set_pixel(px, py, color)


func _rect_outline(
	image: Image, x: int, y: int, width: int, height: int, thickness: int, color: Color
) -> void:
	_rect(image, x, y, width, thickness, color)
	_rect(image, x, y + height - thickness, width, thickness, color)
	_rect(image, x, y, thickness, height, color)
	_rect(image, x + width - thickness, y, thickness, height, color)


func _line(image: Image, from: Vector2, to: Vector2, thickness: int, color: Color) -> void:
	var steps: int = int(maxf(absf(to.x - from.x), absf(to.y - from.y))) + 1
	var half: int = thickness / 2
	for step: int in range(steps + 1):
		var point: Vector2 = from.lerp(to, float(step) / float(steps))
		_rect(
			image,
			int(round(point.x)) - half,
			int(round(point.y)) - half,
			thickness,
			thickness,
			color
		)


func _ring(image: Image, center: Vector2, radius: float, thickness: int, color: Color) -> void:
	var inner: float = radius - float(thickness)
	var min_x: int = int(center.x - radius) - 1
	var max_x: int = int(center.x + radius) + 1
	var min_y: int = int(center.y - radius) - 1
	var max_y: int = int(center.y + radius) + 1
	for py: int in range(min_y, max_y + 1):
		if py < 0 or py >= image.get_height():
			continue
		for px: int in range(min_x, max_x + 1):
			if px < 0 or px >= image.get_width():
				continue
			var distance: float = Vector2(float(px) + 0.5, float(py) + 0.5).distance_to(center)
			if distance <= radius and distance >= inner:
				image.set_pixel(px, py, color)


func _triangle(
	image: Image, a: Vector2, b: Vector2, c: Vector2, color: Color
) -> void:
	var min_x: int = maxi(int(floor(minf(a.x, minf(b.x, c.x)))), 0)
	var max_x: int = mini(int(ceil(maxf(a.x, maxf(b.x, c.x)))), image.get_width() - 1)
	var min_y: int = maxi(int(floor(minf(a.y, minf(b.y, c.y)))), 0)
	var max_y: int = mini(int(ceil(maxf(a.y, maxf(b.y, c.y)))), image.get_height() - 1)
	for py: int in range(min_y, max_y + 1):
		for px: int in range(min_x, max_x + 1):
			if _point_in_triangle(Vector2(float(px) + 0.5, float(py) + 0.5), a, b, c):
				image.set_pixel(px, py, color)


func _point_in_triangle(point: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1: float = _cross(point - a, b - a)
	var d2: float = _cross(point - b, c - b)
	var d3: float = _cross(point - c, a - c)
	var has_negative: bool = d1 < 0.0 or d2 < 0.0 or d3 < 0.0
	var has_positive: bool = d1 > 0.0 or d2 > 0.0 or d3 > 0.0
	return not (has_negative and has_positive)


func _cross(first: Vector2, second: Vector2) -> float:
	return first.x * second.y - first.y * second.x
