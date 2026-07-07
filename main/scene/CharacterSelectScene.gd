class_name CharacterSelectScene
extends Control

##
##
## ┌──────────────────────────────────────────────────┐
## │  ┌────────────────────────────────────────┐      │
## │  └────────────────────────────────────────┘      │
## ├──────────────────────────────────────────────────┤
## │  ┌─────┐  ┌──────────────┐  ┌──────────────┐    │
## │  └─────┘  └──────────────┘  ├──────────────┤    │
## │                              └──────────────┘    │
## └──────────────────────────────────────────────────┘
##

# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

const CHAR_CONFIG_PATH := "res://config/selectable_characters.json"

const COLOR_BG := Color(0.06, 0.06, 0.1)
const COLOR_TEXT := Color(0.9, 0.9, 0.95)
const COLOR_DIM := Color(0, 0, 0, 0.35)
const COLOR_SECTION_BG := Color(0, 0, 0, 0.55)

const COLOR_CARD_BG := Color(0.15, 0.15, 0.22, 0.85)
const COLOR_CARD_HOVER := Color(0.25, 0.28, 0.38, 0.9)
const COLOR_CARD_SELECTED := Color(0.3, 0.42, 0.58, 0.95)
const COLOR_CARD_DISABLED := Color(0.1, 0.1, 0.12, 0.6)
const COLOR_CARD_BORDER := Color(0.6, 0.7, 0.9, 0.0)
const COLOR_CARD_BORDER_SEL := Color(0.5, 0.7, 1.0, 0.8)

const COLOR_BAR_BG := Color(0.18, 0.18, 0.25)
const COLOR_BAR_FILL := Color(0.45, 0.65, 0.95)
const COLOR_BAR_LABEL := Color(0.7, 0.7, 0.75)

const COLOR_DESC := Color(0.6, 0.6, 0.68)
const COLOR_VERSION := Color(0.35, 0.35, 0.4)

const COLOR_BTN_BG := Color(0.2, 0.3, 0.45, 0.9)
const COLOR_BTN_HOVER := Color(0.3, 0.4, 0.55, 0.95)
const COLOR_BTN_DISABLED := Color(0.12, 0.12, 0.15, 0.8)

const TOP_RATIO: float = 0.5
const CARD_TITLE_RATIO: float = 0.15
const CARD_AREA_TOP: float = 0.15
const CARD_AREA_BOTTOM: float = 0.95
const LEFT_COL_R: float = 0.22
const CENTER_COL_L: float = 0.22
const CENTER_COL_R: float = 0.72

const CARD_W: float = 160.0
const CARD_H: float = 200.0
const CARD_GAP: float = 24.0

var CLASS_MAP: Dictionary = {}

# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

var _characters: Array = []
var _cards: Dictionary[String, Button] = {}        # id → Button
var _selected_id: String = ""

var _card_container: Control
var _grid_container: GridContainer

var _left_portrait: TextureRect
var _left_name: Label
var _center_demo: SubViewportContainer
var _demo_viewport: SubViewport
var _start_btn: Button
var _stat_fills: Dictionary[String, ColorRect] = {}
var _desc_label: Label


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _ready() -> void:
	CLASS_MAP = {
		"swordman":  {"class": GhostKnight_male, "stats": "res://config/stats/swordman_base.tres"},
		"f_swordman":{"class": GhostKnight_female, "stats": "res://config/stats/f_swordman_base.tres"},
		"f_gunner":  {"class": Gunner_female, "stats": "res://config/stats/f_gunner_base.tres"},
		"atpriest":  {"class": F_Priest, "stats": "res://config/stats/atpriest_base.tres"},
		"fighter":   {"class": Fighter, "stats": "res://config/stats/fighter_base.tres"},
		"atfighter": {"class": AtFighter, "stats": "res://config/stats/atfighter_base.tres"},
		"gunner":    {"class": Gunner_male, "stats": "res://config/stats/gunner_base.tres"},
		"mage":      {"class": Mage, "stats": "res://config/stats/mage_base.tres"},
		"atmage":    {"class": AtMage, "stats": "res://config/stats/atmage_base.tres"},
		"priest":    {"class": Priest, "stats": "res://config/stats/priest_base.tres"},
		"thief":     {"class": Thief, "stats": "res://config/stats/thief_base.tres"},
	}
	mouse_filter = MOUSE_FILTER_STOP
	size = r.windowSize()
	_load_characters()
	_build_ui()

	tree_exiting.connect(_on_before_exit)

	if _characters.size() > 0:
		call_deferred("_start_bgm")


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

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


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _build_ui() -> void:
	_build_background()
	_build_top_section()
	_build_bottom_section()
	_build_back_button()
	_build_version_label()



