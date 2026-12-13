extends "res://main/player/SkillControllerBase.gd"
## 剑魂转职技能控制器：流心、剑阵、追击、突进和独立攻击对象。
##
## 证据来源（神迹新生客户端 PVF 明文 SQR + 可直接分节读取的 .skl）：
##  - 技能指令：flowmindone「(流心)X」/ flowmindtwo「(流心)C，追加 X」/ flowmindthree「(流心)Z」
##    （skills.json 的 command 字段，来自 SKL 文本）
## 神迹新生技能副本列在 native_skill_effects.json。流心的轨迹用道场录像核对，
## 受击顿帧暂停技能时间，位置按两帧的轨迹差推进。技能切换不改变基础走跑跳参数。
## flowmindtwo.nut 的 200/201 是额外空中下落状态，不能作为地面起跳的固定挂接。
## hundredswordhit.nut 的 X 连按只加快剑阵连斩，起手和终结独立计时。

const PREFIX := "skill/swordman/"
const FLOWMIND := PREFIX + "flowmind.skl"
const FLOWMIND_ONE := PREFIX + "flowmindone.skl"
const FLOWMIND_TWO := PREFIX + "flowmindtwo.skl"
const FLOWMIND_THREE := PREFIX + "flowmindthree.skl"
const HUNDREDSWORD := PREFIX + "hundredsword.skl"
const RAPIDMOVESLASH := PREFIX + "rapidmoveslash.skl"
const SWORDOFMIND := PREFIX + "swordman_swordofmind.skl"
const CHARGECRASH := PREFIX + "chargecrash.skl"
const FLASHCUT := PREFIX + "swordman_flashcut.skl"
const ILLUSION := PREFIX + "illusionslash.skl"
const DRAW := PREFIX + "momentaryslash.skl"
const CHARGE_EX := PREFIX + "chargecrashex.skl"
const METEOR := PREFIX + "swordman_meteorsword.skl"
const DRAW_EX := PREFIX + "momentaryslashex.skl"
const DRAW_CHARGE_AUDIO := "P_DRAWING_SWORD_LOOP"
const COMBO := PREFIX + "weaponcombo.skl"
const BACK_CUT := PREFIX + "backstepcutter.skl"
const HITBACK := PREFIX + "hitback.skl"
const MELEE_SKILLS: Array[String] = [
	FLOWMIND_ONE, FLOWMIND_TWO, FLOWMIND_THREE, HUNDREDSWORD, RAPIDMOVESLASH,
	SWORDOFMIND, CHARGECRASH, CHARGE_EX, METEOR, ILLUSION, COMBO, DRAW_EX,
	DRAW, HITBACK, BACK_CUT,
]

const SUPPORTED: Array[String] = [
	FLOWMIND, FLOWMIND_ONE, FLOWMIND_TWO, FLOWMIND_THREE, HUNDREDSWORD,
	RAPIDMOVESLASH, SWORDOFMIND, CHARGECRASH, BACK_CUT,
]
const BRANCHES: Array[String] = [FLOWMIND_ONE, FLOWMIND_TWO, FLOWMIND_THREE]

## 暴风式剑阵：源 hundredsword.nut 的抓取范围（中心 150 前方 / 半宽 240 / 半高 75 / 高度 300）。
## 工程适配：本项目是 2D 横版，没有 Z 轴自立高度，源里的 height=300 不参与筛选（只用 X/Y 平面）。
const ARRAY_CENTER_X := 150.0
const ARRAY_HALF_X := 240.0
const ARRAY_HALF_Y := 75.0
## hundredsword.nut 写入 20 步，ap_hundredsword.nut 在初始位置与阵心之间匀速插值。
const ARRAY_PULL_STEPS := 20.0
const ARRAY_LIFT_MS := 700.0
const ARRAY_LIFT_PX := 70.0
const ARRAY_FEET := Vector2(0, 47)
## 源 `ap_hundredsword.nut`：finish 状态帧 >1 时解除钉住；本项目 finish 帧 2 开始出原生大盒。
const HUNDRED_FINISH_FRAME := 2

## 暴风式连打：源 nut 的 150→800（%），5 级
const HUNDRED_SPEED_MIN := 1.5
const HUNDRED_SPEED_MAX := 8.0
const HUNDRED_SPEED_STEPS := 5
const HOLD_FRAME_MS := 3000.0
const TWO_ATTACK_OPEN_MS := 60.0
## 光剑道场录像，扣除镜头平移后，跃顶点约 +200px、落点约 +298px。
## Y 轴可控来自 SKL 说明，最大纵深是工程适配，未从无方向输入录像推定。
const LEAP_HEIGHT := 50.0
const LEAP_DEPTH := 50.0
const RISE_DROP_MS := 500.0
## 刺的画面自带身体前倾，镜头随角色根实际移动约 28px。
const STAB_DISTANCE := 28.0
const STAB_MS := 180.0
const RAPID_DASH_SPEED := 2000.0
const RAPID_DASH_ACCEL := -5000.0
const RAPID_DASH_MS := 300.0

## 破军升龙击：源 `.skl [static data] = [700, -1500, 300, 400]`（pvp 版末项 600）。
## 前三项与流心·刺/猛龙同构：突进速度 700 px/s / 加速度 -1500 px/s² / 时长 300ms → 积分 ≈142.5px。
## level property 将第 4 项 400 标为巨剑/钝器下捶的蓄力上限。
const CC_DASH_SPEED := 700.0
const CC_DASH_ACCEL := -1500.0
const CC_DASH_MS := 300.0

## 预热：只预解控制器接管的 6 项技能（65 轨道 / 131 帧唯一纹理）。
## 实测冷缓存约 +0.8s 生成耗时；把 13 项全解约 +3s，性价比不足，其余技能仍按首次施放现解。
const PREWARM_SKILLS: Array[String] = [
	"hundredsword", "flowmindone", "flowmindtwo", "flowmind",
	"flowmindthree", "rapidmoveslash", "backstepcutter",
]
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const ATK := "passiveobject/character/swordman/attackinfo/"
const FLASH_ATK := "passiveobject/script_sqr_nut_qq506807329/swordman/attackinfo/"
const MASTERY := {
	"ssword":"shortswordmastery", "katana":"blademastery", "hsword":"heavyswordmastery",
	"club":"bluntmastery", "beamsword":"lightswordmastery",
}
var _passive_rules: Dictionary
var _shadow_visual_ms := 0.0
var _shadow_attack_ms := 0.0
var _shadow_active := false
var _mind_cross := false
var _cross_pending := false
var _wave_play: int = -1
var _flash_targets: Array[HurtBox] = []
var _flash_area: HitBox
var _flash_facing: float
var _flash_distance: float = 0.0
var _flash_left: int = 0
var _flash_wait: float = 0.0
var _flash_background: Node2D
var _slash_tint_ms := -1.0
var _slash_white := false
var _mind_flash: Polygon2D
var _mind_flash_ms := 0.0
var _rain_left: int = 0
var _sky_left := 0
var _sky_wait := 0.0
var _sky_row: Array = []
var _sky_controlled: Dictionary = {}
var _rain_weapon := ""
var _rain_wait: float = 0.0
var _rain_center: Vector2
var _meteor_ms := 0.0
var _meteor_air := false
var _meteor_action := ""
var _meteor_held := false
var _meteor_marker: Node2D
var _skill_flash: Polygon2D
var _meteor_landing := false
var _meteor_focus := 0.0
var _meteor_power := 1.0

enum Phase {
	STANCE_START,
	STANCE,
	ONE,
	ONE_ADD,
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
	CC_DASH,
	CC_UPPER,
	CC_FINISH,
	BACK_CUT,
}

var phase: int = Phase.STANCE_START
var hundred_step: int = 0
var _armed_frame: int = -1
var _pending_branch: String = ""

var _array_targets: Array[Dictionary] = []
var _array_field: AttackObject
var _array_power: Array = []
var _array_lift_ms := 0.0
var _array_flash_ms := -1.0
var _array_center: Vector2 = Vector2.ZERO
const BLADES_PER_RING := 12
var _array_blades: Array[Node2D] = []
var _array_origin := Vector2.ZERO
var _array_facing := 1.0
var _finish_struck: bool = false

## 竖直抛物线
var _air: bool = false
var _air_elapsed_ms: float = 0.0
var _air_up_ms: float = 0.0
var _air_down_ms: float = 0.0
var _air_height: float = 0.0
var _air_start_z := 0.0
var _air_distance := Vector2.ZERO
var _leap_attacked := false
var _pending_land: bool = false
var _pending_finish: bool = false
var _deferred_hold_skip: bool = false

## 水平突进
var _dash: bool = false
var _dash_elapsed_ms: float = 0.0
var _dash_ms: float = 0.0
var _dash_speed: float = 0.0
var _dash_accel: float = 0.0

## 破空斩蓄力
var _charge_elapsed_ms: float = 0.0
var _crash_holding := false
var _hold_action: String = "skill_z"
var _released: bool = false

var illusion_swings: Array = []
var illusion_rate: float = 1.0
var _slash_cap: int
var _wave_hits: int
var _mind_targets: Array[HurtBox] = []
var _mind_area: HitBox
var _mind_wait := 0.0
var _mind_left := 0
var _mind_facing := 1.0
var _charge_weapon := ""
var _mind_weapon := ""
var _mind_power := 1.0
var _ex_facing := 1.0
var _ex_distance := 0.0
var _ex_origin_x := 0.0
var _ex_reach := 0.0
var _rapid_direction := 0.0
var draw_ex_ratio := 0.0
var _draw_charge_serial := -1
var _flow_armor_ms := 0.0
var _backstrike_protection_ms := 0.0
var _strike_hit_play := -1
var _strike_hits_left := 0
var _strike_gap_ms := 0.0
var _strike_wait_ms := 0.0
var _flow_shock := false

func flow_armor_active() -> bool:
	return _flow_armor_ms > 0.0 and has_limit()

func _limit_row() -> Array:
	var level := passive_level("swordman_stateoflimit")
	var rows: Array = _passive_rules.limit_levels
	return rows[mini(level, rows.size()) - 1] if level > 0 else []

## 流心三分支的起手都调用 248 第 1 列。架势本身不授予霸体，收招也不提前结束计时。
func _start_flow_armor() -> void:
	var row := _limit_row()
	_flow_armor_ms = float(row[1]) if not row.is_empty() else 0.0

## 以第一帧真实攻击盒为零点，不能靠重复播放动作制造连击。
## 次数按副本 level property，刺的特殊次数为 static[5]×2。间隔按静态表映射，
## 升的 45ms 也与光剑实测两次命中相符。持续帧的后续采样不会重播喊声和挥击声。
func _arm_strike_hits(anim: String) -> void:
	if _strike_hit_play == player._melee_play_id:
		return
	var weapon := player._get_weapon_type()
	var fast := weapon in ["beamsword", "katana"]
	var params: Dictionary
	var count := 1
	match anim:
		"chargecrashdash":
			params = _timeline(CHARGECRASH).dungeon
			count = int(params.hits)
		"rapidmoveslashmove1", "rapidmoveslashmove2":
			# 工程映射：短剑贴身实测先两击、约 140ms 后再一击。飓风独立，后续挥砍重采当前武器盒。
			params = _timeline(RAPIDMOVESLASH).dungeon
			count = int(params.hits)
		"flowmindone":
			params = _timeline(FLOWMIND_ONE).dungeon
			count = int(params.fast_hits if fast else params.hits)
		"flowmindthreeattack":
			params = _timeline(FLOWMIND_THREE).dungeon
			if fast:
				count = int(params.fast_hits)
		"flowmindtwoattack1", "flowmindtwoattack2":
			params = _timeline(FLOWMIND_TWO).dungeon
			if weapon in ["ssword", "katana"]:
				count = int(params.wide_hits)
			_flow_shock = weapon == "club"
		_:
			return
	_strike_hit_play = player._melee_play_id
	_strike_hits_left = count - 1
	_strike_gap_ms = float(params.interval_ms)
	_strike_wait_ms = _strike_gap_ms

func _advance_strike_hits(ms: float) -> void:
	if _strike_hits_left <= 0 or _strike_hit_play != player._melee_play_id:
		return
	_strike_wait_ms -= ms * player._anim_speed_normal
	while _strike_hits_left > 0 and _strike_wait_ms <= 0.0 and _strike_hit_play == player._melee_play_id:
		_strike_wait_ms += _strike_gap_ms
		_strike_hits_left -= 1
		player._attack_box_node().sample_next_pulse()

func _face(direction: float) -> void:
	if is_zero_approx(direction):
		return
	player.playable.facing_right = direction > 0.0
	player.animated_sprite.flip_h = direction < 0.0

