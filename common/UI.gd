class_name UI

static var instance: UI = null

# 常量（Intro 动画用，暂时注释保留）
#const INTRO_FRAMES_DIR := "res://assets/loading/intro/frames/"
#const INTRO_REVIEW_DIR := "res://assets/loading/intro/review_grade/"
#const INTRO_BASE_W := 800
#const INTRO_BASE_H := 600


static func _initialize() -> void:
	log.info("UI 初始化完成")
	instance = UI.new()


func loadMenu(node: Node) -> Node:
	var parent = Node.new()
	parent.name = "mainBox"

# ===== 背景图 & Intro 动画（暂时注释） =====
#	# 静态背景图
#	var bg := TextureRect.new()
#	bg.name = "bg"
#	bg.texture = load("res://assets/loading/intro/background.png")
#	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
#	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
#	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
#	parent.add_child(bg)
#
#	# DNF Intro 动画层
#	var intro_layer = CanvasLayer.new()
#	intro_layer.name = "introBackground"
#	parent.add_child(intro_layer)
#
#	var screen_size = r.windowSize()
#	var scale_f: float = minf(screen_size.x / INTRO_BASE_W, screen_size.y / INTRO_BASE_H)
#	var ox: float = (screen_size.x - INTRO_BASE_W * scale_f) / 2
#	var oy: float = (screen_size.y - INTRO_BASE_H * scale_f) / 2
#
#	var s = {}
#	s["bg"]     = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0000.png", 0, 0, scale_f, ox, oy)
#	s["smog"]   = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0004.png", 200, 120, scale_f, ox, oy)
#	s["logo02"] = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0002.png", -133, -89, scale_f, ox, oy)
#	s["logo"]   = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0001.png", -4, 13, scale_f, ox, oy)
#	s["brush"]  = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0005.png", 130, 200, scale_f, ox, oy)
#	s["grade"]  = _intro_sprite(intro_layer, INTRO_REVIEW_DIR + "0003.png", 4, -4, scale_f, ox, oy)
#	s["flash1"] = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0009.png", 227, 204, scale_f, ox, oy)
#	s["flash2"] = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0010.png", 227, 204, scale_f, ox, oy)
#	s["flash3"] = _intro_sprite(intro_layer, INTRO_FRAMES_DIR + "0011.png", 227, 204, scale_f, ox, oy)
#
#	# 先挂场景树（Intro 动画的精灵必须在场景树中才能被 Tween 驱动）
#	Global.instance.main.add_child(parent)
#
#	# 启动 Intro 动画
#	_intro_animate(s, func():
#		var tween = Global.instance.main.get_tree().create_tween()
#		tween.tween_property(btnBox, "modulate", Color(1, 1, 1, 1), 0.8)
#	)
#	return parent

	# ===== 菜单 UI =====
	var screen_size = r.windowSize()
	var ui = Control.new()
	ui.size = screen_size
	ui.position = Vector2(0, 0)
	parent.add_child(ui)

	var btnBox = VBoxContainer.new()
	btnBox.alignment = BoxContainer.ALIGNMENT_CENTER
	btnBox.size = screen_size / 4
	btnBox.position = Vector2(screen_size.x/2 - btnBox.size.x/2, screen_size.y - btnBox.size.y)
	ui.add_child(btnBox)

	# 开始按钮
	var startBtn = Button.new()
	startBtn.text = "start"
	startBtn.size = Vector2(100, 100)
	startBtn.pressed.connect(_on_start_button_pressed.bind(startBtn))
	btnBox.add_child(startBtn)

	# 设置按钮
	var optionBtn = Button.new()
	optionBtn.text = "option"
	optionBtn.pressed.connect(option_btn_pressed)
	btnBox.add_child(optionBtn)

	# 退出按钮
	var quitBtn = Button.new()
	quitBtn.text = "quit"
	quitBtn.pressed.connect(_on_quit_pressed)
	btnBox.add_child(quitBtn)

	# 切换边框按钮
	var borderBtn = Button.new()
	borderBtn.text = "切换边框"
	borderBtn.pressed.connect(_on_button_pressed)
	btnBox.add_child(borderBtn)

	Global.instance.main.add_child(parent)
	return parent


