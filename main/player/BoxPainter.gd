@tool
class_name BoxPainter
extends Node2D

## 独立的 DNF 碰撞箱绘制节点 —— 只要 HitboxDebug 的绘制能力，**不依赖 BasePlayerCharacter**。
##
## 数据全部自给，来自两个 JSON 导出路径（留空则该组不画）：
##   ① character_json = {职业}.json
##        · anim_clips[动画].hitboxes  → 受击盒（DAMAGE BOX，逐盒；{x,y,w,h} = 中心+宽高）
##        · anim_clips[动画].image_pos → 锚点差基准（画在与角色对齐的位置）
##   ② attack_boxes_json = {职业}_attack_boxes.json
##        · body        → 身体动画攻击盒（.ani 原始六元组 [[s0..s5], …]）
##        · weapon_dir  → 按**武器模型目录**的武器盒（六元组）
##        · weapon_item → 武器条目 id → 模型目录（weapon_dirs 里可直接填 id，自动展开）
##
## 与 HitboxDebug 的关系：绘制规则 / 槽位读法 / 配色一致；区别是本类
##   · 不读父节点类型、不读任何角色实例字段（零 BasePlayerCharacter 依赖）
##   · 不连 sprite 信号 —— 编辑器与运行时都靠 10Hz 状态键轮询重绘（避开 _ready 时序坑）
##   · 绘制方式与 HitboxDebug 一致：全部在 `_draw()` 里自绘，不生成任何子节点
##   · 不假设挂载位置、**不动 z_index**（要盖在角色上请自行设，建议 300；不覆盖场景里的值）
##   · 不画"身体 bbox 参考框"（那是图像对齐参考，不是碰撞箱）
##
## 用法：角色场景里挂一个名为 `BoxPainter` 的 Node2D（挂本脚本）→ 填 character_json /
## attack_boxes_json → 填 anim + frame（或 follow_sprite 跟随动画精灵）→ 编辑器即画。
## 角色类侧通过 `box_painter` 成员引用该节点（单向依赖：角色知道 BoxPainter，反向不成立）。

# ── 数据来源 ──
## 角色主 JSON（{职业}.json）：受击盒 + image_pos 锚点
@export_file("*.json") var character_json: String = ""
## 攻击盒 JSON（{职业}_attack_boxes.json）：body / weapon_dir / weapon_item
@export_file("*.json") var attack_boxes_json: String = ""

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
## 受击盒（character_json 的 anim_clips[*].hitboxes，逐盒）
@export var show_damage_boxes: bool = true
## 身体攻击盒（attack_boxes_json 的 body）
@export var show_attack_boxes: bool = true
## 武器盒（attack_boxes_json 的 weapon_dir，按 weapon_dirs 选目录）
@export var show_weapon_boxes: bool = true
## 总开关（false = 完全不画，也不轮询）
@export var enabled: bool = true

# ── 攻击盒槽位读法 ──
## 六元组 [s0..s5] 的坐标读法（.ani 槽位语义未定稿，用 compare_all_semantics 肉眼判定）
## ⚠️ 标签里**不能出现逗号**：@export_enum 把逗号当参数分隔符（写成 (s0,s1) 直接 Parser Error）
@export_enum("C1 四角 s0 s1 - s2 s3", "C2 两组对调", "C3 中心 s0 s1 + 尺寸 s4 s5", "C4 左上 s0 s1 + 尺寸 s4 s5", "C5 分组 x=s2 s3 / y=s0 s1")
var attack_box_semantics: int = 0
## true = 一次性把五种读法全画出来（每种读法一帧内并集成 1 个框 + 角标 C1..C5），用于选语义
## false = 只画 attack_box_semantics 那一档，且**逐盒**画（与运行期要生成的形状一一对应）
@export var compare_all_semantics: bool = true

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

## 五种候选语义配色（C1..C5，与 attack_box_semantics 标签同序）
const SEMANTIC_COLORS: Array[Color] = [
	Color(0, 1, 0, 0.95), Color(1, 0.55, 0, 0.95), Color(1, 0, 1, 0.95),
	Color(0, 1, 1, 0.95), Color(1, 1, 0, 0.95),
]
const SEMANTIC_NAMES: Array[String] = ["C1", "C2", "C3", "C4", "C5"]

## 重绘轮询间隔（秒）：10Hz。够跟手，又不让编辑器视口持续重画
const REDRAW_INTERVAL := 0.1