## 第一帧就有攻击盒，必须在播放动画前切换朝向，不能等渲染下一帧再翻转。
func face_charge_ex(anim: String) -> void:
	_ex_distance = 0.0
	if anim == "chargecrashexshoulder":
		_ex_facing = player._facing_sign()
		_ex_origin_x = player.global_position.x
		_ex_reach = float(_timeline(CHARGE_EX).dungeon["static"][0])
	elif anim == "chargecrashexpick":
		# 靠墙时仅折返实际走过的路程，避免冲撞受阻却倒退完整一段。
		_ex_reach = maxf(0.0, (player.global_position.x - _ex_origin_x) * _ex_facing)
		_face(-_ex_facing)
	elif anim == "chargecrashexupper":
		_face(_ex_facing)

## 光剑左右录制中，肩撞和穿刺均先快后慢，在各自标志 1 前走完。
## 二次减速是实测拟合，进度取当前身体帧，保持与变速、顿帧、朝向同步。
func _advance_charge_ex(anim: String) -> void:
	var params: Dictionary = _timeline(CHARGE_EX).dungeon
	if not params.motion.has(anim):
		return
	var motion: Dictionary = params.motion[anim]
	var delays: Array = player._anim_clips_data[anim].delay
	var frame := player.animated_sprite.frame
	var elapsed := float(delays[frame]) * player.animated_sprite.frame_progress
	for i in frame:
		elapsed += float(delays[i])
	var distance: float
	if anim == "chargecrashexupper":
		var seconds := maxf(0.0, elapsed - float(motion.flag_ms)) * 0.001
		distance = float(params["static"][2]) * seconds + 0.5 * float(params["static"][3]) * seconds * seconds
	else:
		var remaining := 1.0 - minf(1.0, elapsed / float(motion.flag_ms))
		distance = _ex_reach * (1.0 - remaining * remaining)
	if distance > _ex_distance:
		player.playable.move_native_horizontal(player._facing_sign(), distance - _ex_distance)
		_ex_distance = distance

func _request_rapid() -> void:
	queued = true
	_rapid_direction = Input.get_axis("left", "right")

## 异常按命中前的状态计算。钝器这一击才造成的眩晕只能影响后续攻击。
func _flow_target_multiplier(target: HurtBox, feedback: Dictionary) -> float:
	if feedback.get("skill_key") not in [FLOWMIND_ONE, FLOWMIND_THREE]:
		return 1.0
	var actor := target.get_parent()
	if feedback.skill_key == FLOWMIND_ONE:
		if actor is BaseEnemy and actor.has_abnormal_status():
			var bonus := float(_timeline(FLOWMIND_ONE).dungeon.abnormal_pct)
			bonus += _tp_level(FLOWMIND_ONE) * float(_passive_rules.tp[FLOWMIND_ONE].abnormal_pct)
			return 1.0 + bonus * 0.01
	elif feedback.get("weapon") in ["club", "ssword", "hsword"]:
		var airborne: bool = (actor is BaseEnemy and actor.airborne_height > 0.0) \
			or (actor is BasePlayerCharacter and actor.jump_z > 0.0)
		if airborne:
			return 1.0 + float(_timeline(FLOWMIND_THREE).dungeon.airborne_pct) * 0.01
	return 1.0

func _on_melee_contact(target: Node, _damage: float, feedback: Dictionary) -> void:
	if not target is HurtBox or not target.get_parent() is BaseEnemy:
		return
	if feedback.get("skill_key") == CHARGE_EX and feedback.get("animation") == "chargecrashexshoulder":
		_try_charge_stun(target, randi_range(0, 999))
	elif feedback.get("skill_key") == FLOWMIND_ONE and feedback.get("animation") == "flowmindone" and feedback.get("weapon") == "club":
		_try_stab_stun(target, randi_range(0, 999))
	elif feedback.get("skill_key") in [COMBO, DRAW, RAPIDMOVESLASH]:
		_try_mastery_status(target, feedback.skill_key, str(feedback.get("weapon", "")), bool(player.get("_draw_follow_used")))

## 仅本体有效命中走精通。拔刀限追击，独立剑气和猛龙飓风不重复掷骰。
func _try_mastery_status(hurt: HurtBox, skill: String, weapon: String, follow: bool, roll: int = -1) -> void:
	if (skill == DRAW and not follow) or weapon != player._get_weapon_type():
		return
	var rules: Dictionary = _passive_rules.mastery_status.get(weapon, {})
	var rule: Dictionary = rules.get(skill.get_file().get_basename(), {})
	if rule.is_empty():
		return
	var learned := mastery_level()
	if learned < int(rule.min_level):
		return
	var row: Array = rule.levels[mini(learned, rule.levels.size()) - 1]
	if (randi_range(0, 999) if roll < 0 else roll) < int(row[0]):
		_apply_ailment(hurt, "lightning" if weapon == "beamsword" else "bleeding",
			int(row[1]), int(row[2]), float(row[3]))

func _try_charge_stun(hurt: HurtBox, roll: int) -> void:
	var row: Array = _timeline(CHARGE_EX).dungeon.levels[0]
	_apply_stun(hurt, roll, int(row[5]), int(row[6]), int(row[7]))

func _try_stab_stun(hurt: HurtBox, roll: int) -> void:
	var params: Dictionary = _timeline(FLOWMIND_ONE).dungeon
	var row: Array = params.levels[0]
	_apply_stun(hurt, roll, int(row[2]), int(row[3]), int(params.stun_ms))

func _apply_stun(hurt: HurtBox, roll: int, permille: int, level: int, duration_ms: int) -> void:
	var actor := hurt.get_parent() as BaseEnemy
	# 项目尚无异常抗性和等级差修正，先用副本首级的千分率、异常等级和持续毫秒。
	if not is_instance_valid(actor) or actor._dead or roll >= permille:
		return
	# 与破军斩龙击共用同一份 common/activestatus/animation/stun1、stun2。
	var tracks: Array = _timeline(CHARGE_EX).object_tracks.stun.duplicate(true)
	for track: Dictionary in tracks:
		track.lifetime_ms = duration_ms
	# 以实际受击形状上沿定位，兼容训练沙包与不同身高的怪物。
	actor.apply_stun(level, duration_ms, _attach_status(hurt, tracks, "stun"))

## 只在剑魂生效。配置为已学等级，武器奥义另按原生表的五个列号相加。
func passive_level(slug: String) -> int:
	if player.growtype_index != 1:
		return 0
	return maxi(0, int(player.config.get("passive_levels", {}).get(slug, 0)))

func mastery_level() -> int:
	var slug: String = MASTERY.get(player._get_weapon_type(), "")
	if slug.is_empty():
		return 0
	var bonus: Array = _passive_rules.mastery_bonus[slug]
	return mini(50, passive_level(slug) + int(bonus[mini(passive_level("weaponmasteryup"), bonus.size() - 1)]))

func has_limit() -> bool:
	return passive_level("swordman_stateoflimit") > 0

func _tp_level(id: String) -> int:
	var rule: Dictionary = _passive_rules.tp[id]
	return mini(int(rule.max_level), passive_level(rule.feature))

func _tp_attack(id: String) -> float:
	return 1.0 + _tp_level(id) * float(_passive_rules.tp[id].attack_pct) * 0.01

## 副本强化逆转反击：背击免伤与主动技能 CD 独立。项目沿用零 MP 和背击硬直内反击的规则。
func consume_backstrike_protection() -> bool:
	if _backstrike_protection_ms > 0.0 or _tp_level(HITBACK) == 0:
		return false
	_backstrike_protection_ms = float(_passive_rules.tp[HITBACK].protection_ms)
	return true

func draw_delay_ms() -> float:
	return _tp_level(DRAW) * float(_passive_rules.tp[DRAW].delay_ms)

## 神迹新生训练场 R 键录音中随按键起止。原声长 1172ms，足够覆盖最长 500ms 蓄力。
func start_draw_charge_sound() -> void:
	stop_draw_charge_sound()
	var manager := player._audio_manager()
	var events: Array = player._animation_audio_events.get(DRAW_CHARGE_AUDIO, [])
	if events.is_empty():
		push_warning("破空拔刀斩缺少蓄力声映射 " + DRAW_CHARGE_AUDIO)
		return
	var event: Dictionary = events.front()
	var stream := DnfRuntimeAssets.packed_sound_stream(event.npk, event.file, player._char_name)
	if manager and stream:
		_draw_charge_serial = manager.play_scoped_sfx(stream)

func stop_draw_charge_sound() -> void:
	if _draw_charge_serial < 0:
		return
	var manager := player._audio_manager()
	if manager:
		manager.stop_scoped_sfx(_draw_charge_serial)
	_draw_charge_serial = -1

func illusion_queue(animations: Array) -> Array:
	if animations.size() < 2:
		return animations
	illusion_swings = animations.slice(0, animations.size() - 1)
	var params: Dictionary = _timeline(ILLUSION).dungeon
	# 副本 level property 引用 static[1/2] 和 [25/26]；钝器实测与巨剑同为九次续斩喊声。
	var weapon := player._get_weapon_type()
	var counts: Array = params.by_weapon.get(weapon, params.basic)
	if weapon in ["beamsword", "katana"] and mastery_level() < 7:
		counts = params.basic
	var amount := int(counts[0])
	_slash_cap = int(counts[1])
	_wave_hits = int(params.wave[0])
	# 工程映射：实测光剑每刀约 74ms，共用一段连斩时长，收招保留原 ANI 速度。
	illusion_rate = float(amount) / illusion_swings.size()
	illusion_rate *= 1.0 + 0.01 * float(_passive_rules.illusion_tp_speed_pct) * _tp_level(ILLUSION)
	var sequence: Array = []
	for i in amount:
		sequence.append(illusion_swings[i % illusion_swings.size()])
	sequence.append(animations.back())
	return sequence

func illusion_segment_rate() -> float:
	# 工程映射：实录起手到首个续斩声约 42/85ms，后续约 74/135ms。
	# 只缩短第一段，保留完整帧序列、武器盒及收招原速。
	return illusion_rate * (2.0 if player._skill_anim_queue.size() == player._skill_anim_total else 1.0)

func _extend_illusion() -> void:
	if not Input.is_action_just_pressed("attack") or player.current_state != player.State.SkillActive:
		return
	if not str(player.animated_sprite.animation) in illusion_swings or player._skill_anim_total - 1 >= _slash_cap:
		return
	# 每次连按追加一刀，达到上限时使用表内最大剑气次数。原客户端按键阈值未确认。
	var index: int = (player._skill_anim_total - 1) % illusion_swings.size()
	player._skill_anim_queue.insert(player._skill_anim_queue.size() - 1, illusion_swings[index])
	player._skill_anim_total += 1
	if player._skill_anim_total - 1 == _slash_cap:
		_wave_hits = int(_timeline(ILLUSION).dungeon.wave[1])

## 独立对象由原身体帧触发，脱离本体后由自己的时钟同步画面和攻击判定。
func _timeline(id: String) -> Dictionary:
	return player._native_skill_timeline(EFFECTS_PATH).get("skills", {}).get(id, {})

## 独立对象按各自 ATK 取击退和浮空，缺列沿用身体技能默认值，显式零值保留。
## 0.5/0.2 为项目二维映射。以出手时朝向为准，延迟攻击不随玩家回头。
func _object_knockback(atk: String, direction: float) -> Vector2:
	var record: Dictionary = HitFeedback.data().attacks.get(atk, {})
	return Vector2(float(record.get("push_aside", 100)) * 0.5 * direction, -float(record.get("lift_up", 100)) * 0.2)

func _spawn(source: Dictionary, atk: String, point: Vector2, direction: float, delay_ms: float = 0.0) -> void:
	if source.is_empty():
		push_warning("剑魂独立攻击对象缺少定义：" + atk)
		return
	source.attacks = [{"source": atk, "knockback": _object_knockback(atk, direction)}]
	if source.has("lift_up"):
		source.attacks[0].knockback.y = -float(source.lift_up) * 0.2
	for track: Dictionary in source.get("tracks", []):
		track.flip_h_override = direction < 0.0
		track.object_space = true
	var obj := AttackObject.new()
	player.add_child(obj)
	if atk == FLASH_ATK + "flashcutcut.atk":
		# setup 会立即采样第 0 帧，命中监听必须先于 setup。
		obj.struck.connect(_mark_target)
	elif atk == FLASH_ATK + "swordofmindthirdphase.atk":
		obj.struck.connect(_mind_status.bind(_mind_weapon))
	elif atk == FLASH_ATK + "stateoflimitmeteorsword.atk":
		obj.struck.connect(_sky_contact.bind(player._get_weapon_type(), _sky_row, _sky_controlled))
	elif atk == FLASH_ATK + "meteorsword.atk" and _rain_weapon == "katana":
		obj.struck.connect(_rain_contact)
	obj.setup(player, source, point, direction, delay_ms)

