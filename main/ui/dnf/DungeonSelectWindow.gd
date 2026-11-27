# ═══════════════════════════════════════════════════════════════
# 副本选择窗口（DNF 原版两阶段形态，复刻 70宽屏燃梦 worldmap/common.ui + lorien.ui）
# 阶段一 title: 全屏地图 + 中央"选择地图"横幅(f80 @ UI(0,250)) + 键提示条(f76)
# 阶段二 list:  按↑↓进入 —— 横幅消失, 副本圆点(f77)+黑卡框(f1)+引线出现,
#               选中卡显示等级范围, 右下 N 标签跟随, Space/点击进入副本
# 布局来源: PVF worldmap/ui/common/common.ui（横幅/键条/按钮排 y=541）
#           worldmap/ui/lorien.ui（balloon 坐标 800×600 UI 空间, X 拉伸至窗口宽）
# 数据源: main/scene/Elvengard/dungeons.json（worldmap.bg / dungeons[].pos|name|min_level|max_level）
# 暂停: open_with 挂起场景树（窗口 process_mode=WHEN_PAUSED），close/进本恢复
# 素材溯源: assets/worldmap_select/素材来源.md（sprite_worldmap NPK selectdungeon02.img
#           f1 卡框/f76 键条/f77 圆点/f80 横幅/f79 上下边框）
# ═══════════════════════════════════════════════════════════════
extends CanvasLayer

signal dungeon_selected(d: Dictionary)

const ASSET_DIR := "res://main/ui/dnf/assets/worldmap_select/"
## lorien.ui 原始 UI 坐标空间（balloon/横幅坐标定义域）
const UI_SPACE := Vector2(800, 600)
## 项目固定窗口（main.gd GameWindow.size(1119,600)）
## 70宽屏客户端规则：X 横向拉伸 800→1119，Y 1:1
const WIN_SIZE := Vector2(1119, 600)
## 副本位置圆点（selectdungeon02 f77 36×36，0.61 缩放≈原版屏观感）
const PIN_SIZE := Vector2(22, 22)
## 副本卡片（selectdungeon02 f1 卡框 200×107 × 0.65；名/级/场景图三段）
const CARD_SIZE := Vector2(130, 84)
## slot 图场景区裁剪（168×73 上段 ~20px 为烤图名字条，场景取下半）
const SLOT_ART_REGION := Rect2(0, 20, 168, 53)
const ART_SIZE := Vector2(111, 45)
## 卡底中心与圆点中心的引线可见段（卡底→圆点间隙）
const LINE_GAP := 30.0

## 动态卡片封装（内聚类：卡片节点 + 等级行引用）
class DungeonCard extends Control:
	var lv_label: Label
	var frame: TextureRect

	func set_selected(selected: bool) -> void:
		lv_label.visible = selected
		frame.modulate = Color(1.05, 1.05, 1.05) if selected else Color(0.88, 0.88, 0.88)

@onready var _title_banner: TextureRect = $Root/TitleBanner
@onready var _balloon_root: Control = $Root/BalloonRoot
@onready var _region_name: Label = $Root/RegionName
@onready var _town_btn: TextureButton = $Root/BottomBar/TownBtn
@onready var _quick_btn: TextureButton = $Root/BottomBar/QuickBtn
@onready var _hell_btn: TextureButton = $Root/BottomBar/HellBtn

var _dungeons: Array = []
## 两阶段状态机：title=横幅 / list=副本卡片列表
var _stage := "title"
var _selected_idx := 0
var _cards: Array = []
var _pins: Array = []
## 纹理缓存（open_with 反复进出触发区不重复 load）
var _tex_cache: Dictionary = {}


