class_name CoverPoint
extends RefCounted
## M8: авторская точка укрытия (бруствер, воронка, окоп) или вырытый окоп.
## Чистые данные и математика: не знают про UI, камеру и сцены.
## Сектор: нормаль смотрит ОТ укрытия к угрозе; фланговый огонь укрытие не режет.

enum Kind { BREASTWORK, CRATER, TRENCH, ENTRENCHED, RUBBLE }

var id: int = 0
var kind: Kind = Kind.BREASTWORK
var position: Vector3 = Vector3.ZERO
## Горизонтальная нормаль «от укрытия к угрозе».
var normal: Vector3 = Vector3.FORWARD
## Качество укрытия 0..1 (см. CoverSystem).
var quality: float = 0.60
## Сколько бойцов вмещает точка (для поиска свободного укрытия).
var capacity: int = 2
## Радиус зоны «в укрытии», м.
var radius: float = 0.90
## Половина угла сектора защиты, градусы.
var half_angle_degrees: float = 60.0
## Остаётся на карте после ухода бойца (окоп). Снимается только лимитом реестра.
var persistent: bool = true


func covers_point(point: Vector3) -> bool:
	var offset: Vector3 = point - position
	offset.y = 0.0
	return offset.length() <= radius


## Защита от угрозы в точке `threat` (горизонтальное направление): 0..quality.
func protection_from(threat: Vector3) -> float:
	var to_threat: Vector3 = threat - position
	to_threat.y = 0.0
	if to_threat.length_squared() < 0.0001:
		return quality
	var direction: Vector3 = to_threat.normalized()
	var normal_flat: Vector3 = Vector3(normal.x, 0.0, normal.z)
	if normal_flat.length_squared() < 0.0001:
		return quality
	var angle: float = rad_to_deg(acos(clampf(normal_flat.normalized().dot(direction), -1.0, 1.0)))
	if angle >= 90.0:
		return 0.0
	if angle <= half_angle_degrees:
		return quality
	return quality * (1.0 - (angle - half_angle_degrees) / (90.0 - half_angle_degrees))


func distance_to(point: Vector3) -> float:
	var offset: Vector3 = point - position
	offset.y = 0.0
	return offset.length()
