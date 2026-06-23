extends Node

# ── 角色选择常量 ──
const CHAR_CONFIG_PATH := "res://config/selectable_characters.json"
const COLOR_BG := Color(0.08, 0.08, 0.12)
const COLOR_CARD_NORMAL := Color(0.15, 0.15, 0.2)
const COLOR_CARD_HOVER := Color(0.25, 0.25, 0.35)
const COLOR_CARD_SELECTED := Color(0.3, 0.5, 0.8)
const COLOR_TEXT := Color(0.9, 0.9, 0.95)

var _characters: Array = []
var _cards: Dictionary = {}       # id → Button
var _selected_id: String = ""
var _start_btn: Button = null
var _desc_label: Label = null


func _ready() -> void:
	log.info("game = {}", self)
	log.info("OS Name = {}", OS.get_name())
	var screen_size = r.windowSize()
	log.info("Screen Resolution: {} x {}", screen_size.x, screen_size.y)

	Global._initialize(self)
	Global.instance.bgmPlay(preload("res://assets/static/hotlineMiami/The Green Kingdom - Untitled.mp3"))
	UI._initialize()
	GameWindow._initialize()
	GameWindow.instance.size(1920, 1080)
	log.info("config = {}", Global.instance.config)
	Global.instance.configSave({"debug": true, "statime": r.now()})

	_build_character_select()


func _build_character_select() -> void:
	var screen_size = r.windowSize()

	# 背景
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.size = screen_size
	bg.position = Vector2(0, 0)
	add_child(bg)

	# 背景图
	var bg_tex := _load_tex("res://assets/ui/charactercreate_png/0000.png")
	if bg_tex:
		var bg_sprite := TextureRect.new()
		bg_sprite.texture = bg_tex
		bg_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg_sprite.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg_sprite)

	# 标题
	var title := Label.new()
	title.text = "选择角色"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title.position = Vector2(0, 40)
	title.size = Vector2(screen_size.x, 60)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)

	# 加载角色数据
	_load_characters()

	# 角色卡片容器（手动定位，避免 HBoxContainer 布局重叠）
	var card_container := Node.new()
	card_container.name = "cardContainer"
	add_child(card_container)

	var card_w := 240
	var card_h := 300
	var card_spacing := 30
	var total_w := _characters.size() * card_w + (_characters.size() - 1) * card_spacing
	var start_x := screen_size.x / 2 - total_w / 2
	var start_y := screen_size.y / 2 - card_h / 2 - 30

	for i in _characters.size():
		var data = _characters[i]
		var card := _create_card(data)
		card.position = Vector2(start_x + i * (card_w + card_spacing), start_y)
		card_container.add_child(card)

	# 角色描述
	_desc_label = Label.new()
	_desc_label.text = ""
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_label.add_theme_font_size_override("font_size", 18)
	_desc_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
	_desc_label.position = Vector2(0, screen_size.y / 2 + 130)
	_desc_label.size = Vector2(screen_size.x, 40)
	_desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_desc_label)

	# 开始游戏按钮
	_start_btn = Button.new()
	_start_btn.text = "选择角色后开始"
	_start_btn.size = Vector2(240, 50)
	_start_btn.position = Vector2(screen_size.x / 2 - 120, screen_size.y / 2 + 200)
	_start_btn.disabled = true
	_start_btn.pressed.connect(_on_start_pressed)
	add_child(_start_btn)


func _load_characters() -> void:
	var file := FileAccess.open(CHAR_CONFIG_PATH, FileAccess.READ)
	if file == null:
		push_error("无法读取角色配置 ", CHAR_CONFIG_PATH)
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("JSON 解析失败")
		return
	file.close()
	_characters = json.get_data().get("characters", [])


static func _load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	var img := Image.new()
	if img.load(path) == OK:
		return ImageTexture.create_from_image(img)
	push_error("纹理加载失败 ", path)
	return null


