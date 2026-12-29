class_name LineOfSight
extends RefCounted
## Проверка линии видимости лучом по физическому миру.
## Чистая математика боя: не знает про UI, камеру и конкретные сцены.
## Блокируют только твёрдые укрытия, дым и рельеф; юниты луч не останавливают.

## Слои `terrain` (1), `cover_hard` (4) и `smoke_los_blocker` (5).
const BLOCKER_MASK: int = (1 << 0) | (1 << 3) | (1 << 4)


## Есть ли прямая видимость между двумя точками мира.
static func has_line_of_sight(world: World3D, from: Vector3, to: Vector3) -> bool:
	if world == null:
		return false
	if from.is_equal_approx(to):
		return true
	PerfCounters.los_checks += 1
	PerfCounters.raycasts += 1
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, to, BLOCKER_MASK
	)
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	return hit.is_empty()
