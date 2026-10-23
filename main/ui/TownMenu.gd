class_name TownMenu
extends CanvasLayer

## TOWN 场景 ESC 菜单
## 半透明遮罩 + 两个按钮（返回角色选择 / 退出游戏）
## 纯代码，不依赖 tscn

# ── 颜色 ──
const COLOR_DIM := Color(0, 0, 0, 0.55)
const COLOR_FONT := Color(0.85, 0.85, 0.9)
const COLOR_FONT_HOVER := Color.WHITE
const COLOR_BTN := Color(0.15, 0.15, 0.2, 0.85)
const COLOR_BTN_HOVER := Color(0.25, 0.3, 0.4, 0.9)
const COLOR_BTN_CLICK := Color(0.2, 0.25, 0.35, 0.9)

# ── 尺寸 ──
const BTN_W := 260
const BTN_H := 50
const BTN_SPACING := 16
const FONT_SIZE := 20

var _dim: ColorRect
var _btn_container: Control
var _is_open := false


func _ready() -> void:
	layer = 128
	_build_ui()
	_hide()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		for dialogue: Node in get_tree().get_nodes_in_group("npc_dialogues"):
			if dialogue.get("opened") == true:
				return
		# 地图打开时Esc交给地图或地区下拉框，避免同时弹出城镇菜单。
		for map: Node in get_tree().get_nodes_in_group("town_maps"):
			if map.get("_is_open") == true:
				return
		for window: Node in get_tree().get_nodes_in_group("inventory_windows"):
			if window is Control and window.is_visible_in_tree():
				return
		for window: Node in get_tree().get_nodes_in_group("userinfo_windows"):
			if window is Control and window.is_visible_in_tree():
				return
		for window: Node in get_tree().get_nodes_in_group("skillshop_windows"):
			if window is Control and window.is_visible_in_tree():
				return
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	if _is_open:
		_hide()
	else:
		_show()


func _show() -> void:
	_is_open = true
	_dim.visible = true
	_btn_container.visible = true


func _hide() -> void:
	_is_open = false
	_dim.visible = false
	_btn_container.visible = false


# ── UI 构建 ──

func _build_ui() -> void:
	_dim = ColorRect.new()
	_dim.color = COLOR_DIM
	_dim.size = r.windowSize()
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)

	_btn_container = Control.new()
	_btn_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_btn_container)

	var cx := r.windowSize().x / 2
	var cy := r.windowSize().y / 2 - 30

	_add_button("返回角色选择", cx, cy, _on_back_to_select)
	_add_button("退出游戏", cx, cy + BTN_H + BTN_SPACING, _on_quit)


func _add_button(text: String, cx: float, y: float, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = text
	btn.size = Vector2(BTN_W, BTN_H)
	btn.position = Vector2(cx - BTN_W / 2, y)
	btn.add_theme_font_size_override("font_size", FONT_SIZE)
	btn.add_theme_color_override("font_color", COLOR_FONT)
	btn.add_theme_color_override("font_hover_color", COLOR_FONT_HOVER)
	btn.add_theme_stylebox_override("normal", _make_btn_style(COLOR_BTN))
	btn.add_theme_stylebox_override("hover", _make_btn_style(COLOR_BTN_HOVER))
	btn.add_theme_stylebox_override("pressed", _make_btn_style(COLOR_BTN_CLICK))
	btn.pressed.connect(callback)
	_btn_container.add_child(btn)


static func _make_btn_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	var r := 6
	s.corner_radius_top_left = r
	s.corner_radius_top_right = r
	s.corner_radius_bottom_left = r
	s.corner_radius_bottom_right = r
	s.content_margin_left = 0
	s.content_margin_right = 0
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	return s


# ── 事件回调 ──

func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_hide()


func _on_back_to_select() -> void:
	AudioManager.stop_playlist(0.3)
	await get_tree().create_timer(0.35).timeout
	preload("res://main/scene/LoadingScene.gd").goto(
		preload("res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn").instantiate(),
		"character_select"
	)


func _on_quit() -> void:
	AudioManager.stop_playlist(0.3)
	await get_tree().create_timer(0.35).timeout
	get_tree().quit()
