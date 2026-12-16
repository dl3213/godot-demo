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
## 起手和四段循环由 24370/case232 判定，终结由身体帧判定；伤害仍沿用项目口径。
##
## 第二版补充：崩山裂地斩（outragebreak，技能 81）。
## 证据 `sqr/character/swordman/outbreak/outbreak.nut`：
##  - `.skl [static data] = [130, 150, 500, 6, 100, 200, 400, 50, 100]`
##    intData(81,1)=150 = 跳跃高度；5/6/7=200/400/50 = 默认/前按住/后按住的水平距离；8=100 Y 偏移
##  - 子状态 0=起手；按键帧→子状态 10 起跳（按左右方向取距离、上下取 Y 偏移）；
##    到第 5 帧（ENUM_OUTRAGEBREAK_STATE_DROP_FRAME）→ 子状态 1 落地斩
##  - 撞墙时停止推进并把总长度减去已走距离（不补距）
## 起手扣地下城首级 levelData(81,3)，起跳锁定 X/Y，跳高与地面纵深分开处理。
##
## 第三版补充：致命血陨（fatalblood，技能 245）。
## 证据 `sqr/character/swordman/fatalblood/fatalblood.nut`：
##  - 子状态 0=第一击；1=第二击前冲（帧 1..5，距离 47，按住前方向 68）；
##    2=第三击（帧 0..3，距离 54 / 按住前 56）；3=第三击落空版（48 / 按住前 93）
##  - 0/1 命中过（`var.bool(0)`）或前方找到目标（`sq_FindTarget(-140,350,60,350)`）才进 2，否则进 3
##  - 2 的关键帧 1：震屏 + 黑屏闪烁 + `directionforeground.ani`；关键帧 2：换 attackInfo 99 并重置命中列表
##
## 第四版补充：鲜血暴掠（bloodsnatch，技能 233）。
## 证据 `sqr/character/swordman/bloodsnatch/bloodsnatch.nut`：
##  - 子状态 0=起手(135)；1=冲刺(136，220×30%=**66px**)；2=冲刺抓取(137，220×70%=**154px**)；
##    3=原地抓取(138，无位移)；4=旋转(139，帧 3..5=122ms，**50px**)；5=收招(140，帧 0..3=142ms，**50px**)
##  - 起手结束：按住面向方向 → 1，否则 → 3
##  - 2/3 结束：没命中 → 直接 STATE_STAND（技能结束）；命中 → 4 → 5
##  - 命中时给目标挂 `ap_bloodsnatch.nut` + `sq_HoldAndDelayDie`（抓取）
##
## 第五版补充：血魔·弑天（bloodriven，技能 231）—— 按住蓄力 → 跃击。
## 证据 `sqr/character/swordman/bloodriven/bloodriven.nut`：
##  - 子状态 0=起手(123)；1=蓄力(124，循环)，上限 `intData(231,0)=**500ms**`；
##    2=蓄力完成(125)；3=跃击(126，前进 **300px**，`intData(231,2)` 为定值)；
##    4=收招(127)
##  - 起手结束按住技能键 → 1，否则 → 2（蓄力比 0）
##  - 蓄力比影响终爆范围（100%→150%）和眩晕半径（120→200），伤害沿用项目值。

const PREFIX := "skill/swordman/"
const Grab := preload("res://main/player/SkillGrab.gd")
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"
const RAGE := PREFIX + "swordman_rage.skl"
const OUTRAGEBREAK := PREFIX + "outragebreak.skl"
const FATALBLOOD := PREFIX + "swordman_fatalblood.skl"
const BLOODSNATCH := PREFIX + "swordman_bloodsnatch.skl"
const BLOODRIVEN := PREFIX + "swordman_bloodriven.skl"
const SACRIFICE := PREFIX + "sacrifice.skl"
const SHARE := PREFIX + "swordman_sacrifice.skl"
const RECKLESS := PREFIX + "reckless.skl"
const Survival := preload("res://main/player/GhostKnight_male/BerserkerSurvival.gd")
const DIEHARD := Survival.DIEHARD
const DEFANE := Survival.DEFANE
const FRENZY := PREFIX + "frenzy.skl"
const BLOODYRAVE := PREFIX + "bloodyrave.skl"
const BLOODBOOM := PREFIX + "swordman_bloodboom.skl"
const BLOODSWORD := PREFIX + "bloodsword.skl"
const BLAST := PREFIX + "bloodblast.skl"
const BLAST_EX := PREFIX + "bloodblastex.skl"
const HAND := PREFIX + "grabblastblood.skl"
const HAND_EX := PREFIX + "grabblastbloodex.skl"
const MARBLE := PREFIX + "swordman_bloodmarble.skl"
const HELL := PREFIX + "hellbenter.skl"
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const Marble := preload("res://main/player/GhostKnight_male/BloodMarble.gd")
# 神迹新生道场对照：血之狂暴消失时 Q/E/Shift 同时变灰，技能 103/81/79。
const FRENZY_REQUIRED: Array[String] = [BLOODSWORD, OUTRAGEBREAK, BLOODYRAVE]
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")

const SUPPORTED: Array[String] = [
	DIEHARD, DEFANE,
	RAGE, OUTRAGEBREAK, FATALBLOOD, BLOODSNATCH, BLOODRIVEN, SACRIFICE, SHARE, RECKLESS, FRENZY, BLOODYRAVE,
	BLOODBOOM, BLOODSWORD, BLAST, BLAST_EX, HAND, HAND_EX, MARBLE, HELL,
]

## 源 static data [4, 30]
const RAGE_SEGMENTS := 4
const RAGE_SPEED_STEP := 30.0
const RAGE_SPEED_MAX_STEP := 5

## 源 static data：默认/前/后 水平距离与跳跃高度
## 起跳段 = outragebreakslash 第 0..4 帧：120+120+60+120+180 = 600ms（源 DROP_FRAME=5）
const OUTRAGE_LEAP_MS := 600.0

## 致命血陨：源 nut 的三段前冲距离（默认 / 按住前方向）与帧窗口时长
const FATAL_HIT2_DISTANCE := 47.0
const FATAL_HIT2_FORWARD := 68.0
const FATAL_HIT3_DISTANCE := 54.0
const FATAL_HIT3_FORWARD := 56.0
const FATAL_FAIL_DISTANCE := 48.0
const FATAL_FAIL_FORWARD := 93.0

## 鲜血暴掠：源 nut 的位移（220×30% / 220×70% / 50 / 50）与帧窗
const BS_DASH_DISTANCE := 66.0
const BS_DASHCATCH_DISTANCE := 154.0
const BS_SPIN_DISTANCE := 50.0
const BS_FINISH_DISTANCE := 50.0


## 神迹道场长按嗜血的实测工程折算，按秒结算，不随项目渲染帧数变化。
const SACRIFICE_HOLD_RATE := 0.15
const SHARE_SHADER := preload("res://main/player/GhostKnight_male/BloodShare.gdshader")
const BLEED_COLUMNS := {BLAST: 4, BLAST_EX: 4, OUTRAGEBREAK: 5, BLOODSWORD: 6}

## 血之狂暴：当前源 ap_swordman_comminterrupt.nut 对技能 76 切换 STATE_FFRENZY，
## 不能把 static 里的 10000 当持续时间；CD 取技能 JSON 的原始 cool time=10s。
## 起手和 HP 维护均由技能 JSON 的 native_frenzy 提供，来源为当前 PVF 首级数值和用户录屏姿态对照。

