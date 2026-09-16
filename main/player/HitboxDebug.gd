@tool
class_name HitboxDebug
extends Node2D

## `.ani` 盒几何的唯一换算处（受击盒左上角口径；与运行期/BoxPainter 同源）
const BoxGeometryScript := preload("res://main/player/BoxGeometry.gd")

## 编辑器调试节点：显示角色指定动画/帧的 DAMAGE BOX（受击碰撞箱/hurtbox）。
## DNF .ani 的 DAMAGE BOX 是角色「受击判定」区域（非攻击判定），随动画姿态变化。
## 挂在 BasePlayerCharacter 下，放角色本地原点 (0,0)，绘制矩形与角色对齐。
## live=true 跟随 AnimatedSprite2D 当前动画/帧；live=false 固定显示 anim/frame。
## frame=-1 且 live=false 时叠加显示该动画所有帧的 box。
## runtime_enabled=true 时运行游戏也绘制（默认开；正式版可关）。测试用，正式版可移除。

## 固定显示的动画名（仅 live=false 时生效）
@export var anim: String = "Attack1"
## 固定显示的局部帧（0 基）；-1 显示该动画所有帧叠加（仅 live=false 时生效）
@export var frame: int = 0
## true = 跟随 AnimatedSprite2D 当前选中的动画/帧（inspector 里切动画/选帧即显示）
@export var live: bool = true
## 运行游戏时也绘制（false = 仅编辑器预览，默认行为）
@export var runtime_enabled: bool = true
## 是否绘制攻击盒（.ani ATTACK_BOX 原始六元组）；卡顿/只想看受击箱时可关闭
@export var show_attack_boxes: bool = true
## 六元组 [s0..s5] 的坐标读法（.ani 槽位顺序尚未定稿，用眼睛判定）：
##   C1 = 四角 (s0,s1)-(s2,s3)                ← 当前实现（导出/运行期也用它）
##   C2 = 两组对调（x 取 s1/s3，y 取 s0/s2）
##   C3 = 位置 (s0,s1) 当**中心** + 尺寸 (s4,s5)
##   C4 = 位置 (s0,s1) 当**左上角** + 尺寸 (s4,s5)
## 选一帧攻击动画（如 Attack3 f2/f3），哪个框贴住刀光/弹道，哪个就是正确语义。
##   C5 = 分组式（x 取 s2/s3，y 取 s0/s1）
## ⚠️ 标签里**不能出现逗号**：@export_enum 把逗号当参数分隔符（写成 (s0,s1) 会直接 Parser Error）
@export_enum("C1 四角 s0 s1 - s2 s3", "C2 两组对调", "C3 中心 s0 s1 + 尺寸 s4 s5", "C4 左上 s0 s1 + 尺寸 s4 s5", "C5 分组 x=s2 s3 / y=s0 s1")
var attack_box_semantics: int = 0
## 叠画**当前装备武器类别**的武器盒（同帧多武器模型有差异时全部画出）
@export var show_weapon_boxes: bool = true
## 一次性把五种候选语义**全部画出来**（各配色 + 角标 C1..C5），不用来回切下拉：
##   绿=C1 四角 / 橙=C2 两组对调 / 品红=C3 中心+尺寸 / 青=C4 左上+尺寸 / 黄=C5 分组
## 勾上后直接看哪一色贴住刀光（武器盒仍按 attack_box_semantics 那一档画）
## ⚠️ 默认开：语义未定稿期间要的就是"一眼看全"，定稿后此开关与 attack_box_semantics 都可撤掉
@export var compare_all_semantics: bool = true

## 候选配色（与 C1..C5 一一对应）
const SEMANTIC_COLORS: Array[Color] = [
	Color(0, 1, 0, 0.95), Color(1, 0.55, 0, 0.95), Color(1, 0, 1, 0.95),
	Color(0, 1, 1, 0.95), Color(1, 1, 0, 0.95),
]
const SEMANTIC_NAMES: Array[String] = ["C1", "C2", "C3", "C4", "C5"]

