extends "res://main/player/SkillControllerBase.gd"
## 剑魂（Sword Soul）转职技能控制器 —— 流心四式 / 暴风式连打加速 / 猛龙三段突进 / 转职技能预热。
##
## 证据来源（神迹新生客户端 PVF 明文 SQR + 可直接分节读取的 .skl）：
##  - 技能指令：flowmindone「(流心)X」/ flowmindtwo「(流心)C，追加 X」/ flowmindthree「(流心)Z」
##    （skills.json 的 command 字段，来自 SKL 文本）
##  - `sqr/character/swordman/weaponmaster/flowmind.nut`
##      onProc_FlowMind：架势中按技能键给自身挂 `ap_liuxing` 附加（有时限）→ 架势是"限时可用分支"的状态
##  - `sqr/character/swordman/weaponmaster/flowmindone.nut`
##      刺中按跳跃键 / 技能键可切到别的流心段（本版只做"刺结束回待机"）
##  - `sqr/character/swordman/weaponmaster/flowmindtwo.nut`
##      跃按子状态 200 判空中，`posZ==0` 落地切 landing；下落时长按 `posZ<=150` 分 300/400ms
##  - `sqr/character/swordman/hundredsword/hundredswordhit.nut`
##      状态内按 X（E_ATTACK_COMMAND）或技能键，把 speedRate 从 150 逐级提到 800（5 级上限）
##
## 动作数值来源 = `.skl` 的 `[static data]`（Archive.sections 可直接读，不是猜的）：
##  - flowmindtwo   [300, 200, 150, -10000, 300, ...]  → 上升 300ms / 高度 200 / 落差阈值 150 / 下落 300ms
##  - flowmindthree [180, 350, 45, ..., 220]           → 上升 180ms / 高度 350 / 下落 220ms
##  - flowmindone   [..., 450, 300, -1500, ...]        → 突进速度 450 / 时长 300ms / 加速度 -1500
##  - rapidmoveslash[4, 1, 2000, -5000, 300, -1000, 0] → 突进速度 2000 / 加速度 -5000 / 300ms
##  升的 350 也可能是"敌人浮空值"而非自身高度，按候选值接入并在此标注，未宣称逐项验证。
##
## 工程适配（无程序级证据，已在此显式标注，不宣称原机逐毫秒）：
##  - 流心架势窗口 3s 是工程参数：源里真正的时长在 SKL 的 int data 110[1]（二进制，读不到）；
##    flowmindstart 末帧的 10000ms 是"等状态切换"的 hold 标记，不是时长
##  - 跃/升的空中只做竖直抛物线 + 落地位移，不做 Y 轴自由位移（源 nut 只给了竖直段）
##  - 猛龙四段按"ready→move→ready→move"交替播（SKL 只声明四条动画，起播顺序未被程序级证实）
##  - 刺结束回待机；刺中接其它流心段暂不实现（nut 里的目标状态号在 306 项 CHR 表中对不上）

const PREFIX := "skill/swordman/"
const FLOWMIND := PREFIX + "flowmind.skl"
const FLOWMIND_ONE := PREFIX + "flowmindone.skl"
const FLOWMIND_TWO := PREFIX + "flowmindtwo.skl"
const FLOWMIND_THREE := PREFIX + "flowmindthree.skl"
const HUNDREDSWORD := PREFIX + "hundredsword.skl"
const RAPIDMOVESLASH := PREFIX + "rapidmoveslash.skl"
const SWORDOFMIND := PREFIX + "swordman_swordofmind.skl"

const SUPPORTED: Array[String] = [
	FLOWMIND, FLOWMIND_ONE, FLOWMIND_TWO, FLOWMIND_THREE, HUNDREDSWORD,
	RAPIDMOVESLASH, SWORDOFMIND,
]
const BRANCHES: Array[String] = [FLOWMIND_ONE, FLOWMIND_TWO, FLOWMIND_THREE]

