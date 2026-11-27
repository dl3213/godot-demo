extends "res://main/player/SkillControllerBase.gd"
## 狂战士（Berserker）转职技能控制器 —— 第一版：暴怒狂斩（swordman_rage）。
##
## 证据（`sqr/character/swordman/rage/rage.nut`，神迹新生明文）：
##  - `.skl [static data] = [4, 30]`：4 段循环、每级加速 +30%
##  - 子状态 0=起手(anim129)，1..4=循环(130..133)，5=收招(134)
##  - `onProcCon`：按技能键或 X → var[0]++（上限 5），
##    `sq_GetUniformVelocity(100, 100 + intData[1]*5, step, 5)` → 实时改速度（100% → 250%）
##  - `onProcCon`：跳跃键 → STATE_STAND（可中途取消）
##
## 未接：循环段落的 shadow/trace 独立特效（源里是 sq_AddDrawOnlyAniFromParent 动态对象，
## 现有 native 轨道已包含同名前缀层，未逐条核对）、命中/伤害（伤害公式未重做）。
##
## 第二版补充：崩山裂地斩（outragebreak，技能 81）。
## 证据 `sqr/character/swordman/outbreak/outbreak.nut`：
##  - `.skl [static data] = [130, 150, 500, 6, 100, 200, 400, 50, 100]`
##    intData(81,1)=150 = 跳跃高度；5/6/7=200/400/50 = 默认/前按住/后按住的水平距离；8=100 Y 偏移
##  - 子状态 0=起手；按键帧→子状态 10 起跳（按左右方向取距离、上下取 Y 偏移）；
##    到第 5 帧（ENUM_OUTRAGEBREAK_STATE_DROP_FRAME）→ 子状态 1 落地斩
##  - 撞墙时停止推进并把总长度减去已走距离（不补距）
## 未接：Y 轴偏移（需要 Playable 的纵向原生位移接口）、HP 消耗（levelData(81,3)，等级表未解密）。
##
## 第三版补充：致命血陨（fatalblood，技能 245）。
## 证据 `sqr/character/swordman/fatalblood/fatalblood.nut`：
##  - 子状态 0=第一击；1=第二击前冲（帧 1..5，距离 47，按住前方向 68）；
##    2=第三击（帧 0..3，距离 54 / 按住前 56）；3=第三击落空版（48 / 按住前 93）
##  - 0/1 命中过（`var.bool(0)`）或前方找到目标（`sq_FindTarget(-140,350,60,350)`）才进 2，否则进 3
##  - 2 的关键帧 1：震屏 + 黑屏闪烁 + `directionforeground.ani`；关键帧 2：换 attackInfo 99 并重置命中列表
## 未接：`sq_FindTarget` 的几何搜索（本版只用"前两击是否命中"判分支）、流血状态、震屏/全屏特效。
##
## 第四版补充：鲜血暴掠（bloodsnatch，技能 233）。
## 证据 `sqr/character/swordman/bloodsnatch/bloodsnatch.nut`：
##  - 子状态 0=起手(135)；1=冲刺(136，220×30%=**66px**)；2=冲刺抓取(137，220×70%=**154px**)；
##    3=原地抓取(138，无位移)；4=旋转(139，帧 3..5=122ms，**50px**)；5=收招(140，帧 0..3=142ms，**50px**)
##  - 起手结束：按住面向方向 → 1，否则 → 3
##  - 2/3 结束：没命中 → 直接 STATE_STAND（技能结束）；命中 → 4 → 5
##  - 命中时给目标挂 `ap_bloodsnatch.nut` + `sq_HoldAndDelayDie`（抓取）
## 未接：目标抓取/悬空/抛掷（源 `ap_bloodsnatch`）、血液命中特效、宝珠爆炸与震屏。
##
## 第五版补充：血魔·弑天（bloodriven，技能 231）—— 按住蓄力 → 跃击。
## 证据 `sqr/character/swordman/bloodriven/bloodriven.nut`：
##  - 子状态 0=起手(123)；1=蓄力(124，循环)，上限 `intData(231,0)=**500ms**`；
##    2=蓄力完成(125)；3=跃击(126，前进 **300px**，`intData(231,2)` 为定值)；
##    4=收招(127)
##  - 起手结束按住技能键 → 1，否则 → 2（蓄力比 0）
##  - 蓄力比只影响伤害（100%→150%）与眩晕半径（120→200），本版未接数值