@export var fill_color: Color = Color(1, 0, 0, 0.4)
@export var outline_color: Color = Color(1, 1, 1, 1.0)

# ── 编辑器精确控帧（底部动画面板**点帧不改节点当前帧**，只有播放/移动帧按钮才改 → 用这两个变量控帧）──
## 编辑器：切到该动画（空 = 不动）；改值即生效
@export var scrub_anim: String = "": set = _set_scrub_anim
## 编辑器：切到该帧（-1 = 不动；改值/按上下箭头即生效，碰撞箱会跟着重画）
@export var scrub_frame: int = -1: set = _set_scrub_frame

var _diag_seen := {}              # 已打印过的诊断（按消息去重；不再"只打第一条"）
var _atk_cache_key := ""          # 攻击盒并集缓存键（"动画/帧"）
var _atk_cache_rect := Rect2()    # 缓存的攻击盒并集矩形
var _state_key := ""              # 上次绘制状态（动画/帧/朝向），变化才重绘
var _editor_accum := 0.0          # 编辑器重绘节流累计
var _scrub_ready := false         # _ready 之后才响应控帧 setter（防"载入场景时把存下来的 scrub 值套到精灵上"抢掉用户存的帧）

## 编辑器重绘节流间隔（秒）：10Hz。够跟手，又不像每帧重绘那样让编辑器视口持续重画
const EDITOR_REDRAW_INTERVAL := 0.1


## 编辑器切动画（Inspector 改 scrub_anim 即调用）
func _set_scrub_anim(v: String) -> void:
	scrub_anim = v
	if not Engine.is_editor_hint() or not _scrub_ready or v.is_empty():
		return
	var spr := _sprite()
	if spr == null or spr.sprite_frames == null or not spr.sprite_frames.has_animation(v):
		return
	spr.animation = v
	spr.frame = 0
	scrub_frame = 0
	_state_key = ""
	queue_redraw()


## 编辑器切帧（Inspector 改 scrub_frame / 按上下箭头即调用）
func _set_scrub_frame(v: int) -> void:
	scrub_frame = v
	if not Engine.is_editor_hint() or not _scrub_ready or v < 0:
		return
	var spr := _sprite()
	if spr == null or spr.sprite_frames == null:
		return
	var count: int = spr.sprite_frames.get_frame_count(spr.animation)
	spr.frame = clampi(v, 0, maxi(0, count - 1))
	_state_key = ""
	queue_redraw()


func _ready() -> void:
	z_index = 300
	# 编辑器里跟随 AnimatedSprite2D 帧变化：连信号重绘。
	# ⚠️ 子节点 _ready 先于父节点 _setup()，此刻 ch.animated_sprite 还是 null —— 按节点名兜底取，
	#    否则信号永远接不上（编辑器表现为画一次后再也不更新/不显示）。
	var spr := _sprite()
	if spr and not spr.frame_changed.is_connected(_on_frame_changed):
		spr.frame_changed.connect(_on_frame_changed)
	if not Engine.is_editor_hint() and not runtime_enabled:
		set_process(false)
	queue_redraw()  # 保证进树后至少绘制一次（不依赖信号/编辑器是否重画视口）
	_diag("_ready editor=%s sprite=%s parent=%s process=%s" % [
		Engine.is_editor_hint(), spr, get_parent(), is_processing()])
	if not visible:
		_diag("⚠️ visible=false —— 本节点不会绘制任何东西（Scene 面板点眼睛图标 / Inspector 勾 Visible）")
	_scrub_ready = true


## 取角色的 AnimatedSprite2D（父节点字段未赋值时按场景节点名兜底）
func _sprite() -> AnimatedSprite2D:
	var ch := get_parent() as BasePlayerCharacter
	if ch == null:
		return null
	if ch.animated_sprite:
		return ch.animated_sprite
	return ch.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D