## 暴风式剑阵：源 hundredsword.nut 的抓取范围（中心 150 前方 / 半宽 240 / 半高 75 / 高度 300）。
## 工程适配：本项目是 2D 横版，没有 Z 轴自立高度，源里的 height=300 不参与筛选（只用 X/Y 平面）。
const ARRAY_CENTER_X := 150.0
const ARRAY_HALF_X := 240.0
const ARRAY_HALF_Y := 75.0
## 源按每次剑击推进（20 步）；本项目 5 段斩，按每段 1/5 收拢，保证 5 段内到位
const ARRAY_PULL_STEPS := 5.0
## 收招最终一击倍率：源 `.skl [level info]` 未解密，2.0 是工程参数（让最后一击明显重于 5 段连斩）。
const HUNDRED_FINISH_MULT := 2.0
## 源 `ap_hundredsword.nut`：finish 状态帧 >1 时解除钉住；本项目 finish 帧 2 开始出原生大盒。
const HUNDRED_FINISH_FRAME := 2

## 暴风式连打：源 nut 的 150→800（%），5 级
const HUNDRED_SPEED_MIN := 1.5
const HUNDRED_SPEED_MAX := 8.0
const HUNDRED_SPEED_STEPS := 5
## 流心架势窗口：**工程参数**（SKL int data 110[1] 加密读不到）
const STANCE_WINDOW_MS := 3000.0
## 首帧 >=3000ms 的 hold 是"沿用上一姿势"的控制帧，跳过，否则起手会原地发呆约 1s
const HOLD_FRAME_MS := 3000.0
## 进入架势/分支后的按键缓冲，避免施放键当帧被当成分支输入
const INPUT_GUARD_MS := 60.0
## 跃：起跳后多久接受追加 X
const TWO_ATTACK_OPEN_MS := 60.0

## 跃/升的竖直抛物线（源 static data）
const TWO_HEIGHT := 200.0
const TWO_UP_MS := 300.0
const TWO_DOWN_MS := 300.0
const THREE_HEIGHT := 350.0
const THREE_UP_MS := 180.0
const THREE_DOWN_MS := 220.0

## 突进（源 static data：速度 px/s、加速度 px/s²、时长 ms）
const ONE_DASH_SPEED := 450.0
const ONE_DASH_ACCEL := -1500.0
const ONE_DASH_MS := 300.0
const RAPID_DASH_SPEED := 2000.0
const RAPID_DASH_ACCEL := -5000.0
const RAPID_DASH_MS := 300.0

## 破空斩：源 `.skl [static data] = [1500]`（`sq_GetIntData(234, 0)` = 最长蓄力 ms）
const SWORD_CHARGE_MS := 1500.0

## 猛龙断空斩：源 SKL 只声明四条动画（ready1/ready2/move1/move2），SKL static[0]=3/4 是段数候选。
## 这里按"三段突进"接成 ready1→move1→ready2→move2→ready2→move2（第三段复用源动画，未证实）。
const RAPID_SEQUENCE: Array[String] = [
	"rapidmoveslashready1", "rapidmoveslashmove1",
	"rapidmoveslashready2", "rapidmoveslashmove2",
	"rapidmoveslashready2", "rapidmoveslashmove2",
]

## 预热：只预解控制器接管的 6 项技能（65 轨道 / 131 帧唯一纹理）。
## 实测冷缓存约 +0.8s 生成耗时；把 13 项全解约 +3s，性价比不足，其余技能仍按首次施放现解。
const PREWARM_SKILLS: Array[String] = [
	"hundredsword", "flowmindone", "flowmindtwo", "flowmind",
	"flowmindthree", "rapidmoveslash",
]
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"

enum Phase {
	STANCE_START,
	STANCE,
	ONE,
	TWO_JUMP,
	TWO_LAND,
	TWO_ATK1,
	TWO_ATK2,
	THREE_READY,
	THREE_ATTACK,
	HUNDRED,
	RAPID,
	SWORD_CHARGE,
	SWORD_ATTACK,
}

var phase: int = Phase.STANCE_START
var hundred_step: int = 0
var _armed_frame: int = -1
var _stance_ms: float = 0.0
var _stance_window_ms: float = 2000.0

var _array_targets: Array[Dictionary] = []
var _array_center: Vector2 = Vector2.ZERO
var _finish_struck: bool = false

## 竖直抛物线
var _air: bool = false
var _air_elapsed_ms: float = 0.0
var _air_up_ms: float = 300.0
var _air_down_ms: float = 300.0
var _air_height: float = 200.0
var _pending_land: bool = false
var _pending_finish: bool = false