func animation_started() -> void:
	if player.current_skill_data == null:
		return
	var anim := str(player.animated_sprite.animation)
	var id: String = player.current_skill_data.skill_id
	if id == COMBO:
		# attack.nut 67/1 巨剑风压，67/3、3、2 短剑剑气。独立对象按出生时的朝向结算。
		var combo := _timeline(COMBO)
		var event: Dictionary = combo.object_events.get(anim, {})
		if not event.is_empty():
			var source: Dictionary = combo.attack_objects[event.kind].duplicate(true)
			var facing := player._facing_sign()
			_spawn(source, source.source_atk, player.global_position + Vector2.RIGHT * float(event.x) * facing, facing)
	elif id == ILLUSION and player._skill_anim_queue.size() == player._skill_anim_total:
		player._emit_skill_audio_id("SM_HOANYOUNG_START")
		_shadow_active = has_limit()
		_shadow_visual_ms = 0.0
		_shadow_attack_ms = float(_passive_rules.limit_attack_ms)
		_tick_shadows(0.0)
	elif id == ILLUSION and anim == "illusionslashfinal":
		_shadow_active = false
	elif id == ILLUSION and anim in illusion_swings:
		# 起手有独立人声，连续挥击的随机喊声自第二刀起各播一次。
		player._emit_skill_audio_id("R_SM_HOANYOUNG")
	elif id == CHARGECRASH and anim == "chargecrashupper" and has_limit():
		# 248 子类型 2，原生偏移 (30, -1, 0)。
		var dir := player._facing_sign()
		_spawn(_timeline(id).attack_objects.limit_crash.duplicate(true), FLASH_ATK + "stateoflimitswordlasteffect.atk",
			player.global_position + Vector2(30 * dir, -1), dir)
	elif id == RAPIDMOVESLASH and anim.begins_with("rapidmoveslashready"):
		# 实测喊声先于突进音约 170~190ms，单按不补收招喊声。
		var voices: Array = _timeline(id).dungeon.voices
		var index := 0 if stage == 0 else (2 if stage + 2 >= player._skill_anim_total else 1)
		player._emit_skill_audio_id(voices[index].id)
	elif id == RAPIDMOVESLASH and anim.begins_with("rapidmoveslashmove") and has_limit():
		_limit_dragon()
	if id == SWORDOFMIND and anim == "swordofmindchargeattack":
		_clear_mind()
		var params: Dictionary = _timeline(id).dungeon
		_mind_weapon = _charge_weapon
		_mind_power = _mind_charge_ratio(_mind_weapon, _charge_elapsed_ms)
		_mind_wait = float(params.delay_ms)
		_mind_left = int(params.pulse_count) + int(params.bonus.get(_mind_weapon, 0)) + 1
		_mind_facing = player._facing_sign()
		_mind_cross = has_limit()
		_start_mind_flash("swordofmind_release")
	if id == FLASHCUT and anim == "flashcutready_body":
		_slash_tint_ms = 0.0
		_slash_white = false
	if id == FLASHCUT and anim == "flashcutatk_body":
		_clear_flash()
		_flash_distance = 0.0
		_flash_facing = player._facing_sign()
		CombatCamera.request(player, "flashcut_dash")
		_flash_background = spawn_skill_object(_timeline(id).object_tracks.background, _cut_screen_center())
		if is_instance_valid(_flash_background):
			_flash_background.tree_exiting.connect(_forget_cut_background.bind(_flash_background), CONNECT_ONE_SHOT)
		_spawn(_timeline(id).attack_objects.cut.duplicate(true), FLASH_ATK + "flashcutcut.atk",
			player.global_position, _flash_facing)
	if id == METEOR:
		_meteor_ms = 0.0
		if anim == "meteorswordstart":
			_rain_weapon = player._get_weapon_type()
			_meteor_power = 1.0
			_meteor_action = _find_hold_action(id)
			_meteor_held = Input.is_action_pressed(_meteor_action)
		elif anim == "meteorswordup":
			_meteor_air = true
			_rain_center = player.global_position
			CombatCamera.request(player, "meteorsword_takeoff")
			var blast: Dictionary = _timeline(id).attack_objects["27"].duplicate(true)
			blast.damage_multipliers = [_meteor_power]
			_spawn(blast, FLASH_ATK + "meteorswordsub.atk", _rain_center, player._facing_sign())
		elif anim == "meteorsworddrop":
			_rain_left = int(_timeline(id).dungeon.drop_count)
			_rain_wait = 150.0
			_sky_row = _limit_row()
			# 落剑对象可能晚于收招命中，保留其绑定的旧字典。
			_sky_controlled = {}
			_sky_left = int(_sky_row[8]) if not _sky_row.is_empty() else 0
			_sky_wait = 0.0
		elif anim == "meteorswordexplosion":
			CombatCamera.request(player, "meteorsword_landing")
			_set_skill_flash(Color.WHITE, 0.0)

func frame_changed() -> void:
	if player.current_state != player.State.SkillActive or player.current_skill_data == null:
		return
	var anim := str(player.animated_sprite.animation)
	var frame: int = player.animated_sprite.frame
	var id: String = player.current_skill_data.skill_id
	if id == BACK_CUT and anim == "basic_jumpattack":
		_back_cut_shock(frame)
	if id == COMBO and anim == "weaponcomboblunt4" and frame == int(_timeline(COMBO).dust_frame):
		spawn_skill_object(_timeline(COMBO).object_tracks.blunt_dust, player.global_position, player._facing_sign())
	if id == HUNDREDSWORD and anim == "hundredswordready":
		match frame:
			11: _show_sword_array()
			18: _start_array_field()
			19: _strike_array_field(true)
	if id == FLASHCUT and anim == "flashcutatk_body":
		_advance_cut()
	if id == FLASHCUT and frame == int(_timeline(id).dungeon.flags.get(anim, -1)):
		match anim:
			"flashcutready_body": CombatCamera.request(player, "flashcut_ready")
			"flashcutatk_body": CombatCamera.request(player, "flashcut_stop")
			"flashcutend_body":
				_slash_white = true
				_slash_tint_ms = 0.0
				_tick_slash_tint(0.0)
				if not _flash_targets.is_empty() and _flash_left == 0:
					_flash_left = int(_timeline(id).dungeon.pulse_count) + 1
					_flash_wait = 0.0
					_flash_area = HitBox.new()
					_flash_area.hit_resolved.connect(player._on_attack_landed)
					player.add_child(_flash_area)
	if _wave_play == player._melee_play_id:
		return
	if id == CHARGECRASH and anim == "chargecrashfinish" and player._get_weapon_type() == "club":
		var params: Dictionary = _timeline(id).dungeon
		if frame == int(params.impact_frame):
			_wave_play = player._melee_play_id
			var shock: Dictionary = _timeline(id).attack_objects.club_shock.duplicate(true)
			var facing := player._facing_sign()
			# 工程映射：下捶首次出现装备攻击盒时，另在落点生成独立的贴地冲击波。
			_spawn(shock, shock.source_atk, player.global_position + Vector2(float(params.impact_x) * facing, 47.0), facing)
	elif id == ILLUSION and anim == "illusionslashfinal" and frame == 5:
		_wave_play = player._melee_play_id
		_illusion_wave()
	elif id == DRAW_EX and anim == "momentaryslashex" and frame == 2:
		_wave_play = player._melee_play_id
		_draw_wave(_timeline(id).attack_objects.wave, ATK + "momentaryslashexwave.atk", draw_ex_ratio)
	elif id == DRAW and anim == "momentaryslash" and frame == 6 and player._get_weapon_type() == "ssword":
		_wave_play = player._melee_play_id
		var wave: Dictionary = _timeline(DRAW).attack_objects.short_wave
		if mastery_level() >= int(wave.mastery_min):
			_draw_wave(wave, wave.source_atk, 0.0)

func _draw_wave(template: Dictionary, attack: String, ratio: float) -> void:
	var source := template.duplicate(true)
	# 破空拔刀光剑贴身实测只命中一次。普通短剑拔刀在收刀时另起剑气，实测与本体相隔约 180ms。
	source.share_melee_hit = player.current_skill_data.skill_id == DRAW_EX
	# 工程映射：按训练场轻按和满蓄的弧顶、前沿拟合。OBJ 的 int data 300 没有时长单位。
	var expansion: Dictionary = source.expansion
	var duration := lerpf(expansion.hold_ms[0], expansion.hold_ms[1], ratio)
	source.size_rate = lerpf(expansion.initial_rate[0], expansion.initial_rate[1], ratio)
	source.frames[0].delay = duration
	for track: Dictionary in source.tracks:
		track.frames[0].delay = duration
		track.alpha_curve = [[duration, 255], [duration + float(track.frames[1].delay), 0]]
	source.motion_ms = duration
	_spawn(source, attack, player.global_position, player._facing_sign())

func _illusion_wave() -> void:
	var timeline := _timeline(ILLUSION)
	if player._get_weapon_type() == "club" and mastery_level() >= 7:
		# 钝器以地面冲击波代替飞行剑气，落点为工程映射。
		var facing := player._facing_sign()
		var limit := has_limit()
		_spawn(timeline.attack_objects.shock.duplicate(true), (FLASH_ATK if limit else ATK) + "illusionslashsub.atk",
			player.global_position + Vector2((180.0 if limit else 110.0) * facing, 47.0), facing)
		return
	var source: Dictionary = timeline.attack_objects.wave.duplicate(true)
	source.tracks = []
	for original: Dictionary in timeline.animations.illusionslashfinal:
		if not original.get("world", false):
			continue
		if not has_limit() and "/stateoflimit/" in str(original.ani):
			continue
		var track: Dictionary = original.duplicate(true)
		track.start_ms -= 250
		track.detached = false
		source.tracks.append(track)
	if source.tracks.is_empty():
		push_warning("幻影剑舞缺少剑气轨道")
		return
	# 动画循环与攻击频率分开。原机光剑连续命中相隔约 128ms，副本静态表限制攻击次数。
	var root: Dictionary = source.tracks.front()
	source.life_ms = float(root.lifetime_ms)
	# PVF 技能说明允许上下控制剑气。工程映射：出手瞬间锁定偏转，判定和画面共用对象位移。
	var velocity: float = float(root.travel[0]) * 1000.0 / source.life_ms
	var direction := Input.get_axis("up", "down")
	source.motion_velocity = [velocity, velocity * direction * float(timeline.dungeon.steer_ratio)]
	var cycle: float = 0.0
	for frame: Dictionary in source.frames:
		cycle += float(frame.delay)
	source.hit_interval_ms = timeline.dungeon.short_wave_interval_ms if player._get_weapon_type() == "ssword" else timeline.dungeon.wave_interval_ms
	source.max_pulses = _wave_hits
	# 工程映射：剑气与本体斩击分别取副本首级列，连按达到上限时切换到最大列。
	# 武器精通减幅只修正本体斩击，不传给独立剑气和极限境界残影。
	var power: Array = _passive_rules.tp[ILLUSION].power
	var max_wave := _wave_hits == int(timeline.dungeon.wave[1])
	source.damage_multipliers = [_tp_attack(ILLUSION) * float(power[2 if max_wave else 1]) / float(power[0])]
	var loop: Array = source.frames.duplicate()
	for i in range(1, ceili(source.life_ms / cycle)):
		source.frames.append_array(loop)
	var wave_atk := ATK + ("stateoflimitillusionslashwave.atk" if has_limit() else "illusionslashwave.atk")
	_spawn(source, wave_atk, player.global_position, player._facing_sign())

## 248/4。事件 0 立即播放一次纯残影，事件 1 的风刃有自己的 ANI 判定。
## 计时从起手开始，不随斩击动作重播。收招或被打断后不再生成新对象。
func _tick_shadows(ms: float) -> void:
	if not _shadow_active:
		return
	if player.current_state != player.State.SkillActive or player.current_skill_data == null \
			or player.current_skill_data.skill_id != ILLUSION or str(player.animated_sprite.animation) not in illusion_swings:
		_shadow_active = false
		return
	var timeline := _timeline(ILLUSION)
	_shadow_visual_ms -= ms
	_shadow_attack_ms -= ms
	while _shadow_visual_ms <= 0.0:
		spawn_skill_object(timeline.object_tracks.shadows.pick_random(), player.global_position + Vector2.UP, player._facing_sign())
		_shadow_visual_ms += float(_passive_rules.limit_visual_ms)
	while _shadow_attack_ms <= 0.0:
		_spawn(timeline.attack_objects.limit_wind.pick_random().duplicate(true), FLASH_ATK + "stateoflimitshadow.atk",
			player.global_position, player._facing_sign())
		_shadow_attack_ms += float(_passive_rules.limit_attack_ms)

