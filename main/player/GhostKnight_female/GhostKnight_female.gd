@tool
class_name GhostKnight_female extends BasePlayerCharacter

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"
const BasicSkills := preload("res://main/player/FemaleBasicSkills.gd")
var _basic_skills: BasicSkills

## 86活动state108的未启被动基础分支；第四/第五刀须实际被动，不凭转职名开启。
func _get_max_combo() -> int:
	return int(_normal_presentation.get("combo_count", 3))

func _get_attack_states() -> Array:
	return [State.Attack1, State.Attack2, State.Attack3, State.DashAttack]

func _animation_speed_scale(state: State, animation: String = "") -> float:
	if state in [State.Attack1, State.Attack2, State.Attack3]:
		var index: int = [State.Attack1, State.Attack2, State.Attack3].find(state)
		var rates: Array = _normal_presentation.get("stage_speed", [1.8, 1.2, 1.2])
		return maxf(1.0, float(int(get_speed_raw("attack speed") * float(rates[index])))) / 1000.0
	return super._animation_speed_scale(state, animation)

func _queue_attack_combo() -> void:
	if current_state == State.DashAttack: return
	combo_step = mini(_attack_hit + 1, _get_max_combo())
	_try_advance_attack_combo()

func _try_advance_attack_combo() -> void:
	if current_state not in [State.Attack1, State.Attack2] or _hitstop_scale() == 0.0: return
	if animated_sprite.frame <= int(_normal_presentation.get("next_after_frame", 3)): return
	if combo_step <= _attack_hit and not Input.is_action_pressed("attack"): return
	combo_step = _attack_hit + 1
	_advance_attack_combo()

func _advance_body_animation(delta: float) -> void:
	# 按本帧真实消耗时间积分，跨帧/接段后的剩余delta继续消费；不改走跑速度。
	var left: float = delta
	while left > 0.000000001 and current_state in [State.Attack1, State.Attack2, State.Attack3]:
		if not _body_can_advance() or not animated_sprite.is_playing(): return
		var remaining: float = _body_clock.frame_seconds(animated_sprite, animated_sprite.frame) * (1.0 - animated_sprite.frame_progress)
		var step: float = minf(left, maxf(0.000000001, remaining))
		var input_x: float = Input.get_axis("left", "right")
		var move_cfg: Dictionary = _normal_presentation.get("movement", {})
		var key: String = "neutral" if is_zero_approx(input_x) else ("same" if input_x * _facing_sign() > 0.0 else "opposite")
		playable.move_native_horizontal(_facing_sign(), float(move_cfg.get(key, 0)) * step)
		_body_clock.advance(animated_sprite, step, _body_can_advance)
		left -= step
		_try_advance_attack_combo()
	if left > 0.000000001: super._advance_body_animation(left)

func _try_start_dash_attack() -> bool:
	combo_step = 0
	_attack_hit = 0
	velocity = Vector2.ZERO # 原Basic4明确sq_StopMove，位姿由原逐帧IMAGE POS驱动。
	_change_state(State.DashAttack)
	return true

func _ready() -> void:
	_setup()
	if not Engine.is_editor_hint():
		_basic_skills = BasicSkills.new(self)
	_refresh_name_tag()

func _native_skill_active() -> bool:
	return _basic_skills != null and _basic_skills.active

func _process_native_skill(delta: float) -> bool:
	return _basic_skills.process(delta) if _basic_skills != null else false

func _try_cast_skill(skill: SkillData) -> void:
	if _basic_skills != null and _basic_skills.begin(skill):
		return
	super._try_cast_skill(skill)

func release_skill_key(skill_key: String) -> bool:
	if _basic_skills != null:
		_basic_skills.release(skill_key)
	return super.release_skill_key(skill_key)

func _on_anim_finished(state: State) -> void:
	if _basic_skills != null and _basic_skills.animation_finished():
		return
	super._on_anim_finished(state)

func _on_animated_frame_changed() -> void:
	super._on_animated_frame_changed()
	if _basic_skills != null:
		_basic_skills.frame_changed()
	_try_advance_attack_combo()

func _change_state(state: State) -> void:
	if _basic_skills != null and state in [State.Damage1, State.Dead, State.Down]:
		_basic_skills.finish(false)
	super._change_state(state)

## 名称使用已校正的运行职业映射；86原始CHR末位仍为“鬼剑士”，不能当刃影显示名。
func _refresh_name_tag() -> void:
	var tag := get_node_or_null("NameTag") as Label
	if tag == null:
		return
	var names: Array = _get_growtype_names()
	if names.is_empty():
		return
	var idx: int = clampi(growtype_index, 0, names.size() - 1)
	tag.text = String(names[idx])

## 转职切换：基类重建指令表后，刷新头顶名字为新职业名
func set_growtype(idx: int) -> void:
	if _basic_skills != null:
		_basic_skills.finish()
	super.set_growtype(idx)
	_refresh_name_tag()


