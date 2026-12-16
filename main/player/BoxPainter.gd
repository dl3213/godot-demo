@tool
class_name BoxPainter
extends Node2D

## 独立的 DNF 碰撞箱绘制节点 —— 只要 HitboxDebug 的绘制能力，**不依赖 BasePlayerCharacter**。
##
## 数据全部自给，来自两个 JSON 导出路径（留空则该组不画）：
##   ① character_json = {职业}.json —— **角色动画的盒（单一事实：受击 + 攻击都在动画条目里）**
##        · anim_clips[动画].damage_box → 受击盒（pvf `.ani` `[DAMAGE BOX]` 原样六元组：
##          `[[x1,y1,x2,y2,z1,z2], …]` = 两对角点 + 深度范围）
##        · anim_clips[动画].attack_box → 身体动画的攻击盒（pvf `.ani` `[ATTACK BOX]` 原样六元组 `[[s0..s5], …]`）
##        · anim_clips[动画].image_pos → 锚点差基准（画在与角色对齐的位置）
##   ② weapon_attack_boxes_json = {职业}_weapon_attack_boxes.json —— **只有武器动画的攻击盒**（按武器模型目录分组）
##        · weapon_dir  → 按**武器模型目录**的武器攻击盒（六元组）
##        · weapon_item → 武器条目 id → 模型目录（weapon_dirs 里可直接填 id，自动展开）
##
## 与 HitboxDebug 的关系：盒的绘制规则 / 槽位读法 / 配色一致；区别是本类
##   · 不读父节点类型、不读任何角色实例字段（零 BasePlayerCharacter 依赖）
##   · 本节点**自己不画**：把三组盒分别推给同名子节点，在各子节点下绘制（见下），
##     因此每组可单独挪位/隐藏/调层级；**缺哪个子节点就跳过哪组**
##   · 换帧/换动画靠精灵信号即时推送，另有 10Hz 状态键轮询兜底"改属性"（开关/路径/读法）
##   · 不假设挂载位置、**不动 z_index**（要盖在角色上请自行设，建议 300；不覆盖场景里的值）
##   · 不画"身体 bbox 参考框"（那是图像对齐参考，不是碰撞箱）
##
## 本节点同时是**运行期盒数据的唯一来源**（见下方"运行期查询"段）：`damage_rects()` /
## `attack_rects()` / `weapon_rects()` / `dirs_for_weapon_item()` 给 `BodyShape`、`HurtBox`、
## `AttackHitBox` 提供形状矩形，角色类不再自己解析 `{职业}.json` / `{职业}_weapon_attack_boxes.json`。
##
## 用法：角色场景里挂一个名为 `BoxPainter` 的 Node2D（挂本脚本）→ 填 character_json /
## weapon_attack_boxes_json → 填 anim + frame（或 follow_sprite 跟随动画精灵）；
## 再在它下面挂三个子节点（各挂 `BoxGroup.gd`，名字固定）：
##   `AttackBoxes` 身体攻击盒 / `WeaponBoxes` 武器盒 / `DamageBoxes` 受击盒
## 角色类侧通过 `box_painter` 成员引用该节点（单向依赖：角色知道 BoxPainter，反向不成立）。
##
## ✅ **ATTACK_BOX 槽位语义已定稿（2026-09-14）**：6 槽 = **[相对X, 相对Y, 相对Z, 宽度, 高度, 深度]**
##   → 2D 矩形 = **`Rect2(s0, s1, s3, s4)`**（跳掉 s2=Z 与 s5=深度）。
##   · 来源：`NeroBlackstone/dfo-pvf-skill` → `skills/dfo-pvf/references/ani_format.md`
##     （作者与 `tools/dnf/dnf_tools.py` 引用的 `ani-binary.ts` 同人）。
##   · 数据验证（2026-09-14，男鬼 8 帧样本，判据"攻击盒不应垂到脚下/穿到身后"）：
##     权威读法 **0/8 帧越界**；旧的 C1 8/8、C4 6/8、C3 4/8、C2 2/8、C5 1/8。
##   · 旁证：同帧身体盒 `[-32,-13,0,179,26,94]` 与武器盒 `[-32,-10,0,179,20,94]` 的差异恰好落在
##     s1(相对Y) 与 s4(高度) 上 —— 与"武器盒比身体盒低 3、窄 6"完全吻合（旧读法解释不了）。
##   · 本类 `rect_of()` 的 mode 0 即该读法（默认）；mode 1..5 = 旧的 C1..C5 候选（仅供考古对照）。
##   ✅ **运行期已落地（2026-09-14）**：运行期改读原始六元组（`BoxGeometry.ani_rect`），
##     `char-attack-boxes` 工具同步改为 v4（删 `body_center`、改权威换算，仅 bullet-boxes 需重跑）；
##     `placed_damage_boxes()` 与运行期 `_boxes_span()` 的受击盒口径也已一并改为左上角。
##     ⚠️ 仍待落地：运行期"身体盒 ∪ 武器盒"合成（当前只取身体盒）、`AttackHitBox` 逐盒多形状。
##   · 完整结论 / 待落地清单 / 复现方法：Obsidian `godot-dnf/design/攻击盒槽位语义.md`。

# ── 数据来源 ──
## 角色主 JSON（{职业}.json）：受击盒 + image_pos 锚点
@export_file("*.json") var character_json: String = ""
## 攻击盒 JSON（{职业}_weapon_attack_boxes.json，**只有武器动画的攻击盒**）：weapon_dir / weapon_item
@export_file("*.json") var weapon_attack_boxes_json: String = ""