func _on_frame_changed() -> void:
	queue_redraw()


func _process(delta: float) -> void:
	# 编辑器里**不**每帧重绘（每帧重画叠加攻击盒计算会让编辑器视口持续重画、操作迟钝），
	# 但必须周期性检查状态并重绘——原生帧模式下编辑器不会自动播动画，
	# 光靠 frame_changed 信号不足以覆盖（切动画只改属性、首帧绘制可能早于 _setup 数据就绪）。
	if Engine.is_editor_hint():
		_editor_accum += delta
		if _editor_accum < EDITOR_REDRAW_INTERVAL:
			return
		_editor_accum = 0.0
		if not visible:
			_diag("⚠️ visible=false —— 本节点不会绘制任何东西（Scene 面板点眼睛图标 / Inspector 勾 Visible）")
			return
		var key := _current_state_key()
		if key != _state_key:
			_state_key = key
			queue_redraw()
			_diag("editor 状态变化 → queue_redraw  %s" % key)
		return
	if runtime_enabled:
		queue_redraw()


## 当前绘制状态标识（live → 跟随 AnimatedSprite2D；否则用固定 anim/frame）
## 含 Inspector 开关：改 show_attack_boxes / live 也要重绘（否则勾了没反应）
func _current_state_key() -> String:
	var flags := "%d%d%d%d%d" % [1 if show_attack_boxes else 0, 1 if live else 0,
		1 if show_weapon_boxes else 0, attack_box_semantics, 1 if compare_all_semantics else 0]
	var spr := _sprite()
	if live and spr:
		return "%s/%d/%d/%s" % [spr.animation, spr.frame, 1 if spr.flip_h else 0, flags]
	return "%s/%d/fixed/%s" % [anim, frame, flags]


