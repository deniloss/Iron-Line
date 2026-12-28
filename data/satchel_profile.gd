class_name SatchelProfile
extends Resource
## Связки гранат как свойство `UnitProfile`: запас, дистанция применения.
## Зарядов может быть несколько; `Unit` хранит остаток в `satchel_charges_left`.

@export var id: StringName = &"satchel"
@export var display_name: String = "Связка гранат"
## Сколько связок у юнита на старте боя.
@export_range(0, 20, 1) var charges: int = 2
## Максимальная дистанция применения, м.
@export_range(0.5, 20.0, 0.5) var use_range: float = 2.5