func _ready() -> void:
	visible = false
	_town_btn.pressed.connect(close)
	# 快速组队/挑战深渊派对：占位（后续接组队/深渊模式）
	_quick_btn.pressed.connect(func() -> void: log.info("DungeonSelectWindow: 快速组队（未实现）"))
	_hell_btn.pressed.connect(func() -> void: log.info("DungeonSelectWindow: 挑战深渊派对（未实现）"))


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_UP:
			_move_selection(-1)
			get_viewport().set_input_as_handled()
		KEY_DOWN:
			_move_selection(1)
			get_viewport().set_input_as_handled()
		KEY_SPACE, KEY_ENTER:
			if _stage == "list":
				_enter_selected()
				get_viewport().set_input_as_handled()


## 打开世界地图：默认 title 阶段（横幅），挂起场景树锁玩家
func open_with(worldmap: Dictionary) -> void:
	_dungeons = worldmap.get("dungeons", [])
	_bg_texture(worldmap)
	_stage = "title"
	_selected_idx = 0
	_region_name.text = _dungeon_name(0)
	_clear_dynamic()
	_apply_stage()
	get_tree().paused = true
	visible = true
	# 原版流程：横幅展示约 1.2s 后自动过渡到副本列表（SceneTreeTimer 默认 process_always，暂停期照走）
	get_tree().create_timer(1.2).timeout.connect(_on_intro_timeout)


## 过渡守卫：期间被关闭/已手动进入列表则不重复触发
func _on_intro_timeout() -> void:
	if visible and _stage == "title":
		_enter_list()


func _enter_list() -> void:
	_stage = "list"
	_apply_stage()
	_update_selection()


func close() -> void:
	get_tree().paused = false
	visible = false


func _bg_texture(worldmap: Dictionary) -> void:
	($Root/Background as TextureRect).texture = _tex(str(worldmap.get("bg", "lorien_bg.png")))


func _dungeon_name(idx: int) -> String:
	if idx < 0 or idx >= _dungeons.size():
		return ""
	return str(_dungeons[idx].get("name", ""))


# ═══════════════════════════════════════════════════════════════
# 两阶段切换
# ═══════════════════════════════════════════════════════════════

func _apply_stage() -> void:
	var listing := _stage == "list"
	_title_banner.visible = not listing
	_balloon_root.visible = listing
	if listing and _cards.is_empty():
		_build_listing()


## ↑↓：title 阶段立即跳入 list（跳过横幅过渡）；list 阶段循环切换
func _move_selection(dir: int) -> void:
	if _stage != "list":
		_enter_list()
		return
	_selected_idx = wrapi(_selected_idx + dir, 0, _dungeons.size())
	_update_selection()


func _update_selection() -> void:
	for i in _cards.size():
		(_cards[i] as DungeonCard).set_selected(i == _selected_idx)
	_region_name.text = _dungeon_name(_selected_idx)


func _enter_selected() -> void:
	if _selected_idx >= 0 and _selected_idx < _dungeons.size():
		_select_dungeon(_dungeons[_selected_idx])


# ═══════════════════════════════════════════════════════════════
# list 阶段动态构建：圆点(f77) + 引线 + 卡片(f1 框)
# ═══════════════════════════════════════════════════════════════

func _clear_dynamic() -> void:
	_cards.clear()
	_pins.clear()
	for c in _balloon_root.get_children():
		c.queue_free()


func _build_listing() -> void:
	for i in _dungeons.size():
		var d: Dictionary = _dungeons[i]
		var pos: Array = d.get("pos", [])
		if pos.size() != 2:
			continue  # 无坐标的副本不出标记（后续 worldmap 数据驱动）
		var pin_center := Vector2(_sx(float(pos[0])), _sy(float(pos[1])))
		# 引线（先加压底）
		var line := Line2D.new()
		line.width = 2.0
		line.default_color = Color(0.05, 0.05, 0.05, 0.85)
		var card_pos := _card_position(pin_center)
		line.add_point(card_pos + Vector2(CARD_SIZE.x * 0.5, CARD_SIZE.y))
		line.add_point(pin_center)
		_balloon_root.add_child(line)
		# 位置圆点
		var pin := TextureButton.new()
		pin.texture_normal = _tex("node_pin.png")
		pin.ignore_texture_size = true
		pin.stretch_mode = TextureButton.STRETCH_SCALE
		pin.size = PIN_SIZE
		pin.position = pin_center - PIN_SIZE * 0.5
		pin.mouse_entered.connect(_on_pin_hover.bind(i))
		pin.pressed.connect(_select_dungeon.bind(d))
		_balloon_root.add_child(pin)
		_pins.append(pin)
		# 副本卡片
		var card := _build_card(d, i)
		card.position = card_pos
		_balloon_root.add_child(card)
		_cards.append(card)
	_update_selection()


