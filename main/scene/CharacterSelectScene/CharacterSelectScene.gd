## 两组选角共用存档、确认与返回流程。浏览只更新本地选中项。
extends Control


const CHAR_CONFIG_PATH := PlayerFactory.ROSTER
const TownScenes := preload("res://common/TownScenes.gd")

# 游戏开始按钮四态贴图路径（118x47, selectcharacter 帧 64-67）
const BTN_START_NORMAL := "res://main/scene/CharacterSelectScene/assets/btn_start_normal.png"
const BTN_START_HOVER := "res://main/scene/CharacterSelectScene/assets/btn_start_hover.png"
const BTN_START_PRESSED := "res://main/scene/CharacterSelectScene/assets/btn_start_pressed.png"
const BTN_START_DISABLED := "res://main/scene/CharacterSelectScene/assets/btn_start_disabled.png"

# 背景色（极深蓝黑，作为 StandingArt 加载前的底色）
const BG_COLOR := Color(0.05, 0.05, 0.08, 1)

# 无图标占位边框色（对应图标三态框色：normal 灰 / hover 蓝 / selected 金）
const PH_BORDER_NORMAL := Color(0.42, 0.44, 0.5, 1.0)
const PH_BORDER_HOVER := Color(0.35, 0.62, 0.95, 1.0)
const PH_BORDER_SELECTED := Color(0.9, 0.72, 0.25, 1.0)


var _characters: Array = []
var _selected_id: String = ""
var _icon_buttons: Dictionary = {}  # cid → Button
var _loading: bool = false
var _dnf_ids: Array[String] = []
var _other_ids: Array[String] = []
var _last_dnf := ""
var _last_other := ""


@onready var _standing_art: TextureRect = $StandingArt
@onready var _icon_column: GridContainer = $IconColumn
@onready var _start_btn: TextureButton = $BottomBar/StartBtn
@onready var _corner_back_btn: Button = $CornerBackBtn
@onready var _dnf: Control = $DnfSelection
@onready var _card_defaults: Dictionary = {
	"series": $KofCard/Series.text, "hint": $KofCard/Hint.text,
	"path": $KofCard/Path.text, "bottom": $KofCard/Portrait.offset_bottom,
}


# ═══════════════════════════════════════════════════════════════
# 生命周期
# ═══════════════════════════════════════════════════════════════

func _ready() -> void:
	_load_characters()
	if _characters.is_empty():
		push_error("CharacterSelectScene: 角色配置为空")
		return
	_build_icon_buttons()
	_setup_start_button()
	_setup_corner_back_btn()
	$DnfSelection/Cards/Previous.pressed.connect(_step.bind(-1))
	$DnfSelection/Cards/Next.pressed.connect(_step.bind(1))
	$Roster.visible = not _other_ids.is_empty() and not _dnf_ids.is_empty()
	var remembered := PlayerFactory.current_cid()
	if remembered in _dnf_ids or remembered in _other_ids:
		_select_character(remembered)
	elif not _dnf_ids.is_empty():
		_select_character(_dnf_ids[0])
	elif not _other_ids.is_empty():
		_select_character(_other_ids[0])
	call_deferred("_start_bgm")


# ═══════════════════════════════════════════════════════════════
# 图标列构建
# ═══════════════════════════════════════════════════════════════

func _build_icon_buttons() -> void:
	var group := ButtonGroup.new()

	for data: Dictionary in _characters:
		var dnf: bool = data.has("selection_background")
		var btn := $DnfSelection/Cards.get_node(str(data.id)) as TextureButton if dnf else TextureButton.new()
		btn.toggle_mode = true
		btn.button_group = group
		btn.focus_mode = Control.FOCUS_NONE
		if not dnf:
			btn.custom_minimum_size = Vector2(60, 54)
			_icon_column.add_child(btn)
		btn.tooltip_text = str(data.name)
		btn.ignore_texture_size = true
		btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED

		if dnf:
			_dnf.setup_portrait(btn, data)
		else:
			_setup_other_portrait(btn, data)

		btn.disabled = not data.get("available", false)
		btn.set_meta("character_id", data.id)

		btn.pressed.connect(_on_icon_pressed.bind(data.id))
		if not btn.disabled:
			if dnf:
				_dnf_ids.append(data.id)
				$DnfSelection/Backdrop.queue_clip(data.selection_background)
			else:
				_other_ids.append(data.id)
		_icon_buttons[data.id] = btn