## 嗜魂封魔斩：源 static data [500, 3000, 180, 55, 8, 250, ...] → 吸附范围取第三项 180px
## 吸附时长 = bloodyraveinhale 的 870ms（按攻速缩放）；目标点 = 身前 40px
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
	BSAC_RELEASE,
	FRENZY_CAST,
	BVR_INHALE,
	BVR_SLASH,
	BOOM_CAST,
	SWORD_MAKE,
	SWORD_CHARGE,
	BLAST_START,
	BLAST_RISE,
	HAND_GRAB,
	MARBLE_READY,
	HELL_SUMMON,
	HELL_FINISH,
}

var phase: int = Phase.RAGE_START
var _rage_loop: int = 1
var _speed_step: int = 0

var _leap: bool = false
var _leap_elapsed_ms: float = 0.0
var _leap_ms: float = OUTRAGE_LEAP_MS
var _leap_data: Dictionary
var _leap_step := Vector2.ZERO

var _br_jump_ms := 0.0
var _br_jump_elapsed := 0.0
var _motion_distance := 0.0
var _motion_first := 0
var _motion_last := 0
var _motion_progress := 0.0
var _blood_tint: Polygon2D
var _blood_border: Node2D
var _blood_flash_ms := 0.0
var _blood_white := false
var _fatal_flag := 0
var _hit_confirmed: bool = false
var _hit_area: Node = null

var _br_charge_ms: float = 0.0
var _br_ratio: float = 0.0
var _br_released: bool = false
var _br_data: Dictionary = {}
var _br_pulses: int = 0
var _br_stun_sent: bool = false
var _br_shade: Polygon2D
var _br_shade_ms := 0.0
var _br_hold_ms := 0.0
var _hold_action: String = "skill_z"
var _sacrifice_action := ""
var _sacrifice_aura: Renderer
var _reckless_cutin: Node2D
var _share_material: ShaderMaterial
var _share_elapsed_ms := 0.0
var _buff_cast_ms := 0.0
var _buff_rows: Dictionary = {}
var _strength: Dictionary = {}
var _hit_stacks := 0
var survival: Survival

var _grab: Grab
var _snatch_grabs: Array[Grab] = []
var _grab_token: int = 0
var _hand_ms: float = 0.0
var _hand_data: Dictionary = {}
var _marble: Marble
var _hell_aura: Renderer
var _hell_data: Dictionary = {}
var _hell_recover_ms: float = 0.0

var _pull: Array[Dictionary] = []
var _pull_ms: float = BLOODYRAVE_PULL_MS
var _pull_elapsed_ms: float = 0.0
var _inhale_audio: int = -1
var _inhale_hold_ms: float = 0.0
var _inhale_data: Dictionary = {}
var _boom_spawned: bool = false
var _burst_parts: Array[AttackObject] = []
var _burst_ms: float = 0.0
var _burst_data: Dictionary = {}

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	var skills: Dictionary = player._native_skill_timeline(EFFECTS_PATH).skills
	_leap_data = skills[OUTRAGEBREAK].leap
	survival = Survival.new(player, skills)
	owner_player.get("_buffs").limit_drain = survival.limit_hp
	_grab = Grab.new(owner_player)
	owner_player.tree_exiting.connect(_grab.release)
	owner_player.tree_exiting.connect(_release_snatch)
	owner_player.tree_exiting.connect(_release_pull)
	owner_player.get("_buffs").removed.connect(_on_buff_removed)
	prepare_buff_effects()

var _checked_layers := false

## 只清理当前角色运行时的纯缺图层。原始 ANI、对象寿命、根帧与攻击判定均保留。
## 将来当前素材源补齐同路径 IMG 后，重新加载角色即可自动恢复。
func _prepare_object_layers() -> void:
	if _checked_layers:
		return
	_checked_layers = true
	var skills: Dictionary = player._native_skill_timeline(EFFECTS_PATH).skills
	var absent: Dictionary = {}
	for id: String in [BLOODSWORD, HELL]:
		for part: Dictionary in skills[id].attack_objects.values():
			for img: String in part.get("missing_images", []):
				if not absent.has(img) and not DnfRuntimeAssets.has_img(img, player._char_name):
					absent[img] = true
			var tracks: Array = part.tracks
			for i in range(tracks.size() - 1, -1, -1):
				if _only_missing_images(tracks[i], absent):
					tracks.remove_at(i)
	if not absent.is_empty():
		push_warning("狂战士当前素材源缺少以下 IMG，已跳过纯视觉缺层：%s" % str(absent.keys()))

static func _only_missing_images(track: Dictionary, absent: Dictionary) -> bool:
	var missing := false
	for frame: Dictionary in track.get("frames", []):
		if not frame.get("sounds", []).is_empty() or frame.has("camera_event"):
			return false
		var img := str(frame.get("img", ""))
		if not img.is_empty():
			if not absent.has(img):
				return false
			missing = true
	return missing

func prepare_buff_effects() -> void:
	if player.growtype_index != 3 or not is_instance_valid(player._native_effect_player):
		return
	_prepare_object_layers()
	for id: String in [SACRIFICE, SHARE, RECKLESS, DIEHARD, DEFANE]:
		player._buff_cast_indicator.prepare_icon(id)

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key)

func _frenzy_cfg() -> Dictionary:
	return player._get_skills_json().get(FRENZY, {}).get("native_frenzy", {})

func _buff_data(id: String) -> Dictionary:
	return player._native_skill_timeline(EFFECTS_PATH).skills[id].buff

func _hp_cost(id: String) -> float:
	return player.stats.hp_max * float(_buff_data(id).static_data[0]) / 100.0