# ── 画哪一帧 ──
## 动画名（live=true 且 follow_sprite 有效时忽略）
@export var anim: String = "Attack1"
## 帧号（0 基；-1 = 该动画所有帧叠加；live=true 且 follow_sprite 有效时忽略）
@export var frame: int = 0
## 跟随的 AnimatedSprite2D（NodePath；留空 = 用上面的 anim/frame）。不要求父节点是任何特定类型
@export var follow_sprite: NodePath
## true = 跟随精灵的 animation/frame/flip_h；false = 用本节点的 anim/frame/flip_h
@export var live: bool = true
## 不跟随时的手动朝向（true = 面向左 → x 镜像）
@export var flip_h: bool = false

# ── 画什么 ──
## 受击盒（character_json 的 anim_clips[*].damage_box，逐盒）
@export var show_damage_boxes: bool = true
## 身体攻击盒（character_json 的 anim_clips[*].attack_box）
@export var show_attack_boxes: bool = true
## 武器盒（weapon_attack_boxes_json 的 weapon_dir，按 weapon_dirs 选目录）
@export var show_weapon_boxes: bool = true
## 总开关（false = 完全不画，也不轮询）
@export var enabled: bool = true

# ── 攻击盒槽位读法 ──
## 六元组 [s0..s5] 的坐标读法。**已定稿：权威读法 = mode 0**（`Rect2(s0, s1, s3, s4)`，
## 即 [相对X, 相对Y, 相对Z, 宽度, 高度, 深度] 里取 X/Y/宽/高）——来源与验证见类头注释。
## 其余 5 档是旧的 C1..C5 候选（当时靠肉眼/量化试出来的），**仅供考古对照**，不要用于新代码。
## ⚠️ 标签里**不能出现逗号**：@export_enum 把逗号当参数分隔符（写成 (s0,s1) 直接 Parser Error）
@export_enum("权威 relX relY W H", "旧C1 四角 s0 s1 - s2 s3", "旧C2 两组对调", "旧C3 中心 s0 s1 + 尺寸 s4 s5", "旧C4 左上 s0 s1 + 尺寸 s4 s5", "旧C5 分组 x=s2 s3 / y=s0 s1")
var attack_box_semantics: int = 0
## true = 把**旧的五种候选**全画出来（每种读法一帧内并集成 1 个框 + 角标 C1..C5），考古对照用
## false（默认）= 只画 `attack_box_semantics` 那一档，且**逐盒**画（权威读法下的真实判定区域）
@export var compare_all_semantics: bool = false

# ── 武器盒选哪些目录 ──
## 模型目录名（如 beamswdc1）**或**武器条目 id（如 101040374，自动展开成目录）；空 = 不画武器盒
@export var weapon_dirs: PackedStringArray = PackedStringArray()

# ── 锚点对齐 ──
## 盒坐标减去 image_pos 锚点差（与 HitboxDebug 同规则：当前动画 image_pos − 参考动画 image_pos）
@export var use_image_pos_delta: bool = true
## 锚点差的基准动画（HitboxDebug 用职业默认动画，本类需显式指定）
@export var reference_anim: String = "Stay"

# ── 配色 ──
## 受击盒填充色（多盒时逐个加深）
@export var fill_color: Color = Color(1, 0, 0, 0.4)
## 受击盒描边色
@export var outline_color: Color = Color(1, 1, 1, 1.0)
## 武器盒颜色
@export var weapon_color: Color = Color(1, 0.55, 0, 0.95)

## 五种**旧候选**语义配色（C1..C5，与 attack_box_semantics 的 mode 1..5 对应；仅考古对照模式使用）
## ⚠️ C2 原本用橙 `(1,0.55,0)`，与武器盒颜色**完全相同** → 2026-09-14 改为深棕，武器盒保持橙
const SEMANTIC_COLORS: Array[Color] = [
	Color(0, 1, 0, 0.95), Color(0.6, 0.3, 0, 0.95), Color(1, 0, 1, 0.95),
	Color(0, 1, 1, 0.95), Color(1, 1, 0, 0.95),
]
## 五种旧候选的名字（C1..C5，与 mode 1..5 对应）
const SEMANTIC_NAMES: Array[String] = ["C1", "C2", "C3", "C4", "C5"]
## **权威读法**（mode 0）的绘制颜色：亮绿
const AUTHORITATIVE_COLOR := Color(0.1, 1.0, 0.2, 0.95)

## 重绘轮询间隔（秒）：10Hz。够跟手，又不让编辑器视口持续重画
const REDRAW_INTERVAL := 0.1

# JSON 工具显式 preload（不依赖 class_name 缓存，headless/--script 环境可用；且带 BOM 剥离）
## `.ani` 盒几何的唯一换算处（权威读法 / 左上角口径）——本类 mode 0 与受击盒都走它
const BoxGeometryScript := preload("res://main/player/BoxGeometry.gd")

var _char_data: Dictionary = {}      # character_json 解析结果
var _char_path := ""                 # 已载入的 character_json（路径变了才重载）
var _atk_data: Dictionary = {}       # weapon_attack_boxes_json 解析结果
var _atk_path := ""                  # 已载入的 weapon_attack_boxes_json
var _diag_seen := {}                 # 诊断去重（按消息）
var _state_key := ""                 # 上次绘制状态，变化才重绘
var _accum := 0.0                    # 轮询累计
var _sig_sprite: AnimatedSprite2D = null   # 已连信号的精灵（换帧/换动画立刻推送）


# ══════════════════════ 生命周期 ══════════════════════

func _ready() -> void:
	_diag("_ready editor=%s enabled=%s 角色JSON=%s 攻击盒JSON=%s" % [
		Engine.is_editor_hint(), enabled,
		character_json if not character_json.is_empty() else "(空)",
		weapon_attack_boxes_json if not weapon_attack_boxes_json.is_empty() else "(空)"])
	if not Engine.is_editor_hint():
		# 运行期：场景里那个静态 CollisionShape2D 交给形状池接管——先禁用，
		# 免得"这一帧没有盒"时它仍以场景里的占位尺寸参与判定
		for group: String in AREA_NAMES:
			var cs := _static_shape(group)
			if cs != null:
				cs.disabled = true
	_push_groups()   # 进树即推送一次（不依赖任何信号）


