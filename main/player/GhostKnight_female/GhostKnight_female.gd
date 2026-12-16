@tool
class_name GhostKnight_female extends "res://main/player/DnfJobCharacter.gd"

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"
const BasicSkills := preload("res://main/player/FemaleBasicSkills.gd")
const SkillWarmup := preload("res://main/player/SkillWarmup.gd")
var _skill_warmup: SkillWarmup
const JobSkills := preload("res://main/player/GhostKnight_female/FemaleJobSkills.gd")
const Buffs := preload("res://main/player/SkillBuffs.gd")
var _job_skills: JobSkills
var _buffs: Buffs
var _basic_skills: BasicSkills
var _resolving_guard := false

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

func _body_can_advance() -> bool:
	# Guard_Ex 是单帧姿态。按住时保持该帧，松开后沿用身体时钟收招。
	if _job_skills != null and _job_skills.guarding() and _job_skills.holding_guard():
		return false
	if _job_skills != null and _job_skills.magic.waiting:
		return false
	return super._body_can_advance()

func _advance_body_animation(delta: float) -> void:
	if _job_skills != null and current_state == State.SkillActive:
		_job_skills.advance_motion(delta)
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
	if _job_skills != null and not _job_skills.blade.active.is_empty():
		_job_skills.blade.sync()
	if _job_skills != null and _job_skills.hanging:
		_job_skills.sync_hangover()
	if _job_skills != null and _job_skills.devil.stage == JobSkills.Devil.DASH:
		_job_skills.devil.sync_dash()

func _try_start_dash_attack() -> bool:
	combo_step = 0
	_attack_hit = 0
	velocity = Vector2.ZERO # 原Basic4明确sq_StopMove，位姿由原逐帧IMAGE POS驱动。
	_change_state(State.DashAttack)
	return true

func _ready() -> void:
	_setup()
	if not Engine.is_editor_hint():
		_buffs = Buffs.new(self)
		_job_skills = JobSkills.new(self, _buffs)
		var aliases: Array = _normal_presentation.get("frame_audio_aliases", []).duplicate()
		aliases.append_array(_job_skills.definitions[JobSkills.Vegabond.DUAL].animations.keys())
		_normal_presentation["frame_audio_aliases"] = aliases
		_basic_skills = BasicSkills.new(self)
		_skill_warmup = SkillWarmup.new()
		add_child(_skill_warmup)
		# 破晓背景四张 1000×800 黑底图，需在冲刺结束前完成亮度透明度转换。
		var backgrounds: Array = []
		for track: Dictionary in _job_skills.definitions["skill/atswordman/daybreak.skl"].animations.daybreakattack_body:
			if str(track.ani).ends_with("/daybreakattackbottom_01.ani"):
				var batch := track.duplicate()
				batch["split_decode"] = true
				backgrounds.append(batch)
		_skill_warmup.priority_tracks[5] = backgrounds
		_skill_warmup.setup(self, _job_skills.definitions, {})
	_refresh_name_tag()

func get_attrs() -> Dictionary:
	var attrs := super.get_attrs()
	if _job_skills != null:
		_job_skills.apply_attrs(attrs)
	return attrs

func _native_skill_active() -> bool:
	return _basic_skills != null and _basic_skills.active

func _process_native_skill(delta: float) -> bool:
	if _job_skills != null:
		var choosing := _job_skills.magic.waiting
		_job_skills.tick(delta)
		# 松开招架后的持防尾帧仍处于 SkillActive，基础输入此时尚未恢复。
		if _job_skills.guarding() and not _job_skills.holding_guard() and Input.is_action_just_pressed("skill_z") and _try_counter_command():
			return true
		# 选属性与解除用掉本帧输入，避免解除的空格又命中基础手搓指令。
		if choosing:
			return true
	return _basic_skills.process(delta) if _basic_skills != null else false

func _skill_uses_segment_ledger() -> bool:
	return current_state == State.SkillActive and current_skill_data != null and _job_skills != null and _job_skills.supports(current_skill_data.skill_id)

func _instant_job_ready(key: String) -> bool:
	if key != JobSkills.Dark.BUCK or not _get_skills_json().get(key, {}).get("instant_job", false):
		return false
	var data: Dictionary = _native_skill_timeline(JobSkills.TIMELINE).skills.get(key, {})
	return not data.get("objects", {}).get("instant", []).is_empty() and not data.get("animations", {}).get("instant", []).is_empty()

