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
	NavigationServer3D.map_force_update(get_world_3d().navigation_map)