## 248/3。状态 10 跟随突进，状态 11 在原地消散，沿用同一命中登记。
func _limit_dragon() -> void:
	var defs: Dictionary = _timeline(RAPIDMOVESLASH).attack_objects
	var source: Dictionary = defs.limit_dragon.duplicate(true)
	# 工程映射：跟随窗口取副本 static[4] 实际移动时长。避免消散前跟到下一次反向突进。
	var duration := RAPID_DASH_MS
	source.follow_dash_ms = duration
	for frame: Dictionary in source.frames:
		frame.delay = duration / source.frames.size()
	for track: Dictionary in source.tracks:
		var total := 0.0
		for frame: Dictionary in track.frames:
			total += float(frame.delay)
		for frame: Dictionary in track.frames:
			frame.delay = float(frame.delay) * duration / maxf(1.0, total)
	for original: Dictionary in defs.limit_vanish.tracks:
		var end: Dictionary = original.duplicate(true)
		end.start_ms += duration
		source.tracks.append(end)
	source.frames.append_array(defs.limit_vanish.frames)
	_spawn(source, FLASH_ATK + "stateoflimitspin.atk", player.global_position, player._facing_sign())

## 原脚本用屏幕中心 X 与角色脚下 Y，上移 70px。背景独立于瞬斩位移和攻击盒。
func _cut_screen_center() -> Vector2:
	var center := player.get_canvas_transform().affine_inverse() * player.get_viewport_rect().get_center()
	return Vector2(center.x, player.global_position.y + ARRAY_FEET.y - 70.0)

func _forget_cut_background(background: Node2D) -> void:
	if _flash_background == background:
		_flash_background = null

## 破空斩出刀与 234 状态 11 的暗场参数相同。十字可以在人物已收招或转入其他技能后触发。
func _start_mind_flash(event: String) -> void:
	CombatCamera.request(player, event)
	if not is_instance_valid(_mind_flash):
		_mind_flash = _new_stage_tint("SwordOfMindFlash")
	_mind_flash_ms = 300.0
	_tick_mind_flash(0.0)

func _tick_mind_flash(ms: float) -> void:
	if not is_instance_valid(_mind_flash):
		return
	_mind_flash_ms = maxf(0.0, _mind_flash_ms - ms)
	_mind_flash.global_transform = player.get_canvas_transform().affine_inverse()
	_mind_flash.color = Color(Color.BLACK, minf(1.0, _mind_flash_ms / 180.0) * 102.0 / 255.0)
	if _mind_flash_ms <= 0.0:
		_mind_flash.queue_free()
		_mind_flash = null

func _tick_slash_tint(ms: float) -> void:
	_tick_mind_flash(ms)
	if is_instance_valid(_flash_background):
		_flash_background.global_position = _cut_screen_center()
	if _slash_tint_ms < 0.0 or player.current_skill_data == null:
		return
	_slash_tint_ms += ms
	if not _slash_white:
		var fade := float(_timeline(FLASHCUT).dungeon.darken_ms)
		_tint_stage(Color.BLACK, minf(1.0, _slash_tint_ms / fade) * 130.0 / 255.0)
		return
	# 瞬斩末段白闪 50+300ms。
	var opacity := 1.0 - clampf((_slash_tint_ms - 50.0) / 300.0, 0.0, 1.0)
	_tint_stage(Color.WHITE, opacity * 240.0 / 255.0)
	if opacity <= 0.0:
		_slash_tint_ms = -1.0

func _advance_cut() -> void:
	# flashcut.nut：第 0、1 帧内走完等级数据 0 的 370px；以身体进度计，避免攻速影响距离。
	var frame: int = player.animated_sprite.frame
	var fraction: float = player.animated_sprite.frame_progress
	var params: Dictionary = _timeline(FLASHCUT).dungeon
	var delays: Array = params.dash_ms
	var duration := float(delays[0]) + float(delays[1])
	var t := float(delays[0]) * fraction if frame == 0 else (float(delays[0]) + float(delays[1]) * fraction if frame == 1 else duration)
	var distance := float(params.distance) * t / duration
	if distance > _flash_distance:
		player.playable.move_native_horizontal(_flash_facing, distance - _flash_distance)
		_flash_distance = distance

func _mark_target(target: Node) -> void:
	if target is HurtBox and not _flash_targets.has(target):
		_flash_targets.append(target)

func _flash_pulse() -> void:
	var last: bool = _flash_left == 1
	var source: String = FLASH_ATK + ("flashcutdelayattackfinish.atk" if last else "flashcutdelayattack.atk")
	var timeline := _timeline(FLASHCUT)
	# 236 的 ATK 14、55、56 分别取首击、追击、终结。项目首击按基础攻击折算。
	var power: Array = timeline.dungeon.power
	_flash_area.damage = player.stats.attack * float(power[2 if last else 1]) / float(power[0])
	_flash_area.feedback_snapshot = HitFeedback.for_player(player, "", source, true)
	_flash_area.feedback_snapshot.skill_key = FLASHCUT
	_flash_area.feedback_snapshot.facing = _flash_facing
	_flash_area.knockback = _object_knockback(source, _flash_facing)
	var sounded: bool = false
	for target: HurtBox in _flash_targets.duplicate():
		if not is_instance_valid(target) or target.is_queued_for_deletion() or not target.is_inside_tree():
			continue
		if target.owner_stats != null and target.owner_stats.hp <= 0:
			continue
		var tracks: Array = timeline.object_tracks[str(5 if last else randi_range(1, 4))]
		spawn_skill_object(tracks, target.global_position, _flash_facing)
		if not sounded:
			player._emit_skill_audio_id(timeline.hit_sound)
			sounded = true
		target.receive_hit(_flash_area, true)
		if _flash_left == 0:
			return
	_flash_left -= 1
	if _flash_left == 0:
		_clear_flash()

## swordofmind.nut 的 onAttack 只记录首击实际命中的目标。24370 的状态 10
## 在生成后 200ms 启动事件 0，之后每 120ms 送一次命中，计数归零改用 ATK 10。
func _mark_mind(target: Node, _damage: float) -> void:
	if _mind_left <= 0 or not target is HurtBox or _mind_targets.has(target):
		return
	if player.current_state != player.State.SkillActive or player.animated_sprite.animation != &"swordofmindchargeattack":
		return
	_mind_targets.append(target)
	spawn_skill_object(_timeline(SWORDOFMIND).object_tracks.newhit, target.global_position, _mind_facing)

func _clear_mind() -> void:
	_cross_pending = false
	_mind_cross = false
	_mind_targets.clear()
	_mind_left = 0
	if is_instance_valid(_mind_area):
		_mind_area.queue_free()
	_mind_area = null

## 巨剑只强化独立追击和爆炸。200ms 是加成达到上限的时间，蓄力上限仍为 1500ms。
func _mind_charge_ratio(weapon: String, ms: float) -> float:
	if weapon != "hsword":
		return 1.0
	var params: Dictionary = _timeline(SWORDOFMIND).dungeon
	var progress := clampf(ms / float(params.heavy_charge_ms), 0.0, 1.0)
	return 1.0 + floorf(progress * float(params.heavy_bonus_pct)) * 0.01

func _mind_status(target: Node, weapon: String, roll: int = -1) -> void:
	if not target is HurtBox:
		return
	var row: Array = _timeline(SWORDOFMIND).dungeon.status.get(weapon, [])
	if row.is_empty():
		return
	var chance := randi_range(0, 999) if roll < 0 else roll
	if weapon == "club":
		_apply_stun(target, chance, int(row[0]), int(row[1]), int(row[2]))
	elif chance < int(row[0]):
		# 234 状态传给 24370 的感电威力取 0.2，出血取 1.0。
		var light := weapon == "beamsword"
		_apply_ailment(target, "lightning" if light else "bleeding", int(row[1]), int(row[3]),
			floorf(float(row[2]) * (0.2 if light else 1.0)))

func _pull_mind_targets(ms: float) -> void:
	var params: Dictionary = _timeline(SWORDOFMIND).dungeon
	var center := player.global_position + ARRAY_FEET
	# sq_AttractToMe 的速度率按每千单位映射到像素，每秒最多移动 190 * 200/1000。
	var step := 190.0 * float(params.pull_rate) * 0.001 * ms * 0.001
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var actor := node as BaseEnemy
		if not is_instance_valid(actor) or actor.is_queued_for_deletion() or actor.is_in_group("training_targets"):
			continue
		if actor._dead or actor.stats == null or actor.stats.hp <= 0 or not is_instance_valid(actor.hurt_box):
			continue
		if not actor.hurt_box.monitorable or actor.hurt_box.is_invincible() or actor.global_position.distance_to(center) > float(params.pull_range):
			continue
		actor.global_position = actor.global_position.move_toward(center, step)

## 234 状态 11。选取剩余 HP 最高的存活标记者，十字自身按 cross_eff.ani 范围命中。
func _mind_cross_attack() -> void:
	var focus: HurtBox
	for target: HurtBox in _mind_targets:
		if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
			continue
		if target.owner_stats == null or target.owner_stats.hp <= 0:
			continue
		if focus == null or target.owner_stats.hp > focus.owner_stats.hp:
			focus = target
	if focus != null:
		# 原生取目标半高。工程映射到受击形状中心，不能用沙包在地面的 Area 原点。
		var shape := focus.get_node_or_null("CollisionShape2D") as CollisionShape2D
		var center := shape.global_position if shape != null else focus.global_position
		var timeline := _timeline(SWORDOFMIND)
		var cross: Dictionary = timeline.attack_objects.cross.duplicate(true)
		_start_mind_flash("swordofmind_cross")
		cross.damage_multipliers = [_mind_power * float(timeline.dungeon.power[1]) / float(timeline.dungeon.power[0])]
		_spawn(cross, FLASH_ATK + "swordofmindthirdphase.atk",
			center, _mind_facing)
	_clear_mind()

func _advance_mind(ms: float) -> void:
	if _mind_left <= 0 and not _cross_pending:
		return
	_mind_wait -= ms
	while (_mind_left > 0 or _cross_pending) and _mind_wait <= 0.0:
		if _cross_pending:
			_mind_cross_attack()
			return
		if _mind_targets.is_empty():
			_clear_mind()
			return
		if _mind_area == null:
			_mind_area = HitBox.new()
			_mind_area.hit_landed.connect(func(target: Node, _damage: float) -> void: _mind_status(target, _mind_weapon))
			_mind_area.hit_resolved.connect(player._on_attack_landed)
			player.add_child(_mind_area)
		var timeline := _timeline(SWORDOFMIND)
		var last := _mind_left == 1
		var power: Array = timeline.dungeon.power
		_mind_area.damage = player.stats.attack * _mind_power * (float(power[1]) / float(power[0]) if last else 1.0)
		var atk := FLASH_ATK + ("swordofmindexp.atk" if last else "swordofmind.atk")
		_mind_area.feedback_snapshot = HitFeedback.for_player(player, "", atk, true)
		_mind_area.feedback_snapshot.skill_key = SWORDOFMIND
		_mind_area.feedback_snapshot.facing = _mind_facing
		_mind_area.knockback = _object_knockback(atk, _mind_facing)
		var sounded := false
		for target: HurtBox in _mind_targets.duplicate():
			if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
				continue
			if target.owner_stats != null and target.owner_stats.hp <= 0:
				continue
			if last:
				spawn_skill_object(timeline.object_tracks.last_hit, target.global_position, _mind_facing)
				if not sounded:
					player._emit_skill_audio_id(timeline.dungeon.end_sound)
					sounded = true
			target.receive_hit(_mind_area, true)
			if _mind_left == 0:
				return
		_mind_wait += float(timeline.dungeon.interval_ms)
		_mind_left -= 1
		if _mind_left == 0:
			if _mind_cross:
				_cross_pending = true
			else:
				_clear_mind()

func _tick_objects(ms: float) -> void:
	_tick_slash_tint(ms)
	_tick_shadows(ms)
	_advance_mind(ms)
	var anim := str(player.animated_sprite.animation)
	if anim.begins_with("chargecrashex") and player.current_state == player.State.SkillActive:
		_advance_charge_ex(anim)
	if player.current_state == player.State.SkillActive and anim == "flashcutatk_body":
		_advance_cut()
	if _flash_left > 0:
		_flash_wait -= ms
		while _flash_left > 0 and _flash_wait <= 0.0:
			_flash_pulse()
			_flash_wait += 100.0
	if player.current_state == player.State.SkillActive and anim.begins_with("meteorsword"):
		_tick_meteor(anim, ms)

func clear_cast_presentation() -> void:
	_slash_tint_ms = -1.0
	if is_instance_valid(_flash_background):
		_flash_background.call("retire")
	_flash_background = null
	stop_draw_charge_sound()
	_clear_meteor_marker()
	_array_flash_ms = -1.0
	if is_instance_valid(_skill_flash):
		_skill_flash.hide()
		_skill_flash.queue_free()
		_skill_flash = null
	_meteor_focus = 0.0
	_meteor_landing = false
	_meteor_power = 1.0
	if _meteor_air:
		_meteor_air = false
		_land()
	_rain_left = 0
	_sky_left = 0
	_sky_row = []
	_meteor_held = false