func _draw() -> void:
	_diag("_draw 进入 editor=%s runtime=%s" % [Engine.is_editor_hint(), runtime_enabled])
	if not Engine.is_editor_hint() and not runtime_enabled:
		return
	var ch := get_parent() as BasePlayerCharacter
	if ch == null:
		_diag("父节点不是 BasePlayerCharacter: %s" % str(get_parent()))
		return
	var cur_anim := anim
	var cur_frame := frame
	var spr := _sprite()
	if live and spr:
		cur_anim = spr.animation
		cur_frame = spr.frame
	# ⚠️ 防御：@tool 热重载后父节点实例可能"半新半旧"（成员槽位错位），明确报因而不是静默画不出
	var clips: Variant = ch._anim_clips_data
	if not (clips is Dictionary):
		_diag("⚠️ 父节点 _anim_clips_data 类型异常（%s，应为 Dictionary）——@tool 脚本热重载残留的脏实例，请重启编辑器（只重载场景不够）"
			% type_string(typeof(clips)))
		return
	var clip: Variant = clips.get(cur_anim)
	if not (clip is Dictionary):
		_diag("动画 %s 无 anim_clips 条目，跳过绘制" % cur_anim)
		return
	var box_data: Variant = (clip as Dictionary).get("damage_box")
	if not (box_data is Dictionary):
		_diag("动画 %s 无碰撞箱数据（anim_clips 含 %d 个动画）" % [cur_anim, clips.size()])
		return
	var frames_dict: Dictionary = box_data
	var facing: float = -1.0 if (spr and spr.flip_h) else 1.0
	# image_pos 差值（渲染锚点平移，box 需一致）
	var delta := ch._image_pos_delta(cur_anim)
	# 原点标记：确认绘制本身生效
	var m := 6.0
	draw_line(Vector2(-m, 0), Vector2(m, 0), Color(0, 1, 1, 0.9), 1.5)
	draw_line(Vector2(0, -m), Vector2(0, m), Color(0, 1, 1, 0.9), 1.5)
	# 身体参考框（蓝色）：显示该帧实际身体 bbox 在节点本地的位置，用于对照 box
	_draw_body_ref(ch, cur_anim, cur_frame, facing)
	# 攻击盒：真实 .ani ATTACK_BOX 原始六元组（tools/dnf char-attack-boxes 生成）
	#   绿 = 身体动画盒 ∪（同帧多盒取并集）   橙 = 当前装备武器类别的武器盒（每模型一条）
	# 槽位读法由 attack_box_semantics 选择；与受击盒对照即可判断坐标系/语义是否对齐
	if show_attack_boxes:
		if compare_all_semantics:
			# 一次性画出全部候选（各自配色 + 角标 C1..C5），不用来回切下拉
			_draw_all_semantics(ch, cur_anim, cur_frame, facing, delta)
		var atk_key := "%s/%d/%d" % [cur_anim, cur_frame, attack_box_semantics]
		if atk_key != _atk_cache_key:
			_atk_cache_key = atk_key
			_atk_cache_rect = _body_attack_rect(ch, cur_anim, cur_frame, facing, delta)
		if not compare_all_semantics and _atk_cache_rect.size != Vector2.ZERO:
			draw_rect(_atk_cache_rect, Color(0, 1, 0, 0.22), true)
			draw_rect(_atk_cache_rect, Color(0, 1, 0, 0.9), false, 1.5)
		if show_weapon_boxes:
			var wr := _draw_weapon_boxes(ch, cur_anim, cur_frame, facing, delta)
			var dirs: Array = ch.get_weapon_ani_dirs()
			draw_string(ThemeDB.fallback_font, Vector2(-70.0, -78.0),
				"ATK %s  身体 %.0fx%.0f  武器 %.0fx%.0f  [%s]" % [
					"全部对照" if compare_all_semantics else "C%d" % (attack_box_semantics + 1),
					_atk_cache_rect.size.x, _atk_cache_rect.size.y,
					wr.size.x, wr.size.y,
					", ".join(dirs) if not dirs.is_empty() else "无武器盒数据"],
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 0))
	if cur_frame < 0:
		for key: String in frames_dict:
			_draw_frame_boxes(frames_dict[key], facing, delta)
	else:
		var boxes: Variant = frames_dict.get(str(cur_frame))
		if boxes != null:
			_draw_frame_boxes(boxes, facing, delta)
			_draw_label(boxes, facing, delta, "%s f%d" % [cur_anim, cur_frame])
		else:
			_diag("动画 %s 帧 %d 无 box 数据（共 %d 帧）" % [cur_anim, cur_frame, frames_dict.size()])
	_diag("绘制 %s f%d" % [cur_anim, cur_frame])


## 取某动画某帧的攻击盒并集矩形（节点本地；无数据返回空 Rect2）——结果由 _draw 按帧缓存
## ⚠️ 运行期的攻击盒已在 `BasePlayerCharacter` 内换算成 Rect2 数组（BoxGeometry 权威口径）
func _attack_rect(ch: BasePlayerCharacter, anim_name: String, frame: int) -> Rect2:
	var frames: Array = ch._get_attack_boxes(anim_name)
	if frame < 0 or frame >= frames.size():
		return Rect2()
	var fb: Variant = frames[frame]
	if not (fb is Array) or (fb as Array).is_empty():
		return Rect2()
	return ch._union_box_rect(fb)


## 六元组 [s0..s5] → 节点本地矩形（按 attack_box_semantics 选读法；未做 facing/delta）
func _rect_of(box: Array, mode: int) -> Rect2:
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
		_:   # C1 四角 (s0,s1)-(s2,s3)（当前实现）
			return Rect2(Vector2(minf(s0, s2), minf(s1, s3)), Vector2(absf(s0 - s2), absf(s1 - s3)))


## 本地矩形 → 绘制矩形：按 facing 镜像 x，并减去 image_pos 锚点差（与受击盒同一套换算）
func _place_local(r: Rect2, facing: float, delta: Vector2) -> Rect2:
	var pos := Vector2(r.position.x - delta.x, r.position.y - delta.y)
	if facing < 0.0:
		pos.x = -(pos.x + r.size.x)
	return Rect2(pos, r.size)