func _setup_other_portrait(btn: TextureButton, data: Dictionary) -> void:
	var tex_normal := _load_tex(data.get("icon", ""))
	var tex_hover := _load_tex(data.get("icon_hover", ""))
	var tex_pressed := _load_tex(data.get("icon_selected", ""))
	if data.id == PlayerFactory.THE_SON and data.available:
		tex_normal = PlayerFactory.preview_icon(data)
	if data.id in PlayerFactory.KOF_IDS or data.id in [PlayerFactory.THE_SON,PlayerFactory.YASUO]:
		tex_hover = tex_normal
		tex_pressed = tex_normal
		btn.draw.connect(_draw_portrait_border.bind(btn))

	# 无图标素材的角色（KOF 5 角色暂缺）：生成边框占位贴图
	if tex_normal == null:
		tex_normal = _make_placeholder_tex(PH_BORDER_NORMAL)
		btn.draw.connect(_draw_placeholder_name.bind(btn, str(data.name).get_slice(" · ", 0)))
	if tex_hover == null:
		tex_hover = _make_placeholder_tex(PH_BORDER_HOVER)
	if tex_pressed == null:
		tex_pressed = _make_placeholder_tex(PH_BORDER_SELECTED)

	btn.texture_normal = tex_normal if tex_normal else tex_hover
	btn.texture_hover = tex_hover if tex_hover else tex_normal
	btn.texture_pressed = tex_pressed if tex_pressed else btn.texture_normal
	# 未选中角色也显示图标（disabled 仍用 normal 贴图）
	btn.texture_disabled = btn.texture_normal


func _draw_portrait_border(btn: TextureButton) -> void:
	if btn.button_pressed or btn.is_hovered():
		btn.draw_rect(Rect2(Vector2.ZERO, btn.size), PH_BORDER_SELECTED if btn.button_pressed else PH_BORDER_HOVER, false, 2.0)


func _draw_placeholder_name(btn: TextureButton, title: String) -> void:
	btn.draw_string(btn.get_theme_default_font(), Vector2(0, 32), title, HORIZONTAL_ALIGNMENT_CENTER, btn.size.x, 12, Color("dddbe2"))


func _setup_start_button() -> void:
	var tex_normal := _load_tex(BTN_START_NORMAL)
	var tex_hover := _load_tex(BTN_START_HOVER)
	var tex_pressed := _load_tex(BTN_START_PRESSED)
	var tex_disabled := _load_tex(BTN_START_DISABLED)

	if tex_normal:
		_start_btn.texture_normal = tex_normal
	if tex_hover:
		_start_btn.texture_hover = tex_hover
	if tex_pressed:
		_start_btn.texture_pressed = tex_pressed
	if tex_disabled:
		_start_btn.texture_disabled = tex_disabled

	# 贴图 118x47 与节点尺寸一致，原生尺寸显示
	_start_btn.ignore_texture_size = true
	_start_btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED


## 右上角隐形返回按钮：立绘烤图自带原版"返回"小图标（背景自带非独立素材），
## 在其显示位置叠透明点击区，点击行为与左下返回一致
func _setup_corner_back_btn() -> void:
	var empty := StyleBoxEmpty.new()
	for state_name in ["normal", "hover", "pressed", "disabled", "focus"]:
		_corner_back_btn.add_theme_stylebox_override(state_name, empty)


# ═══════════════════════════════════════════════════════════════
# 选择逻辑
# ═══════════════════════════════════════════════════════════════

func _on_icon_pressed(cid: String) -> void:
	_select_character(cid)


func _switch_roster() -> void:
	if _dnf.visible and not _other_ids.is_empty():
		_select_character(_last_other if not _last_other.is_empty() else _other_ids[0])
	elif not _dnf_ids.is_empty():
		_select_character(_last_dnf if not _last_dnf.is_empty() else _dnf_ids[0])


