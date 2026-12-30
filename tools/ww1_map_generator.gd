class_name WW1MapGenerator
extends RefCounted
## Инструмент авторинга карты «WW1 Trench» (не игра): строит рельеф Terrain3D
## с окопами и воронками, слитую сетку проволоки и файл сцены `WW1Map.tscn`.
##
## Запуск: `execute_script` с обёрткой, которая создаёт `WW1MapGenerator`,
## вызывает `generate(root)` и печатает `report()`. Скрипт детерминирован
## (SEED) — повторный запуск пересобирает те же высоты и те же расстановки.
##
## Что где:
## - `res://terrain_data_ww1/` — данные рельефа Terrain3D (регион 256×256, шаг 1 м);
## - `res://generated/ww1_wire.res` — слитая сетка всех полос проволоки (1 draw call);
## - `res://scenes/arenas/WW1Map.tscn` — сцена карты: статические узлы (Terrain3D,
##   проволока, здания, точки укрытия, навмеш-регион, камера), видны во вьюпорте.
##
## Форма окопа выбрана по `docs/M8_TERRAIN_COVER_SETUP.md` §3.2: перепад 0.55–0.60 м
## перед позицией даёт укрытие (тело закрыто, глаза видны), глубина канавы 0.60 м
## не мешает отряду спуститься по склонам ≤ 37°, а бруствер-перепад 1.2 м —
## это «тело закрыто, голова видна», а не «цели не видно».

const MAP_SIZE: int = 256
const DATA_DIR: String = "res://terrain_data_ww1/"
const WIRE_MESH_PATH: String = "res://generated/ww1_wire.res"
## Мешки бруствера — тоже слитая сетка (1 draw call): светлая линия по гребню
## бруствера делает окоп читаемым сверху, как на реальных аэрофотоснимках.
const SANDBAG_MESH_PATH: String = "res://generated/ww1_sandbags.res"
## Ассеты рельефа — ОТДЕЛЬНЫЙ файл, не под-ресурс сцены: в игре Terrain3D
## (`free_editor_textures`) перезагружает ассеты по пути, а у под-ресурса путь
## `scene.tscn::Assets` не читается — список текстур остаётся пустым и рельеф
## рисуется «шахматкой» (проверено прогоном сцены).
const ASSETS_PATH: String = "res://generated/ww1_terrain_assets.tres"
const GROUND_TEXTURE_PATH: String = "res://assets/generated/ww1_ground_mud.png"
## Нормаль — отдельный ресурс, а не под-ресурс `.tres`: Terrain3D иначе пишет
## предупреждение о текстуре, вшитой в сцену/ресурс.
const NORMAL_TEXTURE_PATH: String = "res://generated/ww1_ground_mud_normal.res"
const SCENE_PATH: String = "res://scenes/arenas/WW1Map.tscn"
const SEED: int = 19160425

# --- профиль окопа ---------------------------------------------------------
const TRENCH_DEPTH: float = 0.60
const TRENCH_BOTTOM_HALF: float = 1.80
const TRENCH_TOP_HALF: float = 2.60
const PARAPET_HEIGHT: float = 0.60
const PARAPET_RISE: float = 0.70
const PARAPET_FLAT: float = 1.10
const PARAPET_FALLOFF: float = 1.30
const TRENCH_TAPER: float = 5.0

# --- воронки ---------------------------------------------------------------
const CRATER_COUNT: int = 120
const CRATER_MIN_RADIUS: float = 2.2
const CRATER_MAX_RADIUS: float = 5.2
const CRATER_MIN_DEPTH: float = 0.45
const CRATER_MAX_DEPTH: float = 1.25
const CRATER_FIELD: Vector2 = Vector2(96.0, 160.0)

# --- проволока -------------------------------------------------------------
const POST_SPACING: float = 3.2
const POST_HEIGHT: float = 1.10
const POST_SIZE: float = 0.10
const STRAND_HEIGHTS: Array[float] = [0.30, 0.62, 0.92]
const STRAND_SIZE: float = 0.035
const WIRE_SEGMENTS: Array = [[20.0, 84.0], [92.0, 148.0], [156.0, 236.0]]

# --- мешки бруствера -------------------------------------------------------
## Шаг мешка вдоль бруствера и его габарит (длина, высота, ширина).
const SANDBAG_STEP: float = 0.58
const SANDBAG_SIZE: Vector3 = Vector3(0.62, 0.34, 0.46)
## Где по профилю стоит гребень бруствера: TOP_HALF + RISE + середина плоской части.
const PARAPET_CREST_OFFSET: float = 3.85
## Насколько мешок утоплен в бруствер: физика — рельеф, мешки только визуал,
## и верх мешка должен совпадать с гребнем из карты высот (не выше на 0.06 м).
const SANDBAG_SINK: float = 0.28

# --- деревенские площадки --------------------------------------------------
const PAD_RADIUS: float = 8.0
const PAD_BLEND: float = 6.0