## 身体动画当前帧的攻击盒并集（原始六元组按语义换算）
func _body_attack_rect(ch: BasePlayerCharacter, anim_name: String, frame: int, facing: float, delta: Vector2) -> Rect2:
	var boxes: Array = ch.get_attack_boxes_raw(anim_name, frame)
	var out := Rect2()
	var first := true
	for b: Variant in boxes:
		if not (b is Array):
			continue
		var r := _place_local(_rect_of(b as Array, attack_box_semantics), facing, delta)
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		out = r if first else out.merge(r)
		first = false
	return out


## 五种候选语义一次性全部画出（各自配色 + 角标），用于一眼判定 .ani 槽位读法
func _draw_all_semantics(ch: BasePlayerCharacter, anim_name: String, frame: int, facing: float, delta: Vector2) -> void:
	var boxes: Array = ch.get_attack_boxes_raw(anim_name, frame)
	if boxes.is_empty():
		return
	var parts: Array[String] = []
	for mode in range(SEMANTIC_COLORS.size()):
		var r := Rect2()
		var first := true
		for b: Variant in boxes:
			if not (b is Array):
				continue
			var rr := _place_local(_rect_of(b as Array, mode), facing, delta)
			if rr.size.x <= 0.0 or rr.size.y <= 0.0:
				continue
			r = rr if first else r.merge(rr)
			first = false
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		var col: Color = SEMANTIC_COLORS[mode]
		draw_rect(r, Color(col.r, col.g, col.b, 0.08), true)
		draw_rect(r, col, false, 1.5)
		draw_string(ThemeDB.fallback_font,
			r.position + Vector2(1.0, -1.0) + Vector2(0.0, 12.0 * mode),
			"%s %.0fx%.0f" % [SEMANTIC_NAMES[mode], r.size.x, r.size.y],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
		parts.append("%s %.0fx%.0f@(%.0f,%.0f)" % [SEMANTIC_NAMES[mode], r.size.x, r.size.y,
			r.position.x, r.position.y])
	# 同步打一行到输出面板（找不到检查器时也能读数字；同帧只打一次）
	_diag("%s f%d 候选: %s" % [anim_name, frame, " | ".join(parts)])


## 武器盒：**当前装备武器**（条目 → 它的模型目录）当前帧的候选；返回并集矩形（画不出来时为空）
func _draw_weapon_boxes(ch: BasePlayerCharacter, anim_name: String, frame: int, facing: float, delta: Vector2) -> Rect2:
	var cands: Array = ch.get_weapon_attack_boxes_raw(anim_name, frame)
	if cands.is_empty():
		return Rect2()
	var union := Rect2()
	var first := true
	for c: Variant in cands:
		if not (c is Array):
			continue
		var r := _place_local(_rect_of(c as Array, attack_box_semantics), facing, delta)
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		draw_rect(r, Color(1, 0.55, 0, 0.18), true)
		draw_rect(r, Color(1, 0.55, 0, 0.95), false, 1.5)
		union = r if first else union.merge(r)
		first = false
	return union


## 画当前帧身体的 bbox（蓝色），对照 DAMAGE BOX 是否贴合
func _draw_body_ref(ch: BasePlayerCharacter, cur_anim: String, cur_frame: int, facing: float) -> void:
	if cur_frame < 0 or ch.body_coords.is_empty():
		return
	var start_frame: int = ch.anim_start_frames.get(cur_anim, 0)
	var idx: int = start_frame + cur_frame
	if idx >= ch.body_coords.size():
		return
	var b: Dictionary = ch.body_coords[idx]
	# 参考中心 = 基础参考 + 当前动画 image_pos 相对 Stay 的偏移（与渲染锚点一致）
	var ref: Vector2 = ch._body_ref_center
	var clip_pos: Variant = ch._anim_clips_data.get(cur_anim, {}).get("image_pos", [])
	var stay_pos: Variant = ch._anim_clips_data.get(ch._default_anim, {}).get("image_pos", [])
	if clip_pos is Array and clip_pos.size() >= 2 and stay_pos is Array and stay_pos.size() >= 2:
		ref += Vector2(float(clip_pos[0]) - float(stay_pos[0]), float(clip_pos[1]) - float(stay_pos[1]))
	var center: Vector2 = Vector2(float(b.x) + float(b.w) / 2.0, float(b.y) + float(b.h) / 2.0) - ref
	center.x *= facing
	var body_rect := Rect2(center - Vector2(float(b.w), float(b.h)) / 2.0, Vector2(float(b.w), float(b.h)))
	draw_rect(body_rect, Color(0, 0.5, 1, 0.2), true)
	draw_rect(body_rect, Color(0, 0.5, 1, 0.9), false, 1.0)
	var msg := "身体bbox 节点本地 中心(%d,%d) 尺寸%dx%d" % [
		int(center.x), int(center.y), int(b.get("w", 0)), int(b.get("h", 0))]
	_diag(str(msg))  # str() 显式兜底：避免 % 格式化结果被推断为非 String 时传参报错


## 一帧可能多个 box（数组）：全部画出，颜色随索引渐变区分
func _draw_frame_boxes(boxes: Variant, facing: float, delta: Vector2) -> void:
	if boxes is Dictionary:
		_draw_box(boxes as Dictionary, facing, delta)
		return
	if not (boxes is Array):
		return
	var idx := 0
	for b: Variant in boxes:
		if b is Dictionary:
			var col := fill_color
			col.a = min(0.9, 0.25 + 0.2 * idx)  # 多 box 时逐级加深，区分先后
			_draw_box(b as Dictionary, facing, delta, col)
			idx += 1


func _draw_box(box: Dictionary, facing: float, delta: Vector2, color: Color = Color(-1, -1, -1, -1)) -> void:
	# ⚠️ 口径：damage_box（原 hitboxes）的 (x,y) 是**中心**（对应 .ani [DAMAGE BOX] 两对角点的中心；
	#    2026-09-14 曾误按左上角读，当天已回退）
	var r := BoxGeometryScript.dict_rect(box)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return  # 0 宽/高（退化 box）不画，避免看不见的矩形
	var rect := BoxGeometryScript.place(r, facing, delta)
	draw_rect(rect, color if color.a >= 0.0 else fill_color, true)
	draw_rect(rect, outline_color, false, 1.5)


func _draw_label(boxes: Variant, facing: float, delta: Vector2, text: String) -> void:
	# 用第一个 box 的位置放标签
	var first: Dictionary = {}
	if boxes is Dictionary:
		first = boxes as Dictionary
	elif boxes is Array and (boxes as Array).size() > 0 and (boxes as Array)[0] is Dictionary:
		first = (boxes as Array)[0] as Dictionary
	if first.is_empty():
		return
	var r := BoxGeometryScript.dict_rect(first)
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var rect := BoxGeometryScript.place(r, facing, delta)
	draw_string(ThemeDB.fallback_font, Vector2(rect.position.x, rect.position.y - 4.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## 诊断打印：同一条消息只打一次（去重，避免刷屏；不同消息都会打出来，
## 因此"没显示"时能在输出面板看到卡在哪一步：_ready / _draw 进入 / 数据缺失）
func _diag(msg: String) -> void:
	# ⚠️ @tool 脚本热重载不给已存在实例重跑成员初始化（_diag_seen 会是 null）→ 先自愈再打印，
	#    否则诊断本身会抛 "Nonexistent function 'has' in base 'Nil'"，把真正的错误盖掉。
	if not (_diag_seen is Dictionary):
		_diag_seen = {}
	if _diag_seen.has(msg):
		return
	_diag_seen[msg] = true
	print("[HitboxDebug] ", msg)