func _step(direction: int) -> void:
	var ids := _dnf_ids if _dnf.visible else _other_ids
	if not ids.is_empty():
		_select_character(ids[wrapi(ids.find(_selected_id) + direction, 0, ids.size())])


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or _loading:
		return
	match (event as InputEventKey).keycode:
		KEY_LEFT: _step(-1)
		KEY_RIGHT: _step(1)
		KEY_ENTER, KEY_KP_ENTER: _on_start_pressed()
		KEY_ESCAPE: _on_back_pressed()
		_: return
	get_viewport().set_input_as_handled()


func _select_character(cid: String) -> void:
	if _loading or not _icon_buttons.has(cid) or _icon_buttons[cid].disabled:
		return
	# 首次自动恢复角色时保持安静，只在手动切换时试听。
	$KofCard/YasuoVoice.preview(cid == PlayerFactory.YASUO and not _selected_id.is_empty())
	_selected_id = cid
	# button_pressed 让 ButtonGroup 同步取消旧选项，键盘切换也只高亮一个头像。
	_icon_buttons[cid].button_pressed = true

	# 查找角色数据
	var data: Dictionary = {}
	for d in _characters:
		if d.id == cid:
			data = d
			break
	if data.is_empty():
		return

	var dnf := cid in _dnf_ids
	_dnf.visible = dnf
	_icon_column.visible = not dnf
	$BottomBar.visible = not dnf
	$VersionLabel.visible = not dnf
	_corner_back_btn.visible = not dnf
	$Roster.text = "其他角色  ›" if dnf else "‹  DNF 角色"
	$KofCard.visible = cid in PlayerFactory.KOF_IDS or cid in [PlayerFactory.THE_SON,PlayerFactory.YASUO]
	_standing_art.texture = null
	if dnf:
		_last_dnf = cid
		_dnf.show_character(data)
	else:
		_last_other = cid
		$DnfSelection/Backdrop.select_clip("")
		var art := _load_tex(data.get("standing_art", ""))
		if $KofCard.visible:
			var preview := cid == PlayerFactory.THE_SON
			$KofCard/Series.text = "HOTLINE MIAMI 2" if preview else _card_defaults.series
			$KofCard/Hint.text = "城镇换装   ·   1 太刀    2 指虎    3 双枪" if preview else _card_defaults.hint
			$KofCard/Path.text = "方向键行走，双击左或右并按住奔跑。" if preview else _card_defaults.path
			$KofCard/Portrait.offset_bottom = 579.0 if preview else _card_defaults.bottom
			if cid == PlayerFactory.YASUO:
				$KofCard/Series.text = "LEAGUE OF LEGENDS"
				$KofCard/Hint.text = "X  四段普攻    C  跳跃    Q W E R  技能    K  指令"
				$KofCard/Path.text = "Q 命中两次，再用 Q 或 EQ 击飞，按 R 追击。\n站立时按 1 玩笑、2 挑衅、3 吹笛、4 大笑。"
				$KofCard/Portrait.offset_bottom = 579.0
			$KofCard/Portrait.texture = art
			$KofCard/Title.text = data.name
			$KofCard/Subtitle.text = data.desc
		else:
			_standing_art.texture = art

	# 创建按钮：仅当角色配置了目标场景时可用
	var has_target: bool = (not data.get("target_scene", "").is_empty()) or (not data.get("scene", "").is_empty())
	_start_btn.disabled = not has_target or not data.get("available", false)
	$DnfSelection/Start.disabled = _start_btn.disabled


# ═══════════════════════════════════════════════════════════════
# 创建角色
# ═══════════════════════════════════════════════════════════════