const PREFIX := "skill/swordman/"
const Grab := preload("res://main/player/SkillGrab.gd")
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"
const RAGE := PREFIX + "swordman_rage.skl"
const OUTRAGEBREAK := PREFIX + "outragebreak.skl"
const FATALBLOOD := PREFIX + "swordman_fatalblood.skl"
const BLOODSNATCH := PREFIX + "swordman_bloodsnatch.skl"
const BLOODRIVEN := PREFIX + "swordman_bloodriven.skl"
const SACRIFICE := PREFIX + "sacrifice.skl"
const FRENZY := PREFIX + "frenzy.skl"
const BLOODYRAVE := PREFIX + "bloodyrave.skl"
const BLOODBOOM := PREFIX + "swordman_bloodboom.skl"

const SUPPORTED: Array[String] = [
	RAGE, OUTRAGEBREAK, FATALBLOOD, BLOODSNATCH, BLOODRIVEN, SACRIFICE, FRENZY, BLOODYRAVE,
	BLOODBOOM,
]

## 源 static data [4, 30]
const RAGE_SEGMENTS := 4
const RAGE_SPEED_STEP := 30.0
const RAGE_SPEED_MAX_STEP := 5

## 源 static data：默认/前/后 水平距离与跳跃高度
const OUTRAGE_DISTANCE := 200.0
const OUTRAGE_DISTANCE_FORWARD := 400.0
const OUTRAGE_DISTANCE_BACK := 50.0
const OUTRAGE_HEIGHT := 150.0
## 起跳段 = outragebreakslash 第 0..4 帧：120+120+60+120+180 = 600ms（源 DROP_FRAME=5）
const OUTRAGE_LEAP_MS := 600.0

## 致命血陨：源 nut 的三段前冲距离（默认 / 按住前方向）与帧窗口时长
const FATAL_HIT2_MS := 274.0
const FATAL_HIT2_DISTANCE := 47.0
const FATAL_HIT2_FORWARD := 68.0
const FATAL_HIT3_MS := 386.0
const FATAL_HIT3_DISTANCE := 54.0
const FATAL_HIT3_FORWARD := 56.0
const FATAL_FAIL_DISTANCE := 48.0
const FATAL_FAIL_FORWARD := 93.0

## 鲜血暴掠：源 nut 的位移（220×30% / 220×70% / 50 / 50）与帧窗
const BS_DASH_DISTANCE := 66.0
const BS_DASH_MS := 88.0
const BS_DASHCATCH_DISTANCE := 154.0
const BS_DASHCATCH_MS := 276.0
const BS_SPIN_DISTANCE := 50.0
const BS_SPIN_MS := 122.0
const BS_SPIN_DELAY_MS := 180.0
const BS_FINISH_DISTANCE := 50.0
const BS_FINISH_MS := 142.0

## 血魔·弑天：源 intData(231,0)=500 蓄力上限、intData(231,2)=300 跃击距离
const BR_CHARGE_MAX_MS := 500.0
const BR_JUMP_DISTANCE := 300.0
const BR_JUMP_MS := 380.0

## 嗜血：源 nut 扣 5% 最大 HP；自施放时物理攻击 ×1.1
## 持续时间是 levelData[2]，等级表未解密 → 10s 为工程参数（已在 AGENTS 标注）
const SACRIFICE_HP_RATE := 0.05
const SACRIFICE_BUFF_MS := 10000.0
const SACRIFICE_ATTACK_MULT := 1.1

## 血之狂暴：源 static data [350, 10000, 110, 100] → 持续时间 10s（第二项）
## 周期扣血幅度是等级表数值（未解密），1% 最大 HP/秒为工程参数
const FRENZY_BUFF_MS := 10000.0
const FRENZY_DRAIN_RATE := 0.01

## 嗜魂封魔斩：源 static data [500, 3000, 180, 55, 8, 250, ...] → 吸附范围取第三项 180px
## 吸附时长 = bloodyraveinhale 的 870ms（按攻速缩放）；目标点 = 身前 40px
const BLOODYRAVE_RANGE := 180.0
const BLOODYRAVE_PULL_MS := 870.0
const BLOODYRAVE_HOLD_X := 40.0