# --- точки укрытия на передовых линиях -------------------------------------
const COVER_STEP: float = 9.0
const COVER_RADIUS: float = 4.5
const COVER_QUALITY: float = 0.70
const COVER_CAPACITY: int = 4

var _paths: Array[Dictionary] = []
var _pads: Array[Dictionary] = []
var _craters: Array[Dictionary] = []
var _belts: Array[Dictionary] = []
var _houses: Array[Dictionary] = []
var _wire_posts: int = 0
var _wire_spans: int = 0
var _report: Array[String] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _box_vertices: PackedVector3Array = PackedVector3Array()
var _box_normals: PackedVector3Array = PackedVector3Array()
var _box_uvs: PackedVector2Array = PackedVector2Array()
var _box_indices: PackedInt32Array = PackedInt32Array()


# --- публичный вход --------------------------------------------------------

func generate(tree_root: Node) -> void:
	_rng.seed = SEED
	_init_box_template()
	_build_paths()
	_build_pads()
	_build_houses()
	_build_belts()
	_build_craters()
	_bake_terrain(tree_root)
	_write_wire_mesh()
	_write_sandbag_mesh()
	_write_terrain_assets()
	_write_scene()
	_summarize()


func report() -> String:
	return "\n".join(_report)


# --- рельеф ----------------------------------------------------------------

## Итоговая высота карты в точке (мировые координаты X, Z): рельеф + окопы + воронки + площадки.
func field_height(x: float, z: float) -> float:
	var height: float = _relief(x, z) + _trench_delta(x, z) + _crater_delta(x, z)
	var pad_weight: float = 0.0
	var pad_target: float = height
	for pad: Dictionary in _pads:
		var center: Vector2 = pad["center"]
		var distance: float = Vector2(x, z).distance_to(center)
		if distance >= PAD_RADIUS + PAD_BLEND:
			continue
		var weight: float = 1.0 - smoothstep(PAD_RADIUS, PAD_RADIUS + PAD_BLEND, distance)
		if weight > pad_weight:
			pad_weight = weight
			pad_target = pad["target"]
	if pad_weight > 0.0:
		height = lerpf(height, pad_target, pad_weight)
	return height


func _relief(x: float, z: float) -> float:
	var height: float = (_noise(x * 0.021, z * 0.021) * 2.0 - 1.0) * 1.25
	height += (_noise(x * 0.062 + 41.3, z * 0.062 + 17.7) * 2.0 - 1.0) * 0.42
	height += (_noise(x * 0.155 + 7.1, z * 0.155 - 3.9) * 2.0 - 1.0) * 0.13
	# Гребень «ничейной земли» между линиями: обе передовые стоят ниже него.
	height += 2.3 * exp(-pow((z - 128.0) / 24.0, 2.0)) * (1.0 + 0.12 * sin(x * 0.0301 + 1.1))
	height += 0.008 * (128.0 - z)
	return height


func _hash(ix: int, iz: int) -> float:
	var value: int = (ix * 73856093) ^ (iz * 19349663) ^ SEED
	value = (value ^ (value >> 13)) * 1274126177
	value = (value ^ (value >> 16)) & 0x7FFFFFFF
	return float(value % 100000) / 100000.0


func _noise(fx: float, fz: float) -> float:
	var x0: int = floori(fx)
	var z0: int = floori(fz)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var sx: float = tx * tx * (3.0 - 2.0 * tx)
	var sz: float = tz * tz * (3.0 - 2.0 * tz)
	var a: float = _hash(x0, z0)
	var b: float = _hash(x0 + 1, z0)
	var c: float = _hash(x0, z0 + 1)
	var d: float = _hash(x0 + 1, z0 + 1)
	return lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sz)


# --- траншеи ---------------------------------------------------------------

func _build_paths() -> void:
	_paths.clear()
	# Передовая линия игрока: z = 70 + 5·sin(0.038x), бруствер в сторону +Z (к противнику).
	_paths.append({"type": "x", "z0": 70.0, "amp": 5.0, "freq": 0.038, "phase": 0.0,
		"min": 16.0, "max": 240.0, "parapet": 1})
	# Поддерживающая линия игрока.
	_paths.append({"type": "x", "z0": 46.0, "amp": 4.0, "freq": 0.031, "phase": 1.2,
		"min": 22.0, "max": 234.0, "parapet": 1})
	# Ходы сообщения игрока (без бруствера).
	for x0: float in [56.0, 128.0, 202.0]:
		_paths.append({"type": "z", "x0": x0, "min": 46.0, "max": 70.0, "parapet": 0})
	# Сапы игрока — выдвинутые вперёд «усы» от передовой линии.
	for x0: float in [40.0, 96.0, 176.0]:
		var start: float = _line_z(70.0, 5.0, 0.038, 0.0, x0) - 1.0
		_paths.append({"type": "z", "x0": x0, "min": start, "max": start + 10.0, "parapet": 0})
	# Передовая линия противника: z = 186 + 5·sin(0.038x + 2.0), бруствер в сторону −Z.
	_paths.append({"type": "x", "z0": 186.0, "amp": 5.0, "freq": 0.038, "phase": 2.0,
		"min": 16.0, "max": 240.0, "parapet": -1})
	# Поддерживающая линия противника.
	_paths.append({"type": "x", "z0": 208.0, "amp": 4.0, "freq": 0.031, "phase": 0.6,
		"min": 22.0, "max": 234.0, "parapet": -1})
	for x0: float in [76.0, 152.0, 224.0]:
		_paths.append({"type": "z", "x0": x0, "min": 186.0, "max": 208.0, "parapet": 0})
	for x0: float in [84.0, 158.0, 232.0]:
		var start: float = _line_z(186.0, 5.0, 0.038, 2.0, x0) + 1.0
		_paths.append({"type": "z", "x0": x0, "min": start - 10.0, "max": start, "parapet": 0})