func _build_background() -> void:
	var screen := r.windowSize()

	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.size = screen
	bg.position = Vector2(0, 0)
	add_child(bg)

	var bg_tex := _load_tex("res://assets/ui/charactercreate_png/0000.png")
	if bg_tex:
		var bg_img := TextureRect.new()
		bg_img.texture = bg_tex
		bg_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_img.size = screen
		bg_img.position = Vector2(0, 0)
		bg_img.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(bg_img)

	var dim := ColorRect.new()
	dim.color = COLOR_DIM
	dim.size = screen
	dim.position = Vector2(0, 0)
	dim.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(dim)

func _build_top_section() -> void:
	var screen := r.windowSize()
	var sec_h := screen.y * TOP_RATIO

	var top_bg := ColorRect.new()
	top_bg.color = COLOR_SECTION_BG
	top_bg.size = Vector2(screen.x, sec_h)
	top_bg.position = Vector2(0, 0)
	top_bg.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(top_bg)

	var title := Label.new()
	title.text = "—  SELECT  CHARACTER  —"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	title.size = Vector2(screen.x, sec_h * CARD_TITLE_RATIO)
	title.position = Vector2(0, 0)
	title.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(title)

	_card_container = Control.new()
	_card_container.name = "CardContainerWrapper"
	_card_container.size = Vector2(screen.x * 0.84, sec_h * (CARD_AREA_BOTTOM - CARD_AREA_TOP))
	_card_container.position = Vector2(screen.x * 0.08, sec_h * CARD_AREA_TOP)
	add_child(_card_container)

	# Find optimal column count that maximizes card size
	var area_w := screen.x * 0.84
	var area_h := sec_h * (CARD_AREA_BOTTOM - CARD_AREA_TOP)
	var char_count := _characters.size()
	var cols: int = 1
	var best_cols: int = 1
	var best_card_w: float = 0.0
	while cols <= char_count:
		var g_rows := int(ceil(float(char_count) / cols))
		var cw_w := (area_w - (cols - 1) * CARD_GAP) / cols
		var cw_h := ((area_h - (g_rows - 1) * CARD_GAP) / g_rows) * CARD_W / CARD_H
		var cw := minf(cw_w, cw_h)
		if cw > best_card_w:
			best_card_w = cw
			best_cols = cols
		cols += 1
	cols = best_cols
	_grid_container = GridContainer.new()
	_grid_container.columns = cols
	_grid_container.mouse_filter = MOUSE_FILTER_STOP
	_card_container.add_child(_grid_container)

	for data: Dictionary in _characters:
		var card := _create_card(data)
		_cards[data.id] = card
		_grid_container.add_child(card)

	_card_container.resized.connect(_on_card_area_resized)
	_on_card_area_resized()

