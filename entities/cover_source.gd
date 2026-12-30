class_name CoverSource
extends Node3D
## M8: необязательный компонент здания: уточняет качество укрытия и сектор.
## Без него здание всё равно даёт укрытие — его коллизия на слое cover_hard
## перекрывает «низкий луч». CoverSource лишь отвечает на вопрос «насколько».

## Качество укрытия 0..1 (капитальная стена — 0.8…0.9, сарай — 0.4…0.6).
@export_range(0.0, 1.0, 0.01) var quality: float = 0.8
## Полная ширина сектора действия, градусы. 360 — со всех сторон.
@export_range(0.0, 360.0, 1.0) var sector_yaw_degrees: float = 360.0


## Качество укрытия для коллайдера `collider`; ищет CoverSource у него, у родителей
## и среди их прямых детей. Нет компонента или угроза вне сектора — база `base`.
static func quality_of(collider: Object, base: float, threat: Vector3) -> float:
	if collider == null or not is_instance_valid(collider):
		return base
	var source: CoverSource = _find_source(collider)
	if source == null:
		return base
	if source.sector_yaw_degrees < 359.9:
		var to_threat: Vector3 = threat - source.global_position
		to_threat.y = 0.0
		var forward: Vector3 = -source.global_transform.basis.z
		forward.y = 0.0
		if to_threat.length_squared() > 0.0001 and forward.length_squared() > 0.0001:
			var angle: float = rad_to_deg(
				acos(clampf(forward.normalized().dot(to_threat.normalized()), -1.0, 1.0))
			)
			if angle > source.sector_yaw_degrees * 0.5:
				return base
	return clampf(source.quality, 0.0, 1.0)


static func _find_source(collider: Object) -> CoverSource:
	var node: Node = collider as Node
	if node == null:
		return null
	for _depth: int in 4:
		if node == null or not is_instance_valid(node):
			return null
		if node is CoverSource:
			return node as CoverSource
		for child: Node in node.get_children():
			if child is CoverSource:
				return child as CoverSource
		node = node.get_parent()
	return null