func _line_z(z0: float, amp: float, freq: float, phase: float, x: float) -> float:
	return z0 + amp * sin(freq * x + phase)


## Расстояние до ближайшей траншеи по оси, перпендикулярной её ходу, и «сторона».
func _path_distance(x: float, z: float) -> float:
	var best: float = 10000.0
	for path: Dictionary in _paths:
		if String(path["type"]) == "x":
			var center: float = _line_z(path["z0"], path["amp"], path["freq"], path["phase"], x)
			best = minf(best, absf(z - center))
		else:
			best = minf(best, absf(x - float(path["x0"])))
	return best


func _trench_delta(x: float, z: float) -> float:
	var carve: float = 0.0
	var parapet: float = 0.0
	for path: Dictionary in _paths:
		var distance: float = 0.0
		var side: float = 1.0
		var taper: float = 1.0
		if String(path["type"]) == "x":
			var center: float = _line_z(path["z0"], path["amp"], path["freq"], path["phase"], x)
			var offset: float = z - center
			distance = absf(offset)
			side = signf(offset)
			taper = clampf(minf(x - float(path["min"]), float(path["max"]) - x) / TRENCH_TAPER, 0.0, 1.0)
		else:
			var offset_x: float = x - float(path["x0"])
			distance = absf(offset_x)
			side = signf(offset_x)
			taper = clampf(
				minf(z - float(path["min"]), float(path["max"]) - z) / TRENCH_TAPER, 0.0, 1.0
			)
		if taper <= 0.0 or distance >= PARAPET_END_CACHED:
			continue
		if distance <= TRENCH_BOTTOM_HALF:
			carve = minf(carve, -TRENCH_DEPTH * taper)
		elif distance < TRENCH_TOP_HALF:
			var fall: float = (TRENCH_TOP_HALF - distance) / (TRENCH_TOP_HALF - TRENCH_BOTTOM_HALF)
			carve = minf(carve, -TRENCH_DEPTH * fall * taper)
		var parapet_side: int = int(path["parapet"])
		if parapet_side == 0:
			continue
		var along: float = distance * side * float(parapet_side)
		if along <= TRENCH_TOP_HALF:
			continue
		var rise: float = PARAPET_HEIGHT
		if along < TRENCH_TOP_HALF + PARAPET_RISE:
			var t: float = (along - TRENCH_TOP_HALF) / PARAPET_RISE
			rise = PARAPET_HEIGHT * smoothstep(0.0, 1.0, t)
		elif along > TRENCH_TOP_HALF + PARAPET_RISE + PARAPET_FLAT:
			var outer: float = along - (TRENCH_TOP_HALF + PARAPET_RISE + PARAPET_FLAT)
			rise = PARAPET_HEIGHT * clampf(1.0 - outer / PARAPET_FALLOFF, 0.0, 1.0)
		parapet = maxf(parapet, rise * taper)
	return carve + parapet


const PARAPET_END_CACHED: float = (
	TRENCH_TOP_HALF + PARAPET_RISE + PARAPET_FLAT + PARAPET_FALLOFF
)


# --- воронки и площадки ----------------------------------------------------

func _build_pads() -> void:
	_pads.clear()
	var centers: Array[Vector2] = [
		Vector2(46.0, 18.0), Vector2(74.0, 14.0), Vector2(58.0, 28.0),
		Vector2(188.0, 240.0), Vector2(208.0, 232.0), Vector2(168.0, 232.0),
	]
	for center: Vector2 in centers:
		_pads.append({"center": center, "target": _relief(center.x, center.y)})