func _process(delta: float) -> void:
	_ensure_sprite_signals()   # 精灵可能晚于本节点解析出来 → 每次轮询补连一次
	# 编辑器与运行时统一走 10Hz 状态键轮询：切动画/选帧/改开关都能刷出来
	_accum += delta
	if _accum < REDRAW_INTERVAL:
		return
	_accum = 0.0
	var key := _state_key_now()
	if key != _state_key:
		_state_key = key
		_push_groups()


## 连精灵信号：换帧/换动画**立刻**推送，不必等下一次轮询。
## 已连过就直接返回；follow_sprite 变了则给新精灵重连。
func _ensure_sprite_signals() -> void:
	var spr := _sprite()
	if spr == null:
		_sig_sprite = null
		return
	if spr == _sig_sprite:
		return
	_sig_sprite = spr
	if not spr.frame_changed.is_connected(_on_sprite_frame):
		spr.frame_changed.connect(_on_sprite_frame)
	if not spr.animation_changed.is_connected(_on_sprite_anim):
		spr.animation_changed.connect(_on_sprite_anim)


func _on_sprite_frame() -> void:
	_state_key = ""      # 置空 → 下次轮询也会重新算（属性改动一样能刷）
	_push_groups()


func _on_sprite_anim() -> void:
	_state_key = ""
	_push_groups()


## 当前状态标识（开关 + 动画/帧/朝向 + 两个路径 + 武器目录）。
## ⚠️ 用数组拼装而不是**单个** % 格式串：格式串占位符与参数个数不一致时，每次轮询都会抛
##    "String formatting error" → queue_redraw 永不执行 → 表现就是"盒子画一次后再也不动"
##    （2026-09-14 实测踩过：给格式串加 enabled 那一位时漏了对应的 %d）。
func _state_key_now() -> String:
	var st := _frame_state()
	var parts: Array[String] = [
		"%s/%d/%d" % [st["anim"], st["frame"], int(st["facing"])],
		character_json,
		weapon_attack_boxes_json,
		"all" if compare_all_semantics else str(attack_box_semantics),
		"1" if use_image_pos_delta else "0",
		reference_anim,
		",".join(weapon_dirs),
		"%d%d%d%d%d%d" % [
			1 if enabled else 0,
			1 if show_damage_boxes else 0,
			1 if show_attack_boxes else 0,
			1 if show_weapon_boxes else 0,
			1 if live else 0,
			1 if flip_h else 0,
		],
	]
	return "|".join(parts)


## 当前动画/帧/朝向（live 且精灵有效 → 跟随精灵；否则用导出项）
func _frame_state() -> Dictionary:
	var a := anim
	var f := frame
	var flip := flip_h
	var spr := _sprite()
	if live and spr != null:
		a = String(spr.animation)
		f = spr.frame
		flip = spr.flip_h
	return {"anim": a, "frame": f, "facing": -1.0 if flip else 1.0}


## follow_sprite 指向的 AnimatedSprite2D（留空/无效 → null）
func _sprite() -> AnimatedSprite2D:
	if follow_sprite.is_empty():
		return null
	return get_node_or_null(follow_sprite) as AnimatedSprite2D


# ══════════════════════ 数据加载（自给，不碰角色实例） ══════════════════════

func _ensure_char() -> void:
	if character_json == _char_path:
		return
	_char_path = character_json
	_char_data = {}
	if character_json.is_empty():
		return
	var d: Variant = ConfigStore.read_json_optional(character_json)
	if d is Dictionary:
		_char_data = d
		_diag("角色 JSON 载入 %s（anim_clips %d 个）" % [
			character_json, (_char_data.get("anim_clips", {}) as Dictionary).size()])
	else:
		_diag("⚠ 角色 JSON 解析失败：%s" % character_json)


func _ensure_atk() -> void:
	if weapon_attack_boxes_json == _atk_path:
		return
	_atk_path = weapon_attack_boxes_json
	_atk_data = {}
	if weapon_attack_boxes_json.is_empty():
		return
	var d: Variant = ConfigStore.read_json_optional(weapon_attack_boxes_json)
	if d is Dictionary:
		_atk_data = d
		_diag("武器攻击盒 JSON 载入 %s（v=%s 武器目录 %d / 武器条目 %d）" % [
			weapon_attack_boxes_json, str((_atk_data as Dictionary).get("version", "?")),
			(_atk_data.get("weapon_dir", {}) as Dictionary).size(),
			(_atk_data.get("weapon_item", {}) as Dictionary).size()])
	else:
		_diag("⚠ 攻击盒 JSON 解析失败：%s" % weapon_attack_boxes_json)


## 角色 JSON 里 `anim_clips[动画][字段]` 的「帧号 → 盒数组」取值（`field` = `"damage_box"` / `"attack_box"`）。
## 两类盒同源同一处（单一事实）：都在角色 JSON 的动画条目里；f < 0 → 该动画所有帧的盒全部返回
func _char_box_frames(field: String, a: String, f: int) -> Array:
	_ensure_char()
	var clips: Variant = _char_data.get("anim_clips")
	if not (clips is Dictionary):
		return []
	var clip: Variant = (clips as Dictionary).get(a)
	if not (clip is Dictionary):
		return []
	var hb: Variant = (clip as Dictionary).get(field)
	if not (hb is Dictionary):
		return []
	var frames: Dictionary = hb
	var out: Array = []
	if f < 0:
		for k: String in frames:
			var v: Variant = frames[k]
			out.append_array(v if v is Array else [v])
		return out
	var cur: Variant = frames.get(str(f))
	if cur == null:
		return out
	return cur if cur is Array else [cur]


