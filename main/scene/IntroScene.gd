class_name IntroScene
extends Node

##

const DNF_ASSETS := "res://assets/loading/cutscene/"

const FONT_SIZE_TITLE := 48
const FONT_SIZE_SUB := 20
const FONT_SIZE_HINT := 18
const COLOR_GODOT := Color(0.4, 0.6, 0.9)

const SCALE_INIT := 0.0

const TIME_FADE := 1.2
const TIME_SCALE := 1.2

# 开场 BGM：场景各过渡阶段按时长平均切分，BGM 结束即场景结束
const BGM_PATH := "res://assets/kof/kof97_ost.mp3"
const PHASE_COUNT := 2

enum Phase { GODOT, DNF, DONE }

var _current_phase := Phase.GODOT
var _can_skip := false
var _cover: ColorRect = null
var _bgm_length: float = 0.0

var _loading_paths: Array[String] = []
var _loading_loaded := false


func _ready() -> void:
	_start_bgm()

	_cover = ColorRect.new()
	_cover.color = Color.BLACK
	_cover.size = r.windowSize()
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)

	# Collect loading screen paths in background
	_collect_loading_screens()

	_show_hint()
	_run_sequence()

	await get_tree().create_timer(0.5).timeout
	_can_skip = true


func _start_bgm() -> void:
	_bgm_length = AudioManager.play_bgm_once(BGM_PATH)
	if _bgm_length < 0.0:
		push_warning("Intro: BGM 加载失败 " + BGM_PATH)
		_bgm_length = 0.0
		return
	# BGM 自然播完即结束场景（兜底；正常流程由序列计时驱动）
	if not AudioManager.bgm_player.finished.is_connected(_go_next):
		AudioManager.bgm_player.finished.connect(_go_next)


func _input(event: InputEvent) -> void:
	if not _can_skip:
		return
	if _current_phase == Phase.DONE:
		return
	if event is InputEventKey and event.pressed:
		_go_next()
	if event is InputEventMouseButton and event.pressed:
		_go_next()


# ═══════════════════════════════════════════════════════
# Loading screen collection
# ═══════════════════════════════════════════════════════

func _collect_loading_screens() -> void:
	var dir := DirAccess.open(DNF_ASSETS)
	if not dir:
		push_warning("Intro: 无法打开 " + DNF_ASSETS)
		return

	# Find the subdirectory containing "loading" (e.g. "历代版本loading登陆图")
	var loading_dir := ""
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if dir.current_is_dir() and f.to_lower().contains("loading"):
			loading_dir = DNF_ASSETS.path_join(f) + "/"
			break
		f = dir.get_next()
	dir.list_dir_end()

	if loading_dir.is_empty():
		push_warning("Intro: 未找到loading图目录，尝试扫描所有子目录")
		# Fallback: scan all subdirectories recursively
		_walk_dir(DNF_ASSETS, _loading_paths)
	else:
		_walk_dir(loading_dir, _loading_paths)

	_loading_loaded = true
	print("Intro: 收集到 ", _loading_paths.size(), " 张历代版本 loading 图")


func _walk_dir(path: String, result: Array[String]) -> void:
	var dir := DirAccess.open(path)
	if not dir:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		var full := path.path_join(entry)
		if dir.current_is_dir():
			_walk_dir(full + "/", result)
		elif entry.ends_with(".png") or entry.ends_with(".jpg"):
			result.append(full)
		entry = dir.get_next()
	dir.list_dir_end()


# ═══════════════════════════════════════════════════════
# Sequence
# ═══════════════════════════════════════════════════════

func _run_sequence() -> void:
	# 各过渡阶段平均切分 BGM 时长；阶段流程不变，停留时间按阶段总时长动态扣除
	var bgm_length: float = 20.0 if _bgm_length <= 0.0 else _bgm_length
	var phase_dur := bgm_length / float(PHASE_COUNT)

	# ── Godot Engine ──
	_build_godot()
	await _fade_from_black()
	_animate_scale("godot_title", "godot_sub")
	await get_tree().create_timer(phase_dur - TIME_FADE * 2.0).timeout
	await _fade_to_black()

	if _current_phase == Phase.DONE:
		return

	# ── DNF Loading Screen ──
	_clear()
	_build_loading()
	await _fade_from_black()
	# Static display — no animation, same duration as before
	await get_tree().create_timer(phase_dur - TIME_FADE).timeout

	_go_next()


# ═══════════════════════════════════════════════════════
# Phase builders
# ═══════════════════════════════════════════════════════

func _build_godot() -> void:
	_current_phase = Phase.GODOT
	var screen := r.windowSize()
	var cx := screen.x / 2
	var cy := screen.y / 2

	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.08, 0.1)
	bg.size = screen
	add_child(bg)

	var engine_ver: String = ProjectSettings.get_setting("application/config/version", "")
	if engine_ver.is_empty():
		engine_ver = Engine.get_version_info().string

	var label := Label.new()
	label.name = "godot_title"
	label.text = "Godot Engine " + engine_ver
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


func _build_loading() -> void:
	_current_phase = Phase.DNF
	var screen := r.windowSize()

	# Pick a random loading screen
	var path := _pick_random_loading()
	var img := Image.new()
	if path.is_empty() or img.load(path) != OK:
		# Fallback: solid black
		var bg := ColorRect.new()
		bg.color = Color(0, 0, 0)
		bg.size = screen
		add_child(bg)
		return

	var tex := ImageTexture.create_from_image(img)

	var spr := Sprite2D.new()
	spr.texture = tex
	spr.centered = true
	spr.position = screen / 2
	add_child(spr)


func _pick_random_loading() -> String:
	if _loading_paths.is_empty():
		return ""
	return _loading_paths[randi() % _loading_paths.size()]


# ═══════════════════════════════════════════════════════
# Shared helpers
# ═══════════════════════════════════════════════════════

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

	SceneManager.goto(preload("res://main/scene/MainMenuScene.gd").new(), "main_menu")


func _clear() -> void:
	for child in get_children():
		if child == _cover or child.name == "hint_layer":
			continue
		child.queue_free()