func meteor_active() -> bool:
	return player.current_state == player.State.SkillActive and player.current_skill_data != null \
		and player.current_skill_data.skill_id == METEOR

func meteor_camera_offset_x() -> float:
	return (_rain_center.x - player.global_position.x) * _meteor_focus if _meteor_air else 0.0

func _clear_meteor_marker() -> void:
	if is_instance_valid(_meteor_marker):
		_meteor_marker.call("retire")
		_meteor_marker = null

## 原生 drawlayer bottom 在地形之上、角色之下。采用世界层，避免对 HUD 和角色整体染色。
func _set_skill_flash(tint: Color, elapsed: float) -> void:
	_tint_stage(tint, minf(1.0, elapsed / 50.0) * (150.0 / 255.0))

func _tint_stage(tint: Color, opacity: float, additive: bool = false) -> void:
	if not is_instance_valid(_skill_flash):
		_skill_flash = _new_stage_tint("SkillFlash")
	if additive and _skill_flash.material == null:
		var glow := CanvasItemMaterial.new()
		glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_skill_flash.material = glow
	elif not additive:
		_skill_flash.material = null
	_skill_flash.global_transform = player.get_canvas_transform().affine_inverse()
	_skill_flash.color = Color(tint, opacity)
	_skill_flash.visible = opacity > 0.0

func _aim_meteor(timeline: Dictionary, ms: float) -> void:
	if not is_instance_valid(_meteor_marker):
		_meteor_marker = spawn_skill_object(timeline.object_tracks.target, _rain_center, player._facing_sign())
		# 准星位于地面。独立对象不跟随升空的身体。
		for track: Dictionary in _meteor_marker.get("renderer").get("tracks"):
			track.sprite.z_index = 0
	var axis := Vector2(Input.get_axis("left", "right"), Input.get_axis("up", "down"))
	if not axis.is_zero_approx():
		var step: Vector2 = axis * float(timeline.dungeon.aim_step) * float(timeline.dungeon.aim_steps_per_sec) * ms * 0.001
		var scene: Node = player.get_parent().get_parent()
		if scene != null and scene.has_method("constrain_skill_target"):
			_rain_center = scene.call("constrain_skill_target", _rain_center, _rain_center + step)
		else:
			var screen: Rect2 = player.get_viewport_rect().grow(-40.0)
			var camera: Transform2D = player.get_canvas_transform()
			_rain_center = camera.affine_inverse() * (camera * (_rain_center + step)).clamp(screen.position, screen.end)
	_meteor_marker.global_position = _rain_center + Vector2.DOWN * 47.0

## 工程映射：与暴风式相同，保留项目单击基准，按 235 首级起跳冲击波换算各段比例。
## 天剑取 248 当前等级，不套用 235 的蓄力加成。
func _meteor_ratio(column: int) -> float:
	var row: Array = _timeline(METEOR).dungeon.levels[0]
	return _meteor_power * float(row[column]) / float(row[2])

func _apply_ailment(hurt: HurtBox, kind: String, level: int, duration_ms: int, power: float) -> void:
	var actor := hurt.get_parent() as BaseEnemy
	if not is_instance_valid(actor) or actor._dead or duration_ms <= 0:
		return
	var timeline := _timeline(METEOR)
	var tracks: Array = timeline.object_tracks[kind].duplicate(true)
	for track: Dictionary in tracks:
		track.lifetime_ms = duration_ms
	var interval := int(timeline.dungeon.bleed_interval_ms) if kind == "bleeding" else 0
	actor.ailments.apply(kind, level, duration_ms, power, player, _attach_status(hurt, tracks, kind), interval)

func _rain_contact(target: Node, roll: int = -1) -> void:
	if not target is HurtBox:
		return
	var row: Array = _timeline(METEOR).dungeon.levels[0]
	if (randi_range(0, 99) if roll < 0 else roll) < int(row[11]):
		_apply_ailment(target, "bleeding", int(row[12]), int(row[13]), float(row[14]))

func _sky_contact(target: Node, weapon: String, row: Array, controlled: Dictionary, roll: int = -1) -> void:
	if not target is HurtBox or row.is_empty():
		return
	var actor := target.get_parent() as BaseEnemy
	if not is_instance_valid(actor) or actor._dead:
		return
	# 24370/248 的 ATK53 强制硬直，不能被后续普通剑的短硬直覆盖。
	# 说明上限 10 个目标。工程映射按单次施放去重，仅限制硬直，不吞命中。
	var id := actor.get_instance_id()
	if controlled.has(id) or controlled.size() < 10:
		controlled[id] = true
		actor.force_hit_stun(int(row[9]))
	var chance := randi_range(0, 99) if roll < 0 else roll
	match weapon:
		"ssword":
			if chance < int(row[11]):
				_apply_ailment(target, "hold", 85, int(row[12]), 0.0)
		"club":
			_apply_stun(target, chance * 10, int(row[13]) * 10, 85, int(row[14]))
		"katana", "beamsword":
			# ap_meteorsword_stateoflimit.nut 的两条分支均实际读取 16~18。
			if chance < int(row[16]):
				_apply_ailment(target, "bleeding" if weapon == "katana" else "lightning",
					85, int(row[17]), float(row[18]))

## ap_meteorsword_stateoflimit：快捷栏施放后，只在落剑事件期间接受普攻追加。
## 248/6 的下落没有攻击盒，300ms 落地切换剑身。钝器、光剑随后另生 248/7。
func _tick_sky_sword(timeline: Dictionary, ms: float) -> void:
	if _sky_left <= 0 or _rain_left <= 0:
		return
	_sky_wait -= ms
	if _sky_wait > 0.0 or not Input.is_action_just_pressed("attack"):
		return
	var weapon := player._get_weapon_type()
	var defs: Dictionary = timeline.attack_objects
	if not defs.sky_swords.has(weapon):
		return
	var params: Dictionary = timeline.dungeon
	_sky_wait = float(params.drop_count) * float(params.interval_ms) / float(_sky_row[8])
	_sky_left -= 1
	var point := _rain_center + Vector2.RIGHT * Input.get_axis("left", "right") * float(params.sky_offset)
	var facing := player._facing_sign()
	var fall := float(params.sky_fall_ms)
	var source: Dictionary = defs.sky_swords[weapon].duplicate(true)
	var base := float(params.levels[0][2])
	var power := float(_sky_row[7]) + (float(_sky_row[10]) if weapon == "hsword" else 0.0)
	source.damage_multipliers = [power / base]
	source.frames.push_front({"delay":fall, "attack_box":[]})
	source.motion_velocity = [0.0, 1000000.0 / fall]
	source.motion_ms = fall
	source.tracks.append_array(timeline.object_tracks.sky_impact.duplicate(true))
	for track: Dictionary in source.tracks:
		track.start_ms += fall
	for track: Dictionary in source.flight:
		track.lifetime_ms = fall
		source.tracks.append(track)
	source.erase("flight")
	_spawn(source, FLASH_ATK + "stateoflimitmeteorsword.atk", point + Vector2.UP * 1000.0, facing)
	if defs.sky_shock.has(weapon):
		var shock: Dictionary = defs.sky_shock[weapon].duplicate(true)
		shock.damage_multipliers = [float(_sky_row[15 if weapon == "club" else 22]) / base]
		_spawn(shock, FLASH_ATK + "stateoflimitmeteorswordshockwave.atk",
			point, facing, fall)

## meteorsword.nut：状态 3 升空与瞄准，状态 4 切换镜头、投剑和落下。
## 投剑期间镜头在中点停留，末剑后再移向落点。角色只在下降开始时改变地面坐标。
func _tick_meteor(anim: String, ms: float) -> void:
	var timeline := _timeline(METEOR)
	var params: Dictionary = timeline.dungeon
	_meteor_ms += ms
	if anim == "meteorswordstart":
		if not _meteor_held or not Input.is_action_pressed(_meteor_action):
			player._skill_anim_queue.erase("meteorswordcharge")
			player._skill_anim_queue.erase("meteorswordchargefinish")
		return
	if anim == "meteorswordcharge":
		_meteor_power = 1.0 + float(params.charge_bonus_pct) * 0.01 * minf(1.0, _meteor_ms / float(params.charge_ms))
		if not _meteor_held or not Input.is_action_pressed(_meteor_action):
			player._skill_anim_queue.erase("meteorswordchargefinish")
		elif _meteor_ms < float(params.charge_ms):
			return
		player._on_anim_finished(player.State.SkillActive)
		return
	if anim == "meteorswordchargefinish":
		# 235 的状态 2 在松键时也可直接跳到状态 3，持续按住才等动作播完。
		if not _meteor_held or not Input.is_action_pressed(_meteor_action):
			player._on_anim_finished(player.State.SkillActive)
		return
	if anim == "meteorswordup":
		player.jump_z = 1000.0 * minf(1.0, _meteor_ms / 150.0)
		_apply_air_visual()
		if _meteor_ms >= 150.0:
			var aim_time := minf(_meteor_ms, 150.0 + float(params.aim_ms)) - maxf(150.0, _meteor_ms - ms)
			_aim_meteor(timeline, maxf(0.0, aim_time))
		if _meteor_ms >= 150.0 + float(params.aim_ms):
			player._on_anim_finished(player.State.SkillActive)
		return
	if anim == "meteorswordexplosion":
		if _meteor_ms < 150.0:
			_set_skill_flash(Color.WHITE, _meteor_ms)
		elif is_instance_valid(_skill_flash):
			_skill_flash.hide()
		return
	if anim != "meteorsworddrop":
		return
	_set_skill_flash(Color.BLACK, _meteor_ms)
	_meteor_focus = minf(0.5, _meteor_ms / 300.0)
	if _meteor_ms >= 150.0:
		_clear_meteor_marker()
		_tick_sky_sword(timeline, ms)
	_rain_wait -= ms
	# 原机 time event 的调度差按三次黑场到白闪拟合。天剑的输入计时仍取原始表值。
	var rain_interval := float(params.interval_ms) + float(params.rain_tick_extra_ms)
	while _rain_left > 0 and _rain_wait <= 0.0:
		var rx := int(params.radius_x)
		var ry := int(params.radius_y)
		var offset := Vector2(randi_range(-rx, rx), randi_range(-ry, ry))
		var source: Dictionary = timeline.attack_objects[str(randi_range(20, 26))].duplicate(true)
		source.damage_multipliers = [_meteor_ratio(5)]
		# 235/2 在 Z=1000 创建。按首帧时长下落，后续音效、判定和地裂层都在落点采样。
		_spawn(source, FLASH_ATK + "meteorsword.atk",
			_rain_center + offset + Vector2.UP * 1000.0, player._facing_sign())
		_rain_left -= 1
		_rain_wait += rain_interval
	if _rain_left == 0:
		var descent := -_rain_wait + rain_interval - 150.0
		_meteor_focus = clampf(1.0 + descent / 300.0, 0.5, 1.0)
		if descent >= 0.0 and not _meteor_landing:
			_meteor_landing = true
			player.global_position = _rain_center
		player.jump_z = 1000.0 * (1.0 - clampf(descent / 150.0, 0.0, 1.0))
		_apply_air_visual()
		if descent >= 150.0:
			_meteor_air = false
			_land()
			player._on_anim_finished(player.State.SkillActive)

func holding_rain() -> bool:
	return _meteor_air and player.current_state == player.State.SkillActive

func _clear_flash() -> void:
	_flash_targets.clear()
	_flash_left = 0
	if is_instance_valid(_flash_area):
		_flash_area.queue_free()
	_flash_area = null

func clear_world_objects() -> void:
	_tick_mind_flash(_mind_flash_ms)
	_flow_armor_ms = 0.0
	_strike_hits_left = 0
	_flow_shock = false
	_shadow_active = false
	_clear_mind()
	_clear_flash()
	clear_cast_presentation()

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	_passive_rules = player._native_skill_timeline(EFFECTS_PATH).swordsoul_passives
	_prepare_resources()
	owner_player.tree_exiting.connect(_release_sword_array)
	owner_player.tree_exiting.connect(stop_draw_charge_sound)
	owner_player._attack_box_node().hit_landed.connect(_mark_mind)
	owner_player._attack_box_node().target_multiplier = _flow_target_multiplier
	owner_player._attack_box_node().hit_resolved.connect(_on_melee_contact)

# ============================================================================
# 预热（转职技能首次施放不现场解 IMG/音频）
# ============================================================================

