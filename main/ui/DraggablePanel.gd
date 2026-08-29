class_name DraggablePanel extends TextureRect
## 可拖拽面板：按住左键拖动，松开停住。挂载在 CanvasLayer 下的 UI 面板上。

var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = event.global_position - global_position
		else:
			_dragging = false
	elif _dragging and event is InputEventMouseMotion:
		global_position = event.global_position - _drag_offset