func has_required_buff(skill_key: String) -> bool:
	if skill_key == DIEHARD:
		return survival.can_heal()
	if skill_key == SHARE:
		return player.stats.hp >= _hp_cost(SHARE)
	if skill_key not in FRENZY_REQUIRED:
		return true
	var buffs: RefCounted = player.get("_buffs")
	return buffs != null and bool(buffs.call("has", "frenzy"))

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if skill.skill_id == MARBLE and is_instance_valid(_marble) and not _marble.is_queued_for_deletion():
		# 项目零冷却，飞行时再次按键只加速当前血球。
		_marble.accelerate()
		return true
	if active:
		return true
	if skill.skill_id == FRENZY:
		var frenzy_source: Dictionary = _frenzy_cfg()
		if str(frenzy_source.get("cast_animation", "")).is_empty() or float(frenzy_source.get("hp_maintain_interval_ms", 0.0)) <= 0.0:
			push_warning("血之狂暴：缺少已取证的 native_frenzy，未施放")
			return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		push_warning("狂战控制器：%s 未施放（当前状态 %d 不是待机/移动）" % [skill.skill_id, player.current_state])
		return true
	if not has_required_buff(skill.skill_id):
		if skill.skill_id == SHARE:
			player._emit_skill_audio_id("SM_NOMANA")
		return true
	# 浴血之怒：源先校验 10% 最大 HP，不足拒绝
	if skill.skill_id == BLOODBOOM and player.stats.hp < player.stats.hp_max * BLOODBOOM_HP_RATE:
		push_warning("狂战控制器：浴血之怒未施放（HP 不足 10%%）")
		return true
	if not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	if skill.skill_id == DEFANE:
		# 源 checkExecutableSkill 只追加状态，原地瞬发，无施放条和专属身体动画。
		survival.activate_guard()
		if cancel_attack:
			player._change_state(player.State.Move if player._has_move_input() else player.State.Stay)
		player.skill_used.emit(DEFANE)
		return true
	if skill.skill_id == FRENZY:
		var frenzy_buffs: RefCounted = player.get("_buffs")
		if frenzy_buffs != null and bool(frenzy_buffs.call("has", "frenzy")):
			# 原 sq_IsUseSkill 成功后才切开关：关闭同样经过资源/CD门禁，不绕过冷却。
			frenzy_buffs.call("remove", "frenzy")
			if cancel_attack:
				player._change_state(player.State.Move if player._has_move_input() else player.State.Stay)
			player.skill_used.emit(FRENZY)
			return true
		var old_frenzy_hp: float = player.stats.hp
		# 原首级开启消耗来自 level_info[0]；最低保留 1HP 是项目规则，未臆造源客户端的低HP拒绝条件。
		player.stats.hp = survival.limit_hp(maxf(1.0, player.stats.hp - float(_frenzy_cfg().get("hp_on_cast", 0.0))))
		player.hp_changed.emit(old_frenzy_hp, player.stats.hp, player.stats.hp_max)
	if skill.skill_id in [SHARE, SACRIFICE, OUTRAGEBREAK]:
		var cost := float(_leap_data.hp) if skill.skill_id == OUTRAGEBREAK else _hp_cost(skill.skill_id)
		var old_hp: float = player.stats.hp
		var remaining := floorf(old_hp - cost) if skill.skill_id == SHARE else old_hp - floorf(cost)
		player.stats.hp = survival.limit_hp(maxf(1.0, remaining))
		player.hp_changed.emit(old_hp, player.stats.hp, player.stats.hp_max)
	if skill.skill_id == BLOODBOOM:
		var old_hp2: float = player.stats.hp
		player.stats.hp = survival.limit_hp(maxf(1.0, player.stats.hp - player.stats.hp_max * BLOODBOOM_HP_RATE))
		player.hp_changed.emit(old_hp2, player.stats.hp, player.stats.hp_max)
	player.velocity = Vector2.ZERO
	_speed_step = 0
	_rage_loop = 1
	_leap = false
	_leap_elapsed_ms = 0.0
	_hit_confirmed = false
	_fatal_flag = 0
	_grab_token += 1
	_grab.reset()
	_br_charge_ms = 0.0
	_br_ratio = 0.0
	_br_released = false
	_boom_spawned = false
	_hold_action = _find_hold_action(skill.skill_id)
	if skill.skill_id in [FATALBLOOD, BLOODSNATCH, BLOODSWORD, HAND, HAND_EX]:
		_connect_hit_signal()
	else:
		_disconnect_hit_signal()
	var initial := _initial_phase(skill.skill_id)
	if skill.skill_id == BLOODRIVEN:
		_br_data = player._native_skill_timeline(EFFECTS_PATH).skills[BLOODRIVEN].transform
		_br_stun_sent = false
	if skill.skill_id == HELL:
		_hell_data = player._native_skill_timeline(EFFECTS_PATH).skills[HELL]
		var buffs: RefCounted = player.get("_buffs")
		if buffs.call("has", "hellbenter"):
			initial = Phase.HELL_FINISH
			buffs.call("remove", "hellbenter")
			# 进 SkillActive 前选好正确的第 0 帧，避免终结时重播召剑起手。
			skill = skill.duplicate() as SkillData
			skill.animation_names.assign(["hellbenterfinish"])
	_enter_skill_active(skill)
	_enter_phase(initial, true)
	player.skill_used.emit(key)
	return true

func _initial_phase(skill_key: String) -> int:
	match skill_key:
		OUTRAGEBREAK: return Phase.OUTRAGE_READY
		FATALBLOOD: return Phase.FATAL_HIT1
		BLOODSNATCH: return Phase.BS_CAST
		BLOODRIVEN: return Phase.BR_CAST
		SACRIFICE, SHARE, RECKLESS, DIEHARD: return Phase.BSAC_CAST
		FRENZY: return Phase.FRENZY_CAST
		BLOODYRAVE: return Phase.BVR_INHALE
		BLOODBOOM: return Phase.BOOM_CAST
		BLOODSWORD: return Phase.SWORD_MAKE
		BLAST, BLAST_EX: return Phase.BLAST_START
		HAND, HAND_EX: return Phase.HAND_GRAB
		MARBLE: return Phase.MARBLE_READY
		HELL: return Phase.HELL_SUMMON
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
	if active and phase == Phase.HAND_GRAB:
		if not _hit_confirmed and _grab.request(target, _grab_token):
			_hit_confirmed = true
			# 当前抓取只接收一个目标，喷发对象可独立波及周围敌人。
			_hit_area.set_attack_segment(false, "")
		return
	_hit_confirmed = true
	if active and key == FATALBLOOD:
		_fatal_bleed(target as HurtBox)
	if active and key == BLOODSNATCH and phase in [Phase.BS_DASH, Phase.BS_DASH_CATCH, Phase.BS_CATCH]:
		# 信号内只记录目标。搬动和暂停 AI 留给动作时钟，避免在物理回调中改树。
		_capture_snatch(target)
		if phase != Phase.BS_DASH and target is HurtBox:
			var shape := target.get_node_or_null("CollisionShape2D") as Node2D
			var point: Vector2 = shape.global_position if shape != null else target.global_position
			var data: Dictionary = player._native_skill_timeline(EFFECTS_PATH).skills[BLOODSNATCH]
			spawn_skill_object(data.object_tracks.contact, point + Vector2.DOWN, player._facing_sign())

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
		Phase.BSAC_RELEASE: return "BSAC_RELEASE"
		Phase.FRENZY_CAST: return "FRENZY_CAST"
		Phase.BVR_INHALE: return "BVR_INHALE"
		Phase.BVR_SLASH: return "BVR_SLASH"
		Phase.BOOM_CAST: return "BOOM_CAST"
		Phase.SWORD_MAKE: return "SWORD_MAKE"
		Phase.SWORD_CHARGE: return "SWORD_CHARGE"
		Phase.BLAST_START: return "BLAST_START"
		Phase.BLAST_RISE: return "BLAST_RISE"
		Phase.HAND_GRAB: return "HAND_GRAB"
		Phase.MARBLE_READY: return "MARBLE_READY"
		Phase.HELL_SUMMON: return "HELL_SUMMON"
		Phase.HELL_FINISH: return "HELL_FINISH"
	return "NONE"

