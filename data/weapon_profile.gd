class_name WeaponProfile
extends Resource
## Данные оружия M2: урон, темп, дальность, точность и подавление за выстрел.
## Чистые данные: не зависят от сцены, UI и камеры.

@export var id: StringName = &"weapon"
@export var display_name: String = ""
@export var damage: float = 10.0
## Секунд между выстрелами.
@export var shot_interval: float = 1.0
@export var fire_range: float = 20.0
## Базовая вероятность попадания без подавления (0–1).
@export_range(0.0, 1.0, 0.01) var hit_chance: float = 0.5
## Подавление цели за каждый выстрел, независимо от попадания.
@export var suppression: float = 5.0
## Уровень пробития: сравнивается с бронёй зоны. Пробивает, если не ниже брони.
@export var penetration: float = 0.0