func _on_card_area_resized() -> void:
	var area_w := _card_container.size.x
	var area_h := _card_container.size.y
	var count := _grid_container.get_child_count()
	if count == 0:
		return
	var cols: int = _grid_container.columns
	var rows: int = int(ceil(float(count) / cols))

	# Calculate card size to fit grid both horizontally and vertically
	var card_w_from_w: float = (area_w - (cols - 1) * CARD_GAP) / cols
	var card_w_from_h: float = ((area_h - (rows - 1) * CARD_GAP) / rows) * CARD_W / CARD_H
	var card_w := clampf(min(card_w_from_w, card_w_from_h), 100.0, 180.0)
	var card_h := card_w * CARD_H / CARD_W

	for child in _grid_container.get_children():
		var card := child as Button
		if not card:
			continue
		card.custom_minimum_size = Vector2(card_w, card_h)
		card.size = Vector2(card_w, card_h)

		var panel := card.get_node("Panel") as ColorRect
		if panel:
			panel.size = Vector2(card_w, card_h)

		var border := card.get_node("Border") as ColorRect
		if border:
			border.size = Vector2(card_w, card_h)

		var icon := card.get_node("Icon") as TextureRect
		if icon:
			icon.size = Vector2(card_w, card_h * 0.65)
			icon.position = Vector2(0, 8)

		var name_label := card.get_node("Name") as Label
		if name_label:
			name_label.size = Vector2(card_w, 28)
			name_label.position = Vector2(0, card_h * 0.65 + 12)

	# Center the grid within the card area
	var grid_w := cols * card_w + (cols - 1) * CARD_GAP
	var grid_h := rows * card_h + (rows - 1) * CARD_GAP
	_grid_container.size = Vector2(grid_w, grid_h)
	_grid_container.position = Vector2(maxf(0.0, (area_w - grid_w) * 0.5), maxf(0.0, (area_h - grid_h) * 0.5))



func _create_card(data: Dictionary) -> Button:
	var card := Button.new()
	var is_available: bool = data.get("available", false)

	card.text = ""
	card.mouse_default_cursor_shape = CURSOR_POINTING_HAND if is_available else CURSOR_ARROW

	card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	card.size = Vector2(CARD_W, CARD_H)

	var panel := ColorRect.new()
	panel.name = "Panel"
	panel.color = COLOR_CARD_BG if is_available else COLOR_CARD_DISABLED
	panel.size = Vector2(CARD_W, CARD_H)
	panel.position = Vector2(0, 0)
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(panel)

	var border := ColorRect.new()
	border.name = "Border"
	border.color = Color.TRANSPARENT
	border.size = Vector2(CARD_W, CARD_H)
	border.position = Vector2(0, 0)
	border.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(border)

	var icon_tex := _load_tex(data.get("icon", ""))
	var icon_rect := TextureRect.new()
	icon_rect.name = "Icon"
	if icon_tex:
		icon_rect.texture = icon_tex
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon_rect.size = Vector2(CARD_W, CARD_H * 0.65)
	icon_rect.position = Vector2(0, 8)
	icon_rect.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(icon_rect)

	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = data.get("name", "")
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", COLOR_TEXT if is_available else Color(0.45, 0.45, 0.5))
	name_label.size = Vector2(CARD_W, 28)
	name_label.position = Vector2(0, CARD_H * 0.65 + 12)
	name_label.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(name_label)

	card.set_meta("character_id", data.id)

	if is_available:
		card.pressed.connect(_on_card_pressed.bind(data.id))
		card.mouse_entered.connect(_on_card_hover.bind(card))
		card.mouse_exited.connect(_on_card_unhover.bind(card))
	else:
		card.disabled = true

	var empty := StyleBoxEmpty.new()
	card.add_theme_stylebox_override("normal", empty)
	card.add_theme_stylebox_override("hover", empty)
	card.add_theme_stylebox_override("pressed", empty)
	card.add_theme_stylebox_override("disabled", empty)
	card.focus_mode = Control.FOCUS_NONE

	return card





