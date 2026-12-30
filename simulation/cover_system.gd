class_name CoverSystem
extends RefCounted
## M8: укрытие и его влияние на бой. Чистая математика без UI, камеры и сцен.
##
## Два уровня: (1) «низкий луч» из тела цели в глаза стрелка — любая геометрия
## на слоях terrain|cover_hard; (2) CoverPoint с направленным сектором.
## Защита = max() уровней, потолок MAX_PROTECTION. Защита фиксируется в момент
## выстрела и летит вместе с пулей (`_flying_cover` в Unit).

const RAY_MASK: int = (1 << 0) | (1 << 3)   # terrain | cover_hard, как ShotGeometry
## Точка тела цели, м над ногами.
const LOW_RAY_HEIGHT: float = 0.45
## Сдвиг старта к стрелку: не поймать землю под ногами самой цели.
const LOW_RAY_OFFSET: float = 0.35
const MIN_HIT_DISTANCE: float = 0.35
const TERRAIN_QUALITY: float = 0.40
const HARD_QUALITY: float = 0.70
const MAX_PROTECTION: float = 0.85

## Доли снижения при полной защите (P = MAX_PROTECTION).
const HIT_REDUCTION: float = 0.60
const DAMAGE_REDUCTION: float = 0.55
const SUPPRESSION_REDUCTION: float = 0.50


## Качество автоматического укрытия по слою коллайдера.
static func quality_from_layer(layer: int) -> float:
	if (layer & (1 << 3)) != 0:
		return HARD_QUALITY
	if (layer & (1 << 0)) != 0:
		return TERRAIN_QUALITY
	return 0.0


## «Низкий луч»: body_point — точка тела цели, eye_point — глаза стрелка.
## Возвращает {"quality": float, "collider": Object}; базу решает слой.
static func low_ray(world: World3D, body_point: Vector3, eye_point: Vector3) -> Dictionary:
	var miss: Dictionary = {"quality": 0.0, "collider": null}
	if world == null:
		return miss
	PerfCounters.cover_rays += 1
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		body_point, eye_point, RAY_MASK
	)
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return miss
	if (hit["position"] as Vector3).distance_to(body_point) < MIN_HIT_DISTANCE:
		return miss
	var collider: Object = hit["collider"]
	var layer: int = 0
	if collider is CollisionObject3D:
		layer = (collider as CollisionObject3D).collision_layer
	else:
		# Коллайдер рельефа Terrain3D — внутреннее тело PhysicsServer, узла сцены
		# у него нет: в попадании лежит сам узел Terrain3D, а он не CollisionObject3D.
		# Слой читаем прямо у физического тела, иначе укрытие от рельефа всегда 0.
		var body: RID = hit.get("rid", RID())
		if body.is_valid():
			layer = PhysicsServer3D.body_get_collision_layer(body)
	return {"quality": quality_from_layer(layer), "collider": collider}


static func hit_factor(protection: float) -> float:
	return 1.0 - HIT_REDUCTION * clampf(protection, 0.0, MAX_PROTECTION)


static func damage_factor(protection: float, armored: bool) -> float:
	if armored:
		return 1.0
	return 1.0 - DAMAGE_REDUCTION * clampf(protection, 0.0, MAX_PROTECTION)


static func suppression_factor(protection: float) -> float:
	return 1.0 - SUPPRESSION_REDUCTION * clampf(protection, 0.0, MAX_PROTECTION)
