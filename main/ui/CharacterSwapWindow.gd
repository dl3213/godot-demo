extends CanvasLayer
## 角色切换弹窗（2026-10-05）
## 用途：在**城镇/地下城场景内**按 ` 键弹出，选择正式角色 → 原地替换当前玩家
##       （场景状态不变：不切场景、保留怪/门/相机/位置）。
## 与 CharacterSelectScene 的区别：CSS 是开局全屏创建角色并切场景；本窗是运行时原地换人。
## 和开局选角共用名单。城镇额外接受展示角色，副本与道场只列可战斗角色。
## 视觉：复用 CSS 子包素材（图标三态 + 全身立绘），风格与创建角色界面一致。
## 暂停：open 时挂起场景树（自身 process_mode=WHEN_PAUSED 存活），close/选中后恢复。

signal character_selected(cid: String)

const CHAR_CONFIG_PATH := PlayerFactory.ROSTER
const TownArrival := preload("res://common/TownArrival.gd")
const ASSET_DIR := "res://main/scene/CharacterSelectScene/assets/"

## 可战斗角色经共享房间进入游戏世界。
const PLAYABLE_TARGET_SCENE := "serias_room"

const BUBBLE_SIZE := Vector2(520, 456)
const ICON_SIZE := Vector2(64, 64)

## 无图标占位边框色（与 CSS 同：normal 灰 / selected 金）
const PH_BORDER_NORMAL := Color(0.42, 0.44, 0.5, 1.0)
const PH_BORDER_SELECTED := Color(0.9, 0.72, 0.25, 1.0)


var _characters: Array = []
var _selected_id: String = ""
var _icons: Dictionary = {}       # cid → TextureButton

var _root: Control
var _standing: TextureRect
var _icon_row: GridContainer
var _name_label: Label


func _ready() -> void:
	visible = false
	_load_characters()
	_build_ui()


func _exit_tree() -> void:
	# 场景切换可能直接释放窗口，不能把 SceneTree 留在 paused 状态。
	if get_tree() != null and get_tree().paused:
		get_tree().paused = false


## 打开弹窗（外部调用）；current_cid 用于默认高亮当前角色
func open(current_cid: String) -> void:
	if visible:
		return
	_select(current_cid if _has_char(current_cid) else _first_cid())
	get_tree().paused = true
	visible = true


func close() -> void:
	get_tree().paused = false
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	# Esc / 再按 ` → 关闭（不换人）
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_switch_character"):
		close()
		get_viewport().set_input_as_handled()


# ─────────────────────────── UI 构建 ───────────────────────────

func _build_ui() -> void:
	# 半透明遮罩（拦截下层点击）
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	# 中央气泡
	_root = PanelContainer.new()
	_root.custom_minimum_size = BUBBLE_SIZE
	_root.anchor_left = 0.5
	_root.anchor_top = 0.5
	_root.anchor_right = 0.5
	_root.anchor_bottom = 0.5
	_root.offset_left = -BUBBLE_SIZE.x * 0.5
	_root.offset_top = -BUBBLE_SIZE.y * 0.5
	_root.offset_right = BUBBLE_SIZE.x * 0.5
	_root.offset_bottom = BUBBLE_SIZE.y * 0.5
	add_child(_root)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12, 0.98)
	style.border_color = Color(0.85, 0.72, 0.35, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	_root.add_theme_stylebox_override("panel", style)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	_root.add_child(vb)

	var title := Label.new()
	title.text = "选择角色（` / Esc 关闭）"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.95, 0.9, 0.7))
	vb.add_child(title)

	# 立绘区
	_standing = TextureRect.new()
	_standing.custom_minimum_size = Vector2(0, 210)
	_standing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_standing.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_standing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_standing)

	# 名字
	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 15)
	_name_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.6))
	vb.add_child(_name_label)

	# 图标行
	_icon_row = GridContainer.new()
	_icon_row.columns = 7 if _characters.size() > 12 else 6
	_icon_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon_row.add_theme_constant_override("h_separation", 6 if _icon_row.columns == 7 else 10)
	_icon_row.add_theme_constant_override("v_separation", 8)
	vb.add_child(_icon_row)

	_build_icon_buttons()


func _build_icon_buttons() -> void:
	var group := ButtonGroup.new()
	for data: Dictionary in _characters:
		var cid := str(data.get("id", ""))
		var btn := TextureButton.new()
		btn.toggle_mode = true
		btn.button_group = group
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = ICON_SIZE
		btn.ignore_texture_size = true
		btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		btn.tooltip_text = str(data.name)

		var tex_normal := _load_tex(str(data.get("icon", "")))
		if cid == PlayerFactory.THE_SON:
			tex_normal = PlayerFactory.preview_icon(data)
		var tex_hover := _load_tex(str(data.get("icon_hover", "")))
		var tex_pressed := _load_tex(str(data.get("icon_selected", "")))
		if tex_normal == null:
			tex_normal = _placeholder_tex(PH_BORDER_NORMAL)
			tex_pressed = _placeholder_tex(PH_BORDER_SELECTED)
		if tex_hover == null:
			tex_hover = tex_normal
		if tex_pressed == null:
			tex_pressed = tex_normal
		btn.texture_normal = tex_normal
		btn.texture_hover = tex_hover
		btn.texture_pressed = tex_pressed

		btn.pressed.connect(_on_icon_pressed.bind(cid))
		_icon_row.add_child(btn)
		_icons[cid] = btn


# ─────────────────────────── 选择逻辑 ───────────────────────────

func _on_icon_pressed(cid: String) -> void:
	_select(cid)
	# 选中即确认换人
	character_selected.emit(cid)
	close()


func _select(cid: String) -> void:
	_selected_id = cid
	var data := _find(cid)
	if data.is_empty():
		return
	_standing.texture = _load_tex(str(data.get("standing_art", "")))
	_name_label.text = str(data.get("name", cid))
	if _icons.has(cid):
		(_icons[cid] as TextureButton).button_pressed = true


# ─────────────────────────── 数据/工具 ───────────────────────────

func _load_characters() -> void:
	var all: Array = ConfigStore.read_dict(CHAR_CONFIG_PATH).get("characters", [])
	_characters = []
	var in_town := not TownArrival.describe(get_parent()).is_empty()
	for d: Dictionary in all:
		# 太子目前只有城镇动作，地下城和道场仅列出战斗角色。
		var allowed: bool = in_town if d.id == PlayerFactory.THE_SON else d.get("target_scene", "") == PLAYABLE_TARGET_SCENE
		if allowed and d.get("available", false) and PlayerFactory.world_assets_ready(str(d.id)):
			_characters.append(d)


func _find(cid: String) -> Dictionary:
	for d in _characters:
		if str(d.get("id", "")) == cid:
			return d
	return {}


func _has_char(cid: String) -> bool:
	return not _find(cid).is_empty()


func _first_cid() -> String:
	return str(_characters[0].get("id", "")) if not _characters.is_empty() else ""


static func _load_tex(path: String) -> Texture2D:
	if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
		return load(path) as Texture2D
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	if img.load(path) == OK:
		return ImageTexture.create_from_image(img)
	return null


static func _placeholder_tex(border: Color) -> ImageTexture:
	var s := 72
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(border)
	img.fill_rect(Rect2i(3, 3, s - 6, s - 6), Color(0.09, 0.09, 0.13, 0.92))
	return ImageTexture.create_from_image(img)
