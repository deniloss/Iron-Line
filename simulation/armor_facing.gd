class_name ArmorFacing
extends RefCounted
## Сектора брони танка M3: чистая математика, не зависящая от UI и камеры.
## 0° — огонь прямо в лоб, 90° — в борт, 180° — в корму.
## Броня и пробитие — числовые уровни (условные очки): оружие пробивает зону,
## если его `penetration` не ниже запаса брони этой зоны.
## Борт и корма с шансом `track_hit_chance` задевают гусеницы и обездвиживают танк.

enum Zone { FRONT, SIDE, REAR, TRACKS }

const FRONT_HALF_ANGLE: float = 60.0
const REAR_HALF_ANGLE: float = 60.0
## Рикошет при пробитии лба танка: даже пробивший лоб снаряд с шансом 25% уходит
## в рикошет и не наносит урон. Процент зафиксирован в коде (не выносится в инспектор),
## чтобы баланс полевой пушки не зависел от настроек каждого танка.
const FRONT_RICOCHET_CHANCE: float = 0.25


## Угол между направлением «вперёд» танка и направлением на стрелка, 0..180°.
static func angle_from_front(forward: Vector3, to_attacker: Vector3) -> float:
	var flat_forward: Vector3 = Vector3(forward.x, 0.0, forward.z)
	var flat_attacker: Vector3 = Vector3(to_attacker.x, 0.0, to_attacker.z)
	if flat_forward.length_squared() < 0.000001 or flat_attacker.length_squared() < 0.000001:
		return 0.0
	return rad_to_deg(flat_forward.angle_to(flat_attacker))


## Зона корпуса без учёта гусениц: фронт, борт или корма.
static func band_for_angle(angle_degrees: float) -> int:
	var angle: float = absf(fposmod(angle_degrees, 360.0))
	if angle > 180.0:
		angle = 360.0 - angle
	if angle <= FRONT_HALF_ANGLE:
		return Zone.FRONT
	if angle >= 180.0 - REAR_HALF_ANGLE:
		return Zone.REAR
	return Zone.SIDE


## Итоговая зона попадания с учётом броска `roll` (0..1): борт/корма могут задеть гусеницы.
## `roll = 1.0` — гусеницы не задеты; бросок 0.0 при шансе > 0 даёт TRACKS.
static func resolve_zone(
	forward: Vector3, to_attacker: Vector3, armor: ArmorProfile, roll: float = 1.0
) -> int:
	var band: int = band_for_angle(angle_from_front(forward, to_attacker))
	if band == Zone.FRONT:
		return Zone.FRONT
	if armor != null and roll < armor.track_hit_chance:
		return Zone.TRACKS
	return band


## Запас брони зоны (в тех же условных очках, что и `WeaponProfile.penetration`).
static func armor_value(zone: int, armor: ArmorProfile) -> float:
	if armor == null:
		return 0.0
	match zone:
		Zone.FRONT:
			return armor.front_armor
		Zone.SIDE:
			return armor.side_armor
		Zone.REAR:
			return armor.rear_armor
		Zone.TRACKS:
			return armor.tracks_armor
	return 0.0


## Пробивает ли оружие броню зоны: `penetration >= armor_value(zone)`.
static func is_penetrated(zone: int, armor: ArmorProfile, penetration: float) -> bool:
	if armor == null:
		return true
	return penetration >= armor_value(zone, armor)


## Итоговая проверка рикошета.
## 1) Если броня зоны не пробита — рикошет всегда.
## 2) Если пробит лоб — добавляется жёсткий шанс FRONT_RICOCHET_CHANCE (25%).
##    В борт и корму дополнительной вероятности рикошета нет.
## `roll` — тот же бросок 0..1, что используется для проверки гусениц.
static func is_ricochet(zone: int, armor: ArmorProfile, penetration: float, roll: float) -> bool:
	if armor == null:
		return false
	if not is_penetrated(zone, armor, penetration):
		return true
	if zone == Zone.FRONT and roll < FRONT_RICOCHET_CHANCE:
		return true
	return false
