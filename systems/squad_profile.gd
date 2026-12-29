class_name SquadProfile
extends Resource
## Данные типа отряда S1: имя, род войск, состав (повторы профиля = несколько бойцов
## одной роли), шаг сетки построения и зазор маршрута якоря от стен.
## Чистые данные: не знают про сцену, выделение и бой.

enum Kind { INFANTRY, VEHICLE, GUN }

@export var id: StringName = &"squad"
@export var display_name: String = ""
@export var kind: Kind = Kind.INFANTRY
## Состав отряда. Один и тот же профиль можно повторить: это несколько бойцов роли.
@export var members: Array[UnitProfile] = []
## Шаг сетки построения, м.
@export_range(0.5, 10.0, 0.1) var spacing: float = 1.8
## Зазор маршрута якоря от стен, м.
@export_range(0.0, 8.0, 0.1) var route_clearance: float = 1.6


## Сколько бойцов в полном составе отряда.
func get_initial_count() -> int:
	return members.size()