func _cast_instant_job_skill(skill: SkillData) -> bool:
	if skill.skill_id == JobSkills.Dark.BUCK:
		_job_skills.dark.fire()
		return true
	if skill.skill_id != JobSkills.Vegabond.DUAL:
		return false
	var dual := _job_skills.vegabond
	# 以复按循环五种副手作为工程映射。没有攻击动作，下一次普攻才开始结算。
	dual.form = (dual.form + 1) % JobSkills.Vegabond.FORMS.size()
	_buffs.apply("dualweapon", 0.0, 1.0, 0.0, skill.skill_id, true)
	return true

func _normal_attack_animation(state: State) -> String:
	if _job_skills != null and growtype_index == 2:
		var name := _job_skills.vegabond.normal(_get_attack_states().find(state))
		if not name.is_empty():
			return name
	return super._normal_attack_animation(state)

func _play_animation(state: State) -> void:
	super._play_animation(state)
	if _job_skills != null and _get_attack_states().has(state) and str(animated_sprite.animation).begins_with("dualweapon_"):
		var layers: Array = _job_skills.definitions[JobSkills.Vegabond.DUAL].animations[str(animated_sprite.animation)]
		_native_effect_player.play_tracks(self, layers)
	if state == State.SkillActive and _skill_uses_segment_ledger():
		_job_skills.start_stage(current_skill_data.skill_id, str(animated_sprite.animation))

func _on_attack_landed(target: Node, damage: float, snapshot: Dictionary = {}) -> void:
	if _job_skills != null and growtype_index == 4:
		_job_skills.dark.on_strike(target, str(snapshot.get("skill_key", "")))
	super._on_attack_landed(target, damage, snapshot)

func is_skill_hotbar_enabled(skill_key: String) -> bool:
	if _job_skills != null and not _job_skills.dark.ready_for(skill_key):
		return false
	if skill_key == JobSkills.Blade.NAIL and (_job_skills == null or _job_skills.blade.find_target(_buffs.has("trace")) == null):
		return false
	if skill_key == JobSkills.Magic.SHOOT and (_buffs == null or not _buffs.has("changesword")):
		return false
	if skill_key == JobSkills.COUNTER and (_job_skills == null or _job_skills.counter_ms <= 0.0):
		return false
	return super.is_skill_hotbar_enabled(skill_key)

func _play_skill_sfx(skill_key: String) -> void:
	# 转职声音已按原始帧挂接，不在首段额外重播目录中的预览音。
	if _job_skills == null or not _job_skills.supports(skill_key):
		super._play_skill_sfx(skill_key)

func _attack_hitbox_enabled(anim_name: String) -> bool:
	# 穿云追击的 1×1 占位盒不另结算，命中由原生定时事件发给首个目标。
	if anim_name.trim_suffix("_magic") in ["thunderslashair3", "thunderslashground3"]:
		return false
	return super._attack_hitbox_enabled(anim_name)

func _before_skill_sample(anim_name: String, _frame: int) -> void:
	if not _skill_uses_segment_ledger():
		return
	var source: Dictionary = _get_skills_json()[current_skill_data.skill_id].get("atk", {}).get(anim_name, {})
	if not source.is_empty():
		_attack_box_node().knockback = Vector2(float(source.get("push aside", 100)) * 0.5 * _facing_sign(),
			-float(source.get("lift up", 100)) * 0.2)

func _on_damage_received(damage: float, knockback: Vector2, incoming: Dictionary = {}) -> void:
	if _job_skills != null and _job_skills.dark.hidden:
		return
	if _job_skills != null and _job_skills.guard_hit(incoming):
		_resolving_guard = true
		super._on_damage_received(_job_skills.guarded_damage(damage, incoming), knockback, incoming)
		_resolving_guard = false
		return
	super._on_damage_received(damage, knockback, incoming)

func _has_skill_super_armor() -> bool:
	return _resolving_guard or super._has_skill_super_armor()

func _try_counter_command() -> bool:
	# 反击要求持续按下方向，成功招架时优先于同指令技能，不依赖方向缓存尚未过期。
	if not is_skill_command_enabled() or not Input.is_action_pressed("down") or not is_skill_hotbar_enabled(JobSkills.COUNTER):
		return false
	try_cast_skill_key(JobSkills.COUNTER)
	if _skill_input != null:
		_skill_input.clear()
	return true

func _try_cast_by_command(key: String) -> bool:
	if key == "Z" and _try_counter_command():
		return true
	return super._try_cast_by_command(key)