func _build_houses() -> void:
	_houses.clear()
	_houses.append({"name": "PlayerFarmhouse0", "scene": "farm", "pad": 0, "yaw": 8.0})
	_houses.append({"name": "PlayerFarmhouse1", "scene": "farm", "pad": 1, "yaw": 152.0})
	_houses.append({"name": "PlayerBarn", "scene": "barn", "pad": 2, "yaw": 24.0})
	_houses.append({"name": "EnemyFarmhouse0", "scene": "farm", "pad": 3, "yaw": 188.0})
	_houses.append({"name": "EnemyBarn", "scene": "barn", "pad": 4, "yaw": 265.0})
	_houses.append({"name": "EnemyFarmhouse1", "scene": "farm", "pad": 5, "yaw": 96.0})


func _build_belts() -> void:
	_belts.clear()
	# Перед своими линиями проволока стоит в 12 и 24 м от бруствера.
	_belts.append({"z0": 82.0, "amp": 5.0, "freq": 0.038, "phase": 0.0})
	_belts.append({"z0": 94.0, "amp": 5.0, "freq": 0.038, "phase": 0.0})
	_belts.append({"z0": 174.0, "amp": 5.0, "freq": 0.038, "phase": 2.0})
	_belts.append({"z0": 162.0, "amp": 5.0, "freq": 0.038, "phase": 2.0})


func _build_craters() -> void:
	_craters.clear()
	var attempts: int = 0
	while _craters.size() < CRATER_COUNT and attempts < 6000:
		attempts += 1
		var x: float = _rng.randf_range(14.0, 242.0)
		var z: float = _rng.randf_range(CRATER_FIELD.x, CRATER_FIELD.y)
		_add_crater(x, z)
	# Отдельные «случайные» воронки за линиями (в тылу тоже падало).
	for index: int in 18:
		var x: float = _rng.randf_range(16.0, 240.0)
		var z: float = _rng.randf_range(24.0, 78.0)
		if index % 2 == 0:
			z = _rng.randf_range(178.0, 232.0)
		_add_crater(x, z)


func _add_crater(x: float, z: float) -> void:
	if _path_distance(x, z) < TRENCH_TOP_HALF + 4.0:
		return
	var radius: float = _rng.randf_range(CRATER_MIN_RADIUS, CRATER_MAX_RADIUS)
	for pad: Dictionary in _pads:
		if Vector2(x, z).distance_to(pad["center"]) < PAD_RADIUS + radius:
			return
	for belt: Dictionary in _belts:
		var center: float = _line_z(belt["z0"], belt["amp"], belt["freq"], belt["phase"], x)
		if absf(z - center) < radius + 3.0:
			return
	for crater: Dictionary in _craters:
		if Vector2(x, z).distance_to(crater["center"]) < radius + float(crater["radius"]) + 1.0:
			return
	_craters.append({
		"center": Vector2(x, z),
		"radius": radius,
		"depth": _rng.randf_range(CRATER_MIN_DEPTH, CRATER_MAX_DEPTH),
	})


func _crater_delta(x: float, z: float) -> float:
	var total: float = 0.0
	for crater: Dictionary in _craters:
		var center: Vector2 = crater["center"]
		var dx: float = x - center.x
		var dz: float = z - center.y
		var radius: float = crater["radius"]
		var reach: float = radius * 2.2
		var distance_squared: float = dx * dx + dz * dz
		if distance_squared > reach * reach:
			continue
		var distance: float = sqrt(distance_squared)
		var depth: float = crater["depth"]
		var bowl: float = -depth * exp(-pow(distance / radius, 2.0))
		var rim: float = depth * 0.20 * exp(-pow((distance - radius * 1.15) / (radius * 0.42), 2.0))
		total += bowl + rim
	return total


# --- выпечка рельефа -------------------------------------------------------

func _bake_terrain(tree_root: Node) -> void:
	var image: Image = Image.create(MAP_SIZE, MAP_SIZE, false, Image.FORMAT_RF)
	for z: int in MAP_SIZE:
		for x: int in MAP_SIZE:
			image.set_pixel(x, z, Color(field_height(float(x), float(z)), 0.0, 0.0, 1.0))
	var terrain: Terrain3D = Terrain3D.new()
	terrain.region_size = MAP_SIZE
	terrain.vertex_spacing = 1.0
	terrain.data_directory = DATA_DIR
	tree_root.add_child(terrain)
	var images: Array[Image] = []
	images.resize(3)
	images[0] = image
	images[1] = null
	images[2] = null
	terrain.data.import_images(images, Vector3.ZERO, 0.0, 1.0)
	terrain.data.save_directory(DATA_DIR)
	_report.append("terrain: regions=%d, files=%s" % [
		terrain.data.get_region_count(), str(DirAccess.get_files_at(DATA_DIR))
	])
	terrain.queue_free()


# --- сетка проволоки -------------------------------------------------------

func _init_box_template() -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	var arrays: Array = box.surface_get_arrays(0)
	_box_vertices = arrays[Mesh.ARRAY_VERTEX]
	_box_normals = arrays[Mesh.ARRAY_NORMAL]
	_box_uvs = arrays[Mesh.ARRAY_TEX_UV]
	_box_indices = arrays[Mesh.ARRAY_INDEX]