func _build_bottom_section() -> void:
	var screen := r.windowSize()
	var bh := screen.y * (1.0 - TOP_RATIO)  # bottom section height
	var bw := screen.x                       # bottom section width
	var lw := bw * LEFT_COL_R                # left column width
	var cw := bw * (CENTER_COL_R - CENTER_COL_L)  # center column width
	var rw := bw * (1.0 - CENTER_COL_R)      # right column width
	var top_y := screen.y * TOP_RATIO        # bottom section Y

	var left := Control.new()
	left.position = Vector2(0, top_y)
	left.size = Vector2(lw, bh)
	add_child(left)

	_left_portrait = TextureRect.new()
	_left_portrait.position = Vector2(lw * 0.15, bh * 0.05)
	_left_portrait.size = Vector2(lw * 0.7, bh * 0.75)
	_left_portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_left_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_left_portrait.mouse_filter = MOUSE_FILTER_IGNORE
	left.add_child(_left_portrait)

	_left_name = Label.new()
	_left_name.position = Vector2(lw * 0.1, bh * 0.84)
	_left_name.size = Vector2(lw * 0.8, bh * 0.12)
	_left_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_left_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_left_name.add_theme_font_size_override("font_size", 22)
	_left_name.add_theme_color_override("font_color", COLOR_TEXT)
	_left_name.mouse_filter = MOUSE_FILTER_IGNORE
	left.add_child(_left_name)

	var center := Control.new()
	center.position = Vector2(lw, top_y)
	center.size = Vector2(cw, bh)
	add_child(center)

	var demo_border := ColorRect.new()
	demo_border.color = Color(0.35, 0.55, 0.85, 0.6)
	demo_border.position = Vector2(cw * 0.05 - 2, bh * 0.05 - 2)
	demo_border.size = Vector2(cw * 0.9 + 4, bh * 0.75 + 4)
	demo_border.mouse_filter = MOUSE_FILTER_IGNORE
	center.add_child(demo_border)

	var demo_glow := ColorRect.new()
	demo_glow.color = Color(0.2, 0.35, 0.6, 0.15)
	demo_glow.position = Vector2(cw * 0.05 - 4, bh * 0.05 - 4)
	demo_glow.size = Vector2(cw * 0.9 + 8, bh * 0.75 + 8)
	demo_glow.mouse_filter = MOUSE_FILTER_IGNORE
	center.add_child(demo_glow)

	_center_demo = SubViewportContainer.new()
	_center_demo.position = Vector2(cw * 0.05, bh * 0.05)
	_center_demo.size = Vector2(cw * 0.9, bh * 0.75)
	_center_demo.mouse_filter = MOUSE_FILTER_IGNORE
	_center_demo.stretch = true
	center.add_child(_center_demo)

	_demo_viewport = SubViewport.new()
	_demo_viewport.size = _center_demo.size
	_demo_viewport.transparent_bg = true
	_demo_viewport.gui_disable_input = false
	_center_demo.add_child(_demo_viewport)

	_start_btn = Button.new()
	_start_btn.text = "开始游戏"
	_start_btn.size = Vector2(200, 48)
	_start_btn.position = Vector2(cw / 2 - 100, bh * 0.82 + (bh * 0.12 - 48) / 2)
	_start_btn.add_theme_font_size_override("font_size", 18)
	_start_btn.add_theme_color_override("font_color", COLOR_TEXT)
	_start_btn.add_theme_color_override("font_disabled_color", Color(0.4, 0.4, 0.45))
	_start_btn.disabled = true
	_start_btn.focus_mode = Control.FOCUS_NONE
	_start_btn.pressed.connect(_on_start_pressed)
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = COLOR_BTN_BG
	style_round(btn_style)
	_start_btn.add_theme_stylebox_override("normal", btn_style)
	var btn_hover := StyleBoxFlat.new()
	btn_hover.bg_color = COLOR_BTN_HOVER
	style_round(btn_hover)
	_start_btn.add_theme_stylebox_override("hover", btn_hover)
	var btn_disabled := StyleBoxFlat.new()
	btn_disabled.bg_color = COLOR_BTN_DISABLED
	style_round(btn_disabled)
	_start_btn.add_theme_stylebox_override("disabled", btn_disabled)
	center.add_child(_start_btn)

	var right := Control.new()
	right.position = Vector2(lw + cw, top_y)
	right.size = Vector2(rw, bh)
	add_child(right)

	var stats_x := rw * 0.1
	var stats_w := rw * 0.8
	var stats_y := bh * 0.08
	var stats_h := bh * 0.44
	var bar_h := stats_h / 4.0
	var stat_names := ["力量", "智力", "速度", "体力"]

	for i in stat_names.size():
		var sname: String = stat_names[i]
		var by := stats_y + i * bar_h

		var label := Label.new()
		label.text = sname
		label.position = Vector2(stats_x, by)
		label.size = Vector2(40, bar_h)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", COLOR_BAR_LABEL)
		label.mouse_filter = MOUSE_FILTER_IGNORE
		right.add_child(label)

		var bar_bg := ColorRect.new()
		bar_bg.color = COLOR_BAR_BG
		bar_bg.position = Vector2(stats_x + 46, by + bar_h * 0.2)
		bar_bg.size = Vector2(stats_w - 46, bar_h * 0.6)
		bar_bg.mouse_filter = MOUSE_FILTER_IGNORE
		right.add_child(bar_bg)

		var bar_fill := ColorRect.new()
		bar_fill.name = "Fill"
		bar_fill.color = COLOR_BAR_FILL
		bar_fill.anchor_left = 0.0
		bar_fill.anchor_top = 0.0
		bar_fill.anchor_bottom = 1.0
		bar_fill.anchor_right = 0.0
		bar_fill.mouse_filter = MOUSE_FILTER_IGNORE
		bar_bg.add_child(bar_fill)
		_stat_fills[sname] = bar_fill

	var sep := ColorRect.new()
	sep.color = Color(0.25, 0.25, 0.3)
	sep.position = Vector2(stats_x, bh * 0.56)
	sep.size = Vector2(stats_w, bh * 0.02)
	sep.mouse_filter = MOUSE_FILTER_IGNORE
	right.add_child(sep)

	_desc_label = Label.new()
	_desc_label.position = Vector2(stats_x, bh * 0.62)
	_desc_label.size = Vector2(stats_w, bh * 0.30)
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_desc_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_desc_label.add_theme_font_size_override("font_size", 14)
	_desc_label.add_theme_color_override("font_color", COLOR_DESC)
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.mouse_filter = MOUSE_FILTER_IGNORE
	right.add_child(_desc_label)


