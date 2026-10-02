@tool
class_name LorienDoor
extends Node2D
## 副本房间门口组件（独立场景，验收后再替换进洛兰静态房）
## 锚点约定：根原点 = 拱中心（对齐 PVF [pathgate pos] 的 x=拱中心语义；旧房节点是左上角语义，替换时需平移）
## 场景契约：根下 Tree/Arch/Panel/Light/Badge，贴图按 dir 三族自动装配（左右共用侧门族）
## 本场景是基件（纯表现）；摆门用门面场景 LorienDoorLeft/Right/Up/Down.tscn（基件实例+Trigger 预调碰撞框）
## 触发区形状=门面场景纯场景数据（同朝向实例共享一个 shape，改门面基场景全量同步；逐门例外才 Make Unique）
## 落位点仍代码计算（PANEL_RECT 驱动）；不做传送——body_entered 由副本场景接线（组件零迷宫知识）
## dest_* 为目的地房间信息（门可来回：来的路 = 另一座门的目的地）；未 setup() 前徽记吃 preview_* 值

## 门朝向（左/右共用竖拱；上/下各自横拱）
enum Dir { LEFT, RIGHT, UP, DOWN }
## 目的地房间类型（PVF 房文件前缀语义：s=start b=boss bn=命名精英 数字=普通）
enum RoomType { NORMAL, ELITE, BOSS, START, END }

## 玩家半箱（落位点 _landing_local 用；⚠️ 玩家运行时已无碰撞形状——2026-09-13 三处形状全删，
## 该常量现仅服务落位公式，DAMAGE BOX 数据体系接管时再统一）
const PLAYER_HALF_X := 15.0
const PLAYER_HALF_Y := 50.0
## 拱尺寸：侧门 145×252，上门 165×213，下门 207×137（sprite_map_pathgate.NPK 实测）
const ARCH_SIZE := {Dir.LEFT: Vector2(145, 252), Dir.RIGHT: Vector2(145, 252), Dir.UP: Vector2(165, 213), Dir.DOWN: Vector2(207, 137)}
## 门扇(Panel)不透明内容实测矩形（局部坐标，原点=画布中心=本组件根；png alpha bbox 逐像素实测，01 帧基准）
## —— 现仅供落位点公式使用（触发区形状已交场景数据）；参考：门扇才是原版真正可通行的口（侧门扇仅 49px 宽）
const PANEL_RECT := {
	Dir.LEFT: Rect2(-34.5, -70.0, 49.0, 169.0),
	Dir.RIGHT: Rect2(-34.5, -70.0, 49.0, 169.0),
	Dir.UP: Rect2(-36.5, -38.5, 73.0, 128.0),
	Dir.DOWN: Rect2(-43.5, 9.5, 87.0, 43.0),
}
## 落位点距触发线内偏量：朝向前进继续穿门、转身回门（方向决定，不会自动弹回——同旧落位 350 vs 345 原理）
const LANDING_MARGIN := 34.0

