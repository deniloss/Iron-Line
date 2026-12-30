class_name TrenchLayer
extends Node3D
## M8: визуал вырытых окопов и их CoverPoint. Узел арены, Pausable.
## Два MultiMeshInstance3D на всю арену (брустверы и земля) — 2 draw calls.
## Физической коллизии у окопа нет: слой cover_hard входит и в маску движения,
## и в LOS — юнит запёрся бы в собственной яме, а навмеш перепекался бы.
## Окоп остаётся после ухода бойца (persistent), лимит — MAX_TRENCHES.

const MAX_TRENCHES: int = Entrenchment.MAX_TRENCHES
## Экземпляров бруствера на один окоп: 3 фронтальных + 2 торцевых траверса.
const BREASTWORK_COUNT: int = 5
const UPDATE_STEP: float = 0.05
const FULL_HEIGHT: float = 0.55
const GROUND_RADIUS: float = 1.25

class TrenchRecord:
	extends RefCounted
	var position: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.FORWARD
	var progress: float = 0.0
	var cover: CoverPoint = null
	var unit_id: int = 0


var _records: Array = []
var _unit_records: Dictionary = {}
var _breastwork: MultiMeshInstance3D = null
var _ground: MultiMeshInstance3D = null
var _applied_progress: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group(&"trench_layer")
	_build_instances()
	EventBus.trench_progressed.connect(_on_trench_progressed)


func _exit_tree() -> void:
	if EventBus.trench_progressed.is_connected(_on_trench_progressed):
		EventBus.trench_progressed.disconnect(_on_trench_progressed)


func get_trench_count() -> int:
	return _records.size()


## Прогресс уже вырытого окопа в радиусе `radius` от точки (0, если рядом пусто).
## Нужен бойцу, который вернулся в свой окоп и продолжает работу.
func get_progress_near(position: Vector3, radius: float) -> float:
	var best: float = 0.0
	for record: TrenchRecord in _records:
		var offset: Vector3 = record.position - position
		offset.y = 0.0
		if offset.length() <= radius:
			best = maxf(best, record.progress)
	return best


func get_cover_point_near(position: Vector3, radius: float) -> CoverPoint:
	for record: TrenchRecord in _records:
		if record.cover == null:
			continue
		if record.cover.distance_to(position) <= radius:
			return record.cover
	return null


func get_records() -> Array:
	return _records.duplicate()


func _on_trench_progressed(unit: Unit, progress: float) -> void:
	if unit == null or not is_instance_valid(unit) or progress <= 0.0:
		return
	var unit_id: int = unit.get_instance_id()
	var record: TrenchRecord = _unit_records.get(unit_id)
	if record != null:
		# Боец ушёл и начал копать в другом месте — там будет новый окоп.
		var offset: Vector3 = record.position - unit.global_position
		offset.y = 0.0
		if offset.length() > 3.0:
			record = null
	if record == null:
		record = _create_record(unit)
		_unit_records[unit_id] = record
	var clamped: float = clampf(progress, 0.0, 1.0)
	if clamped < record.progress:
		# Не даём уменьшать уже вырытый окоп (продолжение после возврата).
		return
	if clamped + 0.0001 < record.progress:
		return
	# Порог логики (появился CoverPoint) применяем сразу, визуал — по шагу.
	if clamped >= Entrenchment.COVER_APPEARS_AT and record.cover == null:
		_ensure_cover(record)
	if record.cover != null:
		record.cover.quality = Entrenchment.quality_for(clamped)
	var last_applied: float = float(_applied_progress.get(record.get_instance_id(), -1.0))
	if record.progress < 1.0 and clamped < 1.0 and clamped - last_applied < UPDATE_STEP:
		record.progress = clamped
		return
	record.progress = clamped
	_applied_progress[record.get_instance_id()] = clamped
	_refresh_record(record)


func _create_record(unit: Unit) -> TrenchRecord:
	if _records.size() >= MAX_TRENCHES:
		var oldest: TrenchRecord = _records.pop_front()
		if oldest.cover != null:
			CoverIndex.unregister(oldest.cover)
		for unit_key: int in _unit_records.keys():
			if _unit_records[unit_key] == oldest:
				_unit_records.erase(unit_key)
		_rebuild_all_slots()
	var record: TrenchRecord = TrenchRecord.new()
	record.position = unit.global_position
	record.position.y = TerrainProbe.height_at(record.position)
	record.normal = _nearest_enemy_direction(unit)
	record.unit_id = unit.get_instance_id()
	_records.append(record)
	_clear_tail_slot(_records.size() - 1)
	return record


func _nearest_enemy_direction(unit: Unit) -> Vector3:
	var best_distance: float = INF
	var direction: Vector3 = Vector3.FORWARD
	var opposing: int = 1 if unit.team == 0 else 0
	for node: Node in get_tree().get_nodes_in_group(&"units"):
		var other: Unit = node as Unit
		if other == null or not is_instance_valid(other) or not other.is_alive():
			continue
		if other.team != opposing:
			continue
		var offset: Vector3 = other.global_position - unit.global_position
		offset.y = 0.0
		if offset.length() < best_distance and offset.length_squared() > 0.0001:
			best_distance = offset.length()
			direction = offset.normalized()
	return direction


