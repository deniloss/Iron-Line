extends SceneTree
## Запуск генератора карты «WW1 Trench» без редактора:
##
##   <Godot> --headless --path "C:/Users/User/Documents/Iron Line" \
##           --script res://tools/ww1_map_generator.gd
##
## Пересобирает детерминированно: `terrain_data_ww1/`, `generated/ww1_wire.res`,
## `generated/ww1_sandbags.res`, `generated/ww1_terrain_assets.tres` и
## `scenes/arenas/WW1Map.tscn`. Логика — в `tools/ww1_map_generator.gd`.

func _init() -> void:
	var script: GDScript = load("res://tools/ww1_map_generator.gd")
	var generator: RefCounted = script.new()
	generator.call("generate", root)
	print(generator.call("report"))
	quit()