## 浴血之怒：源 static data [10, 100] → 施放门槛/消耗都是 10% 最大 HP
const BLOODBOOM_HP_RATE := 0.10

enum Phase {
	RAGE_START,
	RAGE_LOOP,
	RAGE_END,
	OUTRAGE_READY,
	OUTRAGE_LEAP,
	FATAL_HIT1,
	FATAL_HIT2,
	FATAL_HIT3,
	FATAL_HIT3_FAIL,
	BS_CAST,
	BS_DASH,
	BS_DASH_CATCH,
	BS_CATCH,
	BS_SPIN,
	BS_FINISH,
	BR_CAST,
	BR_CHARGE,
	BR_CHANGE,
	BR_JUMP,
	BR_FINISH,
	BSAC_CAST,
	FRENZY_CAST,
	BVR_INHALE,
	BVR_SLASH,
	BOOM_CAST,
}

var phase: int = Phase.RAGE_START
var _rage_loop: int = 1
var _speed_step: int = 0

var _leap: bool = false
var _leap_elapsed_ms: float = 0.0
var _leap_ms: float = OUTRAGE_LEAP_MS
var _leap_distance: float = 0.0
var _leap_height: float = OUTRAGE_HEIGHT

var _fb_dash: bool = false
var _fb_elapsed_ms: float = 0.0
var _fb_ms: float = 0.0
var _fb_delay_ms: float = 0.0
var _fb_distance: float = 0.0
var _hit_confirmed: bool = false
var _hit_area: Node = null

var _br_charge_ms: float = 0.0
var _br_ratio: float = 0.0
var _br_released: bool = false
var _hold_action: String = "skill_z"

var _grab: Grab
var _grab_token: int = 0

var _pull: Array[Dictionary] = []
var _pull_ms: float = BLOODYRAVE_PULL_MS
var _pull_elapsed_ms: float = 0.0

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	_grab = Grab.new(owner_player)
	owner_player.tree_exiting.connect(_grab.release)
	prewarm_first_segments(EFFECTS_PATH, SUPPORTED)

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key)

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		push_warning("狂战控制器：%s 未施放（当前状态 %d 不是待机/移动）" % [skill.skill_id, player.current_state])
		return true
	# 嗜血：源 checkExecutableSkill 先校验 5% 最大 HP，不足直接报错不消耗
	if skill.skill_id == SACRIFICE and player.stats.hp < player.stats.hp_max * SACRIFICE_HP_RATE:
		push_warning("狂战控制器：嗜血未施放（HP 不足 5%%）")
		return true
	# 嗜魂封魔斩：只能在血之狂暴状态下使用（源 explain）
	if skill.skill_id == BLOODYRAVE:
		var buffs: RefCounted = player.get("_buffs")
		if buffs == null or not bool(buffs.call("has", "frenzy")):
			push_warning("狂战控制器：嗜魂封魔斩未施放（需要血之狂暴）")
			return true
	# 浴血之怒：源先校验 10% 最大 HP，不足拒绝
	if skill.skill_id == BLOODBOOM and player.stats.hp < player.stats.hp_max * BLOODBOOM_HP_RATE:
		push_warning("狂战控制器：浴血之怒未施放（HP 不足 10%%）")
		return true
	if not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	if skill.skill_id == SACRIFICE:
		var old_hp: float = player.stats.hp
		player.stats.hp = maxf(1.0, player.stats.hp - player.stats.hp_max * SACRIFICE_HP_RATE)
		player.hp_changed.emit(old_hp, player.stats.hp, player.stats.hp_max)
	if skill.skill_id == BLOODBOOM:
		var old_hp2: float = player.stats.hp
		player.stats.hp = maxf(1.0, player.stats.hp - player.stats.hp_max * BLOODBOOM_HP_RATE)
		player.hp_changed.emit(old_hp2, player.stats.hp, player.stats.hp_max)
	player.velocity = Vector2.ZERO
	_speed_step = 0
	_rage_loop = 1
	_leap = false
	_leap_elapsed_ms = 0.0
	_fb_dash = false
	_fb_elapsed_ms = 0.0
	_fb_delay_ms = 0.0
	_hit_confirmed = false
	_grab_token += 1
	_grab.reset()
	_br_charge_ms = 0.0
	_br_ratio = 0.0
	_br_released = false
	_hold_action = _find_hold_action(skill.skill_id)
	if skill.skill_id == FATALBLOOD or skill.skill_id == BLOODSNATCH:
		_connect_hit_signal()
	else:
		_disconnect_hit_signal()
	_enter_skill_active(skill)
	_enter_phase(_initial_phase(skill.skill_id), true)
	player.skill_used.emit(key)
	return true