func _on_start_pressed() -> void:
	if _selected_id.is_empty() or _start_btn.disabled:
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
	if _selected_id == PlayerFactory.THE_SON and not PlayerFactory.world_assets_ready(_selected_id):
		_start_btn.disabled = true
		return
	if _selected_id == PlayerFactory.YASUO and (not PlayerFactory.world_assets_ready(_selected_id) or PlayerFactory.YasuoArt.frames() == null):
		_start_btn.disabled = true
		return

	if target_scene.is_empty() and scene_path.is_empty():
		push_warning("角色 %s 未配置目标场景" % _selected_id)
		return

	if _loading:
		return
	_loading = true

	Global.current_character_id = _selected_id

	_start_btn.disabled = true
	$DnfSelection/Start.disabled = true

	if not target_scene.is_empty():
		_switch_by_scene_id(target_scene)
		return

	# scene_path 分支（旧 ResourceLoader threaded 路径）——当前全角色 target_scene 有值，
	# 此分支仅为兼容保留；如有角色仅配 scene 不配 target_scene，走 SceneManager
	# 直接实例化场景（scene_path 为 res:// 主路径的 .tscn）
	var loaded_scene := load(scene_path) as PackedScene
	if loaded_scene:
		var inst := loaded_scene.instantiate()
		var scene_id := scene_path.get_file().get_basename()
		SceneManager.goto(inst, scene_id)
	else:
		push_error("场景加载失败: " + scene_path)
		_start_btn.disabled = false
		$DnfSelection/Start.disabled = false
		_loading = false


# ═══════════════════════════════════════════════════════════════
# 返回主菜单
# ═══════════════════════════════════════════════════════════════

func _on_back_pressed() -> void:
	if _loading:
		return
	_loading = true
	preload("res://main/scene/LoadingScene.gd").goto(
		preload("res://main/scene/MainMenuScene.gd").new(),
		"main_menu"
	)


# ═══════════════════════════════════════════════════════════════
# 场景切换
# ═══════════════════════════════════════════════════════════════

func _switch_by_scene_id(scene_id: String) -> void:
	log.info("CharacterSelect: 切换到场景 [{}]，角色 [{}]", scene_id, _selected_id)

	if scene_id == "serias_room":
		var room := TownScenes.instantiate(TownScenes.ROOM_PATH,1,1,true)
		SceneManager.goto(room, scene_id)
	elif scene_id == "elvengard":
		# 太子使用艾尔文防线室外出生点。
		SceneManager.goto(TownScenes.instantiate(TownScenes.path_for(1, 0)), scene_id)
	else:
		# 占位兜底（selectable_characters 全指向 serias_room，此分支当前不可达）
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
	label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.95))
	label.size = r.windowSize()
	label.position = Vector2(0, 0)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	placeholder.add_child(label)

	return placeholder


# ═══════════════════════════════════════════════════════════════
# BGM
# ═══════════════════════════════════════════════════════════════

func _start_bgm() -> void:
	EventBus.bgm_play.emit("res://assets/dnf/Dungeon and Fighter - 登录界面音乐(大转移前) - character select stage.mp3", 1.5)


# ═══════════════════════════════════════════════════════════════
# 数据加载
# ═══════════════════════════════════════════════════════════════

func _load_characters() -> void:
	# 唯一读取入口（ConfigStore：BOM 剥离 + 解析失败带路径/行号上报）
	var config := ConfigStore.read_dict(CHAR_CONFIG_PATH)
	_characters = config.get("characters", [])
	for entry: Dictionary in _characters:
		if not PlayerFactory.world_assets_ready(entry.id):
			entry.available = false
			entry.name = str(entry.name) + " · 缺少本地素材"
			entry.icon = ""


# ═══════════════════════════════════════════════════════════════
# 纹理加载（运行时 PNG 无 .import sidecar）
# ═══════════════════════════════════════════════════════════════

static func _load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if ResourceLoader.exists(path, "Texture2D"):
		return load(path) as Texture2D
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) == OK:
			return ImageTexture.create_from_image(img)
	push_error("纹理加载失败 ", path)
	return null


## 生成 60x60 边框占位贴图（内部深色填充 + 3px 边框，无图标角色用）
static func _make_placeholder_tex(border: Color) -> ImageTexture:
	var s := 60
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(border)
	img.fill_rect(Rect2i(3, 3, s - 6, s - 6), Color(0.09, 0.09, 0.13, 0.92))
	return ImageTexture.create_from_image(img)
