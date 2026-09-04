# ═══════════════════════════════════════════════════════════════
# 副本选择窗口（DNF 原版世界地图形态，复刻 70宽屏燃梦 worldmap/UI/Lorien.ui）
# 全屏羊皮纸底图 + 蓝色副本节点 + 悬浮预览卡 + 底栏，替代旧列表弹窗
# 布局来源: PVF worldmap/ui/lorien.ui（balloon 坐标 800×600 UI 空间，X 轴拉伸至窗口宽）
# 数据源: config/dungeons.json（worldmap.bg / dungeons[].pos|card_side|preview）
# 交互: open_with(worldmap) 打开 → 点节点/预览卡 → emit dungeon_selected
# 素材溯源: assets/worldmap_select/素材来源.md（sprite_worldmap/map_cutscene/WindowCommon NPK）
# ═══════════════════════════════════════════════════════════════
extends CanvasLayer

signal dungeon_selected(d: Dictionary)

const ASSET_DIR := "res://main/ui/dnf/assets/worldmap_select/"
## lorien.ui 原始 UI 坐标空间（balloon pos 定义域）
const UI_SPACE := Vector2(800, 600)
## 项目固定窗口（main.gd GameWindow.size(1119,600)，与 project.godot viewport 一致）
## 70宽屏客户端规则：X 横向拉伸 800→1119，Y 1:1；用常量映射避免运行时 size 未就绪
const WIN_SIZE := Vector2(1119, 600)
## 副本槽位图标（WorldMap/SelectdungeonSlot/elvengard.img 168×73，dgn [worldmap pattern info] 帧0-3）
## 0.7 倍等比摆放（不随全局横向拉伸，避免压扁）
const ICON_NATIVE := Vector2(168, 73)
const ICON_SCALE := 0.7
## 预览卡尺寸（bubble 118×94/92 × 1.4 横向适配）
const CARD_ABOVE := Vector2(165, 94)
const CARD_BELOW := Vector2(165, 92)
## 柄尖在卡内的锚点（bubble_down 柄尖 y80 / bubble_up 柄尖 y13）
const STEM_TIP_ABOVE := 80.0
const STEM_TIP_BELOW := 13.0
## 卡内内容布局（上开卡 / 下开卡）
const ART_RECT_ABOVE := Rect2(10, 5, 145, 60)
const ART_RECT_BELOW := Rect2(10, 45, 145, 32)
const NAME_Y_ABOVE := 64.0
const LV_Y_ABOVE := 80.0
const COMBINED_Y_BELOW := 78.0

@onready var _root: Control = $Root
@onready var _bg: TextureRect = $Root/Background
@onready var _balloon_root: Control = $Root/BalloonRoot
@onready var _region_name: Label = $Root/RegionName
@onready var _town_btn: TextureButton = $Root/BottomBar/TownBtn
@onready var _quick_btn: TextureButton = $Root/BottomBar/QuickBtn
@onready var _hell_btn: TextureButton = $Root/BottomBar/HellBtn

var _dungeons: Array = []
## 纹理缓存（open_with 反复进出触发区不重复 load）
var _tex_cache: Dictionary = {}


func _ready() -> void:
	visible = false
	_town_btn.pressed.connect(close)
	# 快速组队/挑战深渊派对：占位（后续接组队/深渊模式）
	_quick_btn.pressed.connect(func() -> void: log.info("DungeonSelectWindow: 快速组队（未实现）"))
	_hell_btn.pressed.connect(func() -> void: log.info("DungeonSelectWindow: 挑战深渊派对（未实现）"))


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


## 打开世界地图并按坐标摆放副本节点与预览卡
func open_with(worldmap: Dictionary) -> void:
	_dungeons = worldmap.get("dungeons", [])
	_bg.texture = _tex(str(worldmap.get("bg", "lorien_bg.png")))
	_region_name.text = str(worldmap.get("name", ""))
	_rebuild_balloons()
	visible = true


func close() -> void:
	visible = false


func _tex(file: String) -> Texture2D:
	if not _tex_cache.has(file):
		_tex_cache[file] = load(ASSET_DIR + file)
	return _tex_cache[file]


## UI 空间坐标 → 屏幕坐标（70宽屏客户端为横向拉伸，Y 1:1）
func _sx(x: float) -> float:
	return x * WIN_SIZE.x / UI_SPACE.x