func _append_box(tool: SurfaceTool, xform: Transform3D) -> void:
	for index: int in _box_indices:
		tool.set_normal(xform.basis * _box_normals[index])
		tool.set_uv(_box_uvs[index])
		tool.add_vertex(xform * _box_vertices[index])


func _write_wire_mesh() -> void:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for belt: Dictionary in _belts:
		for segment: Array in WIRE_SEGMENTS:
			var start: float = float(segment[0])
			var end: float = float(segment[1])
			var posts: Array[Vector3] = []
			var x: float = start
			while x <= end + 0.01:
				var z: float = _line_z(belt["z0"], belt["amp"], belt["freq"], belt["phase"], x)
				z += _rng.randf_range(-0.18, 0.18)
				var y: float = field_height(x, z)
				posts.append(Vector3(x, y, z))
				var tilt: float = _rng.randf_range(-0.10, 0.10)
				var yaw: float = _rng.randf_range(-0.5, 0.5)
				var basis: Basis = Basis.IDENTITY.rotated(Vector3.UP, yaw).rotated(Vector3.RIGHT, tilt)
				basis = basis.scaled(Vector3(POST_SIZE, POST_HEIGHT, POST_SIZE))
				_append_box(tool, Transform3D(basis, Vector3(x, y + POST_HEIGHT * 0.42, z)))
				_wire_posts += 1
				x += POST_SPACING
			for index: int in posts.size() - 1:
				var from: Vector3 = posts[index]
				var to: Vector3 = posts[index + 1]
				for strand_index: int in STRAND_HEIGHTS.size():
					var height: float = STRAND_HEIGHTS[strand_index]
					var jitter: float = _rng.randf_range(-0.04, 0.04)
					var a: Vector3 = from + Vector3(0.0, height + jitter, 0.0)
					var b: Vector3 = to + Vector3(0.0, height + jitter, 0.0)
					_append_box(tool, _span_transform(a, b))
					_wire_spans += 1
	tool.index()
	var mesh: ArrayMesh = tool.commit()
	_report.append("wire mesh: posts=%d, strand spans=%d, surfaces=%d, aabb=%s" % [
		_wire_posts, _wire_spans, mesh.get_surface_count(), str(mesh.get_aabb())
	])
	if ResourceSaver.save(mesh, WIRE_MESH_PATH) != OK:
		_report.append("wire mesh: SAVE FAILED")


## Коробка-«нить» между двумя точками: длина по X, толщина STRAND_SIZE.
func _span_transform(a: Vector3, b: Vector3) -> Transform3D:
	var delta: Vector3 = b - a
	var length: float = delta.length()
	if length < 0.001:
		return Transform3D(Basis().scaled(Vector3(0.001, STRAND_SIZE, STRAND_SIZE)), a)
	var x_axis: Vector3 = delta / length
	var z_axis: Vector3 = x_axis.cross(Vector3.UP)
	if z_axis.length_squared() < 0.0001:
		z_axis = Vector3.FORWARD
	z_axis = z_axis.normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
	var basis: Basis = Basis(x_axis, y_axis, z_axis).scaled(Vector3(length, STRAND_SIZE, STRAND_SIZE))
	return Transform3D(basis, (a + b) * 0.5)


## Мешки бруствера: один ряд по гребню каждого бруствера (у окопов, у которых
## `parapet != 0`). Мешок ставится на рельеф, повёрнут по ходу линии и слегка
## случайно наклонён — ряд выглядит уложенным, а не штампованным.
func _write_sandbag_mesh() -> void:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var placed: int = 0
	for path: Dictionary in _paths:
		if String(path["type"]) != "x" or int(path["parapet"]) == 0:
			continue
		var side: float = float(path["parapet"])
		var x: float = float(path["min"]) + 3.0
		while x <= float(path["max"]) - 3.0:
			var here: float = _line_z(path["z0"], path["amp"], path["freq"], path["phase"], x)
			var ahead: float = _line_z(
				path["z0"], path["amp"], path["freq"], path["phase"], x + 0.5
			)
			var behind: float = _line_z(
				path["z0"], path["amp"], path["freq"], path["phase"], x - 0.5
			)
			var z: float = here + side * PARAPET_CREST_OFFSET + _rng.randf_range(-0.10, 0.10)
			var y: float = field_height(x, z)
			var yaw: float = -atan2(ahead - behind, 1.0) + _rng.randf_range(-0.25, 0.25)
			var basis: Basis = Basis(Vector3.UP, yaw)
			basis = basis.rotated(Vector3.RIGHT, _rng.randf_range(-0.09, 0.09))
			basis = basis.scaled(SANDBAG_SIZE)
			_append_box(tool, Transform3D(basis, Vector3(
				x, y + SANDBAG_SIZE.y * 0.5 - SANDBAG_SINK, z
			)))
			placed += 1
			x += SANDBAG_STEP
	tool.index()
	var mesh: ArrayMesh = tool.commit()
	_report.append("sandbags: %d мешков, aabb=%s" % [placed, str(mesh.get_aabb())])
	if ResourceSaver.save(mesh, SANDBAG_MESH_PATH) != OK:
		_report.append("sandbags: SAVE FAILED")