# ============================================================
# Intro 辅助（暂时注释）
# ============================================================

#func _intro_sprite(parent: Node, tex_path: String,
#		ani_x: int, ani_y: int,
#		scale_f: float, ox: float, oy: float) -> Sprite2D:
#	var tex = _intro_load_tex(tex_path)
#	var s := Sprite2D.new()
#	s.texture = tex
#	s.centered = false
#	s.position = Vector2(ox + ani_x * scale_f, oy + ani_y * scale_f)
#	s.scale = Vector2(scale_f, scale_f)
#	s.modulate = Color(1, 1, 1, 0)
#	parent.add_child(s)
#	return s
#
#
#static func _intro_load_tex(path: String) -> Texture2D:
#	var img := Image.new()
#	var err := img.load(path)
#	if err != OK:
#		push_error("Intro: 无法加载 ", path, " err=", err)
#		var fb := Image.create(64, 64, false, Image.FORMAT_RGBA8)
#		fb.fill(Color(0, 0, 0))
#		return ImageTexture.create_from_image(fb)
#	return ImageTexture.create_from_image(img)
#
#
#func _intro_ani_frame(spr: Sprite2D, x: int, y: int, sx: float, sy: float, a: float) -> void:
#	var ss: Vector2 = r.windowSize()
#	var sc: float = minf(ss.x / INTRO_BASE_W, ss.y / INTRO_BASE_H)
#	var ox: float = (ss.x - INTRO_BASE_W * sc) / 2
#	var oy: float = (ss.y - INTRO_BASE_H * sc) / 2
#	spr.position = Vector2(ox + x * sc, oy + y * sc)
#	spr.scale = Vector2(sx * sc, sy * sc)
#	spr.modulate.a = a
#
#
#func _intro_animate(s: Dictionary, on_finished: Callable) -> void:
#	var tree = Global.instance.main.get_tree()
#	var t: Tween = tree.create_tween()
#	t.set_parallel(false)
#	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
#
#	# 按任意键跳过 Intro 动画 (约20s)
#	var poll_stop := false
#	var poll := func():
#		await tree.create_timer(0.5).timeout
#		while not poll_stop:
#			if Input.is_anything_pressed():
#				poll_stop = true
#				t.kill()
#				on_finished.call()
#				return
#			await tree.create_timer(0.05).timeout
#	poll.call()
#
#	# base.ani: 背景
#	var bg: Sprite2D = s["bg"]
#	t.tween_property(bg, "modulate:a", 1.0, 0.0)
#	t.tween_interval(4.4)
#	t.tween_property(bg, "modulate:a", 0.0, 0.3)
#	t.tween_property(bg, "modulate:a", 0.0, 0.3)
#
#	# smog.ani: 烟雾
#	var smog: Sprite2D = s["smog"]
#	t.tween_interval(0.45)
#	t.tween_property(smog, "modulate:a", 0.0, 0.0)
#	t.tween_callback(func(): _intro_ani_frame(smog, 300, 195, 0.8, 0.8, 1.0)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(smog, 140, 80, 1.2, 1.2, 0.8)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(smog, 80, 20, 1.5, 1.5, 0.4)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(smog, 35, 0, 1.8, 1.8, 0.2)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(smog, 10, -30, 2.0, 2.0, 0.0)).set_delay(0.1)
#
#	# logo02.ani: 副标题
#	var l2: Sprite2D = s["logo02"]
#	t.tween_interval(0.1)
#	t.tween_callback(func(): _intro_ani_frame(l2, -133, -89, 3, 3, 0.0)).set_delay(0.0)
#	t.tween_callback(func(): _intro_ani_frame(l2, -196, -128, 2, 2, 0.8)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(l2, -128, -76, 1.5, 1.5, 0.88)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(l2, -65, -22, 1.2, 1.2, 1.0)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(l2, -2, 32, 1.0, 1.0, 0.6)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(l2, -1, 35, 1.0, 1.0, 0.2)).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(l2, -2, 35, 1.0, 1.0, 0.0)).set_delay(0.2)
#
#	var flash_names := ["flash1", "flash2", "flash3"]
#	for fn in flash_names:
#		var f: Sprite2D = s[fn]
#		t.tween_callback(func(): f.show()).set_delay(0.1)
#		t.tween_callback(func(): _intro_ani_frame(f, 227, 204, 1.0, 1.0, 1.0)).set_delay(0.0)
#	t.tween_callback(func(): _intro_ani_frame(s["flash3"], -400, -600, 1.0, 1.0, 0.0)).set_delay(0.08)
#
#	var logo: Sprite2D = s["logo"]
#	t.tween_interval(0.4)
#	t.tween_callback(func():
#		logo.texture = _intro_load_tex(INTRO_FRAMES_DIR + "0003.png")
#		_intro_ani_frame(logo, 234, 209, 0.98, 0.98, 1.0)
#	).set_delay(0.1)
#	t.tween_callback(func(): _intro_ani_frame(logo, 227, 204, 1.0, 1.0, 1.0)).set_delay(0.8)
#	t.tween_interval(0.6)
#	var alphas := [205, 155, 100, 50, 0]
#	for a in alphas:
#		var af = a / 255.0
#		t.tween_callback(func(): logo.modulate.a = af).set_delay(0.1)
#
#	var brush: Sprite2D = s["brush"]
#	t.tween_interval(2.5)
#	t.tween_callback(func():
#		brush.texture = _intro_load_tex(INTRO_FRAMES_DIR + "0006.png")
#		brush.modulate.a = 0.8
#	).set_delay(0.08)
#	t.tween_callback(func():
#		brush.texture = _intro_load_tex(INTRO_FRAMES_DIR + "0007.png")
#	).set_delay(0.08)
#	t.tween_callback(func():
#		brush.texture = _intro_load_tex(INTRO_FRAMES_DIR + "0008.png")
#	).set_delay(0.08)
#	t.tween_interval(0.2 + 1.46)
#	t.tween_callback(func(): brush.modulate.a = 0.5).set_delay(0.2)
#	t.tween_callback(func(): brush.modulate.a = 0.0).set_delay(0.2)
#
#	var grade: Sprite2D = s["grade"]
#	t.tween_interval(2.7)
#	t.tween_property(grade, "modulate:a", 1.0, 0.4)
#	t.tween_interval(1.3)
#	t.tween_property(grade, "modulate:a", 0.0, 0.6)
#
#	t.tween_callback(func(): poll_stop = true)
#	t.tween_callback(on_finished).set_delay(0.5)


# ============================================================
# 按钮回调
# ============================================================

func _on_button_pressed():
	var current_state = DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, not current_state)
	GameWindow.instance.default()
	print("无边框模式: ", not current_state)


func _on_start_button_pressed(btn: Button):
	btn.text = "Loading..."
	btn.disabled = true

	var path := "res://main/npc/Nancy Lee/Nancy Lee.tscn"
	ResourceLoader.load_threaded_request(path)

	# 等待异步加载完成
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.ThreadLoadStatus.THREAD_LOAD_IN_PROGRESS:
		await Global.instance.get_tree().process_frame

	var scene = ResourceLoader.load_threaded_get(path) as PackedScene
	if scene:
		Global.instance.get_tree().change_scene_to_packed(scene)
	else:
		push_error("Start: 场景加载失败 ", path)
		btn.text = "start"
		btn.disabled = false


func _on_quit_pressed():
	Global.instance.systemQuit()


func option_btn_pressed():
	print("按钮被点击了!")
	print(self)
	pass
