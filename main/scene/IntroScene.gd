class_name IntroScene
extends Node

## 标题过场场景
##
## 过场 + 渐入渐出 + 缩放：Godot → DNF → 进入首页
## 按任意键跳过（延迟 0.5s 防误触）

const FONT_SIZE_TITLE := 48
const FONT_SIZE_SUB := 20
const FONT_SIZE_HINT := 18
const FONT_SIZE_DNF := 56
const FONT_SIZE_DNF_SUB := 24
const COLOR_GODOT := Color(0.4, 0.6, 0.9)
const COLOR_DNF := Color(0.95, 0.45, 0.15)
const COLOR_DNF_SUB := Color(0.6, 0.6, 0.65)

# 缩放
const SCALE_INIT := 0.0

# 时序（秒）
const TIME_FADE := 1.2
const TIME_SCALE := 1.2
const TIME_GODOT_SHOW := 2.5
const TIME_LOGO_SHOW := 2.5

enum Phase { GODOT, DNF, DONE }

var _current_phase := Phase.GODOT
var _can_skip := false
var _cover: ColorRect = null


func _ready() -> void:
	_cover = ColorRect.new()
	_cover.color = Color.BLACK
	_cover.size = r.windowSize()
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)

	# 跳过提示始终在最上层（CanvasLayer）
	_show_hint()

	_run_sequence()

	# 延迟允许跳过
	await get_tree().create_timer(0.5).timeout
	_can_skip = true


func _input(event: InputEvent) -> void:
	if not _can_skip:
		return
	if _current_phase == Phase.DONE:
		return
	if event is InputEventKey and event.pressed:
		_go_next()
	if event is InputEventMouseButton and event.pressed:
		_go_next()


func _run_sequence() -> void:
	# ── Godot Engine ──
	_build_godot()
	await _fade_from_black()
	_animate_scale("godot_title", "godot_sub")
	await get_tree().create_timer(TIME_GODOT_SHOW).timeout
	await _fade_to_black()

	if _current_phase == Phase.DONE:
		return

	# ── DNF ──
	_clear()
	_build_dnf()
	await _fade_from_black()
	_animate_scale("dnf_title", "dnf_sub")
	await get_tree().create_timer(TIME_LOGO_SHOW).timeout

	_go_next()


## 第 1 屏：Godot
func _build_godot() -> void:
	_current_phase = Phase.GODOT
	var screen := r.windowSize()
	var cx := screen.x / 2
	var cy := screen.y / 2

	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.08, 0.1)
	bg.size = screen
	add_child(bg)

	var label := Label.new()
	label.name = "godot_title"
	label.text = "Godot Engine 4.6"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", FONT_SIZE_TITLE)
	label.add_theme_color_override("font_color", COLOR_GODOT)
	label.size = screen
	label.pivot_offset = Vector2(cx, cy)
	label.scale = Vector2(SCALE_INIT, SCALE_INIT)
	add_child(label)

	var sub := Label.new()
	sub.name = "godot_sub"
	sub.text = "Powered by"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", FONT_SIZE_SUB)
	sub.add_theme_color_override("font_color", Color(0.3, 0.3, 0.35))
	sub.size = Vector2(screen.x, 40)
	sub.position = Vector2(0, cy - 60)
	sub.pivot_offset = Vector2(cx, 20)
	sub.scale = Vector2(SCALE_INIT, SCALE_INIT)
	add_child(sub)


## 第 2 屏：DNF
func _build_dnf() -> void:
	_current_phase = Phase.DNF
	var screen := r.windowSize()
	var cx := screen.x / 2
	var cy := screen.y / 2

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0)
	bg.size = screen
	add_child(bg)

	var title := Label.new()
	title.name = "dnf_title"
	title.text = "DNF"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", FONT_SIZE_DNF)
	title.add_theme_color_override("font_color", COLOR_DNF)
	title.size = screen
	title.pivot_offset = Vector2(cx, cy)
	title.scale = Vector2(SCALE_INIT, SCALE_INIT)
	add_child(title)

	var sub := Label.new()
	sub.name = "dnf_sub"
	sub.text = "Dungeon & Fighter"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", FONT_SIZE_DNF_SUB)
	sub.add_theme_color_override("font_color", COLOR_DNF_SUB)
	sub.size = Vector2(screen.x, 40)
	sub.position = Vector2(0, cy + 60)
	sub.pivot_offset = Vector2(cx, 20)
	sub.scale = Vector2(SCALE_INIT, SCALE_INIT)
	add_child(sub)


## 从小放大动画
func _animate_scale(name_main: String, name_sub: String) -> void:
	var tween := create_tween().set_parallel(true)
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_BACK)

	var a := get_node_or_null(name_main)
	var b := get_node_or_null(name_sub)
	if a:
		tween.tween_property(a, "scale", Vector2(1.0, 1.0), TIME_SCALE)
	if b:
		tween.tween_property(b, "scale", Vector2(1.0, 1.0), TIME_SCALE)


## 跳过提示 - 用 CanvasLayer 确保在最上层
func _show_hint() -> void:
	var screen := r.windowSize()
	var layer := CanvasLayer.new()
	layer.name = "hint_layer"
	layer.layer = 10
	add_child(layer)

	var hint := Label.new()
	hint.name = "hint"
	hint.text = "按任意键继续"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hint.size = Vector2(screen.x, 40)
	hint.position = Vector2(0, screen.y - 80)
	layer.add_child(hint)

	var tween := create_tween()
	tween.set_loops(-1)
	tween.tween_property(hint, "modulate:a", 0.3, 1.2)
	tween.tween_property(hint, "modulate:a", 1.0, 1.2)


func _fade_from_black() -> void:
	_cover.color = Color(0, 0, 0, 1)
	var tween := create_tween()
	tween.tween_property(_cover, "color:a", 0.0, TIME_FADE)
	await tween.finished


func _fade_to_black() -> void:
	_cover.color = Color(0, 0, 0, 0)
	var tween := create_tween()
	tween.tween_property(_cover, "color:a", 1.0, TIME_FADE)
	await tween.finished


func _go_next() -> void:
	if _current_phase == Phase.DONE:
		return
	_current_phase = Phase.DONE

	SceneManager.instance.goto(preload("res://main/scene/MainMenuScene.gd").new(), "main_menu")


func _clear() -> void:
	for child in get_children():
		if child == _cover or child.name == "hint_layer":
			continue
		child.queue_free()