## 受击盒原始六元组（pvf `[DAMAGE BOX]` 原样：`[x1,y1,x2,y2,z1,z2]` = 两对角点 + 深度范围）：
## 某动画某帧；f < 0 → 该动画所有帧的盒全部返回
func damage_boxes(a: String, f: int) -> Array:
	return _char_box_frames("damage_box", a, f)


## 由角色选定当前动作的被动附加盒字段。绘制与命中同取一次并集，不修改共享的动画数据。
var extra_attack_box_field: String = ""
## 地下城 TP 扩大指定招式的攻击范围，仍让预览与实际判定读取同一组盒。
var attack_range_rates: Dictionary = {}

## 身体攻击盒原始六元组（pvf `[ATTACK BOX]` 原样：`[相对X,相对Y,相对Z,宽,高,深]`）：
## 某动画某帧（f < 0 = 全部帧）。数据源 = 角色 JSON 的 `anim_clips[动画].attack_box`
func attack_boxes_raw(a: String, f: int) -> Array:
	var boxes := _char_box_frames("attack_box", a, f)
	var rate := float(attack_range_rates.get(a, 1.0))
	if not is_equal_approx(rate, 1.0):
		boxes = boxes.duplicate(true)
		for box: Array in boxes:
			for i in box.size():
				box[i] = float(box[i]) * rate
	if not extra_attack_box_field.is_empty():
		return boxes + _char_box_frames(extra_attack_box_field, a, f)
	return boxes


## 武器盒原始六元组（按 weapon_dir_list() 的目录逐个取，同帧多目录合并返回）
func weapon_boxes_raw(a: String, f: int) -> Array:
	return weapon_boxes_raw_of(weapon_dir_list(), a, f)


## 指定模型目录的武器盒原始六元组（同帧多目录合并）。
## `dirs` 留空 → 用 `weapon_dir_list()`（运行期推入的装备目录，或 Inspector 的 weapon_dirs）
func weapon_boxes_raw_of(dirs: PackedStringArray, a: String, f: int) -> Array:
	var d := dirs if not dirs.is_empty() else weapon_dir_list()
	if d.is_empty():
		return []
	# 技能叠层可按攻击窗拆分身体帧。武器按原动作帧取盒，避免重复帧挤偏后续判定。
	_ensure_char()
	var clip: Dictionary = _char_data.get("anim_clips", {}).get(a, {})
	if clip.has("weapon_box_motion"):
		a = str(clip.weapon_box_motion)
		if f >= 0:
			var indices: Array = clip.weapon_box_frames
			if f >= indices.size():
				return []
			f = int(indices[f])
	_ensure_atk()
	var wd: Variant = _atk_data.get("weapon_dir")
	if not (wd is Dictionary):
		return []
	var out: Array = []
	for dir_name: String in d:
		out.append_array(_frames_of((wd as Dictionary).get(dir_name, {}), a, f))
	return out


## 要画武器盒的模型目录：weapon_dirs 里既可直接填目录名，也可填武器条目 id（经 weapon_item 展开）
## 运行期优先用角色推入的 `runtime_weapon_dirs`（= 当前装备武器的目录）
func weapon_dir_list() -> PackedStringArray:
	if not runtime_weapon_dirs.is_empty():
		return runtime_weapon_dirs
	var out := PackedStringArray()
	if weapon_dirs.is_empty():
		return out
	_ensure_atk()
	var wd: Variant = _atk_data.get("weapon_dir", {})
	var wi: Variant = _atk_data.get("weapon_item", {})
	for raw: String in weapon_dirs:
		var key := raw.strip_edges()
		if key.is_empty():
			continue
		if wd is Dictionary and (wd as Dictionary).has(key):
			if not out.has(key):
				out.append(key)
			continue
		if wi is Dictionary and (wi as Dictionary).has(key):
			for d: Variant in (wi as Dictionary)[key]:
				var s := str(d)
				# 条目声明的目录未必都在 weapon_dir 里（该目录的 .ani 全无 ATTACK_BOX 时生成工具会跳过）
				if wd is Dictionary and not (wd as Dictionary).has(s):
					_diag("⚠ 武器条目 '%s' 声明的模型目录 '%s' 在 weapon_dir 里没有盒数据（该目录 .ani 无 ATTACK_BOX）" % [key, s])
					continue
				if not out.has(s):
					out.append(s)
			continue
		_diag("⚠ weapon_dirs 的 '%s' 既不是武器模型目录，也不是 weapon_item 里的武器条目 id" % key)
	return out


## image_pos 锚点差 = 当前动画 image_pos − 参考动画 image_pos（纯 JSON 计算）
func image_pos_delta(a: String) -> Vector2:
	_ensure_char()
	var clips: Variant = _char_data.get("anim_clips")
	if not (clips is Dictionary):
		return Vector2.ZERO
	# 化身的 IMG 使用特效画布。其左上角不是身体锚点，攻击盒已经相对角色原点。
	if (clips as Dictionary).get(a, {}).get("actor_box_origin", false):
		return Vector2.ZERO
	return _image_pos_of(clips as Dictionary, a) - _image_pos_of(clips as Dictionary, reference_anim)


## 实际参与换算的锚点差（`use_image_pos_delta=false` 时恒为 0）
func _delta_for(a: String) -> Vector2:
	return image_pos_delta(a) if use_image_pos_delta else Vector2.ZERO


func _image_pos_of(clips: Dictionary, a: String) -> Vector2:
	var clip: Variant = clips.get(a)
	if not (clip is Dictionary):
		return Vector2.ZERO
	var ip: Variant = (clip as Dictionary).get("image_pos", [])
	if ip is Array and (ip as Array).size() >= 2:
		return Vector2(float((ip as Array)[0]), float((ip as Array)[1]))
	return Vector2.ZERO