func _prepare_resources() -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var tracks: Array = []
	var sounds: Dictionary = {DRAW_CHARGE_AUDIO: true}
	var skills: Dictionary = timeline.get("skills", {})
	for slug: String in PREWARM_SKILLS:
		var node: Dictionary = skills.get(PREFIX + slug + ".skl", {})
		if node.is_empty():
			continue
		_collect_tracks(node.get("animations", {}), tracks)
		_collect_audio_events(node, sounds)
	_collect_tracks(skills[COMBO].animations, tracks)
	_collect_tracks(skills[COMBO].variant_animations, tracks)
	for id: String in [BACK_CUT, COMBO, METEOR, FLASHCUT, DRAW, DRAW_EX, SWORDOFMIND, HUNDREDSWORD, CHARGECRASH, CHARGE_EX, RAPIDMOVESLASH, ILLUSION, FLOWMIND_TWO]:
		_collect_tracks(skills.get(id, {}).get("attack_objects", {}), tracks)
		_collect_tracks(skills.get(id, {}).get("object_tracks", {}), tracks)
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

func in_flow_stance() -> bool:
	return active and phase in [Phase.STANCE_START, Phase.STANCE]

func can_back_cut() -> bool:
	return not active and player.growtype_index == 1 and player.current_state == player.State.Backstep \
		and player.is_backstepping and player.is_jumping and not player.skill_playing

func _start_back_cut(skill: SkillData) -> void:
	phase = Phase.BACK_CUT
	_enter_skill_active(skill)
	# backstep.nut 状态 49：248/1 独立生成在地面 Y-1，沿出刀方向运动，不跟随后跳或落地回收。
	if has_limit():
		var wave: Dictionary = _timeline(BACK_CUT).attack_objects.wave.duplicate(true)
		wave.damage_multipliers = [float(_limit_row()[0]) * 0.01]
		_spawn(wave, wave.source_atk, player.global_position + ARRAY_FEET + Vector2.UP, player._facing_sign())
	player.skill_used.emit(key)

func _back_cut_shock(frame: int) -> void:
	var timeline := _timeline(BACK_CUT)
	var rules: Dictionary = timeline.dungeon
	if queued or frame != int(rules.blunt_frame) or player._get_weapon_type() != "club":
		return
	var level := mastery_level()
	if level < int(rules.blunt_level):
		return
	queued = true
	# 工程映射：首个有效斩击帧，在身体攻击盒中心对应的地面生成精通冲击波。
	var row: Array = rules.blunt_rows[mini(level, rules.blunt_rows.size()) - 1]
	var shock: Dictionary = timeline.attack_objects.club.duplicate(true)
	shock.fixed_damage = float(row[1])
	shock.lift_up = float(row[0])
	var direction := player._facing_sign()
	var at := player.global_position + ARRAY_FEET + Vector2(direction * float(rules.blunt_offset), 0)
	_spawn(shock, shock.source_atk, at, direction)

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if skill.skill_id == BACK_CUT:
		if can_back_cut() and _check_and_pay(skill):
			_start_back_cut(skill)
		return true
	if active:
		if phase == Phase.RAPID and skill.skill_id == RAPIDMOVESLASH:
			_request_rapid()
			return true
		# 暴风式施放中再按技能键 = 加速一级（nut: 150→800）
		if skill.skill_id == HUNDREDSWORD and phase == Phase.HUNDRED:
			_bump_hundred()
			return true
		# 道场同一快捷键再次按下即收势，不重复施放、扣费或触发起手声。
		if phase == Phase.STANCE and skill.skill_id == FLOWMIND:
			finish()
			return true
		if in_flow_stance() and BRANCHES.has(skill.skill_id):
			if phase == Phase.STANCE_START:
				if _pending_branch.is_empty():
					_pending_branch = skill.skill_id
			elif _check_and_pay(skill, true):
				_enter_branch(skill)
			return true
		# flowmindtwo.nut 的 0/1 子状态可调用 109，传给状态64的 tick=0 直接转入上斩。
		if _can_chain_rise() and skill.skill_id == FLOWMIND_THREE:
			if _check_and_pay(skill):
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
	if skill.skill_id == SWORDOFMIND:
		_charge_weapon = player._get_weapon_type()
		# SkillData 每次施放独立构建。播放首帧前就选中短剑吸附姿势。
		skill.animation_names[0] = _mind_charge_anim()
	player.velocity = Vector2.ZERO
	_enter_skill_active(skill)
	_enter_phase(_initial_phase(skill.skill_id), true)
	player.skill_used.emit(key)
	return true

func _reset_runtime(skill: SkillData) -> void:
	_pending_branch = ""
	hundred_step = 0
	_finish_struck = false
	_armed_frame = Engine.get_process_frames()
	_air = false
	_air_elapsed_ms = 0.0
	_pending_land = false
	_pending_finish = false
	_dash = false
	_dash_elapsed_ms = 0.0
	_charge_elapsed_ms = 0.0
	_crash_holding = false
	_released = false
	_hold_action = _find_hold_action(skill.skill_id)

func _mind_charge_anim() -> String:
	return "swordofmindchargeattract" if _charge_weapon == "ssword" else "swordofmindcharge"

func _initial_phase(skill_key: String) -> int:
	match skill_key:
		FLOWMIND: return Phase.STANCE_START
		FLOWMIND_ONE: return Phase.ONE
		FLOWMIND_TWO: return Phase.TWO_JUMP
		FLOWMIND_THREE: return Phase.THREE_READY
		HUNDREDSWORD: return Phase.HUNDRED
		RAPIDMOVESLASH: return Phase.RAPID
		SWORDOFMIND: return Phase.SWORD_CHARGE
		CHARGECRASH: return Phase.CC_DASH
	return Phase.ONE

func _can_chain_rise() -> bool:
	return key == FLOWMIND_TWO and _air and phase in [Phase.TWO_JUMP, Phase.TWO_ATK1, Phase.TWO_ATK2]

func _enter_branch(skill: SkillData) -> void:
	var air_rise := skill.skill_id == FLOWMIND_THREE and _can_chain_rise()
	key = skill.skill_id
	stage = 0
	elapsed_ms = 0.0
	queued = false
	_armed_frame = Engine.get_process_frames()
	player.current_skill_data = skill
	# 已在 SkillActive 中，必须自己重播身体动画（不像 begin 那样有 _change_state 代劳）。
	if air_rise:
		_flow_shock = false
		_strike_hits_left = 0
		_start_flow_armor()
		_enter_phase(Phase.THREE_ATTACK)
	else:
		_enter_phase(_initial_phase(key))
	player.skill_used.emit(key)

## 装载当前阶段的身体动画队列；first=true 表示刚刚 _change_state 已经播过首段，不重复 play。
func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	_pending_land = false
	_pending_finish = false
	_deferred_hold_skip = false
	_set_phase_queue(target)
	if not first:
		player._play_animation(player.State.SkillActive)
	if target == Phase.THREE_ATTACK and str(player.animated_sprite.animation) == "flowmindthreeattack":
		# 工程控制映射：源首帧是带攻击盒的 10000ms 控制姿势，保持到浮空顶点，
		# 再进入 20ms 尾帧；不能按一次 process 就跳过，否则判定只剩一帧且随帧率变化。
		_deferred_hold_skip = true
	else:
		_skip_leading_hold()
	if target == Phase.CC_FINISH:
		# 源 ANI 的前 3 帧同姿势，首帧有 65534 控制标记。蓄力期间停留在首帧，释放才播放刀光。
		_crash_holding = true
		_charge_elapsed_ms = 0.0
	else:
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
		Phase.ONE_ADD: names = ["flowmindoneadd"]
		Phase.TWO_JUMP: names = ["flowmindtwojump"]
		Phase.TWO_LAND: names = ["flowmindtwolanding"]
		Phase.TWO_ATK1: names = ["flowmindtwoattack1"]
		Phase.TWO_ATK2: names = ["flowmindtwoattack2"]
		Phase.THREE_READY: names = ["flowmindthreeready"]
		Phase.THREE_ATTACK: names = ["flowmindthreeattack"]
		Phase.HUNDRED:
			# 副本说明为 12 把浮空、12 把落地，实测 24 次挥砍。五套动作是变体。
			names = ["hundredswordready"]
			for i in BLADES_PER_RING * 2:
				var variant := str(i % 5 + 1)
				names.append("hundredswordmoveready" + variant)
				names.append("hundredswordmoveslash" + variant)
			names.append("hundredswordfinish")
		Phase.RAPID:
			# 轻按一段，续按才推进。普通段用下斩，达到上限的末段才用浮空上斩。
			var rapid: Dictionary = _timeline(RAPIDMOVESLASH).dungeon
			var cap := int(rapid.max_dashes)
			if player._get_weapon_type() == "ssword" and mastery_level() >= int(rapid.mastery_min):
				cap += int(rapid.extra_dashes)
			for i in cap:
				var suffix := "2" if i == cap - 1 else "1"
				names.append("rapidmoveslashready" + suffix)
				names.append("rapidmoveslashmove" + suffix)
		Phase.SWORD_CHARGE:
			names = [_mind_charge_anim()]
		Phase.SWORD_ATTACK:
			names = ["swordofmindchargeattack"]
		Phase.CC_DASH:
			names = ["chargecrashdash"]
		Phase.CC_UPPER:
			names = ["chargecrashupper"]
		Phase.CC_FINISH:
			names = ["chargecrashfinish"]
	player._skill_anim_queue.assign(names)
	player._skill_anim_total = names.size()
	player._skill_combo_step = stage

## 阶段起步动作：跃/升起跳、刺与猛龙突进。
func _on_phase_started(target: int) -> void:
	if target in [Phase.ONE, Phase.TWO_JUMP, Phase.THREE_READY]:
		_start_flow_armor()
	match target:
		Phase.ONE:
			_start_dash(2.0 * STAB_DISTANCE * 1000.0 / STAB_MS, -2.0 * STAB_DISTANCE * 1000000.0 / (STAB_MS * STAB_MS), STAB_MS)
		Phase.TWO_JUMP:
			var leap: Array = _timeline(FLOWMIND_TWO).dungeon["static"]
			_leap_attacked = false
			_start_air(LEAP_HEIGHT, float(leap[0]), float(leap[4]), Vector2(leap[1], leap[5]))
		Phase.TWO_ATK1, Phase.TWO_ATK2:
			_leap_attacked = true
		Phase.THREE_ATTACK:
			# 光剑峰值 180px、前进约 45px。巨剑降低跳跃高度已见技能说明，60% 按第8列映射。
			var rise: Array = _timeline(FLOWMIND_THREE).dungeon["static"]
			var scale := float(rise[8]) * 0.01 if player._get_weapon_type() == "hsword" else 1.0
			_start_air(float(rise[0]) * scale, float(rise[1]), RISE_DROP_MS, Vector2(rise[2], 0))
		# 猛龙起手由 _enter_skill_active 与 _enter_phase 各自负责身体和特效。
		Phase.HUNDRED:
			_array_origin = player.visual_root.position
			_array_facing = player._facing_sign()
			_grab_sword_array()
		Phase.SWORD_CHARGE:
			_charge_elapsed_ms = 0.0
			_released = false
			var mind := _timeline(SWORDOFMIND)
			player._emit_skill_audio_id(mind.dungeon.cast_audio.id)
			spawn_skill_object(mind.object_tracks.charge_spin_eff, player.global_position + ARRAY_FEET, player._facing_sign())
		Phase.CC_DASH:
			# 破军升龙击突进：源 static data [700, -1500, 300]（积分 ≈142.5px）。
			_start_dash(CC_DASH_SPEED, CC_DASH_ACCEL, CC_DASH_MS)
			# 首次进入 SkillActive 会先播帧 0 再设置阶段，不能从第 1 帧才开始计时。
			_arm_strike_hits("chargecrashdash")

## 源 hundredsword.nut：进入状态时抓取身前 150px、±240/±75、高度 300 内的可抓目标。
func _grab_sword_array() -> void:
	_array_targets.clear()
	_array_lift_ms = 0.0
	_array_flash_ms = -1.0
	# 未接主动技加点，按副本第一行三列相对值映射，以普通阵斩为 1 倍项目攻击力。
	_array_power = _timeline(HUNDREDSWORD).dungeon.power_by_level[0]
	var facing: float = player._facing_sign()
	_array_center = player.global_position + Vector2(facing * ARRAY_CENTER_X, 0.0)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(node) or not node is BaseEnemy or node.is_queued_for_deletion():
			continue
		var actor := node as BaseEnemy
		# 固定沙包可被地阵正常命中，不挂抓取。怪物的根在脚底。
		if actor.is_in_group("training_targets") or actor._dead or actor.stats == null or actor.stats.hp <= 0.0:
			continue
		if not is_instance_valid(actor.hurt_box) or actor.hurt_box.is_invincible() or not actor.hurt_box.monitorable:
			continue
		var delta: Vector2 = actor.global_position - (_array_center + ARRAY_FEET)
		if absf(delta.x) > ARRAY_HALF_X or absf(delta.y) > ARRAY_HALF_Y:
			continue
		_array_targets.append({"actor": actor, "start": actor.global_position, "hits": 0,
			"offset": actor.animated_sprite.offset, "height": actor.airborne_height, "physics": actor.is_physics_processing(),
			"ai": is_instance_valid(actor.ai_state_machine) and actor.ai_state_machine.is_processing()})
		actor.set_physics_process(false)
		if is_instance_valid(actor.ai_state_machine):
			actor.ai_state_machine.set_process(false)
		if is_instance_valid(actor.hit_box):
			actor.hit_box.set_attack_segment(false, "")