## Ассеты рельефа — отдельный `.tres` (см. комментарий к ASSETS_PATH).
func _write_terrain_assets() -> void:
	var texture: Terrain3DTextureAsset = Terrain3DTextureAsset.new()
	texture.name = "ww1_ground_mud"
	texture.albedo_color = Color(0.92, 0.88, 0.84)
	texture.albedo_texture = load(GROUND_TEXTURE_PATH)
	texture.normal_texture = load(NORMAL_TEXTURE_PATH) as Texture2D
	texture.uv_scale = 0.12
	var textures: Array[Terrain3DTextureAsset] = [texture]
	var assets: Terrain3DAssets = Terrain3DAssets.new()
	assets.texture_list = textures
	if ResourceSaver.save(assets, ASSETS_PATH) != OK:
		_report.append("terrain assets: SAVE FAILED")
		return
	_report.append("terrain assets: %s (текстур %d)" % [ASSETS_PATH, assets.get_texture_count()])


# --- сцена карты -----------------------------------------------------------

func _fmt(value: float) -> String:
	return "%.6f" % value


func _pad(value: float) -> String:
	return "%+.6f" % value


func _xform(position: Vector3, yaw_degrees: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_degrees)), position)


func _xform_text(xform: Transform3D) -> String:
	var basis: Basis = xform.basis
	var parts: Array[String] = []
	for axis: Vector3 in [basis.x, basis.y, basis.z]:
		parts.append(_fmt(axis.x))
		parts.append(_fmt(axis.y))
		parts.append(_fmt(axis.z))
	parts.append(_fmt(xform.origin.x))
	parts.append(_fmt(xform.origin.y))
	parts.append(_fmt(xform.origin.z))
	return "Transform3D(%s)" % ", ".join(parts)