## {动画: {"frames": {帧号: [[六元组], …]}}} 里取某动画某帧的六元组（f < 0 = 全部帧）
func _frames_of(src: Variant, a: String, f: int) -> Array:
	var out: Array = []
	if not (src is Dictionary):
		return out
	var clip: Variant = (src as Dictionary).get(a)
	if not (clip is Dictionary):
		return out
	var frames: Variant = (clip as Dictionary).get("frames")
	if not (frames is Dictionary):
		return out
	var fd: Dictionary = frames
	if f < 0:
		for k: String in fd:
			var v: Variant = fd[k]
			if v is Array:
				out.append_array(v)
		return _unwrap(out)
	var cur: Variant = fd.get(str(f))
	if cur is Array:
		out.append_array(cur)
	return _unwrap(out)


## v2 兼容：条目可能是 {"box": [...]} 包装（v3 直接是六元组数组）
func _unwrap(items: Array) -> Array:
	var out: Array = []
	for b: Variant in items:
		out.append((b as Dictionary).get("box", []) if b is Dictionary else b)
	return out


# ══════════════════════ 几何换算（纯函数，与 HitboxDebug 同规则） ══════════════════════

## 六元组 [s0..s5] → 节点本地矩形（按读法；未做 facing / 锚点差）
## **mode 0 = 权威读法（已定稿）**：槽位 = [相对X, 相对Y, 相对Z, 宽度, 高度, 深度]
##   → `Rect2(s0, s1, |s3|, |s4|)`（跳掉 Z 与深度）。来源/验证见类头注释。
## mode 1..5 = 旧的 C1..C5 候选，仅供考古对照（C1 8/8 帧越界、C5 最接近但仍错位）。
func rect_of(box: Array, mode: int) -> Rect2:
	if box.size() < 6:
		return Rect2()
	var s0 := float(box[0]); var s1 := float(box[1])
	var s2 := float(box[2]); var s3 := float(box[3])
	var s4 := float(box[4]); var s5 := float(box[5])
	match mode:
		1:   # 旧C2 两组对调
			return Rect2(Vector2(minf(s1, s3), minf(s0, s2)), Vector2(absf(s1 - s3), absf(s0 - s2)))
		2:   # 旧C3 位置(s0,s1) 作中心 + 尺寸(s4,s5)
			return Rect2(Vector2(s0 - absf(s4) * 0.5, s1 - absf(s5) * 0.5), Vector2(absf(s4), absf(s5)))
		3:   # 旧C4 位置(s0,s1) 作左上角 + 尺寸(s4,s5)
			return Rect2(Vector2(s0, s1), Vector2(absf(s4), absf(s5)))
		4:   # 旧C5 分组式：x 取 s2/s3，y 取 s0/s1
			return Rect2(Vector2(minf(s2, s3), minf(s0, s1)), Vector2(absf(s2 - s3), absf(s0 - s1)))
		5:   # 旧C1 四角 (s0,s1)-(s2,s3)
			return Rect2(Vector2(minf(s0, s2), minf(s1, s3)), Vector2(absf(s0 - s2), absf(s1 - s3)))
		_:   # 0 = 权威：[相对X, 相对Y, 相对Z, 宽度, 高度, 深度] → 委托唯一换算处
			return BoxGeometryScript.ani_rect(box)


## 本地矩形 → 实际绘制矩形：减锚点差、facing<0 时 x 镜像（与受击盒同一套换算）
func place_local(r: Rect2, facing: float, delta: Vector2) -> Rect2:
	var pos := Vector2(r.position.x - delta.x, r.position.y - delta.y)
	if facing < 0.0:
		pos.x = -(pos.x + r.size.x)
	return Rect2(pos, r.size)