# JSON 工具显式 preload（不依赖 class_name 缓存，headless/--script 环境可用；且带 BOM 剥离）
const CC := preload("res://common/CharacterConfig.gd")

var _char_data: Dictionary = {}      # character_json 解析结果
var _char_path := ""                 # 已载入的 character_json（路径变了才重载）
var _atk_data: Dictionary = {}       # attack_boxes_json 解析结果
var _atk_path := ""                  # 已载入的 attack_boxes_json
var _diag_seen := {}                 # 诊断去重（按消息）
var _state_key := ""                 # 上次绘制状态，变化才重绘
var _accum := 0.0                    # 轮询累计
var _sig_sprite: AnimatedSprite2D = null   # 已连信号的精灵（换帧/换动画立刻重绘）


# ══════════════════════ 生命周期 ══════════════════════

func _ready() -> void:
	_diag("_ready editor=%s enabled=%s 角色JSON=%s 攻击盒JSON=%s" % [
		Engine.is_editor_hint(), enabled,
		character_json if not character_json.is_empty() else "(空)",
		attack_boxes_json if not attack_boxes_json.is_empty() else "(空)"])
	queue_redraw()   # 进树后至少画一次（不依赖任何信号）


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
		queue_redraw()


## 连精灵信号：换帧/换动画**立刻**重绘，不必等下一次轮询（与 HitboxDebug 连 frame_changed 同理）。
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
	queue_redraw()


func _on_sprite_anim() -> void:
	_state_key = ""
	queue_redraw()