func _create_card(data: Dictionary) -> Button:
	var card := Button.new()
	var is_available: bool = data.available

	card.size = Vector2(240, 300)
	card.text = ""
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	if is_available:
		card.pressed.connect(_on_card_pressed.bind(data.id))
		var card_bg := ColorRect.new()
		card_bg.name = "cardBg"
		card_bg.color = COLOR_CARD_NORMAL
		card_bg.size = card.size
		card_bg.position = Vector2(0, 0)
		card_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(card_bg)

		# 角色头像
		var icon_tex := _load_tex(data.get("icon", ""))
		if icon_tex:
			var icon_rect := TextureRect.new()
			icon_rect.texture = icon_tex
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			icon_rect.size = Vector2(240, 180)
			icon_rect.position = Vector2(0, 10)
			icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_child(icon_rect)

		# 角色名
		var name_label := Label.new()
		name_label.text = data.name
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 20)
		name_label.add_theme_color_override("font_color", COLOR_TEXT)
		name_label.size = Vector2(240, 40)
		name_label.position = Vector2(0, 200)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(name_label)

		# 可用标签
		var tag := Label.new()
		tag.text = "可用"
		tag.add_theme_font_size_override("font_size", 14)
		tag.add_theme_color_override("font_color", Color(0.4, 0.6, 0.9))
		tag.size = Vector2(80, 24)
		tag.position = Vector2(80, 260)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(tag)

		card.mouse_entered.connect(_on_card_hover.bind(card))
		card.mouse_exited.connect(_on_card_unhover.bind(card))
	else:
		card.disabled = true
		var card_bg := ColorRect.new()
		card_bg.name = "cardBg"
		card_bg.color = Color(0.1, 0.1, 0.12)
		card_bg.size = card.size
		card_bg.position = Vector2(0, 0)
		card_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(card_bg)

		var name_label := Label.new()
		name_label.text = data.name
		name_label.add_theme_font_size_override("font_size", 18)
		name_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.55))
		name_label.size = Vector2(240, 300)
		name_label.position = Vector2(0, 0)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(name_label)

	_cards[data.id] = card
	return card


func _on_card_pressed(id: String) -> void:
	_selected_id = id
	for cid in _cards:
		var card: Button = _cards[cid]
		if card.disabled:
			continue
		var bg := card.get_node("cardBg") as ColorRect
		if bg:
			bg.color = COLOR_CARD_NORMAL

	var selected_card := _cards.get(id) as Button
	if selected_card:
		var bg := selected_card.get_node("cardBg") as ColorRect
		if bg:
			bg.color = COLOR_CARD_SELECTED

	for data in _characters:
		if data.id == id:
			_desc_label.text = data.desc
			break

	_start_btn.text = "开始游戏"
	_start_btn.disabled = false


func _on_card_hover(card: Button) -> void:
	if card.disabled:
		return
	if _cards.values().has(card) && card != _cards.get(_selected_id):
		var bg := card.get_node("cardBg") as ColorRect
		if bg && bg.color == COLOR_CARD_NORMAL:
			bg.color = COLOR_CARD_HOVER


func _on_card_unhover(card: Button) -> void:
	if card.disabled:
		return
	if _cards.values().has(card) && card != _cards.get(_selected_id):
		var bg := card.get_node("cardBg") as ColorRect
		if bg && bg.color == COLOR_CARD_HOVER:
			bg.color = COLOR_CARD_NORMAL


func _on_start_pressed() -> void:
	if _selected_id.is_empty():
		return

	var scene_path := ""
	for data in _characters:
		if data.id == _selected_id:
			scene_path = data.scene
			break

	if scene_path.is_empty():
		push_error("未找到角色场景 ", _selected_id)
		return

	_start_btn.text = "Loading..."
	_start_btn.disabled = true
	ResourceLoader.load_threaded_request(scene_path)

	while ResourceLoader.load_threaded_get_status(scene_path) == ResourceLoader.ThreadLoadStatus.THREAD_LOAD_IN_PROGRESS:
		await Global.instance.get_tree().process_frame

	var scene = ResourceLoader.load_threaded_get(scene_path) as PackedScene
	if scene:
		Global.instance.get_tree().change_scene_to_packed(scene)
	else:
		push_error("场景加载失败 ", scene_path)
		_start_btn.text = "开始游戏"
		_start_btn.disabled = false