## 六元组数组 → 逐个换算后的矩形数组（**逐盒**，不并集）
func placed_boxes(raw: Array, mode: int, facing: float, delta: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for b: Variant in raw:
		if not (b is Array):
			continue
		var r := place_local(rect_of(b as Array, mode), facing, delta)
		if r.size.x > 0.0 and r.size.y > 0.0:
			out.append(r)
	return out


## 受击盒 → 矩形数组（**逐盒**；pvf `[DAMAGE BOX]` 原始六元组 = 两对角点 + 深度范围，
## 由 BoxGeometry.damage_rects 换算成 Rect2）
func placed_damage_boxes(boxes: Array, facing: float, delta: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for r: Rect2 in BoxGeometryScript.damage_rects(boxes):
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		out.append(place_local(r, facing, delta))
	return out


## 当前帧三组盒的矩形（已换算/已镜像/已减锚点差）—— **逐盒原始数据**，供外部读取与测试；
## 注意与绘制结果的差别：绘制时攻击盒按读法并集（对照模式 5 个并集框）、武器盒与受击盒逐盒，
## 见 `_draw()`。不依赖绘制。
func collect_rects() -> Dictionary:
	var st := _frame_state()
	var a: String = st["anim"]
	var f: int = st["frame"]
	var facing: float = st["facing"]
	var delta := _delta_for(a)
	return {
		"anim": a,
		"frame": f,
		"facing": facing,
		"delta": delta,
		"damage": placed_damage_boxes(damage_boxes(a, f), facing, delta),
		"attack": placed_boxes(attack_boxes_raw(a, f), attack_box_semantics, facing, delta),
		"weapon": placed_boxes(weapon_boxes_raw(a, f), attack_box_semantics, facing, delta),
	}


# ══════════════════════ 运行期查询（判定形状的数据源入口） ══════════════════════
## 本类是角色**盒数据的唯一来源**：`BodyShape` / `HurtBox` / `AttackHitBox` 的形状都由这里取，
## 运行期不再各自解析 JSON。下面 `*_rects()` 返回**已换算 + 已减锚点差 + 已镜像**的角色本地矩形
## （与绘制/渲染同一空间），可直接当 `CollisionShape2D` 的 `position` + `size` 用。
## ⚠️ 运行期一律走**定稿读法**（mode 0），与调试用的 `attack_box_semantics`（旧 C1..C5 考古档）无关。

## 受击盒（DAMAGE BOX）逐盒矩形（`f < 0` = 该动画全部帧）
func damage_rects(a: String, f: int, facing: float) -> Array[Rect2]:
	return placed_damage_boxes(damage_boxes(a, f), facing, _delta_for(a))


## 身体攻击盒（ATTACK_BOX）逐盒矩形
func attack_rects(a: String, f: int, facing: float) -> Array[Rect2]:
	return placed_boxes(attack_boxes_raw(a, f), 0, facing, _delta_for(a))


## 武器盒逐盒矩形（`dirs` = 武器模型目录；留空则用 Inspector 的 `weapon_dirs`）
func weapon_rects(a: String, f: int, facing: float, dirs: PackedStringArray = PackedStringArray()) -> Array[Rect2]:
	return placed_boxes(weapon_boxes_raw_of(dirs, a, f), 0, facing, _delta_for(a))


## 某动画**逐帧**身体攻击盒矩形（`[[Rect2,…], …]`，帧号连续化；未做 facing/锚点差）
## 供 HitboxDebug 这类"按读法考古对照"的调试器逐帧取用
func attack_frames_rects(a: String) -> Array:
	var out: Array = []
	_ensure_char()
	var clips: Variant = _char_data.get("anim_clips")
	if not (clips is Dictionary):
		return out
	var clip: Variant = (clips as Dictionary).get(a)
	if not (clip is Dictionary):
		return out
	var frames: Variant = (clip as Dictionary).get("attack_box")
	if not (frames is Dictionary):
		return out
	var max_frame := -1
	for k: String in (frames as Dictionary):
		max_frame = maxi(max_frame, int(k))
	out.resize(max_frame + 1)
	for i in range(max_frame + 1):
		var v: Variant = (frames as Dictionary).get(str(i))
		out[i] = BoxGeometryScript.ani_rects(v if v is Array else [])
	return out


## 武器条目 id → 该条目 `.equ` 声明的武器动画模型目录（攻击盒 JSON 的 `weapon_item`）
func dirs_for_weapon_item(item_id: String, animation: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	if item_id.is_empty():
		return out
	_ensure_atk()
	var wi: Variant = _atk_data.get("weapon_item")
	var normal: Dictionary = _atk_data.get("normal_collision", {})
	if animation in normal.get("aliases", []) or animation in _atk_data.get("job_collision", {}).get("aliases", []):
		for model: Variant in normal.get("weapon_item", {}).get(item_id, []):
			out.append(str(model))
		return out
	# 基础技能按EQU真实职业块选择模型；缺绑定时不套男角色目录。
	var basic: Dictionary = _atk_data.get("basic_collision", {})
	if animation in basic.get("aliases", []):
		for model: Variant in basic.get("weapon_item", {}).get(item_id, []):
			out.append(str(model))
		return out
	if not (wi is Dictionary):
		return out
	var dirs: Variant = (wi as Dictionary).get(item_id)
	if dirs is Array:
		for d: Variant in dirs:
			out.append(str(d))
	return out


# ══════════════════════ 判定形状驱动（CollisionShape2D 的唯一写入者） ══════════════════════
## 攻击判定区状态——**由 `BasePlayerCharacter` 喂入**：只有角色知道"攻击帧窗口 + 子类开关"
## （如女枪普攻不用近战盒）。几何仍由本节点算。
var attack_active: bool = false
## 无真实 ATTACK_BOX 数据时的**手写回退矩形**（角色算好交来；空 = 无回退）
var attack_fallback: Rect2 = Rect2()
## 运行期武器模型目录（角色按当前装备推入；非空时优先于 Inspector 的 `weapon_dirs`）
## ⚠️ 用独立变量而不是写 `weapon_dirs` 导出项——@tool 下写导出项会把值存进场景文件
var runtime_weapon_dirs := PackedStringArray()
## 判定形状池：组 → Array[CollisionShape2D]（**仅运行期建**；编辑器只用场景里那 1 个静态形状）
var _pool: Dictionary = {}

## 角色推入"当前装备武器用的模型目录"（变了才刷新；武器盒的**判定与绘制**都跟着它走）
func set_weapon_dirs(dirs: PackedStringArray) -> void:
	if dirs == runtime_weapon_dirs:
		return
	runtime_weapon_dirs = dirs
	_push_groups()

## 角色每帧调用：更新攻击窗口状态 → 立刻同步形状
func apply_attack_state(active: bool, fallback: Rect2 = Rect2()) -> void:
	attack_active = active
	attack_fallback = fallback
	_push_groups()  # 技能许可在身体换帧回调后更新，立即刷新，避免显示滞后一帧。


## 运行期画实际启用的矩形形状，逐盒保留间隙；编辑器仍可查看原始ANI数据。
func active_attack_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	var area := area_of("attack")
	var canvas := get_node_or_null("AttackBoxes") as Node2D
	if area == null or canvas == null:
		return result
	for node: Node in area.get_children():
		if node is CollisionShape2D and not node.disabled and node.shape is RectangleShape2D:
			var size: Vector2 = node.shape.size
			var transform: Transform2D = canvas.global_transform.affine_inverse() * node.global_transform
			result.append(transform * Rect2(-size * 0.5, size))
	return result


## 把本帧的盒写进各组判定区的形状（本类是这些形状的**唯一写入者**）。
## ⚠️ 与"画不画"无关：`enabled` / `show_*` 只管绘制，判定形状照常驱动。
##   · attack ← **身体攻击盒 ∪ 武器盒**（逐盒；2026-09-13 定稿）；一个盒都没有 → 用 `attack_fallback`；
##              形状 `disabled = not attack_active`；无盒无回退 → 全部禁用
##   · damage ← 受击盒逐盒。稀疏帧继续继承，逐帧核对过的动作可明确用 [] 关闭受击。
func sync_shapes() -> void:
	var st := _frame_state()
	var a: String = st["anim"]
	var f: int = st["frame"]
	var facing: float = st["facing"]
	var atk := attack_rects(a, f, facing)
	atk.append_array(weapon_rects(a, f, facing))
	if atk.is_empty() and attack_fallback.size != Vector2.ZERO:
		atk.append(attack_fallback)
	_drive_shapes("attack", atk, not attack_active)
	var dmg := damage_rects(a, f, facing)
	if not dmg.is_empty():
		_drive_shapes("damage", dmg, false)
	elif _char_data.get("anim_clips", {}).has(a):
		var clip: Dictionary = _char_data.anim_clips[a]
		if clip.get("explicit_empty_damage", false) and clip.damage_box.get(str(f)) == []:
			_drive_shapes("damage", dmg, true)


## 判定区（Area2D）：`<组画布>/<AREA_NAMES[组]>`；没有 → null（该组只画不判定）
func area_of(group: String) -> Area2D:
	var g: Variant = GROUP_NAMES.get(group)
	var n: Variant = AREA_NAMES.get(group)
	if g == null or n == null:
		return null
	return get_node_or_null("%s/%s" % [g, n]) as Area2D


## 场景里那个静态 `CollisionShape2D`（运行期会被形状池接管为 0 号槽；没有 → null）
func _static_shape(group: String) -> CollisionShape2D:
	var area := area_of(group)
	if area == null:
		return null
	return area.get_node_or_null("CollisionShape2D") as CollisionShape2D


## 判定形状（判定区下的 `CollisionShape2D`，即 0 号槽）；没有 → null
func shape_of(group: String) -> CollisionShape2D:
	return _static_shape(group)


## 逐盒写入一个组的判定形状。
## · **运行期**：一帧 N 盒 → N 个 `CollisionShape2D`（`Shape0..N-1` 自建，各自一个 `RectangleShape2D`），
##   多余的槽 `disabled=true` 留着复用（不删节点）。0 号槽复用场景里那个静态形状。
## · **编辑器**：只驱动场景里那 1 个静态形状（取并集）——@tool 下**不往场景里塞节点**（免得被存进 tscn）
func _drive_shapes(group: String, rects: Array[Rect2], disabled: bool) -> void:
	if Engine.is_editor_hint():
		_drive_shape(group, _union(rects), disabled)
		return
	var slots := _pool_slots(group, rects.size())
	for i in slots.size():
		var cs: CollisionShape2D = slots[i]
		if i >= rects.size():
			cs.disabled = true
			continue
		cs.disabled = disabled
		cs.position = rects[i].get_center()
		var sh := cs.shape as RectangleShape2D
		if sh == null:
			sh = RectangleShape2D.new()
			cs.shape = sh
		sh.size = rects[i].size


## 取（按需扩到）某组的形状池；0 号槽优先复用场景里的静态 `CollisionShape2D`
func _pool_slots(group: String, n: int) -> Array:
	var area := area_of(group)
	if area == null:
		return []
	var slots: Array = _pool.get(group, [])
	for i in range(slots.size() - 1, -1, -1):   # 清理失效引用（节点被换掉/释放）
		if not is_instance_valid(slots[i]):
			slots.remove_at(i)
	while slots.size() < n:
		var cs: CollisionShape2D = null
		if slots.is_empty():
			cs = _static_shape(group)
		if cs == null:
			cs = CollisionShape2D.new()
			cs.name = "Shape%d" % slots.size()
			area.add_child(cs)
		slots.append(cs)
	_pool[group] = slots
	return slots


## 单形状写入（编辑器路径 / 旧行为）：空矩形 → 只改 `disabled`，不动几何（保留旧形状）
func _drive_shape(group: String, rect: Rect2, disabled: bool) -> void:
	var shape := shape_of(group)
	if shape == null:
		return
	shape.disabled = disabled
	if rect.size == Vector2.ZERO:
		return
	shape.position = rect.get_center()
	if shape.shape is RectangleShape2D:
		(shape.shape as RectangleShape2D).size = rect.size


# ══════════════════════ 推送给三个子节点（本节点自己不画） ══════════════════════
## 三组盒分别推给同名子节点，在各子节点下绘制；**缺哪个子节点就跳过哪组**：
##   AttackBoxes ← 身体攻击盒：对照模式 → 五种读法各 1 个**并集**框（各自配色，填充 alpha 0.08）；
##                             否则 → 选定读法的**并集**框（该读法配色，填充 0.22）
##   WeaponBoxes ← 武器盒：**逐盒**（橙，填充 0.18）
##   DamageBoxes ← 受击盒：**逐盒**（红，多盒逐个加深填充 0.25+0.2i）
## 子节点各自可挪位/隐藏/调层级（节点顺序 = 绘制顺序）。计数看输出面板 _diag 或 collect_rects()。

## 三组 → 子节点名（改场景里节点名要同步改这里）
const GROUP_NAMES := {
	"attack": "AttackBoxes",
	"weapon": "WeaponBoxes",
	"damage": "DamageBoxes",
}

## 组 → 判定区子节点名（各画布的子节点，挂 `HitBox.gd` / `HurtBox.gd`；缺 → 该组只画不判定）
## 判定形状 = 判定区下的 `CollisionShape2D`，几何由本节点 `sync_shapes()` 唯一写入
const AREA_NAMES := {
	"attack": "HitArea",
	"damage": "HurtArea",
}

func _push_groups() -> void:
	sync_shapes()   # 判定形状与"画不画"无关：先驱动，再决定推多少绘制项
	var st := _frame_state()
	var a: String = st["anim"]
	var f: int = st["frame"]
	var facing: float = st["facing"]
	var delta := _delta_for(a)

	var n_atk := 0
	var n_wpn := 0
	var n_dmg := 0

	# ① 身体攻击盒 ∪ 武器盒 → AttackBoxes（画出的并集框与判定形状一致）
	var atk_items: Array = []
	if enabled and show_attack_boxes:
		if not Engine.is_editor_hint() and live:
			# 与普攻共用实际HitArea；不显示未启用的抓取探测/预览盒。
			for rect: Rect2 in active_attack_rects():
				atk_items.append(_attack_item(rect))
				n_atk += 1
		else:
			_source_attack_items(a, f, facing, delta, atk_items)
	n_atk = atk_items.size()
	_push_group("attack", atk_items)

	# ② 武器盒 → WeaponBoxes（逐盒，橙）；运行期只画生效帧。
	var wpn_items: Array = []
	if enabled and show_weapon_boxes and (Engine.is_editor_hint() or not live or attack_active):
		for r: Rect2 in placed_boxes(weapon_boxes_raw(a, f), attack_box_semantics, facing, delta):
			wpn_items.append(_item(r, Color(weapon_color.r, weapon_color.g, weapon_color.b, 0.18), weapon_color))
			n_wpn += 1
	_push_group("weapon", wpn_items)

	# ③ 受击盒 → DamageBoxes（逐盒，红）。
	var dmg_items: Array = []
	if enabled and show_damage_boxes:
		var i := 0
		for r: Rect2 in placed_damage_boxes(damage_boxes(a, f), facing, delta):
			dmg_items.append(_damage_item(r, i))
			i += 1
			n_dmg += 1
	_push_group("damage", dmg_items)

	_diag("推送 %s f%d 受击 %d / 攻击 %d / 武器 %d（dirs=%s）" % [a, f, n_dmg, n_atk, n_wpn, ", ".join(weapon_dir_list())])


func _source_attack_items(a: String, f: int, facing: float, delta: Vector2, items: Array) -> void:
	var raw := attack_boxes_raw(a, f)
	raw.append_array(weapon_boxes_raw(a, f))
	if compare_all_semantics:
		for i in range(SEMANTIC_COLORS.size()):
			var rect := _union(placed_boxes(raw, i + 1, facing, delta))
			if rect.size.x > 0.0 and rect.size.y > 0.0:
				var color: Color = SEMANTIC_COLORS[i]
				items.append(_item(rect, Color(color, 0.08), color))
	else:
		var rect := _union(placed_boxes(raw, attack_box_semantics, facing, delta))
		var color: Color = AUTHORITATIVE_COLOR if attack_box_semantics == 0 else SEMANTIC_COLORS[clampi(attack_box_semantics - 1, 0, SEMANTIC_COLORS.size() - 1)]
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			items.append(_item(rect, Color(color, 0.22), color))


## 独立检视器只画本帧写入的原始盒，不推测类型语义或继承规则，也不生成物理形状。
static func preview_boxes(group: BoxGroup, boxes: Array, frame_index: int, colors: Array[Color]) -> void:
	var items: Array = []
	for box: Dictionary in boxes:
		if int(box.frame) != frame_index:
			continue
		var color := colors[int(box.type) % colors.size()]
		items.append({"rect": BoxGeometryScript.preview_rect(box),
			"fill": Color(color, 0.18), "outline": color, "width": 0.7})
	group.set_items(items)


## 正式角色共用攻防配色，不改变各自动画数据提供的矩形。
func _attack_item(rect: Rect2) -> Dictionary:
	return _item(rect, Color(AUTHORITATIVE_COLOR, 0.22), AUTHORITATIVE_COLOR)


func _damage_item(rect: Rect2, index: int) -> Dictionary:
	return _item(rect, Color(fill_color, minf(0.9, 0.25 + 0.2 * index)), outline_color)


## 一条绘制项（BoxGroup 的 items 元素）
func _item(r: Rect2, fill: Color, outline: Color, width: float = 1.5) -> Dictionary:
	return {"rect": r, "fill": fill, "outline": outline, "width": width}


## 把一组的 items 推给同名子节点；子节点不存在（或没挂 BoxGroup 脚本）→ 该组不画并报一次诊断
func _push_group(key: String, items: Array) -> void:
	var nm: String = GROUP_NAMES.get(key, "")
	var node := get_node_or_null(nm)
	if node == null or not node.has_method("set_items"):
		_diag("⚠ 没有可用的子节点 '%s'（需挂 BoxGroup.gd）→ 「%s」这组不绘制" % [nm, key])
		return
	node.set_items(items)


## 一帧多盒 → 并集矩形（对照模式下每种读法合成 1 个框）；空数组返回空 Rect2
func _union(rects: Array[Rect2]) -> Rect2:
	if rects.is_empty():
		return Rect2()
	var u: Rect2 = rects[0]
	for i in range(1, rects.size()):
		u = u.merge(rects[i])
	return u


# ══════════════════════ 诊断 ══════════════════════

## 打印诊断：同一条消息只打一次（去重，不刷屏；不同消息都会打，便于定位"看不到"卡在哪一步）
func _diag(msg: String) -> void:
	# ⚠️ @tool 热重载不给已存在实例重跑成员初始化（_diag_seen 会是 null）→ 先自愈再打印
	if not (_diag_seen is Dictionary):
		_diag_seen = {}
	if _diag_seen.has(msg):
		return
	_diag_seen[msg] = true
	print("[BoxPainter] ", msg)