func _sy(y: float) -> float:
	return y * WIN_SIZE.y / UI_SPACE.y


func _rebuild_balloons() -> void:
	for c in _balloon_root.get_children():
		c.queue_free()
	for d in _dungeons:
		var pos: Array = d.get("pos", [])
		if pos.size() != 2:
			continue  # 无坐标的副本不出图标（后续 worldmap 数据驱动）
		var np := Vector2(_sx(float(pos[0])), _sy(float(pos[1])))
		var side := str(d.get("card_side", "above"))
		var icon_size := ICON_NATIVE * ICON_SCALE
		# 悬浮预览卡（hover 弹出，先加压底）
		var card := _build_card(d, side, np, icon_size)
		_balloon_root.add_child(card)
		# 副本槽位图标（dgn [worldmap pattern info]，点击进入）
		var icon := TextureButton.new()
		icon.texture_normal = _tex(str(d.get("icon", "slot_1.png")))
		icon.ignore_texture_size = true
		icon.stretch_mode = TextureButton.STRETCH_SCALE
		icon.size = icon_size
		icon.position = np - icon_size * 0.5
		icon.mouse_entered.connect(_on_icon_hover.bind(icon, card, true))
		icon.mouse_exited.connect(_on_icon_hover.bind(icon, card, false))
		icon.pressed.connect(_select_dungeon.bind(d))
		_balloon_root.add_child(icon)


func _on_icon_hover(icon: TextureButton, card: Control, entered: bool) -> void:
	card.visible = entered
	icon.modulate = Color(1.15, 1.15, 1.15) if entered else Color.WHITE


func _build_card(d: Dictionary, side: String, np: Vector2, icon_size: Vector2) -> Control:
	var below := side == "below"
	var card := Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_size: Vector2 = CARD_BELOW if below else CARD_ABOVE
	var bubble := TextureRect.new()
	bubble.texture = _tex("bubble_up.png" if below else "bubble_down.png")
	bubble.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bubble.stretch_mode = TextureRect.STRETCH_SCALE
	bubble.size = card_size
	bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	bubble.gui_input.connect(_on_card_gui_input.bind(d))
	# 移入卡体保持展开（图标→卡过渡不闪断）
	bubble.mouse_entered.connect(func() -> void: card.visible = true)
	bubble.mouse_exited.connect(func() -> void: card.visible = false)
	card.add_child(bubble)
	# 预览画（cutscene 1066×600 全场景图缩入卡内）
	var art := TextureRect.new()
	art.texture = _tex(str(d.get("preview", "preview_1.png")))
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art_rect: Rect2 = ART_RECT_BELOW if below else ART_RECT_ABOVE
	art.position = art_rect.position
	art.size = art_rect.size
	card.add_child(art)
	# 名称 / 等级（黑描边保证压图可读）
	var name_text := str(d.get("name", "?"))
	var lv_text := "Lv.%d+" % int(d.get("min_level", 1))
	if below:
		_add_outline_label(card, "%s  %s" % [name_text, lv_text], COMBINED_Y_BELOW, 11, card_size.x)
	else:
		_add_outline_label(card, name_text, NAME_Y_ABOVE, 12, card_size.x)
		_add_outline_label(card, lv_text, LV_Y_ABOVE, 10, card_size.x, Color(0.69, 0.69, 0.69))
	# 柄尖对准图标上下边缘
	var stem_tip: float = STEM_TIP_BELOW if below else STEM_TIP_ABOVE
	if below:
		card.position = np + Vector2(-card_size.x * 0.5, icon_size.y * 0.5 - stem_tip)
	else:
		card.position = np + Vector2(-card_size.x * 0.5, -icon_size.y * 0.5 - stem_tip)
	card.visible = false
	return card


func _add_outline_label(parent: Control, text: String, y: float, font_size: int, width: float,
		color: Color = Color(0.94, 0.9, 0.78)) -> void:
	var lb := Label.new()
	lb.text = text
	lb.position = Vector2(0, y)
	lb.size = Vector2(width, font_size + 6)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_color_override("font_color", color)
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 4)
	lb.add_theme_font_size_override("font_size", font_size)
	parent.add_child(lb)


func _on_card_gui_input(event: InputEvent, d: Dictionary) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_select_dungeon(d)


func _select_dungeon(d: Dictionary) -> void:
	visible = false
	dungeon_selected.emit(d)
