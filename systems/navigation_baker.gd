class_name NavigationBaker
extends NavigationRegion3D
## Печёт навигационную сетку при старте, чтобы арену не приходилось печь вручную.
## Источник геометрии — узлы в группе `navmesh_source` (земля и препятствия).

@export var bake_on_ready: bool = true


func _ready() -> void:
	if not bake_on_ready:
		return
	await get_tree().process_frame
	bake_navigation_mesh(false)
	var map: RID = get_world_3d().navigation_map
	NavigationServer3D.map_force_update(map)
	# Если сцену добавили посреди кадра (тесты, рестарт), первый bake может
	# не дойти до карты навигации. Через два физических кадра повторно отдаём
	# ту же сетку региону — карта подхватывает её и маршруты начинают считаться.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	navigation_mesh = navigation_mesh
	NavigationServer3D.map_force_update(map)
