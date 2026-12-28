class_name SmokeProfile
extends Resource
## Дымовая граната как свойство `UnitProfile`: запас, дистанция броска и размеры облака.
## Остаток на юните хранится в `Unit.smoke_charges_left`, как и у связок.

@export var id: StringName = &"smoke"
@export var display_name: String = "Дымовая граната"
## Сколько дымовых гранат у юнита на старте боя.
@export_range(0, 20, 1) var charges: int = 1
## Максимальная дистанция броска от юнита до точки на земле, м.
@export_range(1.0, 60.0, 0.5) var throw_range: float = 18.0
## Радиус облака, м.
@export_range(1.0, 20.0, 0.5) var radius: float = 4.0
## Высота облака, м.
@export_range(1.0, 12.0, 0.5) var height: float = 5.0
## Секунд до рассеивания; 0 — облако остаётся до конца матча.
@export_range(0.0, 120.0, 0.5) var duration: float = 18.0