static func style_round(s: StyleBoxFlat) -> void:
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6
	s.corner_radius_bottom_right = 6
	s.content_margin_left = 0
	s.content_margin_right = 0
	s.content_margin_top = 0
	s.content_margin_bottom = 0

func _build_back_button() -> void:
	var back_btn := Button.new()
	back_btn.text = "< 返回"
	back_btn.position = Vector2(16, 12)
	back_btn.add_theme_font_size_override("font_size", 16)
	back_btn.add_theme_color_override("font_color", Color(0.55, 0.55, 0.6))
	back_btn.add_theme_color_override("font_hover_color", Color(0.9, 0.9, 0.95))
	var style := StyleBoxEmpty.new()
	back_btn.add_theme_stylebox_override("normal", style)
	back_btn.add_theme_stylebox_override("hover", style)
	back_btn.add_theme_stylebox_override("pressed", style)
	back_btn.pressed.connect(_on_back_pressed)
	back_btn.focus_mode = Control.FOCUS_NONE
	add_child(back_btn)



func _build_version_label() -> void:
	var ver := Label.new()
	ver.text = "v0.1.0"
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	ver.add_theme_font_size_override("font_size", 11)
	ver.add_theme_color_override("font_color", COLOR_VERSION)
	ver.anchor_left = 0.0
	ver.anchor_top = 0.0
	ver.anchor_right = 1.0
	ver.anchor_bottom = 1.0
	ver.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(ver)


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _start_bgm() -> void:
	EventBus.instance.bgm_play.emit("res://assets/dnf/Dungeon and Fighter - 登录界面音乐(大转移前) - character select stage.mp3", 1.5)


func _select_character(id: String) -> void:
	_selected_id = id

	for cid in _cards:
		var card := _cards[cid] as Button
		if not card or card.disabled:
			continue
		_set_card_selected(card, cid == id)

	var data: Dictionary = {}
	for d in _characters:
		if d.id == id:
			data = d
			break

	if data.is_empty():
		return

	_update_detail(data)


func _set_card_selected(card: Button, selected: bool) -> void:
	var panel := card.get_node("Panel") as ColorRect
	if panel:
		panel.color = COLOR_CARD_SELECTED if selected else COLOR_CARD_BG

	var border := card.get_node("Border") as ColorRect
	if border:
		border.color = COLOR_CARD_BORDER_SEL if selected else Color.TRANSPARENT
		border.size = Vector2(card.size.x, card.size.y) if selected else Vector2(card.size.x, card.size.y)