func _ensure_cover(record: TrenchRecord) -> void:
	if record.cover != null:
		return
	var point: CoverPoint = CoverPoint.new()
	point.kind = CoverPoint.Kind.ENTRENCHED
	point.position = record.position
	point.normal = record.normal
	point.quality = Entrenchment.quality_for(record.progress)
	point.capacity = Entrenchment.COVER_CAPACITY
	point.radius = Entrenchment.COVER_RADIUS
	point.half_angle_degrees = 60.0
	point.persistent = true
	if CoverIndex.register(point):
		record.cover = point


func _build_instances() -> void:
	_breastwork = MultiMeshInstance3D.new()
	_breastwork.name = "BreastworkMultiMesh"
	var breastwork_mesh: BoxMesh = BoxMesh.new()
	breastwork_mesh.size = Vector3.ONE
	var breastwork_multimesh: MultiMesh = MultiMesh.new()
	breastwork_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	breastwork_multimesh.mesh = breastwork_mesh
	breastwork_multimesh.instance_count = MAX_TRENCHES * BREASTWORK_COUNT
	_breastwork.multimesh = breastwork_multimesh
	_breastwork.material_override = _material(Color(0.26, 0.21, 0.14))
	_breastwork.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_breastwork)

	_ground = MultiMeshInstance3D.new()
	_ground.name = "GroundMultiMesh"
	var ground_mesh: CylinderMesh = CylinderMesh.new()
	ground_mesh.top_radius = GROUND_RADIUS
	ground_mesh.bottom_radius = GROUND_RADIUS
	ground_mesh.height = 0.04
	ground_mesh.radial_segments = 12
	var ground_multimesh: MultiMesh = MultiMesh.new()
	ground_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	ground_multimesh.mesh = ground_mesh
	ground_multimesh.instance_count = MAX_TRENCHES
	_ground.multimesh = ground_multimesh
	_ground.material_override = _material(Color(0.13, 0.105, 0.075))
	_ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground)

	_hide_all_instances()


func _material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


func _hide_transform() -> Transform3D:
	return Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0.0, -1000.0, 0.0))


func _hide_all_instances() -> void:
	var hidden: Transform3D = _hide_transform()
	for index: int in MAX_TRENCHES * BREASTWORK_COUNT:
		_breastwork.multimesh.set_instance_transform(index, hidden)
	for index: int in MAX_TRENCHES:
		_ground.multimesh.set_instance_transform(index, hidden)


func _refresh_record(record: TrenchRecord) -> void:
	var slot: int = _records.find(record)
	if slot < 0:
		return
	_refresh_slot(slot, record)


func _refresh_slot(slot: int, record: TrenchRecord) -> void:
	if slot < 0 or slot >= MAX_TRENCHES:
		return
	var progress: float = clampf(record.progress, 0.0, 1.0)
	var height: float = lerpf(0.06, FULL_HEIGHT, sqrt(progress))
	var normal: Vector3 = record.normal
	if normal.length_squared() < 0.0001:
		normal = Vector3.FORWARD
	normal = Vector3(normal.x, 0.0, normal.z).normalized()
	var tangent: Vector3 = Vector3.UP.cross(normal).normalized()
	var base: Vector3 = record.position
	var ground_y: float = TerrainProbe.height_at(base)
	var slot_base: int = slot * BREASTWORK_COUNT

	# 3 фронтальных сегмента: вдоль касательной, на 0.85 м перед бойцом.
	for index: int in 3:
		var lateral: float = (float(index) - 1.0) * 1.05
		var center: Vector3 = Vector3(base.x, ground_y, base.z) + normal * 0.85 + tangent * lateral
		var basis: Basis = Basis(tangent * 1.1, Vector3.UP * height, normal * 0.45)
		_breastwork.multimesh.set_instance_transform(
			slot_base + index, Transform3D(basis, center + Vector3.UP * height * 0.5)
		)
	# 2 торцевых траверса: вдоль нормали, по краям.
	for index: int in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var center: Vector3 = Vector3(base.x, ground_y, base.z) + tangent * side * 1.6 + normal * 0.1
		var basis: Basis = Basis(tangent * 0.4, Vector3.UP * height, normal * 1.5)
		_breastwork.multimesh.set_instance_transform(
			slot_base + 3 + index, Transform3D(basis, center + Vector3.UP * height * 0.5)
		)
	# Земля: круг растёт с прогрессом.
	var ground_scale: float = 0.25 + 0.75 * progress
	var ground_basis: Basis = Basis().scaled(Vector3(ground_scale, 1.0, ground_scale))
	_ground.multimesh.set_instance_transform(
		slot, Transform3D(ground_basis, Vector3(base.x, ground_y + 0.035, base.z))
	)


func _clear_slot(slot: int) -> void:
	if slot < 0 or slot >= MAX_TRENCHES:
		return
	var hidden: Transform3D = _hide_transform()
	for index: int in BREASTWORK_COUNT:
		_breastwork.multimesh.set_instance_transform(slot * BREASTWORK_COUNT + index, hidden)
	_ground.multimesh.set_instance_transform(slot, hidden)


func _clear_tail_slot(slot: int) -> void:
	_clear_slot(slot)


func _rebuild_all_slots() -> void:
	_hide_all_instances()
	_applied_progress.clear()
	for slot: int in _records.size():
		var record: TrenchRecord = _records[slot]
		_applied_progress[record.get_instance_id()] = record.progress
		_refresh_slot(slot, record)
