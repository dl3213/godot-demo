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

const COLOR_TEXT := Color(0.9, 0.9, 0.95)

const COLOR_CARD_BG := Color(0.15, 0.15, 0.22, 0.85)
const COLOR_CARD_HOVER := Color(0.25, 0.28, 0.38, 0.9)
const COLOR_CARD_SELECTED := Color(0.3, 0.42, 0.58, 0.95)
const COLOR_CARD_DISABLED := Color(0.1, 0.1, 0.12, 0.6)
const COLOR_CARD_BORDER := Color(0.6, 0.7, 0.9, 0.0)
const COLOR_CARD_BORDER_SEL := Color(0.5, 0.7, 1.0, 0.8)

const TOP_RATIO: float = 0.5
const CARD_AREA_TOP: float = 0.15
const CARD_AREA_BOTTOM: float = 0.95

const CARD_W: float = 160.0
const CARD_H: float = 200.0
const CARD_GAP: float = 24.0

const STAT_NAMES := ["力量", "智力", "速度", "体力"]

var CLASS_MAP: Dictionary = {}

# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

var _characters: Array = []
var _cards: Dictionary[String, Button] = {}        # id → Button
var _selected_id: String = ""
var _stat_fills: Dictionary[String, ColorRect] = {}

# tscn 静态节点（CharacterSelectScene.tscn，2026-09-04 节点化改造）
@onready var _card_container: Control = $TopSection/CardContainer
@onready var _grid_container: GridContainer = $TopSection/CardContainer/CardGrid
@onready var _left_portrait: TextureRect = $LeftSection/LeftPortrait
@onready var _left_name: Label = $LeftSection/LeftName
@onready var _center_demo: SubViewportContainer = $CenterSection/CenterDemo
@onready var _demo_viewport: SubViewport = $CenterSection/CenterDemo/DemoViewport
@onready var _start_btn: Button = $CenterSection/StartBtn
@onready var _desc_label: Label = $RightSection/DescLabel
var _demo_camera: Camera2D = null  # 预览相机（复用单实例，避免重复创建堆积，2026-09-02 修复 B4）


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _ready() -> void:
	CLASS_MAP = {
		"swordman":  {"scene": "res://main/player/GhostKnight_male/GhostKnight_male.tscn", "stats": "res://main/player/GhostKnight_male/GhostKnight_male_base.tres"},
		"f_swordman":{"scene": "res://main/player/GhostKnight_female/GhostKnight_female.tscn", "stats": "res://main/player/GhostKnight_female/GhostKnight_female_base.tres"},
		"f_gunner":  {"scene": "res://main/player/Gunner_female/Gunner_female.tscn", "stats": "res://main/player/Gunner_female/Gunner_female_base.tres"},
	}
	_load_characters()
	_build_cards()

	# 状态条 Fill 收集（tscn Bar0..Bar3，顺序 = STAT_NAMES）
	for i in STAT_NAMES.size():
		_stat_fills[STAT_NAMES[i]] = $RightSection.get_node("Bar%d/Fill" % i)

	# 注：DemoViewport 尺寸由 SubViewportContainer(stretch=true) 自动同步，勿手动设置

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

func _build_cards() -> void:
	# 列数寻优（CardContainer 占屏宽 0.08..0.92、上半区高度 0.15..0.95，见 tscn 锚点）
	var screen := r.windowSize()
	var sec_h := screen.y * TOP_RATIO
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
	_grid_container.columns = best_cols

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





# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════


# ═══════════════════════════════════════════════════════
# ═══════════════════════════════════════════════════════

func _start_bgm() -> void:
	EventBus.bgm_play.emit("res://assets/dnf/Dungeon and Fighter - 登录界面音乐(大转移前) - character select stage.mp3", 1.5)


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
	_clear_demo_characters()


func _clear_demo_characters() -> void:
	for child in _demo_viewport.get_children():
		child.queue_free()
	_demo_camera = null  # 旧相机已 queue_free，引用清空（复用标记）


func _setup_demo(data: Dictionary) -> void:
	var cid: String = data.get("id", "")
	log.info("setup_demo cid={}", cid)
	_clear_demo_characters()

	if cid in CLASS_MAP:
		var entry: Dictionary = CLASS_MAP[cid]
		var CharClass = entry["scene"]
		var stats_path: String = entry["stats"]
		_setup_character_instance(CharClass, stats_path, cid)
	else:
		_setup_preview_image(data)


func _setup_character_instance(scene_path: String, stats_path: String, cid: String = "") -> void:
	log.info("setup_character cid={} scene={} vp_size={}",
		cid, scene_path, _demo_viewport.size)

	var scene := load(scene_path) as PackedScene
	if scene == null:
		push_error("场景加载失败: " + scene_path)
		return

	var char_instance: Node = scene.instantiate()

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

	# 预览相机：复用单实例（每次 add 新 Camera2D 会堆积且依赖 queue_free 时序）
	if _demo_camera == null:
		_demo_camera = Camera2D.new()
		_demo_viewport.add_child(_demo_camera)
	_demo_camera.enabled = true
	_demo_camera.position = char_pos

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
	# 仅当角色显式配置 preview 字段时显示静态预览图（当前三职业走 CLASS_MAP 实例化，不走此分支）
	var preview_path: String = data.get("preview", "")
	if preview_path.is_empty():
		return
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

	Global.current_character_id = _selected_id
	_start_btn.text = "Loading..."
	_start_btn.disabled = true

	if not target_scene.is_empty():
		_switch_by_scene_id(target_scene)
		return

	if not scene_path.is_empty():
		_load_tscn(scene_path)


func _switch_by_scene_id(scene_id: String) -> void:
	log.info("CharacterSelect: 切换到场景 [{}]，角色 [{}]", scene_id, _selected_id)

	if scene_id == "serias_room":
		var room := preload("res://main/scene/SeriasRoom/SeriasRoom.tscn").instantiate()
		SceneManager.goto(room, scene_id)
	else:
		# 占位兜底（原 arena 分支已随 Arena 死代码删除 2026-09-02，selectable_characters 全指向 serias_room）
		var placeholder := _build_placeholder(scene_id)
		SceneManager.goto(placeholder, scene_id)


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
		await Global.get_tree().process_frame

	var scene = ResourceLoader.load_threaded_get(path) as PackedScene
	if scene:
		Global.get_tree().change_scene_to_packed(scene)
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
