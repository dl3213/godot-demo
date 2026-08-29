@tool
extends Node2D

@export var boundary_width: float = 1066.0
@export var boundary_color: Color = Color(1, 0.8, 0, 0.85)

func _ready() -> void:
	z_index = 100
	z_as_relative = false
	queue_redraw()

func _draw() -> void:
	if not Engine.is_editor_hint():
		return

	var half_w := boundary_width / 2.0
	var c := boundary_color

	var bar_h := 6.0
	draw_rect(Rect2(Vector2(-half_w, -bar_h * 0.5), Vector2(boundary_width, bar_h)), c)

	var dash_len := 24.0
	var gap := 12.0
	var x := -half_w
	while x < half_w:
		var end: float = min(x + dash_len, half_w)
		draw_rect(Rect2(Vector2(x, -bar_h * 0.5 - 6.0), Vector2(end - x, 2.0)), c)
		x += dash_len + gap

	var tick_h := 14.0
	var tick_w := 8.0
	var lw := 3.0
	draw_line(Vector2(-half_w - tick_w, -tick_h), Vector2(-half_w, 0.0), c, lw)
	draw_line(Vector2(half_w + tick_w, -tick_h), Vector2(half_w, 0.0), c, lw)

	draw_boundary_text(c, half_w, bar_h)

func draw_boundary_text(c: Color, half_w: float, bar_h: float) -> void:
	var font := ThemeDB.fallback_font
	if not font:
		return
	var label := "walk_area"
	var fs := ThemeDB.fallback_font_size
	var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var pos := Vector2(-text_size.x * 0.5, -bar_h * 0.5 - 12.0)
	draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)

func get_boundary_y() -> float:
	return global_position.y
