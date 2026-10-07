@tool
class_name TownMap
extends CanvasLayer

## 世界地图（DNF 风格）
## 按 N（InputMap 动作 ui_worldmap）弹出/关闭，Esc（ui_cancel）仅关闭，点击遮罩关闭。
##
## 编辑器预览（@tool）：直接打开 TownMap.tscn 即在 2D 视图构建可见内容——布局按
##   project.godot 的 viewport 1119×600 计算（与运行时窗口同分辨率，观感一致）；
##   Inspector 的 preview_continent 可切大洲（运行时忽略该值，始终默认大洲开）；
##   编辑器下不隐藏、不接输入、不接遮罩点击（接线只属于运行时）。
##
## 数据驱动（P2 重建，取代旧版 19 帧硬编码拼贴）：
##   · 大洲/城镇 → config/continents.json（towns[].rect 仅作数据存档；**城镇白字标签已按
##     用户要求移除 2026-10-07**——地名统一用原素材画板自带的字；regions 数据仍在
##     JSON 里存档，区域点也已整套移除——不画标记/名称/等级，也不可点选）
##   · IMG 帧画布坐标 → config/worldmap_frame_coords.json（拼贴裁切用，PNG 已按帧导出）
## 节点骨架在 TownMap.tscn（遮罩/地图容器/背景/拼贴层/城镇层/顶栏横幅），本脚本只负责内容构建与交互。
##
## 鼠标过滤设计：遮罩 STOP（点空处关闭）；地图内容全部 IGNORE（点击透传给遮罩）。
## 缺素材不回落：读不到就是该层不画 + 一条 push_warning（项目约定，禁止静默兜底贴图）。

## 大洲数据（城镇 rect / 区域 point、level 等）
const CONTINENTS_PATH := "res://config/continents.json"
## 各世界地图 IMG 的帧画布坐标（x/y/w/h 裁切）
const FRAME_COORDS_PATH := "res://config/worldmap_frame_coords.json"
## 背景 PNG（整画布 800×600，按 continents 的 background_frame 取帧）
const BG_PNG_FMT := "res://assets/dnf/worldmap/worldmap_background_png/%04d.png"
## 地图拼贴 PNG（按帧号取，坐标见 FRAME_COORDS_PATH）
const MAP_PNG_FMT := "res://assets/dnf/worldmap/%s_worldmap_png/%04d.png"

## 逻辑画布尺寸（DNF 世界地图 800×600）
const BG_W := 800.0
const BG_H := 600.0
## 顶栏（标题横幅）逻辑高度（title_banner.png = 800×72）
const TOPBAR_H := 72.0
## 适配窗口时的留白系数（沿用旧版 0.85 观感）
const FIT_RATIO := 0.85
## 默认显示的大洲
const DEFAULT_CONTINENT := "arad"
## 静态拼贴所属大洲：该大洲的切片直接序列化在 TownMap.tscn 的 MapRoot/Pieces 里
## （19 张原素材 PNG，编辑器可逐张拖动微调、Ctrl+S 持久；脚本只显隐、绝不重建/清除）
const STATIC_PIECES_CONTINENT := "arad"

## 编辑器预览用大洲（仅 @tool 消费；运行时 _ready 不读它，始终从 DEFAULT_CONTINENT 开）。
## ⚠️ 项目 @tool 铁律：只在 Inspector 里改它，运行期代码永不写这个导出项。
@export_enum("arad", "heaven", "shonan") var preview_continent: String = DEFAULT_CONTINENT:
	set(v):
		preview_continent = v
		# 编辑器里切下拉框即时重建预览（_built_id=="" 说明 _ready 还没跑、配置未加载，跳过）
		if Engine.is_editor_hint() and _built_id != "":
			set_continent(v)

# ── 逻辑布局尺寸（绘制时统一 ×scale）──
const HINT := Vector2(800, 22)            # 底部键位提示

@onready var _dim: ColorRect = $Dim
@onready var _map_root: Control = $MapRoot
@onready var _bg: TextureRect = $MapRoot/Bg
@onready var _pieces: Control = $MapRoot/Pieces
@onready var _dyn_pieces: Control = $MapRoot/DynPieces
@onready var _town_layer: Control = $MapRoot/TownLayer
@onready var _top_bar: Control = $MapRoot/TopBar
@onready var _banner: TextureRect = $MapRoot/TopBar/Banner