func _initial_phase(skill_key: String) -> int:
	match skill_key:
		OUTRAGEBREAK: return Phase.OUTRAGE_READY
		FATALBLOOD: return Phase.FATAL_HIT1
		BLOODSNATCH: return Phase.BS_CAST
		BLOODRIVEN: return Phase.BR_CAST
		SACRIFICE: return Phase.BSAC_CAST
		FRENZY: return Phase.FRENZY_CAST
		BLOODYRAVE: return Phase.BVR_INHALE
		BLOODBOOM: return Phase.BOOM_CAST
	return Phase.RAGE_START

## 源 nut 用 `var.bool(0)` 记录前两击是否命中；这里挂攻击 HitArea 的 hit_landed 信号。
func _connect_hit_signal() -> void:
	_hit_area = null
	if not is_instance_valid(player.box_painter):
		return
	_hit_area = player.box_painter.get_node_or_null("AttackBoxes/HitArea")
	if _hit_area != null and _hit_area.has_signal("hit_landed") and not _hit_area.hit_landed.is_connected(_on_hit_landed):
		_hit_area.hit_landed.connect(_on_hit_landed)

func _disconnect_hit_signal() -> void:
	if is_instance_valid(_hit_area) and _hit_area.has_signal("hit_landed") and _hit_area.hit_landed.is_connected(_on_hit_landed):
		_hit_area.hit_landed.disconnect(_on_hit_landed)
	_hit_area = null

func _on_hit_landed(target: Node, _damage: float) -> void:
	_hit_confirmed = true
	# 鲜血暴掠：冲刺/抓取段打中可抓目标 → 抓住（源 nut 的 sq_HoldAndDelayDie）
	if active and key == BLOODSNATCH and not _grab.is_holding():
		if phase == Phase.BS_DASH or phase == Phase.BS_DASH_CATCH or phase == Phase.BS_CATCH:
			_grab.request(target, _grab_token)

func phase_name() -> String:
	match phase:
		Phase.RAGE_START: return "RAGE_START"
		Phase.RAGE_LOOP: return "RAGE_LOOP"
		Phase.RAGE_END: return "RAGE_END"
		Phase.OUTRAGE_READY: return "OUTRAGE_READY"
		Phase.OUTRAGE_LEAP: return "OUTRAGE_LEAP"
		Phase.FATAL_HIT1: return "FATAL_HIT1"
		Phase.FATAL_HIT2: return "FATAL_HIT2"
		Phase.FATAL_HIT3: return "FATAL_HIT3"
		Phase.FATAL_HIT3_FAIL: return "FATAL_HIT3_FAIL"
		Phase.BS_CAST: return "BS_CAST"
		Phase.BS_DASH: return "BS_DASH"
		Phase.BS_DASH_CATCH: return "BS_DASH_CATCH"
		Phase.BS_CATCH: return "BS_CATCH"
		Phase.BS_SPIN: return "BS_SPIN"
		Phase.BS_FINISH: return "BS_FINISH"
		Phase.BR_CAST: return "BR_CAST"
		Phase.BR_CHARGE: return "BR_CHARGE"
		Phase.BR_CHANGE: return "BR_CHANGE"
		Phase.BR_JUMP: return "BR_JUMP"
		Phase.BR_FINISH: return "BR_FINISH"
		Phase.BSAC_CAST: return "BSAC_CAST"
		Phase.FRENZY_CAST: return "FRENZY_CAST"
		Phase.BVR_INHALE: return "BVR_INHALE"
		Phase.BVR_SLASH: return "BVR_SLASH"
		Phase.BOOM_CAST: return "BOOM_CAST"
	return "NONE"