## 女鬼帝国剑术按当前装备筛选身体动画变体，避免把短剑/太刀/钝器/巨剑整套连播。
func _filter_skill_animation_names(skill: SkillData) -> Array:
	var all: Array = skill.animation_names.duplicate() if skill else []
	# 魔剑状态是另一套身体变体，不能当作普通版结束后的下一段。
	all = all.filter(func(anim: String) -> bool: return not anim.ends_with("_magic"))
	if skill == null or not skill.skill_id.contains("weaponcombo"):
		return all
	var groups := {
		"ssword": "weaponcomboshort",
		"katana": "weaponcombokatana",
		"club": "weaponcomboclub",
		"hsword": "weaponcomboheavy",
	}
	var weapon_type := _get_weapon_type()
	if not groups.has(weapon_type):
		push_warning("女鬼帝国剑术：未知武器类型 '%s'，不做变体筛选" % weapon_type)
		return all
	var prefix: String = groups[weapon_type]
	var picked: Array = []
	for anim in all:
		if String(anim).begins_with(prefix):
			picked.append(anim)
	if weapon_type == "hsword" and picked.has("weaponcomboheavy2charge_body"):
		picked.erase("weaponcomboheavy2charge_body")
		picked.insert(maxi(0, picked.find("weaponcomboheavy2_body")), "weaponcomboheavy2charge_body")
	if picked.is_empty():
		push_warning("女鬼帝国剑术：武器分组 '%s' 没有匹配动画" % prefix)
		return all
	return picked

## 普攻挥击音效：按当前装备武器类型分派（katana→swda / ssword→swdb / hsword→swdc / club→blunt / beamsword→beamswd）
## 对应 audio.xml 女剑士（swordman_f）标签：R_SWDA / R_SWDB / R_SWDC / R_BLUNT / R_BEAMSWD

func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_female/sound/weapon/"
	match _get_weapon_type():
		"katana":
			return [
				base + "swda_01.ogg", base + "swda_02.ogg", base + "swda_03.ogg",
				base + "swda_04.ogg", base + "swda_05.ogg", base + "swda_06.ogg",
			]
		"ssword":
			return [
				base + "swdb_01.ogg", base + "swdb_02.ogg", base + "swdb_03.ogg",
				base + "swdb_04.ogg", base + "swdb_05.ogg",
			]
		"hsword":
			return [
				base + "swdc_01.ogg", base + "swdc_02.ogg", base + "swdc_03.ogg",
				base + "swdc_04.ogg", base + "swdc_05.ogg",
			]
		"club":
			return [
				base + "blunt_01.ogg", base + "blunt_02.ogg", base + "blunt_03.ogg",
				base + "blunt_04.ogg", base + "blunt_05.ogg",
			]
		"beamsword":
			return [
				base + "beamswd_01.ogg", base + "beamswd_02.ogg", base + "beamswd_03.ogg",
				base + "beamswd_04.ogg", base + "beamswd_05.ogg",
			]
	return []

## 普攻命中音效：女剑士通用 swd_hit 组（audio.xml SWD_HIT_01~07），随机
func _get_attack_hit_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_female/sound/weapon/"
	return [
		base + "swd_hit_01.ogg", base + "swd_hit_02.ogg", base + "swd_hit_03.ogg",
		base + "swd_hit_04.ogg", base + "swd_hit_05.ogg", base + "swd_hit_06.ogg", base + "swd_hit_07.ogg",
	]

## 技能槽位 → 技能 key（槽 0 = 浮空击 liftslash：PVF command 字段唯一"操作指令 : Z"的技能）
func _get_skill_key(slot: int) -> String:
	match slot:
		0: return "skill/atswordman/liftslash.skl"
	return ""

## 转职列表（0基础、1..4原四转职、5刃影）；原生none树组与显示槽分开保存。
func _get_growtype_names() -> Array:
	return get_native_skill_catalog().get("professions", ["鬼剑士", "驭剑士", "流浪武士", "契魔者", "暗殿骑士", "刃影"])

## 攻击喊声（sounds_char_swordman_f.npk 的 sw_*atk 组）：按 4 段连招精确匹配——
## 第 1/2/3/4 击分别用 sw_1atk/2atk/3atk/4atk（各段多变体随机）；
## 第 4 击只有 professional（转职）版；跳攻用 sw_jumpatk
## （State 枚举无 DashAttack；sw_dashatk 留待冲刺攻动画接入）
func _get_attack_voice_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_female/sound/char/"
	match current_state:
		State.Attack1:
			return [base + "sw_1atk_01.ogg", base + "sw_1atk_02.ogg"]
		State.Attack2:
			return [
				base + "sw_2atk_01.ogg", base + "sw_2atk_02.ogg", base + "sw_2atk_03.ogg",
			]
		State.Attack3:
			return [
				base + "sw_3atk_01.ogg", base + "sw_3atk_02.ogg", base + "sw_3atk_03.ogg",
			]
		State.Attack4:
			return [base + "sw_4atk_professional_01.ogg", base + "sw_4atk_professional_02.ogg"]
		State.JumpAttack:
			return [base + "sw_jumpatk_01.ogg", base + "sw_jumpatk_02.ogg"]
	return []