var _is_open := false
## 当前大洲 id（arad/heaven/shonan）
var _continent_id := DEFAULT_CONTINENT
## 已构建的大洲（"" = 尚未构建；与 _continent_id 不一致时下次打开重建）
var _built_id := ""
## continents.json 的 {id → 大洲字典}
var _continents: Dictionary = {}
## worldmap_frame_coords.json 的 {键 → {frames:[…]}}
var _frame_coords: Dictionary = {}
## 底部键位提示（重建时先释放）
var _hint: Label = null
## 编辑器预览背景（动态创建、owner=null → 永不序列化进 tscn；重建时先释放）
var _preview_bg: TextureRect = null


func _ready() -> void:
	if Engine.is_editor_hint():
		# 编辑器预览：直接构建可见内容——不隐藏、不接线（接线只属于运行时）
		_continent_id = preview_continent
		_load_config()
		_build()
		return
	layer = 128
	_load_config()
	_dim.gui_input.connect(_on_dim_input)
	_hide()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return  # 编辑器里 N/Esc 不弹地图（预览常驻，免得 toggle 把预览藏没了）
	if event.is_action_pressed("ui_worldmap"):
		toggle()
		get_viewport().set_input_as_handled()
	elif _is_open and event.is_action_pressed("ui_cancel"):
		# Esc 只在打开时消费，避免抢走 TownMenu 等其它 Esc 处理
		_hide()
		get_viewport().set_input_as_handled()


## 弹出/关闭切换。
func toggle() -> void:
	if _is_open:
		_hide()
	else:
		_show()


## 切换显示的大洲（id 无效则告警并保持现状）。
func set_continent(id: String) -> void:
	if not _continents.has(id):
		push_warning("TownMap: 未知大洲 %s" % id)
		return
	_continent_id = id
	if _is_open or Engine.is_editor_hint():
		# 运行时只在打开状态下重建；编辑器里预览常驻、改大洲立即重建
		_build()


func _show() -> void:
	_is_open = true
	if _built_id != _continent_id:
		_build()
	visible = true


func _hide() -> void:
	_is_open = false
	visible = false


# ─────────────────────────── 数据加载 ───────────────────────────


func _load_config() -> void:
	var raw: Dictionary = ConfigStore.read_dict(CONTINENTS_PATH)
	for c: Variant in raw.get("continents", []):
		if c is Dictionary and c.has("id"):
			_continents[String(c["id"])] = c
	_frame_coords = ConfigStore.read_dict(FRAME_COORDS_PATH)
	if _continents.is_empty():
		push_warning("TownMap: 大洲数据为空 %s" % CONTINENTS_PATH)
	if _frame_coords.is_empty():
		push_warning("TownMap: 帧坐标数据为空 %s" % FRAME_COORDS_PATH)
	if not _continents.has(_continent_id):
		_continent_id = DEFAULT_CONTINENT


# ─────────────────────────── 构建 ───────────────────────────


func _build() -> void:
	_clear_content()
	var continent: Dictionary = _continents.get(_continent_id, {})
	if continent.is_empty():
		return

	var screen := _screen_size()
	var scale := _fit_scale(screen.x, screen.y, BG_W, BG_H)
	# 800×600 逻辑画布居中缩放（沿用旧版布局口径）
	_map_root.position = (screen - Vector2(BG_W, BG_H) * scale) / 2.0
	_map_root.size = Vector2(BG_W, BG_H) * scale
	_top_bar.position = Vector2.ZERO
	_top_bar.size = Vector2(BG_W, TOPBAR_H) * scale
	# 横幅贴满 TopBar：默认 KEEP_SIZE 会被贴图原尺寸 800×72 撑出地图宽度
	_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner.stretch_mode = TextureRect.STRETCH_SCALE

	# 背景（整画布，无裁切）
	var bg_path := BG_PNG_FMT % int(continent.get("background_frame", 0))
	var bg_tex := load(bg_path) as Texture2D
	if bg_tex == null:
		push_warning("TownMap: 背景贴图缺失 %s" % bg_path)
	if Engine.is_editor_hint():
		# 编辑器预览：动态 TextureRect（owner=null → 永不写进 tscn，避免把
		# gitignored 的 res://assets/ 背景路径序列化进已跟踪的 TownMap.tscn）
		_preview_bg = TextureRect.new()
		_preview_bg.name = "PreviewBg"
		_preview_bg.texture = bg_tex
		_preview_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_preview_bg.stretch_mode = TextureRect.STRETCH_SCALE
		_preview_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_map_root.add_child(_preview_bg)
		_map_root.move_child(_preview_bg, 0)  # 垫底：拼贴/标签全画在它上面
	else:
		# tscn 静态初值 visible=false（编辑器里 Bg 无贴图、由 PreviewBg 代画）；
		# 运行时必须打开，否则整张羊皮纸背景被藏掉
		_bg.visible = true
		_bg.texture = bg_tex
		_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_bg.stretch_mode = TextureRect.STRETCH_SCALE

	_build_pieces(continent, scale)
	# 城镇白字标签不再绘制（2026-10-07 用户要求）：地名一律用画板原字，towns[] 只存数据
	_build_hint(scale)
	_built_id = _continent_id