const TEX_ARCH_SIDE := [preload("res://main/scene/Lorien/assets/map/gate_side_01.png"), preload("res://main/scene/Lorien/assets/map/gate_side_02.png"), preload("res://main/scene/Lorien/assets/map/gate_side_03.png"), preload("res://main/scene/Lorien/assets/map/gate_side_04.png"), preload("res://main/scene/Lorien/assets/map/gate_side_05.png"), preload("res://main/scene/Lorien/assets/map/gate_side_06.png"), preload("res://main/scene/Lorien/assets/map/gate_side_07.png"), preload("res://main/scene/Lorien/assets/map/gate_side_08.png")]
const TEX_PANEL_SIDE := [preload("res://main/scene/Lorien/assets/map/gate_door_01.png"), preload("res://main/scene/Lorien/assets/map/gate_door_02.png"), preload("res://main/scene/Lorien/assets/map/gate_door_03.png"), preload("res://main/scene/Lorien/assets/map/gate_door_04.png"), preload("res://main/scene/Lorien/assets/map/gate_door_05.png"), preload("res://main/scene/Lorien/assets/map/gate_door_06.png"), preload("res://main/scene/Lorien/assets/map/gate_door_07.png"), preload("res://main/scene/Lorien/assets/map/gate_door_08.png")]
const TEX_ARCH_UP := [preload("res://main/scene/Lorien/assets/map/gate_up_side_01.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_02.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_03.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_04.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_05.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_06.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_07.png"), preload("res://main/scene/Lorien/assets/map/gate_up_side_08.png")]
const TEX_PANEL_UP := [preload("res://main/scene/Lorien/assets/map/gate_up_door_01.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_02.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_03.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_04.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_05.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_06.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_07.png"), preload("res://main/scene/Lorien/assets/map/gate_up_door_08.png")]
const TEX_ARCH_DOWN := [preload("res://main/scene/Lorien/assets/map/gate_down_side_01.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_02.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_03.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_04.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_05.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_06.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_07.png"), preload("res://main/scene/Lorien/assets/map/gate_down_side_08.png")]
const TEX_PANEL_DOWN := [preload("res://main/scene/Lorien/assets/map/gate_down_door_01.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_02.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_03.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_04.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_05.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_06.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_07.png"), preload("res://main/scene/Lorien/assets/map/gate_down_door_08.png")]
const TEX_LIGHT_SIDE := [preload("res://main/scene/Lorien/assets/map/gate_light_01.png"), preload("res://main/scene/Lorien/assets/map/gate_light_02.png")]
const TEX_LIGHT_UP := [preload("res://main/scene/Lorien/assets/map/gate_up_light_01.png"), preload("res://main/scene/Lorien/assets/map/gate_up_light_02.png")]
const TEX_LIGHT_DOWN := [preload("res://main/scene/Lorien/assets/map/gate_down_light_01.png"), preload("res://main/scene/Lorien/assets/map/gate_down_light_02.png")]
const TEX_TREE := [preload("res://main/scene/Lorien/assets/map/pathtree_01.png"), preload("res://main/scene/Lorien/assets/map/pathtree_02.png"), preload("res://main/scene/Lorien/assets/map/pathtree_03.png"), preload("res://main/scene/Lorien/assets/map/pathtree_04.png"), preload("res://main/scene/Lorien/assets/map/pathtree_05.png")]
const TEX_BOSS_ICON := preload("res://main/scene/Lorien/assets/minimap/boss_icon.png")
const ARCH_BY_DIR := {Dir.LEFT: TEX_ARCH_SIDE, Dir.RIGHT: TEX_ARCH_SIDE, Dir.UP: TEX_ARCH_UP, Dir.DOWN: TEX_ARCH_DOWN}
const PANEL_BY_DIR := {Dir.LEFT: TEX_PANEL_SIDE, Dir.RIGHT: TEX_PANEL_SIDE, Dir.UP: TEX_PANEL_UP, Dir.DOWN: TEX_PANEL_DOWN}
const LIGHT_BY_DIR := {Dir.LEFT: TEX_LIGHT_SIDE, Dir.RIGHT: TEX_LIGHT_SIDE, Dir.UP: TEX_LIGHT_UP, Dir.DOWN: TEX_LIGHT_DOWN}
## 桥接副本场景的字符串门键（Lorien.DOOR_DELTA 同款 "left/right/up/down"）
const DIR_KEY := {Dir.LEFT: "left", Dir.RIGHT: "right", Dir.UP: "up", Dir.DOWN: "down"}

## 门朝向：编辑器下拉直改，贴图/几何/徽记摆位即时重装配
@export var dir: Dir = Dir.LEFT:
	set(v):
		dir = v
		_refresh()
## 拱框与门扇帧变体（02~08 原版语义未考证，先作外观变体）
@export_range(1, 8) var variant: int = 1:
	set(v):
		variant = clampi(v, 1, 8)
		_refresh()