## ap_hundredsword.nut 以时间控制 Z，而平面位置只在阵心对象实际命中后改变。
## 二维工程映射：只抬升精灵，受击盒保持在行走轴，不能把浮空量当作纵向位移。
func _advance_array_hold(ms: float) -> void:
	# 道场录像固定背景区域的亮度变化。斩击约100ms加色，终结先压暗再闪白。
	if _array_flash_ms >= 0.0:
		_array_flash_ms += ms
		if _finish_struck:
			var strength := minf(_array_flash_ms / 60.0, (240.0 - _array_flash_ms) / 180.0)
			_tint_stage(Color.WHITE, maxf(0.0, strength) * 0.5)
		elif player.animated_sprite.animation == &"hundredswordfinish":
			_tint_stage(Color.BLACK, minf(1.0, _array_flash_ms / 200.0) * 0.48)
		else:
			var pulse := maxf(0.0, 1.0 - absf(_array_flash_ms - 50.0) / 50.0)
			_tint_stage(Color.WHITE, pulse * (50.0 / 255.0), true)
	_array_lift_ms = minf(_array_lift_ms + ms, ARRAY_LIFT_MS)
	for entry: Dictionary in _array_targets:
		if is_instance_valid(entry.actor) and is_instance_valid(entry.actor.animated_sprite):
			var lift := ARRAY_LIFT_PX * _array_lift_ms / ARRAY_LIFT_MS
			entry.actor.airborne_height = float(entry.height) + lift
			entry.actor.animated_sprite.offset = Vector2(entry.offset) + Vector2.UP * lift
	if is_instance_valid(_array_field) and _array_field.frame_index == 0:
		var drive_ms := float(_array_field.frames[0].delay)
		_array_field.update_at(minf(drive_ms - 0.001, _array_field.age_ms + ms))

func _start_array_field() -> void:
	if is_instance_valid(_array_field):
		return
	var source: Dictionary = _timeline(HUNDREDSWORD).attack_objects.array.duplicate(true)
	source.damage_multipliers = [float(_array_power[0]) / float(_array_power[1])]
	_array_field = AttackObject.new()
	player.add_child(_array_field)
	_array_field.struck.connect(_pull_sword_array)
	_array_field.setup(player, source, _array_center + ARRAY_FEET, _array_facing)
	# 末帧由地阵状态持有，不让独立对象的自动时钟在 101ms 销毁。
	_array_field.set_process(false)
	_array_field.hit_box.knockback = Vector2(float(source.push) * 0.5 * _array_facing, -float(source.lift) * 0.2)
	for track: Dictionary in _array_field.renderer.get("tracks"):
		track.sprite.z_index = 0

func _strike_array_field(insert: bool) -> void:
	if not is_instance_valid(_array_field) or _array_field.finished:
		return
	var area: HitBox = _array_field.hit_box
	if insert:
		if _array_field.frame_index != 0:
			return
		_array_field.update_at(float(_array_field.frames[0].delay))
	else:
		area.damage = player.stats.attack
		area.set_attack_segment(true, "array:%d" % stage)
		area.sample_attack_segment()
	# 同一帧刚被搬动的怪物可能尚未进入物理空间索引，补查仍须通过原盒和本段去重。
	_sample_held_targets(area)
	area.set_attack_segment(false, "")

func _sample_held_targets(area: HitBox) -> void:
	for entry: Dictionary in _array_targets.duplicate():
		if is_instance_valid(entry.actor) and not entry.actor._dead and is_instance_valid(entry.actor.hurt_box):
			entry.actor.hurt_box.receive_hit(area)

## 阵型与取剑顺序为道场画面的工程映射。显示层沿剑阵移动，玩家碰撞根不瞬移。
func _blade_point(index: int) -> Vector2:
	var ground := index % 2 == 1
	var angle := TAU * float(index >> 1) / BLADES_PER_RING + (PI if ground else 0.0)
	var radius := Vector2(240.0 * _array_facing, 75.0)
	return _array_center + Vector2(0.0, 47.0 if ground else -136.0) + Vector2.from_angle(angle) * radius

func _show_sword_array() -> void:
	if not _array_blades.is_empty():
		return
	var tracks: Dictionary = _timeline(HUNDREDSWORD).object_tracks
	for i in BLADES_PER_RING * 2:
		var suffix := str(1 + (i >> 1) % 2)
		var ground := i % 2 == 1
		var defs: Array = tracks[("swordland" if ground else "swordair") + suffix].duplicate(true)
		defs.append_array(tracks["swordlandglow" + suffix if ground else "swordairglow"].duplicate(true))
		for track: Dictionary in defs:
			track.start_ms += (i >> 1) * 35 + (850 if ground else 0)
		_array_blades.append(spawn_skill_object(defs, _blade_point(i), _array_facing))

func _move_sword_array() -> void:
	var anim := str(player._skill_anim_queue[stage])
	if anim == "hundredswordfinish":
		_array_flash_ms = 0.0
		_retire_array_field(true)
		player.visual_root.position = _array_origin
		return
	var index := (stage - 1) >> 1
	var point := _blade_point(index)
	var other := _blade_point(index ^ 1)
	if stage % 2 == 1:
		player.visual_root.position = _array_origin + point - player.global_position - Vector2(0.0, 47.0)
		return
	if index < _array_blades.size() and is_instance_valid(_array_blades[index]):
		_array_blades[index].queue_free()
	_array_flash_ms = 0.0
	var tracks: Dictionary = _timeline(HUNDREDSWORD).object_tracks
	spawn_skill_object(tracks["sworddisappear" + str(1 + (index >> 1) % 2)], point, _array_facing)
	var slash := spawn_skill_object(tracks.slash, point.lerp(other, 0.5))
	slash.rotation = (other - point).angle()
	player.visual_root.position = _array_origin + other - player.global_position - Vector2(0.0, 47.0)

func _pull_sword_array(target: Node) -> void:
	for entry: Dictionary in _array_targets:
		if not is_instance_valid(entry.actor) or entry.actor.hurt_box != target or entry.actor._dead:
			continue
		entry.hits = mini(int(entry.hits) + 1, int(ARRAY_PULL_STEPS))
		var point := Vector2(entry.start).lerp(_array_center + ARRAY_FEET, float(entry.hits) / ARRAY_PULL_STEPS)
		if entry.actor.has_method("bound_ai_point") and not point.is_equal_approx(entry.actor.call("bound_ai_point", point)):
			return # 源 isMovablePos 不允许时保持上一次合法位置。
		entry.actor.global_position = point
		break

## 同一技能不同动作共用施放入口，但 ATK 不同。没有阶段映射时保留基类默认处理。
func stage_attack(anim: String, frame: int) -> String:
	match anim:
		"rapidmoveslashmove1": return "rapidmoveslash1"
		"rapidmoveslashmove2": return "rapidmoveslash2"
		"illusionslashfinal": return "illusionslashupper" if frame < 5 else "illusionslashsmash"
	return anim

## 工程映射：以项目基础攻击为首级第一列。只强化对应技能列，独立被动、下捶和追加斩不继承。
func _strike_multiplier(id: String, anim: String) -> float:
	match id:
		BACK_CUT:
			return float(_timeline(BACK_CUT).dungeon.power_pct) * 0.01
		RAPIDMOVESLASH, CHARGECRASH:
			if anim == "chargecrashfinish":
				return 1.0
			var power: Array = _passive_rules.tp[id].power
			var finish := anim in ["rapidmoveslashmove2", "chargecrashupper"]
			return _tp_attack(id) * (float(power[1]) / float(power[0]) if finish else 1.0)
		FLOWMIND_ONE:
			var stab: Dictionary = _timeline(FLOWMIND_ONE).dungeon
			if anim == "flowmindoneadd":
				return float(stab.additional_pct) / float(stab.levels[0][0])
			var fast := player._get_weapon_type() in ["beamsword", "katana"]
			return _tp_attack(id) * (float(stab.fast_pct) * 0.01 if fast else 1.0)
		FLOWMIND_TWO:
			var wide := float(_timeline(FLOWMIND_TWO).dungeon.wide_pct) * 0.01
			return _tp_attack(id) * (wide if anim == "flowmindtwoattack2" else 1.0)
		FLOWMIND_THREE, DRAW, HITBACK:
			return _tp_attack(id)
		ILLUSION:
			var penalty: Dictionary = _passive_rules.tp[id].mastery_penalty_pct
			if anim in illusion_swings and mastery_level() >= 7:
				return _tp_attack(id) * (1.0 + float(penalty.get(player._get_weapon_type(), 0)) * 0.01)
			return _tp_attack(id)
	return 1.0

## 暴风式在 finish 帧号 2 释放钉住，终结伤害仅由原生上斩盒结算。
func before_sample(anim_name: String, frame: int) -> void:
	if anim_name == "meteorswordexplosion" and meteor_active():
		player._attack_box_node().damage *= _meteor_ratio(10)
	if player.current_skill_data != null and player.current_skill_data.skill_id in [RAPIDMOVESLASH, CHARGECRASH, CHARGE_EX, ILLUSION, FLOWMIND_TWO]:
		var attacks: Dictionary = player._get_skills_json()[player.current_skill_data.skill_id].get("atk", {})
		var info: Dictionary = attacks.get(stage_attack(anim_name, frame), {})
		if not info.is_empty():
			# 沿用基类换算比例，只纠正取第一条 ATK 导致上斩/下捶和突进的击退完全相同。
			player._attack_box_node().knockback = Vector2(float(info.get("push aside", 100)) * 0.5 * player._facing_sign(), -float(info.get("lift up", 100)) * 0.2)
	if player.current_skill_data != null:
		player._attack_box_node().damage *= _strike_multiplier(player.current_skill_data.skill_id, anim_name)
	if player.current_skill_data != null and player.current_skill_data.skill_id == CHARGE_EX:
		_advance_charge_ex(anim_name)
		var area := player._attack_box_node()
		var values: Array = _timeline(CHARGE_EX).dungeon.levels[0]
		# 沿用项目攻击力，按首级肩撞、穿刺、上挑三列的比例结算。
		if anim_name == "chargecrashexpick":
			area.damage *= float(values[1]) / float(values[0])
		elif anim_name == "chargecrashexupper":
			area.damage *= float(values[2]) / float(values[0])
			area.knockback.y = -float(values[3]) * 0.2
	if active and (key in BRANCHES or phase in [Phase.RAPID, Phase.CC_DASH]):
		_arm_strike_hits(anim_name)
	if player.current_skill_data != null and player.current_skill_data.skill_id == COMBO:
		var attack_path := "character/swordman/attackinfo/" + anim_name + ".atk"
		player._attack_box_node().knockback = _object_knockback(attack_path, player._facing_sign())
	if not active or phase != Phase.HUNDRED or anim_name != "hundredswordfinish" or frame < HUNDRED_FINISH_FRAME:
		return
	# 基类每个有效帧都会重填攻击力，后来走入上斩范围的目标也应使用终结列。
	var area: HitBox = player._attack_box_node()
	area.damage *= float(_array_power[2]) / float(_array_power[1])
	if not _finish_struck:
		_finish_struck = true
		_array_flash_ms = 0.0
		_sample_held_targets(area)
		_release_sword_array()

func _retire_array_field(fade: bool) -> void:
	if not is_instance_valid(_array_field):
		return
	var point := _array_field.global_position
	_array_field.stop()
	_array_field.queue_free()
	_array_field = null
	if fade:
		var outro := spawn_skill_object(_timeline(HUNDREDSWORD).object_tracks.array_disappear, point, _array_facing)
		for track: Dictionary in outro.get("renderer").get("tracks"):
			track.sprite.z_index = 0

func _release_sword_array() -> void:
	_retire_array_field(false)
	if not _array_blades.is_empty():
		if is_instance_valid(player.visual_root):
			player.visual_root.position = _array_origin
		for blade: Node2D in _array_blades:
			if is_instance_valid(blade):
				blade.queue_free()
		_array_blades.clear()
	for entry: Dictionary in _array_targets:
		var actor: BaseEnemy = entry.actor
		if is_instance_valid(actor):
			if is_instance_valid(actor.animated_sprite):
				actor.animated_sprite.offset = entry.offset
			actor.airborne_height = float(entry.height)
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
	if not str(player.animated_sprite.animation).begins_with("hundredswordmove"):
		return
	if hundred_step >= HUNDRED_SPEED_STEPS:
		return
	hundred_step += 1
	_apply_hundred_speed()