## 水平突进
var _dash: bool = false
var _dash_elapsed_ms: float = 0.0
var _dash_ms: float = 0.0
var _dash_speed: float = 0.0
var _dash_accel: float = 0.0

## 破空斩蓄力
var _charge_elapsed_ms: float = 0.0
var _hold_action: String = "skill_z"
var _released: bool = false

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	_prepare_resources()

# ============================================================================
# 预热（转职技能首次施放不现场解 IMG/音频）
# ============================================================================

func _prepare_resources() -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var tracks: Array = []
	var sounds: Dictionary = {}
	var skills: Dictionary = timeline.get("skills", {})
	for slug: String in PREWARM_SKILLS:
		var node: Dictionary = skills.get(PREFIX + slug + ".skl", {})
		if node.is_empty():
			continue
		_collect_tracks(node.get("animations", {}), tracks)
		_collect_audio_events(node, sounds)
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("prepare_tracks", player, tracks)
	player._get_audio_map()
	for id: String in sounds:
		for event: Dictionary in player._animation_audio_events.get(id, []):
			if bool(event.get("silent", false)):
				continue
			var pack: String = str(event.get("npk", ""))
			if pack.is_empty():
				DnfRuntimeAssets.sound_stream_any(player._sound_char_code(), str(event.file), player._char_name)
			else:
				DnfRuntimeAssets.packed_sound_stream(pack, str(event.file), player._char_name)

func _collect_tracks(value: Variant, result: Array) -> void:
	if value is Dictionary:
		if value.has("ani") and value.has("frames"):
			result.append(value)
		else:
			for child: Variant in value.values():
				_collect_tracks(child, result)
	elif value is Array:
		for child: Variant in value:
			_collect_tracks(child, result)

func _collect_audio_events(value: Variant, result: Dictionary) -> void:
	if value is Dictionary:
		if value.has("id") and value.has("frame"):
			result[str(value.id)] = true
		else:
			for child: Variant in value.values():
				_collect_audio_events(child, result)
	elif value is Array:
		for child: Variant in value:
			_collect_audio_events(child, result)

# ============================================================================
# 施放
# ============================================================================

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key)

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		# 暴风式施放中再按技能键 = 加速一级（nut: 150→800）
		if skill.skill_id == HUNDREDSWORD and phase == Phase.HUNDRED:
			_bump_hundred()
			return true
		# 流心架势中：分支技能可直接切（指令 X/C/Z 与快捷栏同一条路）
		if phase == Phase.STANCE and BRANCHES.has(skill.skill_id):
			if _check_and_pay(skill, true):
				_enter_branch(skill)
			return true
		# 已在动作中：吞掉，不叠放
		return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		push_warning("剑魂控制器：%s 未施放（当前状态 %d 不是待机/移动，且无普攻取消权）" % [skill.skill_id, player.current_state])
		return true
	if not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	_reset_runtime(skill)
	player.velocity = Vector2.ZERO
	_enter_skill_active(skill)
	_enter_phase(_initial_phase(skill.skill_id), true)
	player.skill_used.emit(key)
	return true

## MP/CD/职业/身体帧门禁 + 扣费，全部成功才返回 true。
func _reset_runtime(skill: SkillData) -> void:
	hundred_step = 0
	_finish_struck = false
	_armed_frame = Engine.get_process_frames()
	_stance_ms = 0.0
	_stance_window_ms = STANCE_WINDOW_MS
	_air = false
	_air_elapsed_ms = 0.0
	_pending_land = false
	_pending_finish = false
	_dash = false
	_dash_elapsed_ms = 0.0
	_charge_elapsed_ms = 0.0
	_released = false
	_hold_action = _find_hold_action(skill.skill_id)

func _initial_phase(skill_key: String) -> int:
	match skill_key:
		FLOWMIND: return Phase.STANCE_START
		FLOWMIND_ONE: return Phase.ONE
		FLOWMIND_TWO: return Phase.TWO_JUMP
		FLOWMIND_THREE: return Phase.THREE_READY
		HUNDREDSWORD: return Phase.HUNDRED
		RAPIDMOVESLASH: return Phase.RAPID
		SWORDOFMIND: return Phase.SWORD_CHARGE
	return Phase.ONE

