class_name PerfCounters
extends RefCounted
## Счётчики горячих путей для замеров M5. Статические: без автозагрузчика и сигналов,
## инкремент стоит один `+= 1`. Сбрасываются перед окном замера и читаются snapshot().

static var los_checks: int = 0
static var raycasts: int = 0
static var target_scans: int = 0
static var candidate_checks: int = 0
static var engage_checks: int = 0
static var path_builds: int = 0
static var path_points: int = 0
## M8: «низкие лучи» укрытия и обращения к CoverIndex/поиску укрытия.
static var cover_rays: int = 0
static var cover_queries: int = 0


static func reset() -> void:
	los_checks = 0
	raycasts = 0
	target_scans = 0
	candidate_checks = 0
	engage_checks = 0
	path_builds = 0
	path_points = 0
	cover_rays = 0
	cover_queries = 0


static func snapshot() -> Dictionary:
	return {
		"los_checks": los_checks,
		"raycasts": raycasts,
		"target_scans": target_scans,
		"candidate_checks": candidate_checks,
		"engage_checks": engage_checks,
		"path_builds": path_builds,
		"path_points": path_points,
		"cover_rays": cover_rays,
		"cover_queries": cover_queries,
	}