## 清空上一次构建的动态内容（tscn 静态节点不动——Pieces 里的静态切片永不释放，否则用户微调丢失）。
func _clear_content() -> void:
	for layer in [_dyn_pieces, _town_layer]:
		for child in layer.get_children():
			layer.remove_child(child)
			child.queue_free()
	if _hint != null and is_instance_valid(_hint):
		_hint.queue_free()
	_hint = null
	if _preview_bg != null and is_instance_valid(_preview_bg):
		# remove 先摘树再释放：避免同名 PendingDeletion 节点与新建者撞名
		_map_root.remove_child(_preview_bg)
		_preview_bg.queue_free()
	_preview_bg = null
	_bg.texture = null


## 拼贴帧：默认大洲用 tscn 里的静态切片（只显隐）；其它大洲按帧坐标动态铺到 DynPieces。
func _build_pieces(continent: Dictionary, scale: float) -> void:
	var cid := String(continent.get("id", ""))
	if cid == STATIC_PIECES_CONTINENT and not _pieces.get_children().is_empty():
		# 静态切片即所见：显隐恢复、位置大小一概不碰（微调结果是唯一事实源）
		for c: Node in _pieces.get_children():
			c.visible = true
		return
	# 非静态大洲：先把静态切片藏起来（heaven/shonan 预览用动态层，两者不叠画）
	for c: Node in _pieces.get_children():
		c.visible = false
	var coords: Dictionary = _frame_coords.get(cid + "_worldmap", {})
	var frames: Array = coords.get("frames", [])
	if frames.is_empty():
		push_warning("TownMap: 缺少帧坐标 %s_worldmap" % cid)
		return
	var missing := 0
	for f: Variant in frames:
		var w := int(f.get("w", 0))
		var h := int(f.get("h", 0))
		if w <= 1 or h <= 1:
			# 1×1 退化帧（素喃部分帧实测如此）不绘制
			continue
		var idx := int(f.get("frame", -1))
		var tex := load(MAP_PNG_FMT % [cid, idx]) as Texture2D
		if tex == null:
			missing += 1
			continue
		var piece := TextureRect.new()
		piece.texture = tex
		# 必须 IGNORE：默认 KEEP_SIZE 会把 size 钳回贴图原尺寸（位置按 scale 压缩、
		# 内容却按 1:1 绘制 → 拼贴在接缝处错位 0.15×片宽），拼接即断开
		piece.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		piece.stretch_mode = TextureRect.STRETCH_SCALE
		piece.position = Vector2(float(f.get("x", 0)), float(f.get("y", 0))) * scale
		piece.size = Vector2(w, h) * scale
		piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dyn_pieces.add_child(piece)
	if missing > 0:
		push_warning("TownMap: %s 拼贴帧缺失 %d 张" % [cid, missing])


## 底部键位提示。
func _build_hint(scale: float) -> void:
	_hint = _make_label("N / Esc 关闭", HINT, 13, scale)
	_hint.position = Vector2(0.0, BG_H - HINT.y - 6.0) * scale
	_map_root.add_child(_hint)


## 统一构造标签：居中、白字黑描边、字号随 scale 缩放（不参与鼠标）。
func _make_label(text: String, logical_size: Vector2, font_px: float, scale: float) -> Label:
	var label := Label.new()
	label.text = text
	label.size = logical_size * scale
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", maxi(8, int(round(font_px * scale))))
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", maxi(2, int(round(3.0 * scale))))
	return label


## 窗口适配缩放（800×600 等比 + 0.85 留白）。
static func _fit_scale(sw: float, sh: float, bw: float, bh: float) -> float:
	var sx := sw / bw
	var sy := sh / bh
	return min(sx, sy) * FIT_RATIO


## 布局用屏幕尺寸：运行时=真实窗口；编辑器=project.godot 的 viewport 尺寸
## （编辑器窗口本身可任意拉伸，预览必须按游戏分辨率 1119×600 排才与运行时一致）。
func _screen_size() -> Vector2:
	if Engine.is_editor_hint():
		return Vector2(
			float(ProjectSettings.get_setting("display/window/size/viewport_width", 1119)),
			float(ProjectSettings.get_setting("display/window/size/viewport_height", 600)))
	return r.windowSize()


# ─────────────────────────── 交互 ───────────────────────────


## 遮罩点击 = 关闭（地图内容全 IGNORE，点空处才到这里）。
func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_hide()