func _enter_branch(skill: SkillData) -> void:
	key = skill.skill_id
	stage = 0
	elapsed_ms = 0.0
	queued = false
	_armed_frame = Engine.get_process_frames()
	player.current_skill_data = skill
	# 已在 SkillActive 中，必须自己重播身体动画（不像 begin 那样有 _change_state 代劳）。
	_enter_phase(_initial_phase(key), false)
	player.skill_used.emit(key)

## 装载当前阶段的身体动画队列；first=true 表示刚刚 _change_state 已经播过首段，不重复 play。
func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	_pending_land = false
	_pending_finish = false
	_set_phase_queue(target)
	if not first:
		player._play_animation(player.State.SkillActive)
	_skip_leading_hold()
	_play_phase_effect()
	_on_phase_started(target)

## 首帧 hold（10s 控制帧）不是真实时长：直接跳到第 1 帧，否则起手会先原地站约 1s。
func _skip_leading_hold() -> void:
	var anim := str(player.animated_sprite.animation)
	var delay: Array = player._anim_clips_data.get(anim, {}).get("delay", [])
	if delay.size() < 2 or float(delay[0]) < HOLD_FRAME_MS:
		return
	player.animated_sprite.set_frame_and_progress(1, 0.0)
	player._body_clock.restart(player.animated_sprite)

func _set_phase_queue(target: int) -> void:
	var names: Array = []
	match target:
		Phase.STANCE_START: names = ["flowmindstart"]
		Phase.STANCE: names = ["flowmindstay"]
		Phase.ONE: names = ["flowmindone"]
		Phase.TWO_JUMP: names = ["flowmindtwojump"]
		Phase.TWO_LAND: names = ["flowmindtwolanding"]
		Phase.TWO_ATK1: names = ["flowmindtwoattack1"]
		Phase.TWO_ATK2: names = ["flowmindtwoattack2"]
		Phase.THREE_READY: names = ["flowmindthreeready"]
		Phase.THREE_ATTACK: names = ["flowmindthreeattack"]
		Phase.HUNDRED:
			names = player.current_skill_data.animation_names.duplicate() if player.current_skill_data else []
		Phase.RAPID:
			names = RAPID_SEQUENCE.duplicate()
		Phase.SWORD_CHARGE:
			names = ["swordofmindcharge"]
		Phase.SWORD_ATTACK:
			names = ["swordofmindchargeattack"]
	player._skill_anim_queue.assign(names)
	player._skill_anim_total = names.size()
	player._skill_combo_step = stage

## 阶段起步动作：跃/升起跳、刺与猛龙突进。
func _on_phase_started(target: int) -> void:
	match target:
		Phase.ONE:
			_start_dash(ONE_DASH_SPEED, ONE_DASH_ACCEL, ONE_DASH_MS)
		Phase.TWO_JUMP:
			_start_air(TWO_HEIGHT, TWO_UP_MS, TWO_DOWN_MS)
		Phase.THREE_READY:
			_start_air(THREE_HEIGHT, THREE_UP_MS, THREE_DOWN_MS)
		Phase.RAPID:
			_play_rapid_segment(0)
		Phase.HUNDRED:
			_apply_hundred_speed()
			_grab_sword_array()
		Phase.SWORD_CHARGE:
			_charge_elapsed_ms = 0.0
			_released = false

## 源 hundredsword.nut：进入状态时抓取身前 150px、±240/±75、高度 300 内的可抓目标。
func _grab_sword_array() -> void:
	_array_targets.clear()
	var facing: float = player._facing_sign()
	_array_center = player.global_position + Vector2(facing * ARRAY_CENTER_X, 0.0)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		if not node is Node2D or not is_instance_valid(node):
			continue
		var target := node as Node2D
		# 静态训练沙包保持场景摆位，不参与收拢（与 SkillGrab 同一约定）。
		if target.is_in_group("training_targets"):
			continue
		var delta: Vector2 = target.global_position - _array_center
		if absf(delta.x) > ARRAY_HALF_X or absf(delta.y) > ARRAY_HALF_Y:
			continue
		var entry := {"node": target, "physics": false, "ai": false, "actor": null}
		if target is BaseEnemy:
			var actor := target as BaseEnemy
			entry.actor = actor
			entry.physics = actor.is_physics_processing()
			entry.ai = actor.ai_state_machine.is_processing() if actor.ai_state_machine != null else false
			actor.set_physics_process(false)
			if actor.ai_state_machine != null:
				actor.ai_state_machine.set_process(false)
		_array_targets.append(entry)