func process(delta: float) -> bool:
	_tick_sacrifice(delta)
	if _share_material != null and _share_elapsed_ms < 240.0:
		_share_elapsed_ms = minf(240.0, _share_elapsed_ms + delta * 1000.0)
		_share_material.set_shader_parameter("strength", lerpf(30.0, 160.0, _share_elapsed_ms / 240.0) / 255.0)
	if is_instance_valid(_blood_tint) or is_instance_valid(_blood_border):
		_advance_blood_flash(delta * 1000.0)
	if is_instance_valid(_br_shade):
		_advance_riven_shade(delta * 1000.0)
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	elapsed_ms += delta * 1000.0
	match phase:
		Phase.BSAC_RELEASE:
			# 死亡抗拒收招是垂剑姿态。Rest 原片段循环，按道场短暂定姿后主动归还控制。
			if key == DIEHARD and elapsed_ms >= float(_buff_data(key).static_data[1]):
				finish()
			else:
				_advance_body(delta)
			return true
		Phase.BSAC_CAST:
			player._buff_cast_indicator.update_cast(elapsed_ms, _buff_cast_ms)
			if elapsed_ms >= _buff_cast_ms:
				player._buff_cast_indicator.complete()
				_apply_buff()
				if key == SACRIFICE:
					finish()
				else:
					_enter_phase(Phase.BSAC_RELEASE)
			else:
				_advance_body(delta)
			return true
		Phase.HELL_FINISH:
			# 原 24370 case85 在父对象进入血柱阶段时结束人物状态，剩余帧由独立对象继续。
			if _boom_spawned and elapsed_ms >= _hell_recover_ms:
				finish()
			else:
				_advance_body(delta)
			return true
		Phase.HAND_GRAB:
			if _hold_hand(delta):
				return true
			_advance_body(delta)
			return true
		Phase.BLAST_START, Phase.BLAST_RISE:
			if key == BLAST_EX:
				_advance_burst(delta)
				if not active or (phase == Phase.BLAST_RISE and player.animated_sprite.frame >= 1):
					return true
			_advance_body(delta)
			return true
		Phase.SWORD_CHARGE:
			# 在身体判定回调外创建对象，避免碰撞查询期间改场景树。
			if not _hit_confirmed:
				_advance_body(delta)
			if active and phase == Phase.SWORD_CHARGE:
				var explosion: Dictionary = _object_data().get("explosion", {})
				if _hit_confirmed or player.animated_sprite.frame >= int(explosion.get("fallback_frame", 11)):
					_detonate_sword()
			return true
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
		Phase.FATAL_HIT2, Phase.FATAL_HIT3, Phase.FATAL_HIT3_FAIL, Phase.BS_DASH, Phase.BS_DASH_CATCH, Phase.BS_CATCH, Phase.BS_SPIN, Phase.BS_FINISH:
			_advance_body(delta)
			if active:
				_sync_blood_motion()
				if key == BLOODSNATCH:
					_follow_snatch()
			return true
		Phase.BR_CHARGE:
			_br_charge_ms += delta * 1000.0
			_advance_body(delta)
			if not player.animated_sprite.is_playing():
				# 源 nut：蓄力动画播完重播
				player._play_animation(player.State.SkillActive)
				_play_effect()
				CombatCamera.request(player, "bloodriven_charge", _riven_duration())
			var held: bool = Input.is_action_pressed(_hold_action)
			if _br_released or not held or _br_charge_ms >= float(_br_data.max_ms):
				_br_ratio = clampf(_br_charge_ms / float(_br_data.max_ms), 0.0, 1.0)
				_enter_phase(Phase.BR_CHANGE)
			return true
		Phase.BR_CHANGE:
			# 时钟跨段时把剩余时间交还跃击，否则第一帧只走动画，少走一截距离。
			var left := player._body_clock.advance(player.animated_sprite, delta,
				func() -> bool: return phase == Phase.BR_CHANGE and player._body_can_advance())
			if active and phase == Phase.BR_JUMP and left > 0.0 and player._hitstop_scale() > 0.0:
				_advance_riven_jump(left)
			return true
		Phase.BR_JUMP:
			_advance_riven_jump(delta)
			return true
		Phase.BVR_INHALE:
			_advance_pull(delta)
			# 吸附动作末帧保持，技能键松开后进入挥斩。起算帧取源 ANI 第一张吸附盒。
			if player.animated_sprite.frame >= 6:
				_inhale_hold_ms += delta * 1000.0
			if player.animated_sprite.frame == 9:
				var held := not _br_released and Input.is_action_pressed(_hold_action)
				var limit: float = _inhale_data.max_ms if held else _inhale_data.min_ms
				if _inhale_hold_ms < limit:
					return true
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
	# bloodsword.nut 子状态 103 为突刺，前置凝剑为快速动作。
	if phase == Phase.SWORD_MAKE:
		mult = 12.0
	elif phase in [Phase.SWORD_CHARGE, Phase.BVR_SLASH]:
		mult = 1.5
	player._set_anim_speed(base * mult)

func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	_motion_distance = 0.0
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
		Phase.BSAC_CAST:
			_buff_cast_ms = float(_buff_data(key).casting_ms) / maxf(0.01, player.get_speed_rate("cast speed"))
			player._buff_cast_indicator.begin(key)
			if key == SACRIFICE:
				_sacrifice_action = _hold_action if Input.is_action_pressed(_hold_action) else ""
			elif key == RECKLESS:
				_show_reckless_cutin()
		Phase.HAND_GRAB:
			_hand_data = player._native_skill_timeline(EFFECTS_PATH).skills[key]
			_hand_ms = 0.0
		Phase.BLAST_START:
			_start_blast()
		Phase.RAGE_LOOP:
			_spawn_native_object(_object_data().get(str(_rage_loop), {}))
		Phase.BR_CAST:
			CombatCamera.request(player, "bloodriven_cast", _riven_duration())
		Phase.BR_CHARGE:
			CombatCamera.request(player, "bloodriven_charge", _riven_duration())
		Phase.BR_CHANGE:
			CombatCamera.request(player, "bloodriven_change")
		Phase.BR_FINISH:
			# 首帧 flag1。切换动画时帧信号可能先于当前阶段初始化，因此在入段处只派发一次。
			CombatCamera.request(player, "bloodriven_finish")
			_br_hold_ms = _riven_duration(1)
			_br_shade_ms = 0.0
			if not is_instance_valid(_br_shade):
				_br_shade = _new_stage_tint("BloodRivenShade")
			_advance_riven_shade(0.0)
			var size_pct: float = _br_data.size_pct
			_spawn_native_object(_object_data().get("explosion", {}), lerpf(1.0, size_pct * 0.01, _br_ratio))
		Phase.OUTRAGE_LEAP:
			_start_leap()
		Phase.FATAL_HIT2:
			_blood_motion(_fatal_distance(FATAL_HIT2_DISTANCE, FATAL_HIT2_FORWARD), 1, 5)
		Phase.FATAL_HIT3:
			_blood_motion(_fatal_distance(FATAL_HIT3_DISTANCE, FATAL_HIT3_FORWARD), 0, 3)
		Phase.FATAL_HIT3_FAIL:
			_blood_motion(_fatal_distance(FATAL_FAIL_DISTANCE, FATAL_FAIL_FORWARD), 0, 3)
		Phase.BS_DASH:
			_blood_motion(BS_DASH_DISTANCE, 0, 3)
		Phase.BS_DASH_CATCH:
			_blood_motion(BS_DASHCATCH_DISTANCE, 0, 5)
		Phase.BS_SPIN:
			_blood_motion(BS_SPIN_DISTANCE, 3, 5)
		Phase.BS_FINISH:
			_blood_motion(BS_FINISH_DISTANCE, 0, 3)
		Phase.BR_JUMP:
			_br_pulses = 0
			_br_jump_elapsed = 0.0
			_br_jump_ms = _riven_duration()
		Phase.BVR_INHALE:
			_start_pull()
		Phase.BOOM_CAST:
			# 爆炸与地面血迹由身体 flag1（当前源第 22 帧）生成，不能起手就播。
			pass

## 工程映射：地下城 static[2:4] 限制吸附宽深，近身目标点取身前 40px。
func _start_pull() -> void:
	_pull.clear()
	_inhale_hold_ms = 0.0
	_inhale_data = player._native_skill_timeline(EFFECTS_PATH).skills[BLOODYRAVE].inhale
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
		# 静态训练沙包保持编辑器摆位。
		if target.is_in_group("training_targets"):
			continue
		var offset: Vector2 = target.global_position - origin
		if offset.x * facing <= 0.0 or absf(offset.x) > float(_inhale_data.range_x) or absf(offset.y) > float(_inhale_data.range_y):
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

func _object_data() -> Dictionary:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	return timeline.get("skills", {}).get(key, {}).get("attack_objects", {})

func _summon_hellbenter() -> void:
	var buffs: RefCounted = player.get("_buffs")
	var config: Dictionary = _hell_data.summon
	buffs.call("apply", "hellbenter", config.duration_ms, 1.0, 0.0, HELL)
	player.set_speed_bonus_percent(HELL, {"attack speed": config.attack_pct, "move speed": config.move_pct})
	_hell_aura = Renderer.new()
	player.add_child(_hell_aura)
	_hell_aura.position.y = 47.0
	_hell_aura.follow_owner_clock = false
	_hell_aura.use_texture_cache(player._native_effect_player.get("_cache"))
	var tracks: Array = _hell_data.aura_tracks.duplicate(true)
	for track: Dictionary in tracks:
		track.object_space = true
	_hell_aura.play_tracks(player, tracks)