## 卡摆在圆点上方，卡底中心对齐圆点 x，卡底与圆点顶留 LINE_GAP 引线段
func _card_position(pin_center: Vector2) -> Vector2:
	return pin_center + Vector2(
		-CARD_SIZE.x * 0.5,
		-PIN_SIZE.y * 0.5 - LINE_GAP - CARD_SIZE.y
	)


func _build_card(d: Dictionary, idx: int) -> DungeonCard:
	var card := DungeonCard.new()
	card.custom_minimum_size = CARD_SIZE
	card.size = CARD_SIZE
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# f1 黑花纹卡框
	var frame := TextureRect.new()
	frame.texture = _tex("card_frame.png")
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.size = CARD_SIZE
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.gui_input.connect(_on_card_gui_input.bind(_dungeons[idx]))
	frame.mouse_entered.connect(_on_pin_hover.bind(idx))
	card.frame = frame
	card.add_child(frame)
	# 名字（顶部）
	card.add_child(_make_label(str(d.get("name", "?")), Vector2(8, 5), Vector2(CARD_SIZE.x - 16, 16),
		12, Color(0.96, 0.94, 0.86)))
	# 等级范围（仅选中显示；max_level 缺省=不封顶 → "Lv.002+"）
	var mn := int(d.get("min_level", 1))
	var mx := int(d.get("max_level", 99))
	var lv_text := "Lv.%03d~%03d" % [mn, mx] if mx < 99 else "Lv.%03d+" % mn
	var lv := _make_label(lv_text, Vector2(8, 21), Vector2(CARD_SIZE.x - 16, 11),
		9, Color(0.72, 0.72, 0.72))
	card.lv_label = lv
	card.add_child(lv)
	# 场景图（slot 图裁掉顶部烤图名字条）
	var art := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = _tex(str(d.get("icon", "slot_1.png")))
	atlas.region = SLOT_ART_REGION
	art.texture = atlas
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.position = Vector2(10, 34)
	art.size = ART_SIZE
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(art)
	return card


func _make_label(text: String, pos: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.position = pos
	lb.size = size
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_color_override("font_color", color)
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 3)
	lb.add_theme_font_size_override("font_size", font_size)
	return lb


func _on_pin_hover(idx: int) -> void:
	if _stage != "list":
		_enter_list()
		_selected_idx = idx
		_update_selection()
		return
	if _selected_idx != idx:
		_selected_idx = idx
		_update_selection()


func _on_card_gui_input(event: InputEvent, d: Dictionary) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_select_dungeon(d)


func _select_dungeon(d: Dictionary) -> void:
	get_tree().paused = false
	visible = false
	dungeon_selected.emit(d)


# ═══════════════════════════════════════════════════════════════
# 坐标与资源工具
# ═══════════════════════════════════════════════════════════════

## UI 空间坐标 → 屏幕坐标（70宽屏客户端为横向拉伸，Y 1:1）
func _sx(x: float) -> float:
	return x * WIN_SIZE.x / UI_SPACE.x


func _sy(y: float) -> float:
	return y * WIN_SIZE.y / UI_SPACE.y


func _tex(file: String) -> Texture2D:
	if not _tex_cache.has(file):
		_tex_cache[file] = load(ASSET_DIR + file)
	return _tex_cache[file]