## 当前状态标识（开关 + 动画/帧/朝向 + 两个路径 + 武器目录）。
## ⚠️ 用数组拼装而不是**单个** % 格式串：格式串占位符与参数个数不一致时，每次轮询都会抛
##    "String formatting error" → queue_redraw 永不执行 → 表现就是"盒子画一次后再也不动"
##    （2026-09-14 实测踩过：给格式串加 enabled 那一位时漏了对应的 %d）。
func _state_key_now() -> String:
	var st := _frame_state()
	var parts: Array[String] = [
		"%s/%d/%d" % [st["anim"], st["frame"], int(st["facing"])],
		character_json,
		attack_boxes_json,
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
	var d: Variant = CC.parse_json_file(character_json)
	if d is Dictionary:
		_char_data = d
		_diag("角色 JSON 载入 %s（anim_clips %d 个）" % [
			character_json, (_char_data.get("anim_clips", {}) as Dictionary).size()])
	else:
		_diag("⚠ 角色 JSON 解析失败：%s" % character_json)


func _ensure_atk() -> void:
	if attack_boxes_json == _atk_path:
		return
	_atk_path = attack_boxes_json
	_atk_data = {}
	if attack_boxes_json.is_empty():
		return
	var d: Variant = CC.parse_json_file(attack_boxes_json)
	if d is Dictionary:
		_atk_data = d
		_diag("攻击盒 JSON 载入 %s（v=%s body %d / 武器目录 %d / 武器条目 %d）" % [
			attack_boxes_json, str((_atk_data as Dictionary).get("version", "?")),
			(_atk_data.get("body", {}) as Dictionary).size(),
			(_atk_data.get("weapon_dir", {}) as Dictionary).size(),
			(_atk_data.get("weapon_item", {}) as Dictionary).size()])
	else:
		_diag("⚠ 攻击盒 JSON 解析失败：%s" % attack_boxes_json)


## 受击盒（{x,y,w,h} 中心+宽高）：某动画某帧；f < 0 → 该动画所有帧的盒全部返回
func damage_boxes(a: String, f: int) -> Array:
	_ensure_char()
	var clips: Variant = _char_data.get("anim_clips")
	if not (clips is Dictionary):
		return []
	var clip: Variant = (clips as Dictionary).get(a)
	if not (clip is Dictionary):
		return []
	var hb: Variant = (clip as Dictionary).get("hitboxes")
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


## 身体攻击盒原始六元组：某动画某帧（f < 0 = 全部帧）
func attack_boxes_raw(a: String, f: int) -> Array:
	_ensure_atk()
	return _frames_of(_atk_data.get("body", {}), a, f)


## 武器盒原始六元组（按 weapon_dir_list() 的目录逐个取，同帧多目录合并返回）
func weapon_boxes_raw(a: String, f: int) -> Array:
	_ensure_atk()
	var wd: Variant = _atk_data.get("weapon_dir")
	if not (wd is Dictionary):
		return []
	var out: Array = []
	for d: String in weapon_dir_list():
		out.append_array(_frames_of((wd as Dictionary).get(d, {}), a, f))
	return out


## 要画武器盒的模型目录：weapon_dirs 里既可直接填目录名，也可填武器条目 id（经 weapon_item 展开）
func weapon_dir_list() -> PackedStringArray:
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
	return _image_pos_of(clips as Dictionary, a) - _image_pos_of(clips as Dictionary, reference_anim)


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
func rect_of(box: Array, mode: int) -> Rect2:
	if box.size() < 6:
		return Rect2()
	var s0 := float(box[0]); var s1 := float(box[1])
	var s2 := float(box[2]); var s3 := float(box[3])
	var s4 := absf(float(box[4])); var s5 := absf(float(box[5]))
	match mode:
		1:   # C2 两组对调
			return Rect2(Vector2(minf(s1, s3), minf(s0, s2)), Vector2(absf(s1 - s3), absf(s0 - s2)))
		2:   # C3 位置(s0,s1) 作中心 + 尺寸(s4,s5)
			return Rect2(Vector2(s0 - s4 * 0.5, s1 - s5 * 0.5), Vector2(s4, s5))
		3:   # C4 位置(s0,s1) 作左上角 + 尺寸(s4,s5)
			return Rect2(Vector2(s0, s1), Vector2(s4, s5))
		4:   # C5 分组式：x 取 s2/s3，y 取 s0/s1
			return Rect2(Vector2(minf(s2, s3), minf(s0, s1)), Vector2(absf(s2 - s3), absf(s0 - s1)))
		_:   # C1 四角 (s0,s1)-(s2,s3)
			return Rect2(Vector2(minf(s0, s2), minf(s1, s3)), Vector2(absf(s0 - s2), absf(s1 - s3)))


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


## 受击盒（中心+宽高）→ 矩形数组（**逐盒**；w/h ≤ 0 的退化盒跳过）
func placed_damage_boxes(boxes: Array, facing: float, delta: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for b: Variant in boxes:
		if not (b is Dictionary):
			continue
		var d := b as Dictionary
		var w := float(d.get("w", 0.0))
		var h := float(d.get("h", 0.0))
		if w <= 0.0 or h <= 0.0:
			continue
		var c := Vector2(float(d.get("x", 0.0)) - delta.x, float(d.get("y", 0.0)) - delta.y)
		c.x *= facing
		out.append(Rect2(c - Vector2(w, h) * 0.5, Vector2(w, h)))
	return out


## 当前帧三组盒的矩形（已换算/已镜像/已减锚点差）—— **逐盒原始数据**，供外部读取与测试；
## 注意与绘制结果的差别：绘制时攻击盒按读法并集（对照模式 5 个并集框）、武器盒与受击盒逐盒，
## 见 `_draw()`。不依赖绘制。
func collect_rects() -> Dictionary:
	var st := _frame_state()
	var a: String = st["anim"]
	var f: int = st["frame"]
	var facing: float = st["facing"]
	var delta := image_pos_delta(a) if use_image_pos_delta else Vector2.ZERO
	return {
		"anim": a,
		"frame": f,
		"facing": facing,
		"delta": delta,
		"damage": placed_damage_boxes(damage_boxes(a, f), facing, delta),
		"attack": placed_boxes(attack_boxes_raw(a, f), attack_box_semantics, facing, delta),
		"weapon": placed_boxes(weapon_boxes_raw(a, f), attack_box_semantics, facing, delta),
	}


# ══════════════════════ 绘制（自绘，规则与 HitboxDebug 一致） ══════════════════════
## 三组盒的绘制规则完全照搬 HitboxDebug：
##   ① 身体攻击盒：compare_all_semantics → 五种读法各 1 个**并集**框 + 角标；
##                  否则 → 选定读法的**并集**框（绿）
##   ② 武器盒：**逐盒**（橙）
##   ③ 受击盒：**逐盒**（红，多盒逐个加深填充）
## 另有原点十字（青）与状态行（黄）——与 HitboxDebug 的对应物一致；不画身体 bbox 参考框。

func _draw() -> void:
	if not enabled:
		return
	var st := _frame_state()
	var a: String = st["anim"]
	var f: int = st["frame"]
	var facing: float = st["facing"]
	var delta := image_pos_delta(a) if use_image_pos_delta else Vector2.ZERO

	# 原点十字（青）：确认绘制本身生效
	var m := 6.0
	draw_line(Vector2(-m, 0), Vector2(m, 0), Color(0, 1, 1, 0.9), 1.5)
	draw_line(Vector2(0, -m), Vector2(0, m), Color(0, 1, 1, 0.9), 1.5)

	var n_atk := 0
	var n_wpn := 0
	var n_dmg := 0

	# ① 身体攻击盒
	if show_attack_boxes:
		var raw := attack_boxes_raw(a, f)
		if compare_all_semantics:
			n_atk += _draw_semantics(a, f, raw, facing, delta)
		else:
			var u := _union(placed_boxes(raw, attack_box_semantics, facing, delta))
			var col: Color = SEMANTIC_COLORS[clampi(attack_box_semantics, 0, SEMANTIC_COLORS.size() - 1)]
			if u.size.x > 0.0 and u.size.y > 0.0:
				draw_rect(u, Color(col.r, col.g, col.b, 0.22), true)
				draw_rect(u, col, false, 1.5)
				n_atk += 1

	# ② 武器盒（橙，逐盒）
	if show_weapon_boxes:
		for r: Rect2 in placed_boxes(weapon_boxes_raw(a, f), attack_box_semantics, facing, delta):
			draw_rect(r, Color(weapon_color.r, weapon_color.g, weapon_color.b, 0.18), true)
			draw_rect(r, weapon_color, false, 1.5)
			n_wpn += 1

	# ③ 受击盒（红，逐盒；多盒逐个加深填充）
	if show_damage_boxes:
		var i := 0
		for r: Rect2 in placed_damage_boxes(damage_boxes(a, f), facing, delta):
			var col2 := fill_color
			col2.a = minf(0.9, 0.25 + 0.2 * i)
			draw_rect(r, col2, true)
			draw_rect(r, outline_color, false, 1.5)
			i += 1
			n_dmg += 1

	_draw_status(a, f, n_dmg, n_atk, n_wpn)
	_diag("绘制 %s f%d 受击 %d / 攻击 %d / 武器 %d（dirs=%s）" % [
		a, f, n_dmg, n_atk, n_wpn,
		", ".join(weapon_dir_list()) if not weapon_dir_list().is_empty() else "无"])


## 五种候选读法各画一个并集框 + 角标（"哪个贴住刀光"用）；返回画出的读法数
func _draw_semantics(a: String, f: int, raw: Array, facing: float, delta: Vector2) -> int:
	if raw.is_empty():
		_diag("%s f%d 身体攻击盒无数据（对照模式无可画）" % [a, f])
		return 0
	var n := 0
	var parts: Array[String] = []
	for mode in range(SEMANTIC_COLORS.size()):
		var u := _union(placed_boxes(raw, mode, facing, delta))
		if u.size.x <= 0.0 or u.size.y <= 0.0:
			continue
		var col: Color = SEMANTIC_COLORS[mode]
		draw_rect(u, Color(col.r, col.g, col.b, 0.08), true)
		draw_rect(u, col, false, 1.5)
		draw_string(ThemeDB.fallback_font, u.position + Vector2(1.0, 12.0 * (mode + 1)),
			"%s %.0fx%.0f" % [SEMANTIC_NAMES[mode], u.size.x, u.size.y],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
		parts.append("%s %.0fx%.0f@(%.0f,%.0f)" % [SEMANTIC_NAMES[mode], u.size.x, u.size.y,
			u.position.x, u.position.y])
		n += 1
	if not parts.is_empty():
		_diag("%s f%d 候选: %s" % [a, f, " | ".join(parts)])
	return n


func _union(rects: Array[Rect2]) -> Rect2:
	if rects.is_empty():
		return Rect2()
	var u: Rect2 = rects[0]
	for i in range(1, rects.size()):
		u = u.merge(rects[i])
	return u


## 状态行（黄）：当前动画/帧 + 三组盒数 + 读法 + 武器目录
func _draw_status(a: String, f: int, n_dmg: int, n_atk: int, n_wpn: int) -> void:
	var dirs := weapon_dir_list()
	draw_string(ThemeDB.fallback_font, Vector2(-90.0, -92.0),
		"%s f%d   受击 %d   攻击 %d%s   武器 %d%s" % [
			a, f, n_dmg, n_atk,
			"" if compare_all_semantics else " (C%d)" % (attack_box_semantics + 1),
			n_wpn, ("  [%s]" % ", ".join(dirs)) if not dirs.is_empty() else ""],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 0))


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