func _show_reckless_cutin() -> void:
	# 原 ANI 已包含水平翻转、裁切偏移及 19 帧延迟。
	# 道场取景的工程映射：横向对准人物，顶边对齐视口，不随施放速度提前截断。
	if is_instance_valid(_reckless_cutin):
		_reckless_cutin.call("retire")
	var tracks: Array = player._native_skill_timeline(EFFECTS_PATH).skills[RECKLESS].cutin
	var top := player.get_canvas_transform().affine_inverse() * Vector2.ZERO
	_reckless_cutin = spawn_skill_object(tracks, Vector2(player.global_position.x, top.y), player._facing_sign())

func _tick_sacrifice(delta: float) -> void:
	if _sacrifice_action.is_empty():
		return
	var hp: float = player.stats.hp
	if hp <= 1.0 or not Input.is_action_pressed(_sacrifice_action):
		_sacrifice_action = ""
		return
	player.stats.hp = survival.limit_hp(maxf(1.0, hp - player.stats.hp_max * SACRIFICE_HOLD_RATE * delta))
	player.hp_changed.emit(hp, player.stats.hp, player.stats.hp_max)

func _apply_buff() -> void:
	var slug := key.get_file().get_basename()
	var rows: Array = _buff_data(key).rows
	var level := int(player.config.get("skill_levels", {}).get(slug, 1))
	var row_index := clampi(level, 1, rows.size()) - 1
	var row: Array = rows[row_index]
	var duration := float(row[2] if key == SHARE else row[0])
	if key == DIEHARD:
		duration = float(row[4])
	var buffs: RefCounted = player.get("_buffs")
	# 刷新旧增益会同步发 removed，先卸旧值再登记新值。
	var held := _sacrifice_action
	buffs.call("apply", slug, duration, 1.0, 0.0, key)
	_buff_rows[slug] = row
	match key:
		DIEHARD:
			_add_strength(slug, survival.start_heal(row, row_index))
		SACRIFICE:
			_sacrifice_action = held
			# 血滴跟随脚底，独立于施放动作，换招不重置循环。
			_sacrifice_aura = Renderer.new()
			player.add_child(_sacrifice_aura)
			_sacrifice_aura.position.y = 47.0
			_sacrifice_aura.follow_owner_clock = false
			_sacrifice_aura.use_texture_cache(player._native_effect_player.get("_cache"))
			var tracks: Array = player._native_skill_timeline(EFFECTS_PATH).skills[key].aura_tracks.duplicate(true)
			for track: Dictionary in tracks:
				track.object_space = true
				track.lifetime_ms = duration
			_sacrifice_aura.play_tracks(player, tracks)
		SHARE:
			_share_elapsed_ms = 0.0
			_share_material = ShaderMaterial.new()
			_share_material.shader = SHARE_SHADER
			_share_material.set_shader_parameter("strength", 30.0 / 255.0)
			sync_share_layers()
			# 单人道场走 ap_sacrifice 的自身分支，1.1 只放大额外力量。
			_add_strength(slug, floorf(float(row[1]) * 1.1))
			if int(player.config.get("passive_levels", {}).get("bloodyvigorous", 0)) > 0:
				player.set_speed_bonus_percent(key, {"attack speed": float(row[3]) / 10.0, "move speed": float(row[4]) / 10.0})
		RECKLESS:
			CombatCamera.request(player, "reckless_release")
			_add_strength(slug, float(row[1]))
			player.set_speed_bonus_percent(key, {"attack speed": float(row[6]) / 10.0, "move speed": float(row[5]) / 10.0})

func sync_share_layers(remove: bool = false) -> void:
	if _share_material == null:
		return
	for layers: Dictionary in player._equip_layer_sprites.values():
		for layer: Sprite2D in layers.values():
			if not is_instance_valid(layer):
				continue
			if remove and layer.material == _share_material:
				layer.material = null
			elif not remove and layer.material == null and not layer.use_parent_material:
				layer.material = _share_material

func _add_strength(id: String, strength: float) -> void:
	# 项目攻击取力量，记录每个来源的净增量，移除时不覆盖别的增益。
	_strength[id] = strength
	player.stats.attack += strength

func apply_buff_attrs(attrs: Dictionary) -> void:
	survival.add_resistance(attrs)
	if _buff_rows.has("diehard"):
		attrs["equipment physical defense"] = float(attrs.get("equipment physical defense", 0)) + float(_buff_rows.diehard[2])
		attrs["hit recovery"] = float(attrs.get("hit recovery", 0)) + float(_buff_rows.diehard[3])
	for value: float in _strength.values():
		attrs["physical attack"] = float(attrs.get("physical attack", 0)) + value
	if _buff_rows.has("reckless"):
		var row: Array = _buff_rows.reckless
		attrs["magical attack"] = float(attrs.get("magical attack", 0)) - float(row[4])
		attrs["all status resistance"] = float(attrs.get("all status resistance", 0)) + float(row[7])
	# 物魔防惩罚只作用于装备防御，不从体力、精神中扣除。

func on_damaged() -> void:
	if not _buff_rows.has("reckless"):
		return
	var row: Array = _buff_rows.reckless
	var stacks := mini(_hit_stacks + 1, int(_buff_data(RECKLESS).static_data[0]))
	var buffs: RefCounted = player.get("_buffs")
	buffs.call("apply", "reckless_hit", float(row[13]))
	_hit_stacks = stacks
	_add_strength("reckless_hit", float(row[12]) * stacks)

func _bleeding_bonus(target: HurtBox, _feedback: Dictionary, skill: String) -> float:
	if not _buff_rows.has("sacrifice"):
		return 1.0
	var enemy := target.get_parent() as BaseEnemy
	if enemy == null or not enemy.ailments.active.has("bleeding"):
		return 1.0
	return 1.0 + float(_buff_rows.sacrifice[BLEED_COLUMNS[skill]]) / 1000.0

func _on_buff_removed(id: String) -> void:
	if _strength.has(id):
		player.stats.attack -= float(_strength[id])
		_strength.erase(id)
	_buff_rows.erase(id)
	match id:
		"sacrifice":
			_sacrifice_action = ""
			if is_instance_valid(_sacrifice_aura):
				_sacrifice_aura.stop()
				_sacrifice_aura.queue_free()
			_sacrifice_aura = null
		"swordman_sacrifice":
			sync_share_layers(true)
			_share_material = null
			player.remove_speed_bonus(SHARE)
		"reckless":
			player.remove_speed_bonus(RECKLESS)
			player.get("_buffs").call("remove", "reckless_hit")
		"reckless_hit":
			_hit_stacks = 0
	if id != "hellbenter":
		return
	player.remove_speed_bonus(HELL)
	if is_instance_valid(_hell_aura):
		_hell_aura.stop()
		_hell_aura.queue_free()
	_hell_aura = null

func hell_feedback() -> Dictionary:
	return HitFeedback.for_player(player, "hellbenterfinish", _hell_data.summon.melee)

func transformed(anim: String, frame: int) -> bool:
	return active and key == BLOODRIVEN and frame >= int(_br_data.hide_from.get(anim, 99999))

func riven_feedback() -> Dictionary:
	var anim := str(player.animated_sprite.animation)
	return HitFeedback.for_player(player, anim, _br_data.jump_atk if anim == "bloodrivenjump" else _br_data.charge_atk)

func _riven_duration(first: int = 0) -> float:
	# 首帧命中会立刻顿帧，不能用已经归零的 get_playing_speed 计算整段时长。
	var delays: Array = player._anim_clips_data[str(player.animated_sprite.animation)].delay
	var ms := 0.0
	for i in range(first, delays.size()):
		ms += player.DnfSpeed.animation_frame_ms(int(delays[i]), player._anim_speed_normal)
	return ms