func _update_detail(data: Dictionary) -> void:
	var icon_tex := _load_tex(data.get("icon", ""))
	_left_portrait.texture = icon_tex
	_left_name.text = data.get("name", "")

	_setup_demo(data)

	_update_stats(data.get("stats", {}))

	_desc_label.text = data.get("desc", "")

	_start_btn.disabled = false
	_start_btn.text = "开始游戏"


func _on_before_exit() -> void:
	_reparent_all_to_root(true)


func _clear_demo_characters() -> void:
	for child in _demo_viewport.get_children():
		child.queue_free()


func _reparent_all_to_root(make_invisible: bool = true) -> void:
	var all_classes := [
		GhostKnight_male,
		GhostKnight_female,
		Gunner_female,
		F_Priest,
		Fighter,
		AtFighter,
		Gunner_male,
		Mage,
		AtMage,
		Priest,
		Thief,
	]
	for CharClass in all_classes:
		if is_instance_valid(CharClass.instance):
			var cur: Node = CharClass.instance.get_parent()
			if cur == _demo_viewport:
				cur.remove_child(CharClass.instance)
				get_tree().root.add_child(CharClass.instance)
				if make_invisible:
					CharClass.instance.set_active(false)


func _setup_demo(data: Dictionary) -> void:
	var cid: String = data.get("id", "")
	log.info("setup_demo cid={}", cid)
	_reparent_all_to_root(true)
	_clear_demo_characters()

	if cid in CLASS_MAP:
		var entry: Dictionary = CLASS_MAP[cid]
		var CharClass = entry["class"]
		var stats_path: String = entry["stats"]
		_setup_character_instance(CharClass, stats_path, cid)
	else:
		_setup_preview_image(data)


func _setup_character_instance(CharClass, stats_path: String, cid: String = "") -> void:
	log.info("setup_character cid={} inst_valid={} vp_size={}",
		cid, is_instance_valid(CharClass.instance), _demo_viewport.size)

	if not is_instance_valid(CharClass.instance):
		CharClass._initialize(get_tree().root)

	if not is_instance_valid(CharClass.instance):
		push_error("%s 单例初始化失败" % CharClass)
		return

	var char_instance: Node = CharClass.instance

	if not char_instance.stats:
		char_instance.stats = load(stats_path)
		if not char_instance.stats:
			push_error("stats load failed: " + stats_path)
			return

	var vp_size := _demo_viewport.size

	# 计算角色高度，垂直居中，确保头不过顶、脚不过底
	var char_height := _get_char_demo_height(char_instance)
	var half_h := maxf(char_height / 2.0, 1.0)
	var center_y := vp_size.y / 2.0
	center_y = maxf(center_y, half_h)                    # 头顶不过顶
	center_y = minf(center_y, vp_size.y - half_h)        # 脚底不过底

	var char_pos := Vector2(vp_size.x / 2.0, center_y)

	# 从旧父节点移除，再以 demo_viewport 坐标系设置位置
	var cur_parent := char_instance.get_parent()
	if cur_parent:
		cur_parent.remove_child(char_instance)
	char_instance.position = char_pos
	_demo_viewport.add_child(char_instance)

	log.info("char cid={} pos={} vp={} height={}", cid, char_pos, vp_size, char_height)

	var camera := Camera2D.new()
	camera.enabled = true
	camera.position = char_pos
	_demo_viewport.add_child(camera)

	log.info("char parent={} vp_child_count={}", char_instance.get_parent().name, _demo_viewport.get_child_count())
	char_instance.set_active(true)


func _get_char_demo_height(char_instance) -> float:
	# 优先用 body_sprite 当前帧纹理高度（最贴近实际渲染尺寸）
	if "body_sprite" in char_instance:
		var spr = char_instance.body_sprite
		if is_instance_valid(spr) and spr.texture:
			return spr.texture.get_size().y

	# 后备：COLLISION_SIZE（碰撞盒高度）
	if "COLLISION_SIZE" in char_instance:
		return char_instance.COLLISION_SIZE.y

	# 默认高度
	return 80.0