func _apply_hundred_speed() -> void:
	var anim := str(player.animated_sprite.animation)
	if not anim.begins_with("hundredswordmove"):
		return
	# hundredswordhit.nut 仅在命中阶段使用固定倍率。实测无加速每刀约 167ms，
	# 将 250ms 准备与 50/60ms 挥刀合并进同一节拍，起手和终结不吃连打倍率。
	var mult: float = lerpf(HUNDRED_SPEED_MIN, HUNDRED_SPEED_MAX, float(hundred_step) / float(HUNDRED_SPEED_STEPS))
	if anim.begins_with("hundredswordmoveready"):
		var slash: String = player._skill_anim_queue[stage + 1]
		var duration := float(player._anim_clips_data[slash].delay[0])
		mult *= 250.0 / (250.0 - duration)
	player._set_anim_speed(mult)

# ============================================================================
# 位移
# ============================================================================

func _start_air(height: float, up_ms: float, down_ms: float, distance: Vector2) -> void:
	# 跃接升从现有高度平滑起步，顶点绝对高度仍沿用本分支。
	_air_start_z = player.jump_z if _air else 0.0
	_air_distance = distance
	_air = true
	_air_height = height
	_air_up_ms = maxf(1.0, up_ms)
	_air_down_ms = maxf(1.0, down_ms)
	_air_elapsed_ms = 0.0
	player.is_jumping = true
	player.jump_z = _air_start_z
	_apply_air_visual()

## 闭合抛物线：上升段 v0=2H/T、g=-2H/T²，顶点后按源下落时长回落；不按帧累加，帧率无关。
func _advance_air(delta: float) -> void:
	if not _air:
		return
	var before := _air_elapsed_ms
	_air_elapsed_ms = minf(before + delta * 1000.0, _air_up_ms + _air_down_ms)
	var rise_ms := minf(_air_elapsed_ms, _air_up_ms) - minf(before, _air_up_ms)
	var drop_ms := _air_elapsed_ms - before - rise_ms
	var advance := _air_distance.x * rise_ms / _air_up_ms + _air_distance.y * drop_ms / _air_down_ms
	var depth := 0.0
	if key == FLOWMIND_TWO:
		depth = Input.get_axis("up", "down") * LEAP_DEPTH * (_air_elapsed_ms - before) / (_air_up_ms + _air_down_ms)
	player.playable.move_native_step(Vector2(player._facing_sign() * advance, depth))
	var z := 0.0
	if _air_elapsed_ms <= _air_up_ms:
		var t: float = _air_elapsed_ms / _air_up_ms
		z = lerpf(_air_start_z, _air_height, 2.0 * t - t * t)
	else:
		var td: float = clampf((_air_elapsed_ms - _air_up_ms) / _air_down_ms, 0.0, 1.0)
		z = _air_height * (1.0 - td * td)
	if _air_elapsed_ms >= _air_up_ms + _air_down_ms - 0.0001:
		z = 0.0
	player.jump_z = maxf(0.0, z)
	_apply_air_visual()
	if _air_elapsed_ms >= _air_up_ms + _air_down_ms - 0.0001:
		_land()
		if _flow_shock and key == FLOWMIND_TWO:
			_flow_shock = false
			# flowmindtwobluntsub.obj 指向 BluntMasterySub/Hit。落点按项目脚下地面映射。
			var leap := _timeline(FLOWMIND_TWO)
			var shock: Dictionary = leap.attack_objects.club.duplicate(true)
			var power: Array = leap.dungeon.levels[0]
			shock.damage_multipliers = [_tp_attack(FLOWMIND_TWO) * float(power[3]) / float(power[0])]
			_spawn(shock, ATK + "flowmindtwobluntsub.atk",
				player.global_position, player._facing_sign())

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
		Phase.BACK_CUT: return "BACK_CUT"
		Phase.STANCE_START: return "STANCE_START"
		Phase.STANCE: return "STANCE"
		Phase.ONE: return "ONE"
		Phase.ONE_ADD: return "ONE_ADD"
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
		Phase.CC_DASH: return "CC_DASH"
		Phase.CC_UPPER: return "CC_UPPER"
		Phase.CC_FINISH: return "CC_FINISH"
	return "NONE"

func process(delta: float) -> bool:
	_backstrike_protection_ms = maxf(0.0, _backstrike_protection_ms - delta * 1000.0)
	_flow_armor_ms = maxf(0.0, _flow_armor_ms - delta * 1000.0)
	_extend_illusion()
	_tick_objects(delta * 1000.0)
	if Input.is_action_just_pressed("attack") and can_back_cut():
		begin(player._build_skill_data(BACK_CUT))
	# 放行基类的后跳积分，避免技能和后跳各推进一次身体时钟。
	if not active or phase == Phase.BACK_CUT:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	var dt_ms: float = delta * 1000.0
	if key in BRANCHES or phase in [Phase.RAPID, Phase.CC_DASH]:
		_advance_strike_hits(dt_ms)
	elapsed_ms += dt_ms
	var armed: bool = Engine.get_process_frames() > _armed_frame
	match phase:
		Phase.STANCE_START:
			# 训练场约 200ms 已可接 C/Z。工程映射为起手期保留首个分支，出招时才校验并结算。
			if armed and _pending_branch.is_empty():
				_pending_branch = _stance_input()
			_advance_body(delta)
			return true
		Phase.STANCE:
			# 神迹新生道场长时间保持架势，方向键不收招。项目零 MP，持续到主动解除、分支或打断。
			if armed:
				var branch := _stance_input()
				if not branch.is_empty():
					_branch(branch)
			return true
		Phase.TWO_JUMP, Phase.TWO_ATK1, Phase.TWO_ATK2:
			if armed and player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z"):
				var rise := player._build_skill_data(FLOWMIND_THREE)
				if rise != null and _can_chain_rise() and _check_and_pay(rise):
					_enter_branch(rise)
					return true
			_advance_air(delta)
			if not _air:
				# 地面跃每次只择一种斩击。原机光剑两次 X 只有一次喊声、一次命中，落地即收招。
				_enter_phase(Phase.TWO_LAND)
				return true
			if phase == Phase.TWO_JUMP and armed and elapsed_ms >= TWO_ATTACK_OPEN_MS and Input.is_action_just_pressed("attack"):
				var wide := player._get_weapon_type() in ["katana", "ssword"]
				_enter_phase(Phase.TWO_ATK2 if wide else Phase.TWO_ATK1)
			elif not _pending_land:
				_advance_body(delta)
			return true
		Phase.THREE_READY:
			_advance_body(delta)
			return true
		Phase.THREE_ATTACK:
			_advance_air(delta)
			if _deferred_hold_skip:
				if _air_elapsed_ms < _air_up_ms - 0.0001:
					return true
				_deferred_hold_skip = false
				_skip_leading_hold()
			if not _pending_finish:
				_advance_body(delta)
			if _pending_finish and not _air:
				finish()
			return true
		Phase.ONE, Phase.RAPID:
			if phase == Phase.ONE and armed and player._get_weapon_type() in ["hsword", "ssword"]:
				if player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z"):
					queued = true
				# 追加 Z 是技能内输入，不解析独立施放指令。先让基础两次突刺采样完成。
				if queued and player.animated_sprite.frame >= 4 and _strike_hits_left == 0:
					_enter_phase(Phase.ONE_ADD)
					return true
			if phase == Phase.RAPID and armed and (Input.is_action_just_pressed(_hold_action) or Input.is_action_just_pressed("attack")):
				_request_rapid()
			_advance_dash(delta)
			# 连按实测约 480ms 一次。副本移动 300ms 到点即可接下一段准备，
			# 未续按或已到末段仍让身体自然收招，不裁剪共用 ANI。
			if phase == Phase.RAPID and stage % 2 == 1 and not _dash and queued and stage + 1 < player._skill_anim_total:
				_play_rapid_segment(stage + 1)
				return true
			_advance_body(delta)
			return true
		Phase.SWORD_CHARGE:
			var cap := float(_timeline(SWORDOFMIND).dungeon.charge_ms)
			var step := minf(dt_ms, cap - _charge_elapsed_ms)
			_charge_elapsed_ms += step
			if _charge_weapon == "ssword":
				_pull_mind_targets(step)
			_advance_body(delta)
			if not player.animated_sprite.is_playing():
				# 源 nut：蓄力动画 sq_IsEnd → sq_Rewind，按住期间循环
				player._play_animation(player.State.SkillActive)
				_play_phase_effect()
			var held: bool = Input.is_action_pressed(_hold_action) or Input.is_action_pressed("skill_z")
			if _released or not held or _charge_elapsed_ms >= cap:
				_enter_phase(Phase.SWORD_ATTACK)
			return true
		Phase.SWORD_ATTACK:
			_advance_body(delta)
			return true
		Phase.CC_DASH:
			_advance_dash(delta)
			_advance_body(delta)
			return true
		Phase.CC_UPPER, Phase.CC_FINISH:
			if _crash_holding:
				_charge_elapsed_ms += dt_ms * player._anim_speed_normal
				if not _released and _charge_elapsed_ms < float(_timeline(CHARGECRASH).dungeon.charge_ms):
					return true
				_crash_holding = false
				_play_phase_effect()
			_advance_body(delta)
			return true
		Phase.HUNDRED:
			_advance_array_hold(dt_ms)
			if Input.is_action_just_pressed("attack"):
				_bump_hundred()
			_advance_body(delta)
			return true
		_:
			_advance_body(delta)
			return true

func _stance_input() -> String:
	if Input.is_action_just_pressed("attack"):
		return FLOWMIND_ONE
	if Input.is_action_just_pressed("jump"):
		return FLOWMIND_TWO
	if player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z"):
		return FLOWMIND_THREE
	return ""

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
	if index % 2 == 0:
		_face(_rapid_direction)
		queued = false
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
	if player.animated_sprite.animation == &"chargecrashexupper" and player.current_state == player.State.SkillActive:
		_advance_charge_ex("chargecrashexupper")
	# 状态 1 的结束由蓄力计时器与松键决定，避免高攻速提前消费蓄满动作。
	if meteor_active() and player.animated_sprite.animation == &"meteorswordcharge" \
			and _meteor_held and Input.is_action_pressed(_meteor_action) \
			and _meteor_ms < float(_timeline(METEOR).dungeon.charge_ms):
		return true
	if not active:
		return false
	match phase:
		Phase.STANCE_START:
			var branch := _pending_branch
			_pending_branch = ""
			_enter_phase(Phase.STANCE)
			if not branch.is_empty():
				_branch(branch)
		Phase.ONE, Phase.ONE_ADD:
			finish()
		Phase.TWO_JUMP, Phase.TWO_ATK1, Phase.TWO_ATK2:
			_pending_land = true
		Phase.TWO_LAND:
			if _leap_attacked:
				finish()
			else:
				# 技能说明：不追加攻击则回到流心初始状态。不重复扣费，也不再次触发起手声。
				var stance: SkillData = player._build_skill_data(FLOWMIND)
				if stance == null:
					finish()
					return true
				player.current_skill_data = stance
				key = FLOWMIND
				_enter_phase(Phase.STANCE)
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
				_move_sword_array()
				player._play_animation(player.State.SkillActive)
				_apply_hundred_speed()
				_play_phase_effect()
				if str(player.animated_sprite.animation).begins_with("hundredswordmoveslash"):
					_strike_array_field(false)
		Phase.RAPID:
			if stage + 1 >= player._skill_anim_total or (stage % 2 == 1 and not queued):
				finish()
			else:
				_play_rapid_segment(stage + 1)
		Phase.SWORD_CHARGE:
			pass
		Phase.SWORD_ATTACK:
			finish()
		Phase.CC_DASH:
			_enter_phase(Phase.CC_UPPER)
		Phase.CC_UPPER:
			if not _released and player._get_weapon_type() in ["hsword", "club"] and mastery_level() >= int(_timeline(CHARGECRASH).dungeon.mastery_min):
				_enter_phase(Phase.CC_FINISH)
			else:
				finish()
		Phase.CC_FINISH:
			finish()
	return true

func release(skill_key: String) -> void:
	if skill_key == METEOR:
		_meteor_held = false
	if active and skill_key == key:
		_released = true

func finish(change_state: bool = true) -> void:
	_pending_branch = ""
	if not active:
		return
	_strike_hits_left = 0
	_crash_holding = false
	_flow_shock = false
	if _air:
		_land()
	_dash = false
	_release_sword_array()
	super.finish(change_state)
