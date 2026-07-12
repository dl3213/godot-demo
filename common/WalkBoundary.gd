@tool
extends Node2D
## 城镇场景行走边界线
## 上边是墙壁/远景（不可行走），下边是行走区域
## 在编辑器中拖动此节点即可调整边界位置
## 该线仅在编辑器中可见，运行时自动隐藏

@export var boundary_width: float = 1066.0
@export var boundary_color: Color = Color(1, 0.8, 0, 0.85)

func _ready() -> void:
	z_index = 100
	z_as_relative = false
	queue_redraw()

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	
	var half_w := boundary_width / 2
	var c := boundary_color
	
	# 粗实心条（6px 高），确保无论如何都能看到
	var bar_h := 6.0
	draw_rect(Rect2(Vector2(-half_w, -bar_h / 2), Vector2(boundary_width, bar_h)), c)
	
	# 上方虚线辅助线
	var dash_len := 24.0
	var gap := 12.0
	var x := -half_w
	while x < half_w:
		var end := min(x + dash_len, half_w)
		draw_rect(Rect2(Vector2(x, -bar_h / 2 - 6), Vector2(end - x, 2)), c)
		x += dash_len + gap
	
	# 左右端部标记（L 形）
	var tick_h := 14.0
	var tick_w := 8.0
	var lw := 3.0
	draw_line(Vector2(-half_w - tick_w, -tick_h), Vector2(-half_w, 0), c, lw)
	draw_line(Vector2(half_w + tick_w, -tick_h), Vector2(half_w, 0), c, lw)
	
	# "▼ 行走区域" 文字
	var font := ThemeDB.fallback_font
	if font:
		var label := "▼ 行走区域"
		var fs := ThemeDB.fallback_font_size
		var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(font, Vector2(-text_size.x / 2, -bar_h / 2 - 12), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)

## 获取边界的全局 Y 坐标
func get_boundary_y() -> float:
	return global_position.y