func process(delta: float) -> bool:
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	elapsed_ms += delta * 1000.0
	match phase:
		Phase.RAGE_START, Phase.RAGE_LOOP:
			# 源 nut：跳跃键直接回 STATE_STAND
			if Input.is_action_just_pressed("jump"):
				finish()
				return true
			# 源 nut：技能键或 X 加速一级（上限 5）
			if Input.is_action_just_pressed("attack") or (player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z")):
				_bump_speed()
			_advance_body(delta)
			return true
		Phase.OUTRAGE_LEAP:
			_advance_leap(delta)
			_advance_body(delta)
			return true
		Phase.FATAL_HIT2, Phase.FATAL_HIT3, Phase.FATAL_HIT3_FAIL:
			_advance_fb_dash(delta)
			_advance_body(delta)
			return true
		Phase.BS_DASH, Phase.BS_DASH_CATCH, Phase.BS_SPIN, Phase.BS_FINISH:
			_advance_fb_dash(delta)
			_advance_body(delta)
			if (phase == Phase.BS_SPIN or phase == Phase.BS_FINISH) and _grab.is_holding():
				if _grab.target_dead():
					_grab.release()
				else:
					_grab.follow(player.global_position + Vector2(player._facing_sign() * 45.0, -20.0))
			return true
		Phase.BR_CHARGE:
			_br_charge_ms += delta * 1000.0
			_advance_body(delta)
			if not player.animated_sprite.is_playing():
				# 源 nut：蓄力动画播完重播
				player._play_animation(player.State.SkillActive)
				_play_effect()
			var held: bool = Input.is_action_pressed(_hold_action) or Input.is_action_pressed("skill_z")
			if _br_released or not held or _br_charge_ms >= BR_CHARGE_MAX_MS:
				_br_ratio = clampf(_br_charge_ms / BR_CHARGE_MAX_MS, 0.0, 1.0)
				_enter_phase(Phase.BR_CHANGE)
			return true
		Phase.BR_JUMP:
			_advance_fb_dash(delta)
			_advance_body(delta)
			return true
		Phase.BVR_INHALE:
			_advance_pull(delta)
			_advance_body(delta)
			return true
		_:
			_advance_body(delta)
			return true

## 源：sq_GetUniformVelocity(100, 100 + step*5, level, 5) → 100%..250%
func _bump_speed() -> void:
	if _speed_step >= RAGE_SPEED_MAX_STEP:
		return
	_speed_step += 1
	_apply_speed()

func _apply_speed() -> void:
	var anim := str(player.animated_sprite.animation)
	var base: float = player._animation_speed_scale(player.State.SkillActive, anim)
	var mult: float = (100.0 + RAGE_SPEED_STEP * float(_speed_step)) / 100.0
	player._set_anim_speed(base * mult)

func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	_set_phase_queue(target)
	if not first:
		player._play_animation(player.State.SkillActive)
	_play_effect()
	_apply_speed()
	_on_phase_started(target)

func _on_phase_started(target: int) -> void:
	match target:
		Phase.OUTRAGE_LEAP:
			_start_leap()
		Phase.FATAL_HIT2:
			_start_fb_dash(_fatal_distance(FATAL_HIT2_DISTANCE, FATAL_HIT2_FORWARD), FATAL_HIT2_MS)
		Phase.FATAL_HIT3:
			_start_fb_dash(_fatal_distance(FATAL_HIT3_DISTANCE, FATAL_HIT3_FORWARD), FATAL_HIT3_MS)
		Phase.FATAL_HIT3_FAIL:
			_start_fb_dash(_fatal_distance(FATAL_FAIL_DISTANCE, FATAL_FAIL_FORWARD), FATAL_HIT3_MS)
		Phase.BS_DASH:
			_start_fb_dash(BS_DASH_DISTANCE, BS_DASH_MS)
		Phase.BS_DASH_CATCH:
			_start_fb_dash(BS_DASHCATCH_DISTANCE, BS_DASHCATCH_MS)
		Phase.BS_SPIN:
			_start_fb_dash(BS_SPIN_DISTANCE, BS_SPIN_MS, BS_SPIN_DELAY_MS)
			if _grab.target != null:
				_grab.hold_at(player.global_position + Vector2(player._facing_sign() * 45.0, -20.0))
		Phase.BS_FINISH:
			_start_fb_dash(BS_FINISH_DISTANCE, BS_FINISH_MS)
		Phase.BR_JUMP:
			_start_fb_dash(BR_JUMP_DISTANCE, BR_JUMP_MS)
		Phase.BVR_INHALE:
			_start_pull()
		Phase.BOOM_CAST:
			_spawn_bloodboom_floor()

## 源 explain：把前方敌人吸附到近身处。范围取 static[2]=180；目标点 = 身前 40px。
func _start_pull() -> void:
	_pull.clear()
	_pull_elapsed_ms = 0.0
	var anim := "bloodyraveinhale"
	var speed_rate: float = player._animation_speed_scale(player.State.SkillActive, anim)
	_pull_ms = BLOODYRAVE_PULL_MS / maxf(0.001, speed_rate)
	var facing: float = player._facing_sign()
	var origin: Vector2 = player.global_position
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		if not node is Node2D or not is_instance_valid(node):
			continue
		var target := node as Node2D
		var dx: float = target.global_position.x - origin.x
		if dx * facing <= 0.0 or absf(dx) > BLOODYRAVE_RANGE:
			continue
		var entry := {"node": target, "from": target.global_position, "physics": false, "ai": false, "actor": null}
		if target is BaseEnemy:
			var actor := target as BaseEnemy
			entry.actor = actor
			entry.physics = actor.is_physics_processing()
			entry.ai = actor.ai_state_machine.is_processing() if actor.ai_state_machine != null else false
			actor.set_physics_process(false)
			if actor.ai_state_machine != null:
				actor.ai_state_machine.set_process(false)
		_pull.append(entry)

## 浴血之怒：把地面血迹/裂纹类轨道摘成世界对象（导入期 world 标注），
## 放在施法瞬间的位置，不跟随玩家。判定/伤害仍由被动对象 24370 负责（未接）。
func _spawn_bloodboom_floor() -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(BLOODBOOM, {})
	var tracks: Array = node.get("animations", {}).get("bloodboom", [])
	var detached: Array = []
	var paths: Array[String] = []
	for track: Dictionary in tracks:
		if bool(track.get("world", false)):
			detached.append(track)
			paths.append(str(track.get("ani", "")))
	if detached.is_empty():
		push_warning("浴血之怒：没有 world 标注轨道，未生成地面对象")
		return
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("remove_animation_tracks", paths)
	spawn_skill_object(detached, player.global_position, player._facing_sign())

func _advance_pull(delta: float) -> void:
	if _pull.is_empty():
		return
	_pull_elapsed_ms = minf(_pull_elapsed_ms + delta * 1000.0, _pull_ms)
	var t: float = clampf(_pull_elapsed_ms / _pull_ms, 0.0, 1.0)
	var point: Vector2 = player.global_position + Vector2(player._facing_sign() * BLOODYRAVE_HOLD_X, 0.0)
	for entry: Dictionary in _pull:
		var node: Node2D = entry.node
		if is_instance_valid(node):
			node.global_position = (entry.from as Vector2).lerp(point, t)

func _release_pull() -> void:
	for entry: Dictionary in _pull:
		var node: Node2D = entry.node
		var actor = entry.get("actor")
		if is_instance_valid(node) and actor != null:
			actor.set_physics_process(entry.physics)
			if is_instance_valid(actor.ai_state_machine):
				actor.ai_state_machine.set_process(entry.ai)
	_pull.clear()

## 源：按住与面向同向的左右键时取"前冲"距离。
func _fatal_distance(default_value: float, forward_value: float) -> float:
	var direction: float = Input.get_axis("left", "right")
	return forward_value if direction * player._facing_sign() > 0.5 else default_value

func _start_fb_dash(distance: float, base_ms: float, delay_ms: float = 0.0) -> void:
	_fb_dash = true
	_fb_elapsed_ms = 0.0
	_fb_distance = distance
	var anim := str(player.animated_sprite.animation)
	var speed_rate: float = player._animation_speed_scale(player.State.SkillActive, anim)
	_fb_delay_ms = delay_ms / maxf(0.001, speed_rate)
	_fb_ms = base_ms / maxf(0.001, speed_rate)

func _advance_fb_dash(delta: float) -> void:
	if not _fb_dash:
		return
	var prev: float = _fb_elapsed_ms - _fb_delay_ms
	_fb_elapsed_ms += delta * 1000.0
	var cur: float = _fb_elapsed_ms - _fb_delay_ms
	var t0: float = clampf(prev / _fb_ms, 0.0, 1.0)
	var t1: float = clampf(cur / _fb_ms, 0.0, 1.0)
	var dx: float = _fb_distance * (t1 - t0)
	if dx > 0.0:
		player.playable.move_native_horizontal(player._facing_sign(), dx)
	if cur >= _fb_ms:
		_fb_dash = false

## 源 nut 子状态 10：按左右方向取 200/400/50 的距离，抛物线到第 5 帧落地。
func _start_leap() -> void:
	var direction: float = Input.get_axis("left", "right")
	var facing: float = player._facing_sign()
	_leap_distance = OUTRAGE_DISTANCE
	if direction * facing > 0.5:
		_leap_distance = OUTRAGE_DISTANCE_FORWARD
	elif direction * facing < -0.5:
		_leap_distance = OUTRAGE_DISTANCE_BACK
	_leap_height = OUTRAGE_HEIGHT
	_leap = true
	_leap_elapsed_ms = 0.0
	var speed_rate: float = player._animation_speed_scale(player.State.SkillActive, "outragebreakslash")
	_leap_ms = OUTRAGE_LEAP_MS / maxf(0.001, speed_rate)
	player.is_jumping = true
	player.jump_z = 0.0

## 水平按时间线性推进（撞墙由 Playable 夹取，不再补距）；竖直用 4H·t(1-t) 抛物线。
func _advance_leap(delta: float) -> void:
	if not _leap:
		return
	var t0: float = clampf(_leap_elapsed_ms / _leap_ms, 0.0, 1.0)
	_leap_elapsed_ms = minf(_leap_elapsed_ms + delta * 1000.0, _leap_ms)
	var t1: float = clampf(_leap_elapsed_ms / _leap_ms, 0.0, 1.0)
	var dx: float = _leap_distance * (t1 - t0)
	if dx > 0.0:
		player.playable.move_native_horizontal(player._facing_sign(), dx)
	var z: float = 4.0 * _leap_height * t1 * (1.0 - t1)
	player.jump_z = z
	player.animated_sprite.position.y = -z
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = -z
	if t1 >= 1.0:
		_end_leap()

func _end_leap() -> void:
	_leap = false
	player.jump_z = 0.0
	player.is_jumping = false
	player.animated_sprite.position.y = 0.0
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = 0.0

func _set_phase_queue(target: int) -> void:
	var names: Array = []
	match target:
		Phase.RAGE_START: names = ["ragestartbody_body"]
		Phase.RAGE_LOOP: names = ["rageloop0%dbody_body" % _rage_loop]
		Phase.RAGE_END: names = ["rageendbody_body"]
		Phase.OUTRAGE_READY: names = ["outragebreakready"]
		Phase.OUTRAGE_LEAP: names = ["outragebreakslash"]
		Phase.FATAL_HIT1: names = ["fatalblood1hit_body"]
		Phase.FATAL_HIT2: names = ["fatalblood2hit_body"]
		Phase.FATAL_HIT3: names = ["fatalblood3hit_body"]
		Phase.FATAL_HIT3_FAIL: names = ["fatalblood3hitfail_body"]
		Phase.BS_CAST: names = ["bloodsnatchcast_body"]
		Phase.BS_DASH: names = ["bloodsnatchdash_body"]
		Phase.BS_DASH_CATCH: names = ["bloodsnatchcatch_body"]
		Phase.BS_CATCH: names = ["bloodsnatchdashcatch_body"]
		Phase.BS_SPIN: names = ["bloodsnatchspin_body"]
		Phase.BS_FINISH: names = ["bloodsnatchfinish_body"]
		Phase.BR_CAST: names = ["bloodrivencast"]
		Phase.BR_CHARGE: names = ["bloodrivencharge"]
		Phase.BR_CHANGE: names = ["bloodrivenchange"]
		Phase.BR_JUMP: names = ["bloodrivenjump"]
		Phase.BR_FINISH: names = ["bloodrivenfinish"]
		Phase.BSAC_CAST: names = ["staysacrifice"]
		Phase.FRENZY_CAST: names = ["frenzy1"]
		Phase.BVR_INHALE: names = ["bloodyraveinhale"]
		Phase.BVR_SLASH: names = ["bloodyraveslash"]
		Phase.BOOM_CAST: names = ["bloodboom"]
	player._skill_anim_queue.assign(names)
	player._skill_anim_total = names.size()
	player._skill_combo_step = 0

func _play_effect() -> void:
	var fx: Dictionary = player._get_skill_effect_cfg(key)
	if fx.is_empty():
		return
	player._play_skill_effect(fx, 0, "", player._get_skill_effect_variant(player.current_skill_data))

func animation_finished() -> bool:
	if not active:
		return false
	match phase:
		Phase.RAGE_START:
			_rage_loop = 1
			_enter_phase(Phase.RAGE_LOOP)
		Phase.RAGE_LOOP:
			if _rage_loop < RAGE_SEGMENTS:
				_rage_loop += 1
				_enter_phase(Phase.RAGE_LOOP)
			else:
				_enter_phase(Phase.RAGE_END)
		Phase.RAGE_END:
			finish()
		Phase.OUTRAGE_READY:
			_enter_phase(Phase.OUTRAGE_LEAP)
		Phase.OUTRAGE_LEAP:
			finish()
		Phase.FATAL_HIT1:
			_enter_phase(Phase.FATAL_HIT2)
		Phase.FATAL_HIT2:
			_enter_phase(Phase.FATAL_HIT3 if _hit_confirmed else Phase.FATAL_HIT3_FAIL)
		Phase.FATAL_HIT3, Phase.FATAL_HIT3_FAIL:
			finish()
		Phase.BS_CAST:
			var direction: float = Input.get_axis("left", "right")
			_enter_phase(Phase.BS_DASH if direction * player._facing_sign() > 0.5 else Phase.BS_CATCH)
		Phase.BS_DASH:
			_enter_phase(Phase.BS_DASH_CATCH)
		Phase.BS_DASH_CATCH, Phase.BS_CATCH:
			if _hit_confirmed:
				_enter_phase(Phase.BS_SPIN)
			else:
				finish()
		Phase.BS_SPIN:
			_enter_phase(Phase.BS_FINISH)
		Phase.BS_FINISH:
			finish()
		Phase.BR_CAST:
			var held: bool = Input.is_action_pressed(_hold_action) or Input.is_action_pressed("skill_z")
			if held:
				_br_charge_ms = 0.0
				_enter_phase(Phase.BR_CHARGE)
			else:
				_br_ratio = 0.0
				_enter_phase(Phase.BR_CHANGE)
		Phase.BR_CHANGE:
			_enter_phase(Phase.BR_JUMP)
		Phase.BR_JUMP:
			_enter_phase(Phase.BR_FINISH)
		Phase.BR_FINISH:
			finish()
		Phase.BSAC_CAST:
			var buffs: RefCounted = player.get("_buffs")
			if buffs != null:
				buffs.call("apply", "sacrifice", SACRIFICE_BUFF_MS, SACRIFICE_ATTACK_MULT, 0.0, SACRIFICE)
			finish()
		Phase.FRENZY_CAST:
			var buffs2: RefCounted = player.get("_buffs")
			if buffs2 != null:
				var drain: float = player.stats.hp_max * FRENZY_DRAIN_RATE
				buffs2.call("apply", "frenzy", FRENZY_BUFF_MS, 1.0, drain, FRENZY)
			finish()
		Phase.BVR_INHALE:
			_release_pull()
			_enter_phase(Phase.BVR_SLASH)
		Phase.BVR_SLASH:
			finish()
		Phase.BOOM_CAST:
			finish()
	return true

func finish(change_state: bool = true) -> void:
	if not active:
		return
	if _leap:
		_end_leap()
	_fb_dash = false
	_release_pull()
	_grab.release()
	_disconnect_hit_signal()
	super.finish(change_state)

func release(skill_key: String) -> void:
	if active and skill_key == key:
		_br_released = true
