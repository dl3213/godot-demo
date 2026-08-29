@tool
class_name ClsnBox
extends Node2D
## MUGEN Clsn 判定盒可视化节点（hitbox 节点）。
## 红 = Clsn1 攻击盒，绿 = Clsn2 受击盒（MUGEN 坐标，y 向下）。

var clsn1: Array = []
var clsn2: Array = []
var box_scale := Vector2.ONE


## 更新当前帧 Clsn 并重绘。
func set_clsn(c1: Array, c2: Array, scale_factor: Vector2 = Vector2.ONE) -> void:
	clsn1 = c1
	clsn2 = c2
	box_scale = scale_factor
	queue_redraw()


func _draw() -> void:
	_draw_boxes(clsn1, Color(1.0, 0.2, 0.2, 0.6), 1.5)   # 攻击盒红
	_draw_boxes(clsn2, Color(0.2, 1.0, 0.3, 0.6), 1.5)   # 受击盒绿


func _draw_boxes(boxes: Array, color: Color, width: float) -> void:
	for box: Array in boxes:
		if box.size() < 4:
			continue
		var rect := Rect2(
			Vector2(box[0], box[1]) * box_scale,
			Vector2(box[2] - box[0], box[3] - box[1]) * box_scale
		)
		draw_rect(rect, color, false, width)