func _advance_riven_shade(ms: float) -> void:
	# sq_flashScreen 的底层黑幕保持到收招末尾，随后独立淡出，不影响 HUD。
	_br_shade_ms += ms
	var fade := _br_shade_ms - 50.0 - _br_hold_ms
	if fade >= 600.0:
		_br_shade.hide()
		_br_shade.queue_free()
		_br_shade = null
		return
	var opacity := minf(clampf(_br_shade_ms / 50.0, 0.0, 1.0), 1.0 - fade / 600.0)
	_br_shade.global_transform = player.get_canvas_transform().affine_inverse()
	_br_shade.color = Color(Color.BLACK, opacity * 150.0 / 255.0)

func _advance_riven_jump(delta: float) -> void:
	# 原脚本以整数毫秒设置 timeEvent。工程映射：到期只重置仍在生效的跃击盒；
	# 若与收招同刻，先撤盒，避免旧姿态在终爆前额外命中一次。道场约 180px 常见 4+1。
	var resets := maxi(1, int(_br_data.hits) - 1)
	var interval := maxf(1.0, floorf(_br_jump_ms / resets))
	var remaining := delta * 1000.0
	while remaining > 0.00001 and active and phase == Phase.BR_JUMP:
		var boundary := interval * (_br_pulses + 1)
		var slice := remaining
		if _br_pulses < resets:
			slice = clampf(boundary - _br_jump_elapsed, 0.0, remaining)
		var advance_ms := clampf(_br_jump_ms - _br_jump_elapsed, 0.0, slice)
		if advance_ms > 0.0:
			player.playable.move_native_horizontal(player._facing_sign(), float(_br_data.distance) * advance_ms / _br_jump_ms)
		_br_jump_elapsed += slice
		remaining -= slice
		_advance_body(slice * 0.001)
		if not active or phase != Phase.BR_JUMP or player._hitstop_scale() <= 0.0:
			return
		if _br_pulses < resets and _br_jump_elapsed + 0.00001 >= boundary:
			_br_pulses += 1
			if boundary < _br_jump_ms:
				player._attack_box_node().sample_next_pulse()
				if player._hitstop_scale() <= 0.0:
					return

func _stun_riven_targets() -> void:
	var radius := lerpf(120.0, float(_br_data.stun_range), _br_ratio)
	var feet := player.global_position + Vector2(0, 47)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var actor := node as BaseEnemy
		if not is_instance_valid(actor) or actor._dead or actor.airborne_height > 300.0 or not is_instance_valid(actor.hurt_box):
			continue
		if feet.distance_to(actor.global_position) > radius or randf() * 100.0 >= float(_br_data.stun_pct):
			continue
		var tracks: Array = player._native_skill_timeline(EFFECTS_PATH).skills[BLOODRIVEN].stun_tracks.duplicate(true)
		for track: Dictionary in tracks:
			track.lifetime_ms = _br_data.stun_ms
		actor.apply_stun(int(_br_data.stun_level), int(_br_data.stun_ms), _attach_status(actor.hurt_box, tracks, "stun"))

func hand_locked() -> bool:
	return active and phase == Phase.HAND_GRAB and _hit_confirmed

func hand_feedback() -> Dictionary:
	return HitFeedback.for_player(player, "grab", _hand_data.grab.source_atk)

func _hold_hand(delta: float) -> bool:
	if not _hit_confirmed or _boom_spawned:
		return false
	# 在物理命中回调外确认；零帧延迟的测试推进也不依赖 call_deferred 到达时刻。
	if _grab.target == null and is_instance_valid(_grab.pending):
		_grab.confirm(_grab.pending)
	if _grab.target_dead():
		_grab.release()
		return false
	if _hand_ms == 0.0:
		# 工程映射：抓取盒中心跟随掌心，静态沙包由 SkillGrab 保持原位。
		_grab.hold_at(player.global_position + Vector2(48.0 * player._facing_sign(), 0.0))
		player._native_effect_player.play_tracks(player, _hand_data.contact_tracks, true)
	_hand_ms += delta * 1000.0
	return player.animated_sprite.frame >= int(_hand_data.grab.hold_frame) and _hand_ms < float(_hand_data.grab.hold_ms)

func _start_blast() -> void:
	_burst_ms = 0.0
	_burst_data = player._native_skill_timeline(EFFECTS_PATH).skills[key]
	var tp := key == BLAST and int(player.config.get("passive_levels", {}).get("bloodblastexp", 0)) > 0
	for part: String in ["launch", "core", "outer"]:
		var data: Dictionary = _burst_data.attack_objects[part]
		if tp and part != "launch":
			# 强化只增加一组内外圈攻击帧，不重复前置浮空，也不改共享时间轴。
			data = data.duplicate()
			var frames: Array = data.frames.duplicate()
			for i in range(frames.size() - 1, -1, -1):
				if not frames[i].attack_box.is_empty():
					for extra in int(_burst_data.tp_hits - _burst_data.hits):
						frames.insert(i + 1, frames[i])
					break
			data.frames = frames
		var object := _spawn_native_object(data)
		if key == BLAST_EX and object != null:
			# 长按由控制器统一推进，松开或受击时能同步清掉持续判定。
			object.set_process(false)
			_burst_parts.append(object)

func _advance_burst(delta: float) -> void:
	var held := not _br_released and Input.is_action_pressed(_hold_action)
	var limit: float = _burst_data.max_ms if held else maxf(_burst_data.min_ms, _burst_ms)
	var step_ms := minf(delta * 1000.0, limit - _burst_ms)
	var seconds := floori(_burst_ms / 1000.0)
	_burst_ms += step_ms
	for part in _burst_parts:
		if is_instance_valid(part):
			part.advance(step_ms * 0.001)
	# 当前项目用地下城首级每秒消耗，保底 1 HP 与其他狂战技能一致。
	var ticks := floori(_burst_ms / 1000.0) - seconds
	if ticks > 0:
		var before: float = player.stats.hp
		player.stats.hp = survival.limit_hp(maxf(1.0, before - ticks * float(_burst_data.hp_per_second)))
		player.hp_changed.emit(before, player.stats.hp, player.stats.hp_max)
	if _burst_ms >= limit:
		_spawn_native_object(_burst_data.attack_objects["end"])
		finish()

func _spawn_native_object(definition: Dictionary, size_rate: float = 1.0) -> AttackObject:
	if definition.is_empty():
		push_warning("狂战士独立攻击对象缺失：" + key)
		return null
	var facing: float = player._facing_sign()
	# 工程映射：角色根到地板的既有 47px 偏移只应用一次。
	var point := player.global_position + Vector2(float(definition.x) * facing, 47.0 - float(definition.get("z", 0)))
	var object := AttackObject.new()
	player.add_child(object)
	var source := definition.duplicate()
	source.ground_anchored = true
	source.size_rate = size_rate
	if BLEED_COLUMNS.has(key):
		source.target_multiplier = _bleeding_bonus.bind(key)
	if key == RAGE:
		source.playback_rate = (100.0 + RAGE_SPEED_STEP * _speed_step) / 100.0
	object.setup(player, source, point, facing, float(definition.get("delay_ms", 0.0)))
	return object

func _detonate_sword() -> void:
	if _boom_spawned:
		return
	_boom_spawned = true
	_spawn_native_object(_object_data().get("explosion", {}))
	finish()

func _spawn_bloodboom_floor() -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(BLOODBOOM, {})
	var detached: Array = node.get("object_tracks", [])
	if detached.is_empty():
		push_warning("浴血之怒：缺少源 flag1 生成的地面轨道，未生成地面对象")
		return
	spawn_skill_object(detached, player.global_position, player._facing_sign())

