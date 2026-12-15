extends Node2D
## 项目换弹特效，时间与角色动作共用，不生成物理对象或额外命中。

var _progress: float


func advance(progress: float) -> void:
	_progress = progress
	queue_redraw()


func _draw() -> void:
	_draw_drop(_progress - 0.18, Vector2(-12, -42), -1.0)
	_draw_drop(_progress - 0.24, Vector2(18, -51), 1.0)


func _draw_drop(age: float, origin: Vector2, side: float) -> void:
	if age < 0.0 or age >= 0.68:
		return
	var fall := minf(age / 0.33, 1.0)
	var bounce := clampf((age - 0.33) / 0.17, 0.0, 1.0)
	var x := origin.x + side * (fall * 25.0 + bounce * 7.0)
	var y := lerpf(origin.y, -3.0, fall * fall) - 20.0 * bounce * (1.0 - bounce)
	var alpha := 1.0 - smoothstep(0.52, 0.68, age)
	draw_set_transform(Vector2(x, y).round(), side * (fall * PI + bounce * PI * 0.5))
	draw_rect(Rect2(-3, -6, 6, 12), Color(0.07, 0.04, 0.1, alpha))
	draw_rect(Rect2(-2, -5, 3, 9), Color(0.32, 0.29, 0.38, alpha))
	draw_rect(Rect2(-2, -5, 1, 8), Color(0.66, 0.59, 0.66, alpha))
	draw_rect(Rect2(-2, 3, 4, 1), Color(1.0, 0.73, 0.25, alpha))