func _setup_preview_image(data: Dictionary) -> void:
	var cid: String = data.get("id", "")
	var preview_path: String = data.get("preview", "")
	if preview_path.is_empty():
		preview_path = "res://assets/character/%s/animation/Stay/0090.png" % cid
	var tex := _load_tex(preview_path)
	if tex:
		var tex_rect := TextureRect.new()
		tex_rect.texture = tex
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.size = _demo_viewport.size
		tex_rect.mouse_filter = MOUSE_FILTER_IGNORE
		_demo_viewport.add_child(tex_rect)


func _update_stats(stats: Dictionary) -> void:
	var max_val := 10.0
	for sname in _stat_fills:
		var fill := _stat_fills[sname] as ColorRect
		if not fill:
			continue
		var val := stats.get(sname, 0) as float
		var ratio := clampf(val / max_val, 0.0, 1.0)
		fill.anchor_right = ratio


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _on_card_pressed(id: String) -> void:
	_select_character(id)


func _on_card_hover(card: Button) -> void:
	if card.disabled:
		return
	var cid: String = card.get_meta("character_id", "")
	if cid != _selected_id:
		var panel := card.get_node("Panel") as ColorRect
		if panel:
			panel.color = COLOR_CARD_HOVER


func _on_card_unhover(card: Button) -> void:
	if card.disabled:
		return
	var cid: String = card.get_meta("character_id", "")
	if cid != _selected_id:
		var panel := card.get_node("Panel") as ColorRect
		if panel:
			panel.color = COLOR_CARD_BG


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _on_back_pressed() -> void:
	preload("res://main/scene/LoadingScene.gd").goto(
		preload("res://main/scene/MainMenuScene.gd").new(),
		"main_menu"
	)


func _on_start_pressed() -> void:
	if _selected_id.is_empty():
		return

	var data: Dictionary = {}
	for d in _characters:
		if d.id == _selected_id:
			data = d
			break

	if data.is_empty():
		return

	var target_scene: String = data.get("target_scene", "")
	var scene_path: String = data.get("scene", "")

	if target_scene.is_empty() and scene_path.is_empty():
		push_error("角色 %s 未配置目标场景" % _selected_id)
		return

	Global.instance.current_character_id = _selected_id
	_start_btn.text = "Loading..."
	_start_btn.disabled = true

	if not target_scene.is_empty():
		_switch_by_scene_id(target_scene)
		return

	if not scene_path.is_empty():
		_load_tscn(scene_path)


func _switch_by_scene_id(scene_id: String) -> void:
	log.info("CharacterSelect: 切换到场景 [{}]，角色 [{}]", scene_id, _selected_id)

	if scene_id == "arena":
		var arena := preload("res://main/scene/arena.tscn").instantiate()
		SceneManager.instance.goto(arena, scene_id)
	elif scene_id == "serias_room":
		var room := preload("res://main/scene/SeriasRoom.tscn").instantiate()
		SceneManager.instance.goto(room, scene_id)
	else:
		var placeholder := _build_placeholder(scene_id)
		SceneManager.instance.goto(placeholder, scene_id)


func _build_placeholder(title: String) -> Node:
	var placeholder := Node.new()
	placeholder.name = title

	var bg := ColorRect.new()
	bg.size = r.windowSize()
	bg.color = Color(0.1, 0.1, 0.15)
	placeholder.add_child(bg)

	var label := Label.new()
	label.text = "场景 [%s] 建设中…\n即将进入" % title
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 36)
	label.add_theme_color_override("font_color", COLOR_TEXT)
	label.size = r.windowSize()
	label.position = Vector2(0, 0)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	placeholder.add_child(label)

	return placeholder


func _load_tscn(path: String) -> void:
	ResourceLoader.load_threaded_request(path)

	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.ThreadLoadStatus.THREAD_LOAD_IN_PROGRESS:
		await Global.instance.get_tree().process_frame

	var scene = ResourceLoader.load_threaded_get(path) as PackedScene
	if scene:
		Global.instance.get_tree().change_scene_to_packed(scene)
	else:
		push_error("场景加载失败 ", path)
		_start_btn.text = "开始游戏"
		_start_btn.disabled = false


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

static func _load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) == OK:
			return ImageTexture.create_from_image(img)
	push_error("纹理加载失败 ", path)
	return null