func _write_scene() -> void:
	var sun_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(-26.0), deg_to_rad(-118.0), 0.0))
	var lines: PackedStringArray = PackedStringArray()
	lines.append("[gd_scene load_steps=14 format=3]")
	lines.append("")
	lines.append("[ext_resource type=\"Script\" path=\"res://scenes/arenas/ww1_map.gd\" id=\"1_map\"]")
	lines.append("[ext_resource type=\"Script\" path=\"res://systems/navigation_baker.gd\" id=\"2_nav\"]")
	lines.append("[ext_resource type=\"PackedScene\" path=\"res://addons/rts_camera_3d/rts_camera.tscn\" id=\"11_cam\"]")
	lines.append("[ext_resource type=\"Script\" path=\"res://entities/cover_point_node.gd\" id=\"4_cover\"]")
	lines.append("[ext_resource type=\"PackedScene\" path=\"res://scenes/props/WW1Farmhouse.tscn\" id=\"5_farm\"]")
	lines.append("[ext_resource type=\"PackedScene\" path=\"res://scenes/props/WW1Barn.tscn\" id=\"6_barn\"]")
	lines.append("[ext_resource type=\"ArrayMesh\" path=\"%s\" id=\"8_wire\"]" % WIRE_MESH_PATH)
	lines.append("[ext_resource type=\"Terrain3DAssets\" path=\"%s\" id=\"9_assets\"]" % ASSETS_PATH)
	lines.append("[ext_resource type=\"ArrayMesh\" path=\"%s\" id=\"10_bags\"]" % SANDBAG_MESH_PATH)
	lines.append("")
	lines.append("[sub_resource type=\"Environment\" id=\"Env\"]")
	lines.append("background_mode = 1")
	lines.append("background_color = Color(0.075, 0.083, 0.078, 1)")
	lines.append("ambient_light_source = 2")
	lines.append("ambient_light_color = Color(0.55, 0.56, 0.5, 1)")
	lines.append("ambient_light_energy = 0.55")
	lines.append("tonemap_mode = 2")
	lines.append("fog_enabled = true")
	lines.append("fog_light_color = Color(0.42, 0.43, 0.36, 1)")
	lines.append("fog_light_energy = 0.8")
	lines.append("fog_sun_scatter = 0.25")
	lines.append("fog_density = 0.0025")
	lines.append("fog_sky_affect = 0.45")
	lines.append("")
	lines.append("[sub_resource type=\"Terrain3DMaterial\" id=\"TerrainMat\"]")
	lines.append("")
	lines.append("[sub_resource type=\"NavigationMesh\" id=\"NavMesh\"]")
	lines.append("geometry_parsed_geometry_type = 1")
	lines.append("geometry_source_geometry_mode = 1")
	lines.append("geometry_source_group_name = &\"navmesh_source\"")
	lines.append("cell_size = 0.5")
	# agent_radius кратен cell_size: иначе Godot округляет его до вокселей
	# (предупреждение «loses precision») и лишний раз размывает дно окопа.
	lines.append("agent_radius = 1.0")
	lines.append("")
	lines.append("[sub_resource type=\"StandardMaterial3D\" id=\"MatWire\"]")
	lines.append("albedo_color = Color(0.16, 0.15, 0.14, 1)")
	lines.append("metallic = 0.4")
	lines.append("roughness = 0.85")
	lines.append("")
	lines.append("[sub_resource type=\"StandardMaterial3D\" id=\"MatSandbag\"]")
	lines.append("albedo_color = Color(0.45, 0.4, 0.31, 1)")
	lines.append("roughness = 1.0")
	lines.append("")
	lines.append("[node name=\"WW1Map\" type=\"Node3D\"]")
	lines.append("script = ExtResource(\"1_map\")")
	lines.append("")
	lines.append("[node name=\"WorldEnvironment\" type=\"WorldEnvironment\" parent=\".\"]")
	lines.append("environment = SubResource(\"Env\")")
	lines.append("")
	lines.append("[node name=\"Sun\" type=\"DirectionalLight3D\" parent=\".\"]")
	lines.append("transform = %s" % _xform_text(Transform3D(sun_basis, Vector3(128.0, 60.0, 128.0))))
	lines.append("light_color = Color(1, 0.86, 0.7, 1)")
	lines.append("light_energy = 1.05")
	lines.append("shadow_enabled = true")
	lines.append("directional_shadow_max_distance = 320.0")
	lines.append("")
	lines.append("[node name=\"Terrain3D\" type=\"Terrain3D\" parent=\".\"]")
	lines.append("data_directory = \"%s\"" % DATA_DIR)
	# `region_size` и `vertex_spacing` НЕ пишем: у Terrain3D это дефолты 256/1.0,
	# а установка `region_size` на узле вне дерева (то есть при instantiate сцены)
	# валит процесс — узел перестраивает регионы до появления в дереве.
	lines.append("material = SubResource(\"TerrainMat\")")
	lines.append("assets = ExtResource(\"9_assets\")")
	lines.append("collision_mode = 3")
	lines.append("collision_layer = 1")
	lines.append("collision_mask = 0")
	# `collision_shape_size` не задаём: у `Full Game` коллизия строится по карте высот
	# (hshape), и замер показал одинаковую точность при 4/8/16/32 — трогать нечего.
	lines.append("top_level = true")
	lines.append("")
	lines.append("[node name=\"FieldWorks\" type=\"Node3D\" parent=\".\"]")
	lines.append("")
	lines.append("[node name=\"BarbedWire\" type=\"MeshInstance3D\" parent=\"FieldWorks\"]")
	lines.append("cast_shadow = 0")
	lines.append("mesh = ExtResource(\"8_wire\")")
	lines.append("surface_material_override/0 = SubResource(\"MatWire\")")
	lines.append("")
	lines.append("[node name=\"Sandbags\" type=\"MeshInstance3D\" parent=\"FieldWorks\"]")
	lines.append("mesh = ExtResource(\"10_bags\")")
	lines.append("surface_material_override/0 = SubResource(\"MatSandbag\")")
	lines.append("")
	lines.append("[node name=\"Village\" type=\"Node3D\" parent=\".\"]")
	for house: Dictionary in _houses:
		var pad: Dictionary = _pads[int(house["pad"])]
		var center: Vector2 = pad["center"]
		var scene_id: String = "5_farm" if String(house["scene"]) == "farm" else "6_barn"
		lines.append("")
		lines.append("[node name=\"%s\" parent=\"Village\" groups=[\"navmesh_source\"] instance=ExtResource(\"%s\")]" % [
			house["name"], scene_id
		])
		lines.append("transform = %s" % _xform_text(
			_xform(Vector3(center.x, float(pad["target"]), center.y), float(house["yaw"]))
		))
	lines.append("")
	lines.append("[node name=\"CoverPoints\" type=\"Node3D\" parent=\".\"]")
	lines.append("")
	lines.append("[node name=\"PlayerFront\" type=\"Node3D\" parent=\"CoverPoints\"]")
	lines.append(_cover_points_text("PlayerFront", 70.0, 5.0, 0.038, 0.0, 180.0))
	lines.append("")
	lines.append("[node name=\"EnemyFront\" type=\"Node3D\" parent=\"CoverPoints\"]")
	lines.append(_cover_points_text("EnemyFront", 186.0, 5.0, 0.038, 2.0, 0.0))
	lines.append("")
	lines.append("[node name=\"NavigationRegion3D\" type=\"NavigationRegion3D\" parent=\".\"]")
	lines.append("navigation_mesh = SubResource(\"NavMesh\")")
	lines.append("script = ExtResource(\"2_nav\")")
	lines.append("")
	# Позиция и поворот — та же камера, что сохранена в WW1Map.tscn (решение владельца:
	# проект полностью на RTSCamera). Генератор больше не возвращает CameraRig.
	lines.append("[node name=\"RTSCamera\" parent=\".\" instance=ExtResource(\"11_cam\")]")
	lines.append("transform = %s" % _xform_text(
		_xform(Vector3(101.29013, 14.277841, 49.933754), 170.69)
	))
	lines.append("")
	var file: FileAccess = FileAccess.open(SCENE_PATH, FileAccess.WRITE)
	if file == null:
		_report.append("scene: OPEN FAILED")
		return
	file.store_string("\n".join(lines) + "\n")
	file.close()
	_report.append("scene: %s (%d строк)" % [SCENE_PATH, lines.size()])