func _try_cast_skill(skill: SkillData) -> void:
	if skill != null and _job_skills != null and not _job_skills.dark.ready_for(skill.skill_id):
		return
	if skill != null and skill.skill_id in [JobSkills.Magic.SHOOT, JobSkills.Blade.NAIL] and not is_skill_hotbar_enabled(skill.skill_id):
		return
	if skill != null and skill.skill_id == JobSkills.COUNTER:
		if not is_skill_hotbar_enabled(skill.skill_id):
			return
		if current_skill_data != null and current_skill_data.skill_id == JobSkills.GUARD:
			var manager := _skill_manager()
			if not _job_skills.guarding() or _job_skills.holding_guard() or stats.mp < skill.mp_cost \
					or (manager != null and manager.is_on_cooldown(skill.skill_id)):
				return
			_change_state(State.Stay)
	if _basic_skills != null and _basic_skills.begin(skill):
		return
	super._try_cast_skill(skill)

func _get_skill_effect_variant(skill: SkillData) -> String:
	if skill != null and skill.skill_id == JobSkills.Devil.ID and _job_skills != null:
		return _job_skills.devil.element
	return super._get_skill_effect_variant(skill)

func release_skill_key(skill_key: String) -> bool:
	if skill_key == JobSkills.GUARD and _job_skills != null and current_skill_data != null and current_skill_data.skill_id == skill_key:
		_job_skills.guard_action = ""
		return true
	if skill_key == JobSkills.Devil.ID and _job_skills != null and not _job_skills.devil.stage.is_empty():
		_job_skills.devil.released = true
		return true
	if _basic_skills != null:
		_basic_skills.release(skill_key)
	return super.release_skill_key(skill_key)

func _on_anim_finished(state: State) -> void:
	if _basic_skills != null and _basic_skills.animation_finished():
		return
	if state == State.SkillActive and _skill_uses_segment_ledger():
		_job_skills.branch()
		if _job_skills.repeat_stage():
			_skill_anim_queue.insert(1, _job_skills.stage_name)
			_skill_anim_total += 1
		if _skill_anim_queue.size() == 1:
			_job_skills.complete(current_skill_data.skill_id)
	super._on_anim_finished(state)

func _on_animated_frame_changed() -> void:
	super._on_animated_frame_changed()
	if _job_skills != null:
		_job_skills.frame_changed()
	if _job_skills != null and not _job_skills.devil.stage.is_empty():
		_job_skills.devil.frame_changed()
	if _basic_skills != null:
		_basic_skills.frame_changed()
	_try_advance_attack_combo()

func _job_or_guard_active() -> bool:
	return _skill_uses_segment_ledger() or (current_skill_data != null and current_skill_data.skill_id == JobSkills.GUARD)

func _change_state(state: State) -> void:
	if _job_skills != null and state != State.SkillActive and current_state == State.SkillActive:
		var interrupted := _job_or_guard_active()
		_job_skills.end_stage(interrupted)
		if interrupted:
			_skill_anim_queue.clear()
			skill_playing = false
			current_skill_data = null
	if _job_skills != null and state == State.Dead:
		_job_skills.clear()
	if _basic_skills != null and state in [State.Damage1, State.Dead, State.Down]:
		_basic_skills.finish(false)
	super._change_state(state)

func set_growtype(idx: int) -> void:
	if _job_skills != null and idx != growtype_index:
		if _job_or_guard_active():
			_change_state(State.Stay)
		_job_skills.clear()
		if is_instance_valid(_native_effect_player):
			_native_effect_player.stop()
	if _basic_skills != null:
		_basic_skills.finish()
	super.set_growtype(idx)


## 女鬼帝国剑术按当前装备筛选身体动画变体，避免把短剑/太刀/钝器/巨剑整套连播。
func _filter_skill_animation_names(skill: SkillData) -> Array:
	if skill != null and skill.skill_id == JobSkills.GUARD and _job_skills != null:
		_job_skills.begin_guard()
		return ["guard", "guard_ex"]
	var all: Array = skill.animation_names.duplicate() if skill else []
	# 魔剑状态是另一套身体变体，不能当作普通版结束后的下一段。
	var magic := _buffs != null and _buffs.has("changesword") and all.any(func(anim: String) -> bool: return anim.ends_with("_magic"))
	all = all.filter(func(anim: String) -> bool: return anim.ends_with("_magic") == magic)
	if skill != null and _job_skills != null and _job_skills.supports(skill.skill_id):
		all = _job_skills.select_stages(skill.skill_id, all)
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
	var suffix := "_magic" if magic else ""
	var charge := "weaponcomboheavy2charge_body" + suffix
	if weapon_type == "hsword" and picked.has(charge):
		picked.erase(charge)
		picked.insert(maxi(0, picked.find("weaponcomboheavy2_body" + suffix)), charge)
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