## 每段斩击把抓到的目标向剑阵中心收拢一档（源按每次剑击推进，本项目 5 段收完）。
func _pull_sword_array() -> void:
	for entry: Dictionary in _array_targets:
		var node: Node2D = entry.node
		if not is_instance_valid(node):
			continue
		node.global_position = node.global_position.lerp(_array_center, 1.0 / ARRAY_PULL_STEPS)

## 每段斩击对仍被抓着的目标结算一次命中：走玩家真实 HitArea（伤害=stats.attack、原生命中反馈/音效/hitstop），
## ignore_guard 绕过"当前形状必须重叠"检查——目标被举在身前 150px，斩击帧本身可以没有攻击盒。
func _hit_sword_array() -> void:
	var area: HitBox = player._attack_box_node()
	if area == null:
		return
	for entry: Dictionary in _array_targets:
		var actor = entry.get("actor")
		if actor == null or not is_instance_valid(actor):
			continue
		if actor.stats != null and actor.stats.hp <= 0.0:
			continue
		var hurt: HurtBox = actor.hurt_box
		if hurt == null or not is_instance_valid(hurt):
			continue
		hurt.receive_hit(area, true)

## 暴风式收招：finish 第 2 帧（源 appendage 在 state 49 帧 >1 解除钉住）对仍被抓着的目标打一次强化终结击，
## 随后放开目标（恢复 physics/AI），让原生 finish 大盒继续结算范围内的其他敌人。
func frame_changed() -> void:
	if not active or phase != Phase.HUNDRED or _finish_struck:
		return
	if str(player.animated_sprite.animation) != "hundredswordfinish":
		return
	if player.animated_sprite.frame < HUNDRED_FINISH_FRAME:
		return
	_finish_struck = true
	_finish_sword_array()

func _finish_sword_array() -> void:
	var area: HitBox = player._attack_box_node()
	if area != null:
		var base_damage: float = area.damage
		area.damage = base_damage * HUNDRED_FINISH_MULT
		for entry: Dictionary in _array_targets:
			var actor = entry.get("actor")
			if actor == null or not is_instance_valid(actor):
				continue
			if actor.stats != null and actor.stats.hp <= 0.0:
				continue
			var hurt: HurtBox = actor.hurt_box
			if hurt == null or not is_instance_valid(hurt):
				continue
			hurt.receive_hit(area, true)
		area.damage = base_damage
	_release_sword_array()

func _release_sword_array() -> void:
	for entry: Dictionary in _array_targets:
		var actor = entry.get("actor")
		if actor != null and is_instance_valid(actor):
			actor.set_physics_process(entry.physics)
			if is_instance_valid(actor.ai_state_machine):
				actor.ai_state_machine.set_process(entry.ai)
	_array_targets.clear()

func _play_phase_effect() -> void:
	var fx: Dictionary = player._get_skill_effect_cfg(key)
	if fx.is_empty():
		return
	player._play_skill_effect(fx, stage, "", player._get_skill_effect_variant(player.current_skill_data))

func _bump_hundred() -> void:
	if hundred_step >= HUNDRED_SPEED_STEPS:
		return
	hundred_step += 1
	_apply_hundred_speed()

func _apply_hundred_speed() -> void:
	var anim := str(player.animated_sprite.animation)
	var base: float = player._animation_speed_scale(player.State.SkillActive, anim)
	var mult: float = lerpf(HUNDRED_SPEED_MIN, HUNDRED_SPEED_MAX, float(hundred_step) / float(HUNDRED_SPEED_STEPS))
	player._set_anim_speed(base * mult)

# ============================================================================
# 位移
# ============================================================================

func _start_air(height: float, up_ms: float, down_ms: float) -> void:
	_air = true
	_air_height = height
	_air_up_ms = maxf(1.0, up_ms)
	_air_down_ms = maxf(1.0, down_ms)
	_air_elapsed_ms = 0.0
	player.is_jumping = true
	player.jump_z = 0.0
	_apply_air_visual()