## 拱旁树：0=无，1~5=pathtree 变体（摆在拱后，位置可在场景里微调）
@export_range(0, 5) var tree: int = 0:
	set(v):
		tree = clampi(v, 0, 5)
		_refresh()
@export var tree_flip: bool = false:
	set(v):
		tree_flip = v
		_refresh()
## 目的地徽记开关（序号 + 类型；嫌画面噪可关，小地图兜底）
@export var show_badge: bool = true:
	set(v):
		show_badge = v
		_refresh_badge()
## 编辑器预览值：运行时被 setup() 注入值覆盖（徽记显示 _wired ? dest_* : preview_*）
@export var preview_order: int = 0:
	set(v):
		preview_order = v
		_refresh_badge()
@export var preview_type: RoomType = RoomType.NORMAL:
	set(v):
		preview_type = v
		_refresh_badge()

## 开闭状态（副本按 greed 掩码注入）：闭门 = 视觉隐藏 + 触发禁用；编辑器不受影响便于摆门
var open: bool = true:
	set(v):
		open = v
		_apply_visibility()
		_refresh_badge()
## 是否可传送（副本接线时注入：可达门=true；默认 false=不可传送）——仅可传送时显示光效 Light
@export var teleportable: bool = false:
	set(v):
		teleportable = v
		_apply_visibility()
## 这扇门通往的房间（来回对称：来路 = 对面房那扇半门的 dest）
var dest_type: RoomType = RoomType.NORMAL:
	set(v):
		dest_type = v
		_wired = true
		_refresh_badge()
var dest_order: int = 0:
	set(v):
		dest_order = v
		_wired = true
		_refresh_badge()
var is_dest_real_boss: bool = false
var _wired := false  # setup()/dest_* 注入过 → 徽记弃用 preview 值
static var _light_frames: Dictionary = {}  # dir -> SpriteFrames（2帧闪烁，缓存复用）


func _ready() -> void:
	_style_label(get_node_or_null("Badge/OrderLabel") as Label, 13, 6)
	_style_label(get_node_or_null("Badge/TypeLabel") as Label, 13, 3)
	_refresh()
	# 碰撞层唯一来源 = CombatLayers。⚠️ 门扇 Trigger 是本门面的**兄弟**节点，
	# 故从父节点（门面场景根）整棵子树施加；幂等，多个门重复调用无副作用。
	if not Engine.is_editor_hint():
		CombatLayers.apply(get_parent(), "door")
	if not Engine.is_editor_hint() and get_door_trigger() == null:
		push_warning("LorienDoor: 未找到 Trigger 触发区——请确认摆的是门面场景（LorienDoorLeft/Right/Up/Down）而非基件")


## 副本场景接线入口：开闭 + 目的地类型/序号/是否真 boss 一次喂齐
func setup(p_open: bool, p_dest_type: RoomType, p_dest_order: int, p_real_boss: bool = false) -> void:
	is_dest_real_boss = p_real_boss
	dest_type = p_dest_type
	dest_order = p_dest_order
	open = p_open


## 触发区查找约定：门面场景把 Trigger 挂在门面根（本组件的**兄弟**节点）；兼容基件下手动挂 Trigger 子节点的用法
func get_door_trigger() -> Area2D:
	var t := get_node_or_null("Trigger") as Area2D
	if t == null and get_parent() != null:
		t = get_parent().get_node_or_null("Trigger") as Area2D
	return t


## 落位点（房间坐标）：穿这扇门进入本房时玩家本体落点（门内侧安全距离外）
func get_landing_point() -> Vector2:
	return to_global(_landing_local())


func dir_key() -> String:
	return DIR_KEY[dir]


