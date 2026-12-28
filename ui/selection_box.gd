extends Control
## Рамка выделения. Узел сам входит в группу `selection_box`, контроллер находит его по группе.
## Работает на паузе, мышь не перехватывает.

const GROUP_SELECTION_BOX: StringName = &"selection_box"

@export var fill_color: Color = Color(0.85, 0.9, 1.0, 0.12)
@export var border_color: Color = Color(0.85, 0.9, 1.0, 0.75)
@export var border_width: float = 2.0

var _rect: Rect2 = Rect2()
var _active: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group(GROUP_SELECTION_BOX)
	visible = false


func show_rect(from: Vector2, to: Vector2) -> void:
	_rect = Rect2(from, to - from).abs()
	_active = true
	visible = true
	queue_redraw()


func hide_rect() -> void:
	_active = false
	visible = false


func _draw() -> void:
	if not _active:
		return
	draw_rect(_rect, fill_color, true)
	draw_rect(_rect, border_color, false, border_width)
