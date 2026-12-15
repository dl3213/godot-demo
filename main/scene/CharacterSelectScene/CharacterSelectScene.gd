# ═══════════════════════════════════════════════════════════════
# DNF 70版创建角色界面风格
# 全屏职业立绘背景 + 左侧纵列职业图标列 + 底部游戏开始按钮
# 素材来源: 本子包 assets/（源自70宽屏燃梦client Sprite解包，子包化 2026-09-05）
#   frames 52/88/58 立绘, 6-8/89-91/22-24 图标, selectcharacter 64-67 游戏开始按钮
# 立绘 1066x600 在 1119x600 视口 COVERED 居中裁切两侧各~26px
# ═══════════════════════════════════════════════════════════════
extends Control


const TownScenes := preload("res://common/TownScenes.gd")
const CHAR_CONFIG_PATH := "res://main/scene/CharacterSelectScene/selectable_characters.json"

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


@onready var _standing_art: TextureRect = $StandingArt
@onready var _icon_column: VBoxContainer = $IconColumn
@onready var _start_btn: TextureButton = $BottomBar/StartBtn
@onready var _corner_back_btn: Button = $CornerBackBtn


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
	# 恢复上次实际使用的角色；没有有效记录才选第一个可用角色。
	for d in _characters:
		if d.get("available", false):
			_select_character(d.id)
			break
	for d in _characters:
		if d.get("available", false) and d.id == Global.current_character_id:
			_select_character(d.id)
			_icon_buttons[d.id].set_pressed_no_signal(true)
			break
	call_deferred("_start_bgm")


# ═══════════════════════════════════════════════════════════════
# 图标列构建
# ═══════════════════════════════════════════════════════════════

func _build_icon_buttons() -> void:
	var group := ButtonGroup.new()

	for data: Dictionary in _characters:
		var btn := TextureButton.new()
		btn.toggle_mode = true
		btn.button_group = group
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(60, 54)
		btn.tooltip_text = str(data.name)
		btn.ignore_texture_size = true
		btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED

		var tex_normal := _load_tex(data.get("icon", ""))
		var tex_hover := _load_tex(data.get("icon_hover", ""))
		var tex_pressed := _load_tex(data.get("icon_selected", ""))

		if data.id == PlayerFactory.THE_SON and data.available:
			tex_normal = PlayerFactory.preview_icon(data)
			tex_hover = tex_normal
			tex_pressed = tex_normal

		# 无图标素材的角色（KOF 5 角色暂缺）：生成边框占位贴图
		if tex_normal == null:
			tex_normal = _make_placeholder_tex(PH_BORDER_NORMAL)
		if tex_hover == null:
			tex_hover = _make_placeholder_tex(PH_BORDER_HOVER)
		if tex_pressed == null:
			tex_pressed = _make_placeholder_tex(PH_BORDER_SELECTED)

		btn.texture_normal = tex_normal if tex_normal else tex_hover
		btn.texture_hover = tex_hover if tex_hover else tex_normal
		btn.texture_pressed = tex_pressed if tex_pressed else btn.texture_normal
		# 未选中角色也显示图标（disabled 仍用 normal 贴图）
		btn.texture_disabled = btn.texture_normal

		btn.disabled = not data.get("available", false)
		btn.set_meta("character_id", data.id)

		btn.pressed.connect(_on_icon_pressed.bind(data.id))
		_icon_column.add_child(btn)
		_icon_buttons[data.id] = btn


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


func _select_character(cid: String) -> void:
	_selected_id = cid

	# 查找角色数据
	var data: Dictionary = {}
	for d in _characters:
		if d.id == cid:
			data = d
			break
	if data.is_empty():
		return

	# 全屏立绘（1066x600，在 1119x600 视口 COVERED 居中裁切）
	_standing_art.texture = _load_tex(data.get("standing_art", ""))

	# 创建按钮：仅当角色配置了目标场景时可用
	var has_target: bool = (not data.get("target_scene", "").is_empty()) or (not data.get("scene", "").is_empty())
	_start_btn.disabled = not has_target


# ═══════════════════════════════════════════════════════════════
# 创建角色
# ═══════════════════════════════════════════════════════════════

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

	if _selected_id == PlayerFactory.THE_SON and not PlayerFactory.world_assets_ready(_selected_id):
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
		_loading = false


# ═══════════════════════════════════════════════════════════════
# 返回主菜单
# ═══════════════════════════════════════════════════════════════

func _on_back_pressed() -> void:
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