## Точки укрытия вдоль передовой линии. PackedStringArray — тип-значение,
## поэтому текст возвращаем строкой, а не дописываем в переданный массив.
func _cover_points_text(
	parent_name: String, z0: float, amp: float, freq: float, phase: float, normal_yaw: float
) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var index: int = 0
	var x: float = 20.0
	while x <= 238.0:
		var z: float = _line_z(z0, amp, freq, phase, x)
		var y: float = field_height(x, z)
		lines.append("")
		lines.append("[node name=\"Cover%02d\" type=\"Node3D\" parent=\"CoverPoints/%s\"]" % [index, parent_name])
		lines.append("transform = %s" % _xform_text(Transform3D(Basis.IDENTITY, Vector3(x, y, z))))
		lines.append("script = ExtResource(\"4_cover\")")
		lines.append("kind = 2")
		lines.append("quality = %.2f" % COVER_QUALITY)
		lines.append("capacity = %d" % COVER_CAPACITY)
		lines.append("radius = %.2f" % COVER_RADIUS)
		lines.append("normal_yaw_degrees = %.1f" % normal_yaw)
		index += 1
		x += COVER_STEP
	return "\n".join(lines)


# --- отчёт -----------------------------------------------------------------

func _summarize() -> void:
	var lowest: float = 1000.0
	var highest: float = -1000.0
	var steepest: float = 0.0
	var steep_count: int = 0
	for z: int in MAP_SIZE:
		for x: int in MAP_SIZE:
			var height: float = field_height(float(x), float(z))
			lowest = minf(lowest, height)
			highest = maxf(highest, height)
			var dx: float = field_height(float(x) + 1.0, float(z)) - height
			var dz: float = field_height(float(x), float(z) + 1.0) - height
			var slope: float = rad_to_deg(atan(sqrt(dx * dx + dz * dz)))
			steepest = maxf(steepest, slope)
			if slope > 40.0:
				steep_count += 1
	_report.append("heights: min=%.2f max=%.2f (перепад %.2f м)" % [
		lowest, highest, highest - lowest
	])
	_report.append("slopes: max=%.1f°, точек круче 40° = %d из %d (%.3f%%)" % [
		steepest, steep_count, MAP_SIZE * MAP_SIZE,
		100.0 * float(steep_count) / float(MAP_SIZE * MAP_SIZE)
	])
	_report.append("craters: %d" % _craters.size())
	_report.append("cover points: %d" % (2 * int((238.0 - 20.0) / COVER_STEP) + 2))
	for x: float in [60.0, 128.0, 200.0]:
		_report.append(_trench_report(x))
	_report.append("house pads: %s" % str(_pads.map(func(p: Dictionary) -> String:
		return "(%.1f, %.1f) h=%.2f" % [p["center"].x, p["center"].y, p["target"]]
	)))


## Проверка формы окопа по §3.2 докой M8: тело закрыто, глаза открыты.
func _trench_report(x: float) -> String:
	var center: float = _line_z(70.0, 5.0, 0.038, 0.0, x)
	var floor_y: float = field_height(x, center)
	var field_y: float = _relief(x, center)
	var crest_y: float = field_height(x, center + 3.4)
	var crest_distance: float = 3.4
	var shooter_distance: float = 30.0
	var shooter_eyes: float = _relief(x, center + shooter_distance) + 1.3
	var body_y: float = floor_y + 0.45
	var eyes_y: float = floor_y + 1.3
	var low_ray: float = body_y + (shooter_eyes - body_y) * crest_distance / shooter_distance
	var eye_ray: float = eyes_y + (shooter_eyes - eyes_y) * crest_distance / shooter_distance
	return "trench x=%.0f: дно=%.2f, поле=%.2f, гребень=%.2f (+%.2f), низкий луч=%.2f %s, луч в глаза=%.2f %s" % [
		x, floor_y, field_y, crest_y, crest_y - field_y, low_ray,
		("ПЕРЕКРЫТ" if low_ray < crest_y else "проходит"), eye_ray,
		("перекрыт" if eye_ray < crest_y else "ПРОХОДИТ"),
	]
