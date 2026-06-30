class_name MainMenuScene
extends Node

## 游戏首页
##
## Intro 之后显示，三个按钮：
## - 开始游戏 → 角色选择
## - 设置 → 占位
## - 退出游戏 → quit

const FONT_COLOR := Color(0.9, 0.9, 0.95)
const FONT_COLOR_BTN := Color(0.85, 0.85, 0.9)
const FONT_COLOR_BTN_HOVER := Color.WHITE
const FONT_SIZE_TITLE := 48
const FONT_SIZE_BTN := 22
const BTN_W := 240
const BTN_H := 54
const BTN_SPACING := 20
const BTN_COLOR := Color(0.15, 0.15, 0.2, 0.8)
const BTN_COLOR_HOVER := Color(0.25, 0.3, 0.4, 0.9)
const BTN_COLOR_CLICK := Color(0.2, 0.25, 0.35, 0.9)

# 弧形标题参数
const TITLE_TEXT := "DNF Demo"
const CHAR_SPACING := 42           # 字符间距
const ARC_HEIGHT := 30             # 弧高度（向上拱）
const FLOAT_AMP := 6.0             # 浮动振幅
const FLOAT_SPEED := 1.5           # 浮动速度

var _chars: Array[Label] = []
var _float_time: float = 0.0


func _ready() -> void:
	_build_ui()
	_start_bgm()


func _process(delta: float) -> void:
	_float_time += delta
	var phase := _float_time * FLOAT_SPEED
	var cx := r.windowSize().x / 2
	var n := _chars.size()
	# 整体基线 Y（屏幕中心偏上）
	var base_y := r.windowSize().y / 2 - 220

	for i in n:
		var t := float(i) / (n - 1) if n > 1 else 0.5
		var angle_rad := t * PI                     # 0→PI
		var x := cx - (n - 1) * CHAR_SPACING / 2.0 + i * CHAR_SPACING
		var y := base_y - sin(angle_rad) * ARC_HEIGHT
		# 每个字符加一点相位偏移，产生波浪感
		y += sin(phase + i * 0.5) * FLOAT_AMP
		_chars[i].position = Vector2(x, y)
		# 沿弧线切线旋转
		var tangent := -cos(angle_rad) * ARC_HEIGHT / (CHAR_SPACING * (n - 1) / PI) if n > 1 else 0.0
		_chars[i].rotation = atan(tangent)


func _build_ui() -> void:
	var screen := r.windowSize()
	var cx := screen.x / 2
	var cy := screen.y / 2

	# 背景图
	var bg := TextureRect.new()
	bg.texture = _load_tex("res://assets/ui/charactercreate_png/0000.png")
	if bg.texture:
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)

	# 半透明遮罩
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.4)
	dim.size = screen
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	# 弧形标题（每个字符独立 Label，沿弧线排列）
	var n := TITLE_TEXT.length()
	for i in n:
		var ch := Label.new()
		ch.text = TITLE_TEXT[i]
		ch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ch.add_theme_font_size_override("font_size", FONT_SIZE_TITLE)
		ch.add_theme_color_override("font_color", FONT_COLOR)
		ch.size = Vector2(CHAR_SPACING, 80)
		ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(ch)
		_chars.append(ch)

	# 按钮组
	_add_button("开始游戏", cx, cy - 40, _on_start_pressed)
	_add_button("设置", cx, cy - 40 + BTN_H + BTN_SPACING, _on_options_pressed)
	_add_button("退出游戏", cx, cy - 40 + (BTN_H + BTN_SPACING) * 2, _on_quit_pressed)

	# 版本号
	var ver := Label.new()
	ver.text = "v0.1.0"
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.add_theme_font_size_override("font_size", 12)
	ver.add_theme_color_override("font_color", Color(0.4, 0.4, 0.45))
	ver.size = Vector2(screen.x - 20, 20)
	ver.position = Vector2(0, screen.y - 25)
	ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ver)


func _add_button(text: String, cx: float, y: float, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = text
	btn.size = Vector2(BTN_W, BTN_H)
	btn.position = Vector2(cx - BTN_W / 2, y)
	btn.add_theme_font_size_override("font_size", FONT_SIZE_BTN)
	btn.add_theme_color_override("font_color", FONT_COLOR_BTN)
	btn.add_theme_color_override("font_hover_color", FONT_COLOR_BTN_HOVER)
	btn.add_theme_color_override("font_pressed_color", FONT_COLOR_BTN_HOVER)
	btn.add_theme_stylebox_override("normal", _make_btn_style(BTN_COLOR))
	btn.add_theme_stylebox_override("hover", _make_btn_style(BTN_COLOR_HOVER))
	btn.add_theme_stylebox_override("pressed", _make_btn_style(BTN_COLOR_CLICK))
	btn.pressed.connect(callback)
	add_child(btn)


static func _make_btn_style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 0
	style.content_margin_right = 0
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	return style


func _start_bgm() -> void:
	EventBus.instance.bgm_play.emit("res://assets/dnf/Dungeon and Fighter - 登录界面音乐(大转移前) - character select stage.mp3", 2.0)


func _on_start_pressed() -> void:
	Global.instance.bgmFadeOut(0.5)
	preload("res://main/scene/LoadingScene.gd").goto(
		preload("res://main/scene/CharacterSelectScene.gd").new(),
		"character_select"
	)


func _on_options_pressed() -> void:
	log.info("MainMenu: 设置 - 待实现")


func _on_quit_pressed() -> void:
	var tween := BgmManager.instance.stop(0.3)
	if tween:
		await tween.finished
	get_tree().quit()


static func _load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	var img := Image.new()
	if img.load(path) == OK:
		return ImageTexture.create_from_image(img)
	push_error("MainMenu: 纹理加载失败 ", path)
	return null