## 闭合抛物线：上升段 v0=2H/T、g=-2H/T²，顶点后按源下落时长回落；不按帧累加，帧率无关。
func _advance_air(delta: float) -> void:
	if not _air:
		return
	_air_elapsed_ms += delta * 1000.0
	var z := 0.0
	if _air_elapsed_ms <= _air_up_ms:
		var t: float = _air_elapsed_ms / _air_up_ms
		z = _air_height * (2.0 * t - t * t)
	else:
		var td: float = clampf((_air_elapsed_ms - _air_up_ms) / _air_down_ms, 0.0, 1.0)
		z = _air_height * (1.0 - td * td)
	if _air_elapsed_ms >= _air_up_ms + _air_down_ms:
		z = 0.0
	player.jump_z = maxf(0.0, z)
	_apply_air_visual()
	if _air_elapsed_ms >= _air_up_ms + _air_down_ms:
		_land()

func _apply_air_visual() -> void:
	player.animated_sprite.position.y = -player.jump_z
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = -player.jump_z

func _land() -> void:
	_air = false
	player.jump_z = 0.0
	player.is_jumping = false
	player.animated_sprite.position.y = 0.0
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = 0.0

func _start_dash(speed: float, accel: float, ms: float) -> void:
	_dash = true
	_dash_speed = speed
	_dash_accel = accel
	_dash_ms = maxf(1.0, ms)
	_dash_elapsed_ms = 0.0

func _advance_dash(delta: float) -> void:
	if not _dash:
		return
	var t1: float = _dash_elapsed_ms / 1000.0
	_dash_elapsed_ms = minf(_dash_elapsed_ms + delta * 1000.0, _dash_ms)
	var t2: float = _dash_elapsed_ms / 1000.0
	var d1: float = _dash_speed * t1 + 0.5 * _dash_accel * t1 * t1
	var d2: float = _dash_speed * t2 + 0.5 * _dash_accel * t2 * t2
	var distance: float = maxf(0.0, d2 - d1)
	if distance > 0.0:
		player.playable.move_native_horizontal(player._facing_sign(), distance)
	if _dash_elapsed_ms >= _dash_ms:
		_dash = false

# ============================================================================
# 每帧
# ============================================================================

func phase_name() -> String:
	match phase:
		Phase.STANCE_START: return "STANCE_START"
		Phase.STANCE: return "STANCE"
		Phase.ONE: return "ONE"
		Phase.TWO_JUMP: return "TWO_JUMP"
		Phase.TWO_LAND: return "TWO_LAND"
		Phase.TWO_ATK1: return "TWO_ATK1"
		Phase.TWO_ATK2: return "TWO_ATK2"
		Phase.THREE_READY: return "THREE_READY"
		Phase.THREE_ATTACK: return "THREE_ATTACK"
		Phase.HUNDRED: return "HUNDRED"
		Phase.RAPID: return "RAPID"
		Phase.SWORD_CHARGE: return "SWORD_CHARGE"
		Phase.SWORD_ATTACK: return "SWORD_ATTACK"
	return "NONE"

