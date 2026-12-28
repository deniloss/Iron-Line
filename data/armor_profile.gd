class_name ArmorProfile
extends Resource
## Броня танка M3: множители урона по зонам и шанс задеть гусеницы.
## Чистые данные: не зависят от сцены, UI и камеры.

@export_group("Корпус")
## Запас брони лба: оружие с penetration ниже этого значения не пробивает.
@export var front_armor: float = 80.0
## Запас брони борта.
@export var side_armor: float = 35.0
## Запас брони кормы.
@export var rear_armor: float = 20.0

@export_group("Гусеницы")
## Запас брони гусениц: если пробитие ниже, гусеницы не повреждаются.
@export var tracks_armor: float = 15.0
## Шанс, что попадание в борт или корму задело гусеницы (0–1).
@export_range(0.0, 1.0, 0.01) var track_hit_chance: float = 0.35