## 源 bloodboom.nut：身体 flag1 创建 24370/case229，custom ANI0/ATK0，出生高度 Z=60。
## 原始盒保存在时间轴 attack_objects；伤害沿用项目 stats.attack，未宣称接入原生伤害公式。
func frame_changed() -> void:
	if not active or _boom_spawned:
		return
	var animation := str(player.animated_sprite.animation)
	var frame := player.animated_sprite.frame
	if phase == Phase.FATAL_HIT3 and animation == "fatalblood3hit_body":
		if frame == 3 and _fatal_flag == 0:
			_fatal_flag = 1
			CombatCamera.request(player, "fatalblood_finish")
			var data: Dictionary = player._native_skill_timeline(EFFECTS_PATH).skills[FATALBLOOD]
			_blood_border = spawn_skill_object(data.object_tracks.foreground, player.global_position)
			_blood_flash(false)
		elif frame == 11 and _fatal_flag == 1:
			_fatal_flag = 2
			_blood_flash_ms = 710.0
		return
	if phase == Phase.BR_CHANGE and animation == "bloodrivenchange" and frame == 2 and not _br_stun_sent:
		_br_stun_sent = true
		_stun_riven_targets()
		return
	if key == HELL and phase == Phase.HELL_FINISH and animation == "hellbenterfinish":
		if frame >= int(_hell_data.summon.spawn_frame):
			_boom_spawned = true
			var parts: Dictionary = _hell_data.attack_objects
			_hell_recover_ms = elapsed_ms + float(parts.column.delay_ms)
			for part: String in ["start", "column", "final"]:
				_spawn_native_object(parts[part])
		return
	if phase == Phase.HAND_GRAB and animation == "grab" and not _hand_data.is_empty():
		if _hit_confirmed and frame >= int(_hand_data.grab.release_frame) and not _grab.target_dead():
			_boom_spawned = true
			_spawn_native_object(_hand_data.attack_objects.explosion)
			_grab.release()
		return
	if key == BLOODYRAVE:
		if phase == Phase.BVR_INHALE and frame == 5 and _inhale_audio < 0:
			# 工程挂接：跟随 new_loop1/2 的 ALS 起始帧，换段或被打断及时停声。
			_inhale_audio = AttackObject.play_loop(player, _inhale_data.loop_audio)
		elif phase == Phase.BVR_SLASH and animation == "bloodyraveslash":
			var slash: Dictionary = _object_data().get("finish", {})
			if not slash.is_empty() and frame >= int(slash.body_spawn_frame):
				_boom_spawned = true
				_spawn_native_object(slash)
		return
	if key == RAGE and phase == Phase.RAGE_START and animation == "ragestartbody_body" and frame >= 5:
		_boom_spawned = true
		_spawn_native_object(_object_data().get("0", {}))
		return
	if key == BLOODSNATCH and phase == Phase.BS_FINISH and animation == "bloodsnatchfinish_body" and frame >= 4:
		_sync_blood_motion(true)
		_follow_snatch()
		_release_snatch()
		CombatCamera.request(player, "bloodsnatch_finish")
		_blood_flash(true)
		_boom_spawned = true
		_spawn_native_object(_object_data().get("explosion", {}))
		return
	if key != BLOODBOOM or phase != Phase.BOOM_CAST:
		return
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(BLOODBOOM, {})
	var definition: Dictionary = node.get("attack_objects", {}).get("explosion", {})
	if definition.is_empty():
		return
	if str(player.animated_sprite.animation) != "bloodboom" or player.animated_sprite.frame < int(definition.get("body_spawn_frame", -1)):
		return
	_boom_spawned = true
	_spawn_bloodboom_floor()
	var object_script: Script = load("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
	var object: Node2D = object_script.new()
	player.add_child(object)
	var point: Vector2 = player.global_position + Vector2(0.0, -float(definition.get("origin_z", 0.0)))
	object.call("setup", player, definition, point, player._facing_sign())
	# 原 share_obj/swordman/setcustomdata.nut case229 在对象初始化时播放，空放也应有爆炸声。
	player._emit_skill_audio_id("BLOODBOOM_EXP")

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
	if _inhale_audio >= 0:
		var manager := player._audio_manager()
		if manager:
			manager.stop_scoped_sfx(_inhale_audio)
		_inhale_audio = -1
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

func blood_feedback() -> Dictionary:
	var anim := str(player.animated_sprite.animation)
	var attack := "bloodsnatch"
	match anim:
		"fatalblood1hit_body": attack = "fatalblood1hit"
		"fatalblood2hit_body": attack = "fatalblood2hit"
		"fatalblood3hitfail_body": attack = "fatalblood3hit"
		"fatalblood3hit_body": attack = "fatalblood4hit" if player.animated_sprite.frame >= 11 else "fatalblood3hit"
	return HitFeedback.for_player(player, anim, "character/swordman/attackinfo/" + attack + ".atk")

## sq_FindTarget 的工程映射：以脚底为原点，前后范围按角色朝向翻转。
func _fatal_has_target() -> bool:
	var feet := player.global_position + Vector2(0, 47)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var actor := node as BaseEnemy
		if not is_instance_valid(actor) or actor._dead or actor.airborne_height > 350 or not is_instance_valid(actor.hurt_box):
			continue
		var offset := actor.global_position - feet
		var x := offset.x * player._facing_sign()
		if x >= -140 and x <= 350 and absf(offset.y) <= 60:
			return true
	return false

func _fatal_bleed(target: HurtBox) -> void:
	if not is_instance_valid(target) or int(player.config.get("passive_levels", {}).get("bloodyvigorous", 0)) <= 0:
		return
	var actor := target.get_parent() as BaseEnemy
	var data: Dictionary = player._native_skill_timeline(EFFECTS_PATH).skills[FATALBLOOD]
	var bleed: Dictionary = data.bleeding
	if not is_instance_valid(actor) or actor._dead or randf() * 100.0 >= float(bleed.chance):
		return
	var tracks: Array = data.object_tracks.bleeding.duplicate(true)
	for track: Dictionary in tracks:
		track.lifetime_ms = bleed.duration_ms
	actor.ailments.apply("bleeding", int(bleed.level), int(bleed.duration_ms), float(bleed.power),
		player, _attach_status(target, tracks, "bleeding"), int(bleed.interval_ms))

## 锁定动作的帧区间。实际时间来自身体时钟，避免攻速、顿帧、跨段余量造成少走或提前落地。
func _blood_motion(distance: float, first: int, last: int) -> void:
	_motion_distance = distance
	_motion_first = first
	_motion_last = last
	_motion_progress = 0.0

func _sync_blood_motion(ending: bool = false) -> void:
	if _motion_distance <= 0.0:
		return
	var sprite := player.animated_sprite
	var delays: Array = player._anim_clips_data[str(sprite.animation)].delay
	var duration := 0.0
	var time := 0.0
	for i in range(_motion_first, _motion_last + 1):
		duration += float(delays[i])
		if i < sprite.frame:
			time += float(delays[i])
		elif i == sprite.frame:
			time += float(delays[i]) * sprite.frame_progress
	var t := 1.0 if ending else clampf(time / duration, _motion_progress, 1.0)
	var dx := (t - _motion_progress) * _motion_distance
	if dx > 0.0:
		player.playable.move_native_horizontal(player._facing_sign(), dx)
	_motion_progress = t
	if phase in [Phase.BS_SPIN, Phase.BS_FINISH]:
		var angle := t if phase == Phase.BS_SPIN else 1.0 - t
		_set_leap_height(120.0 * sin(angle * PI * 0.5))

func _capture_snatch(target: Node) -> void:
	for held: Grab in _snatch_grabs:
		if held.target == target:
			return
	var held := _grab if _snatch_grabs.is_empty() else Grab.new(player)
	if held.confirm(target):
		_snatch_grabs.append(held)

func _release_snatch() -> void:
	for held: Grab in _snatch_grabs:
		held.release()
	_snatch_grabs.clear()

## ap_bloodsnatch 的相对坐标。SkillGrab 以受击框中心挂接，静态沙包只参与判定。
func _follow_snatch() -> void:
	if _boom_spawned or _snatch_grabs.is_empty():
		return
	var f := player.animated_sprite.frame
	var offset := Vector2(80, 0)
	if phase == Phase.BS_SPIN:
		if f < 2:
			offset = Vector2(-25, 0)
		elif f == 2:
			offset = Vector2(-15, 0)
		else:
			offset = Vector2(-20, -11) if f == 3 else Vector2(-45, -76)
	elif phase == Phase.BS_FINISH:
		offset = Vector2(-35, -76) if f < 4 else Vector2(80, -1)
	offset.x *= player._facing_sign()
	for held: Grab in _snatch_grabs:
		if held.target_dead():
			held.release()
		else:
			held.hold_at(player.global_position + offset - Vector2(0, player.jump_z))

func _blood_flash(white: bool) -> void:
	if not is_instance_valid(_blood_tint):
		_blood_tint = _new_stage_tint("BloodFinishFlash")
	_blood_tint.z_index = 4000 if white else -1
	_blood_flash_ms = 0.0
	_blood_white = white
	_advance_blood_flash(0.0)

func _advance_blood_flash(ms: float) -> void:
	var canvas := player.get_canvas_transform().affine_inverse()
	if is_instance_valid(_blood_border):
		_blood_border.global_position = canvas * player.get_viewport_rect().get_center()
	if not is_instance_valid(_blood_tint):
		return
	_blood_flash_ms += ms
	if _blood_flash_ms >= (60.0 if _blood_white else 1010.0):
		_blood_tint.hide()
		_blood_tint.queue_free()
		_blood_tint = null
		return
	_blood_tint.global_transform = canvas
	var fade := clampf(minf(_blood_flash_ms / 60.0, (1010.0 - _blood_flash_ms) / 300.0), 0.0, 1.0)
	_blood_tint.color = Color(Color.WHITE, 178.0 / 255.0) if _blood_white else Color(Color.BLACK, fade * 191.0 / 255.0)

## 源 nut 子状态 10：按左右方向取 200/400/50 的距离，抛物线到第 5 帧落地。
func _start_leap() -> void:
	var direction: float = Input.get_axis("left", "right")
	var facing: float = player._facing_sign()
	var index := 0
	if direction * facing > 0.5:
		index = 1
	elif direction * facing < -0.5:
		index = 2
	var depth := 0.0
	if Input.is_action_pressed("up"):
		depth = -float(_leap_data.depth)
	if Input.is_action_pressed("down"):
		depth = float(_leap_data.depth)
	_leap_step = Vector2(facing * float(_leap_data.distance[index]), depth)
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
	player.playable.move_native_step(_leap_step * (t1 - t0))
	var z: float = 4.0 * float(_leap_data.height) * t1 * (1.0 - t1)
	_set_leap_height(z)
	if t1 >= 1.0:
		_end_leap()
		# 仅自然落地生成对象。中断走 _end_leap 清姿态，不产生攻击。
		var objects: Dictionary = _object_data()
		_spawn_native_object(objects.get("floor", {}))
		_spawn_native_object(objects.get("eruption", {}))

func _set_leap_height(z: float) -> void:
	player.jump_z = z
	player.animated_sprite.position.y = -z
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = -z

func _end_leap() -> void:
	_leap = false
	player.is_jumping = false
	_set_leap_height(0.0)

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
		Phase.BSAC_CAST: names = [player.current_skill_data.animation_names[0]]
		Phase.BSAC_RELEASE: names = [player.current_skill_data.animation_names[1]]
		Phase.FRENZY_CAST: names = [str(_frenzy_cfg().get("cast_animation", ""))]
		Phase.BVR_INHALE: names = ["bloodyraveinhale"]
		Phase.BVR_SLASH: names = ["bloodyraveslash"]
		Phase.BOOM_CAST: names = ["bloodboom"]
		Phase.SWORD_MAKE: names = ["bloodswordmake"]
		Phase.SWORD_CHARGE: names = ["bloodswordcharge"]
		Phase.BLAST_START: names = ["basic_summon1"]
		Phase.BLAST_RISE: names = ["basic_summon2"]
		Phase.HAND_GRAB: names = ["grab"]
		Phase.MARBLE_READY: names = ["bloodmarbleextractready_body"]
		Phase.HELL_SUMMON: names = ["basic_throw2"]
		Phase.HELL_FINISH: names = ["hellbenterfinish"]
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
	_sync_blood_motion(true)
	match phase:
		Phase.BLAST_START:
			_enter_phase(Phase.BLAST_RISE)
		Phase.BLAST_RISE, Phase.HAND_GRAB:
			finish()
		Phase.HELL_SUMMON:
			_summon_hellbenter()
			finish()
		Phase.HELL_FINISH:
			finish()
		Phase.MARBLE_READY:
			_marble = Marble.new()
			player.add_child(_marble)
			_marble.setup(player, player._native_skill_timeline(EFFECTS_PATH).skills[key], _hold_action, _br_released)
			finish()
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
			_enter_phase(Phase.FATAL_HIT3 if _hit_confirmed or _fatal_has_target() else Phase.FATAL_HIT3_FAIL)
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
			var held := not _br_released and Input.is_action_pressed(_hold_action)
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
			# 起手身体动画可能比施放条短，等施放时钟结束再切段。
			pass
		Phase.BSAC_RELEASE:
			finish()
		Phase.FRENZY_CAST:
			var buffs2: RefCounted = player.get("_buffs")
			if buffs2 != null:
				var frenzy_data: Dictionary = _frenzy_cfg()
				var interval_ms: float = float(frenzy_data.get("hp_maintain_interval_ms", 0.0))
				var drain: float = float(frenzy_data.get("hp_maintain", 0.0)) * 1000.0 / interval_ms
				# 首次维护计时从本项目增益生效起算；周期/扣血量来自源，原机首个计时相位尚未运行取证。
				# 道场 Lv20 维护扣到 1/20583 时消失，补满不重开。项目首级角色仅 180 HP，
				# 开启费用保底 1，首次维护才判定是否关闭，避免开启瞬间就失效。
				buffs2.call("apply", "frenzy", 0.0, 1.0, drain, FRENZY, true, interval_ms, true)
			finish()
		Phase.BVR_INHALE:
			_release_pull()
			_enter_phase(Phase.BVR_SLASH)
		Phase.BVR_SLASH:
			finish()
		Phase.BOOM_CAST:
			finish()
		Phase.SWORD_MAKE:
			_enter_phase(Phase.SWORD_CHARGE)
		Phase.SWORD_CHARGE:
			_detonate_sword()
	return true

func finish(change_state: bool = true) -> void:
	if not active:
		return
	if phase == Phase.BSAC_CAST and player._buff_cast_indicator.casting:
		player._buff_cast_indicator.cancel()
		if key == SACRIFICE:
			_sacrifice_action = ""
	for part in _burst_parts:
		if is_instance_valid(part) and not part.finished:
			part.stop()
			part.queue_free()
	_burst_parts.clear()
	_burst_data = {}
	_hand_data = {}
	if _leap:
		_end_leap()
	if key == BLOODSNATCH:
		_set_leap_height(0.0)
		_release_snatch()
	if key == FATALBLOOD and _fatal_flag == 1:
		_blood_flash_ms = 710.0
		if is_instance_valid(_blood_border):
			_blood_border.call("retire")
	_motion_distance = 0.0
	_release_pull()
	_grab.release()
	_disconnect_hit_signal()
	super.finish(change_state)

func release(skill_key: String) -> void:
	if skill_key == SACRIFICE:
		_sacrifice_action = ""
	if skill_key == MARBLE and is_instance_valid(_marble):
		_marble.released = true
	if active and skill_key == key:
		_br_released = true
