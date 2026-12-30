class_name TerrainProbe
extends RefCounted
## M8: тонкая прослойка над Terrain3D. Не ссылается на тип расширения (аддон
## не является частью ядра игры) и на плоских аренах возвращает нейтральные значения.

static var _terrain: Node = null
static var _data: Object = null


static func set_terrain(terrain: Node) -> void:
	_terrain = terrain
	_data = null
	if terrain != null and is_instance_valid(terrain):
		_data = terrain.get("data") as Object


static func clear() -> void:
	_terrain = null
	_data = null


static func has_terrain() -> bool:
	return _terrain != null and is_instance_valid(_terrain) and _data != null


static func height_at(position: Vector3) -> float:
	if not has_terrain():
		return 0.0
	return float(_data.call("get_height", position))


static func normal_at(position: Vector3) -> Vector3:
	if not has_terrain():
		return Vector3.UP
	var normal: Vector3 = _data.call("get_normal", position)
	if normal.length_squared() < 0.0001:
		return Vector3.UP
	return normal.normalized()


static func slope_degrees_at(position: Vector3) -> float:
	return Entrenchment.slope_degrees(normal_at(position))


## Сетка высот площадки `area` (мировые координаты) шагом `step` — для навмеша.
## Возвращает непустой ArrayMesh или null, если террейна нет / площадь пустая.
static func build_nav_mesh(area: AABB, step: float = 2.0) -> ArrayMesh:
	if not has_terrain() or step <= 0.0:
		return null
	var x_count: int = maxi(2, ceili(area.size.x / step) + 1)
	var z_count: int = maxi(2, ceili(area.size.z / step) + 1)
	var vertices: PackedVector3Array = PackedVector3Array()
	vertices.resize(x_count * z_count)
	for iz: int in z_count:
		for ix: int in x_count:
			var x: float = area.position.x + float(ix) * area.size.x / float(x_count - 1)
			var z: float = area.position.z + float(iz) * area.size.z / float(z_count - 1)
			var probe: Vector3 = Vector3(x, area.position.y, z)
			var sampled: float = height_at(probe)
			# За границей региона `get_height` возвращает NaN: одна такая точка
			# ломает всю сетку (NaN разносится по AABB и печь навмеша даёт 0 полигонов).
			vertices[iz * x_count + ix] = Vector3(x, 0.0 if is_nan(sampled) else sampled, z)
	if vertices.is_empty():
		return null
	var indices: PackedInt32Array = PackedInt32Array()
	for iz: int in z_count - 1:
		for ix: int in x_count - 1:
			var a: int = iz * x_count + ix
			var b: int = a + 1
			var c: int = a + x_count
			var d: int = c + 1
			# Godot лицевая сторона — по часовой стрелке сверху; подъём по y.
			indices.append_array([a, b, c, b, d, c])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
