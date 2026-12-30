class_name UnitProfile
extends Resource
## Данные юнита M2: здоровье, скорость, оружие, дальность видимости и восстановление подавления.
## Чистые данные: не зависят от сцены, UI и камеры.

@export var id: StringName = &"unit"
@export var display_name: String = ""
@export var max_health: float = 100.0
@export var move_speed: float = 4.0
@export var weapon: WeaponProfile
## Дальность видимости вражеских юнитов, м. Влияет на выбор цели и радиус круга при выделении.
@export_range(1.0, 100.0, 0.5) var sight_range: float = 18.0
## Секунд без нового подавления до начала восстановления.
@export var suppression_recovery_delay: float = 2.5
## Единиц подавления в секунду после задержки.
@export var suppression_recovery_rate: float = 8.0

@export_group("Броня")
## `null` — юнит небронированный; у танка — ArmorProfile.
@export var armor: ArmorProfile

@export_group("Связки гранат")
## `null` — связок нет. Иначе заряды, дистанция применения и их остаток.
@export var satchel: SatchelProfile

@export_group("Дым")
## `null` — дымовых гранат нет. Иначе заряды, дальность броска и размеры облака.
@export var smoke: SmokeProfile

@export_group("Медик")
## Сколько комплектов лечения у медика на старте боя. 0 — юнит не медик.
@export_range(0, 20, 1) var medic_charges: int = 0

@export_group("Окапывание (M8)")
## Есть ли лопата: пехота с лопатой роет окоп, простояв без приказа IDLE_BEFORE_DIG.
@export var has_shovel: bool = false
## Скорость окапывания: 1.0 — полный окоп за 25 с; 0 — не копает.
@export_range(0.0, 4.0, 0.05) var entrench_rate: float = 1.0

@export_group("Сектор обстрела")
## Скорость доводки на цель, град/с. 0 — без доводки.
@export var turn_speed_degrees: float = 0.0
## Полный угол сектора обстрела, градусы. 360 — стрелять можно в любую сторону.
@export_range(10.0, 360.0, 1.0) var fire_arc_degrees: float = 360.0