func process(delta: float) -> bool:
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	var dt_ms: float = delta * 1000.0
	elapsed_ms += dt_ms
	var armed: bool = Engine.get_process_frames() > _armed_frame
	match phase:
		Phase.STANCE:
			# 架势停在 flowmindstay 首帧（不推进身体时钟），等待分支键或窗口耗尽。
			_stance_ms += dt_ms
			if armed:
				if Input.is_action_just_pressed("attack"):
					_branch(FLOWMIND_ONE)
					return true
				if Input.is_action_just_pressed("jump"):
					_branch(FLOWMIND_TWO)
					return true
				if player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z"):
					_branch(FLOWMIND_THREE)
					return true
				# 移动键直接收架势（原版不会带着架势走路）
				if Input.is_action_pressed("left") or Input.is_action_pressed("right") \
						or Input.is_action_pressed("up") or Input.is_action_pressed("down"):
					finish()
					return true
			if _stance_ms >= _stance_window_ms:
				finish()
			return true
		Phase.TWO_JUMP:
			_advance_air(delta)
			_advance_body(delta)
			if _air and armed and elapsed_ms >= TWO_ATTACK_OPEN_MS and Input.is_action_just_pressed("attack"):
				_enter_phase(Phase.TWO_ATK1)
			if not _air and phase == Phase.TWO_JUMP and _pending_land:
				_enter_phase(Phase.TWO_LAND)
			return true
		Phase.TWO_ATK1, Phase.TWO_ATK2:
			_advance_air(delta)
			_advance_body(delta)
			if phase == Phase.TWO_ATK1 and elapsed_ms >= INPUT_GUARD_MS and Input.is_action_just_pressed("attack"):
				queued = true
			return true
		Phase.THREE_READY, Phase.THREE_ATTACK:
			_advance_air(delta)
			_advance_body(delta)
			if _pending_finish and not _air:
				finish()
			return true
		Phase.ONE, Phase.RAPID:
			_advance_dash(delta)
			_advance_body(delta)
			return true
		Phase.SWORD_CHARGE:
			_charge_elapsed_ms += dt_ms
			_advance_body(delta)
			if not player.animated_sprite.is_playing():
				# 源 nut：蓄力动画 sq_IsEnd → sq_Rewind，按住期间循环
				player._play_animation(player.State.SkillActive)
				_play_phase_effect()
			var held: bool = Input.is_action_pressed(_hold_action) or Input.is_action_pressed("skill_z")
			if _released or not held or _charge_elapsed_ms >= SWORD_CHARGE_MS:
				_enter_phase(Phase.SWORD_ATTACK)
			return true
		Phase.SWORD_ATTACK:
			_advance_body(delta)
			return true
		Phase.HUNDRED:
			if Input.is_action_just_pressed("attack") or (player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z")):
				_bump_hundred()
			_advance_body(delta)
			return true
		_:
			_advance_body(delta)
			return true

func _branch(skill_key: String) -> void:
	var skill: SkillData = player._build_skill_data(skill_key)
	if skill == null:
		return
	if not _check_and_pay(skill, true):
		return
	_enter_branch(skill)

# ============================================================================
# 猛龙：ready→move 交替 + 每段 move 突进
# ============================================================================

func _play_rapid_segment(index: int) -> void:
	stage = index
	player._skill_combo_step = stage
	player._play_animation(player.State.SkillActive)
	_play_phase_effect()
	if index % 2 == 1:
		_start_dash(RAPID_DASH_SPEED, RAPID_DASH_ACCEL, RAPID_DASH_MS)

# ============================================================================
# 段结束
# ============================================================================

func animation_finished() -> bool:
	if not active:
		return false
	match phase:
		Phase.STANCE_START:
			_enter_phase(Phase.STANCE)
		Phase.ONE:
			finish()
		Phase.TWO_JUMP:
			if _air:
				_pending_land = true
			else:
				_enter_phase(Phase.TWO_LAND)
		Phase.TWO_ATK1:
			if queued:
				_enter_phase(Phase.TWO_ATK2)
			elif _air:
				_pending_land = true
			elif _pending_land:
				_enter_phase(Phase.TWO_LAND)
			else:
				finish()
		Phase.TWO_ATK2:
			if _air:
				_pending_land = true
			elif _pending_land:
				_enter_phase(Phase.TWO_LAND)
			else:
				finish()
		Phase.TWO_LAND:
			finish()
		Phase.THREE_READY:
			_enter_phase(Phase.THREE_ATTACK)
		Phase.THREE_ATTACK:
			if _air:
				_pending_finish = true
			else:
				finish()
		Phase.HUNDRED:
			stage += 1
			if stage >= player._skill_anim_total:
				finish()
			else:
				player._skill_combo_step = stage
				player._play_animation(player.State.SkillActive)
				_play_phase_effect()
				_apply_hundred_speed()
				if str(player.animated_sprite.animation).begins_with("hundredswordmoveslash"):
					_pull_sword_array()
					_hit_sword_array()
		Phase.RAPID:
			if stage + 1 >= RAPID_SEQUENCE.size():
				finish()
			else:
				_play_rapid_segment(stage + 1)
		Phase.SWORD_CHARGE:
			pass
		Phase.SWORD_ATTACK:
			finish()
	return true

func release(skill_key: String) -> void:
	if active and skill_key == key:
		_released = true

func finish(change_state: bool = true) -> void:
	if not active:
		return
	if _air:
		_land()
	_dash = false
	_release_sword_array()
	super.finish(change_state)
