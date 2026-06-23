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

	# ===== 背景图 =====
	var bg := TextureRect.new()
	bg.name = "bg"
	bg.texture = load("res://assets/ui/charactercreate_png/0000.png")
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(bg)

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
# 按钮回调
# ============================================================

func _on_button_pressed():
	var current_state = DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, not current_state)
	GameWindow.instance.default()
	print("无边框模式: ", not current_state)


func _on_start_button_pressed(btn: Button):
	CharacterSelect.show()


func _on_quit_pressed():
	Global.instance.systemQuit()


func option_btn_pressed():
	print("按钮被点击了!")
	print(self)
	pass