## 落位（局部）：门朝向前进方向再出「玩家半箱+安全距」——落位必在门扇 Trigger 框外（防传送落地即重叠回弹）；
## 侧门落门扇内缘外一步；上下门沿拱门朝向（进房方向）落到门扇框缘外
func _landing_local() -> Vector2:
	var p: Rect2 = PANEL_RECT[dir]
	var pc: Vector2 = p.get_center()
	var hw: float = p.size.x * 0.5
	var hh: float = p.size.y * 0.5
	match dir:
		Dir.LEFT:
			return Vector2(pc.x + hw + PLAYER_HALF_X + LANDING_MARGIN, 0.0)
		Dir.RIGHT:
			return Vector2(pc.x - hw - PLAYER_HALF_X - LANDING_MARGIN, 0.0)
		Dir.UP:
			return Vector2(pc.x, pc.y + hh + PLAYER_HALF_Y + LANDING_MARGIN)
		_:
			return Vector2(pc.x, pc.y - hh - PLAYER_HALF_Y - LANDING_MARGIN)


func _refresh() -> void:
	if not is_node_ready():
		return
	$Arch.texture = ARCH_BY_DIR[dir][variant - 1]
	$Panel.texture = PANEL_BY_DIR[dir][variant - 1]
	$Light.frames = _light_sf(dir)
	if not $Light.is_playing():
		$Light.play()
	$Tree.flip_h = tree_flip
	if tree > 0:
		$Tree.texture = TEX_TREE[tree - 1]
	_refresh_badge()
	_apply_visibility()


func _apply_visibility() -> void:
	if not is_node_ready():
		return
	var ed := Engine.is_editor_hint()
	_set_vis("Tree", tree > 0 and (ed or open))
	_set_vis("Arch", ed or open)
	_set_vis("Panel", ed or open)
	_set_vis("Light", ed or (open and teleportable))


func _refresh_badge() -> void:
	if not is_node_ready():
		return
	var badge := get_node_or_null("Badge")
	if badge == null:
		return
	var ed := Engine.is_editor_hint()
	badge.visible = show_badge and (ed or open)
	# 徽记挂拱顶正上方
	badge.position = Vector2(0.0, -ARCH_SIZE[dir].y * 0.5 - 44.0)
	var t: RoomType = dest_type if _wired else preview_type
	var order: int = dest_order if _wired else preview_order
	$Badge/OrderLabel.text = str(order)
	var icon := $Badge/TypeIcon as Sprite2D
	icon.visible = false
	match t:
		RoomType.START:
			_set_type_label("起点", Color(0.55, 0.95, 0.55))
		RoomType.ELITE:
			_set_type_label("精英", Color(0.45, 0.70, 1.0))
		RoomType.BOSS:
			icon.texture = TEX_BOSS_ICON
			icon.visible = true
			_set_type_label("真BOSS" if (is_dest_real_boss and _wired) else "BOSS", Color(0.85, 0.35, 1.0))
		RoomType.END:
			_set_type_label("出口", Color(1.0, 0.6, 0.5))
		_:
			_set_type_label("普通", Color(0.8, 0.8, 0.8))


func _set_type_label(text: String, color: Color) -> void:
	$Badge/TypeLabel.text = text
	$Badge/TypeLabel.add_theme_color_override("font_color", color)


func _set_vis(path: String, v: bool) -> void:
	var nd := get_node_or_null(path)
	if nd != null:
		nd.visible = v


## Label 像素风描边四件套（MinimapHUD:30-33 / GoblinThrower:40-43 同款配方）
func _style_label(label: Label, font_size: int, outline: int) -> void:
	if label == null:
		return
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.95, 0.93, 0.85))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", outline)


## 光效 2 帧循环闪烁（Goblin._add_anim 同款代码构建 SpriteFrames，按朝向缓存）
func _light_sf(d: Dir) -> SpriteFrames:
	if _light_frames.has(d):
		return _light_frames[d]
	var sf := SpriteFrames.new()
	sf.add_animation(&"default")
	sf.set_animation_loop(&"default", true)
	sf.set_animation_speed(&"default", 4.0)
	for tex in LIGHT_BY_DIR[d]:
		sf.add_frame(&"default", tex)
	_light_frames[d] = sf
	return sf
