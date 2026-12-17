@tool
class_name GhostKnight_male extends "res://main/player/DnfJobCharacter.gd"

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"
const SkillWarmup := preload("res://main/player/SkillWarmup.gd")
var _skill_warmup: SkillWarmup
const BasicSkills := preload("res://main/player/GhostKnight_male/MaleBasicSkills.gd")
const SwordSoulSkills := preload("res://main/player/GhostKnight_male/SwordSoulSkills.gd")
const BerserkerSkills := preload("res://main/player/GhostKnight_male/BerserkerSkills.gd")
const SoulBenderSkills := preload("res://main/player/GhostKnight_male/SoulBenderSkills.gd")
const GhostStep := preload("res://main/player/GhostKnight_male/GhostStepSkills.gd")
const AsuraSkills := preload("res://main/player/GhostKnight_male/AsuraSkills.gd")
const Buffs := preload("res://main/player/SkillBuffs.gd")
const FrenzyNormal := preload("res://main/player/GhostKnight_male/FrenzyNormalAttack.gd")
const JobAttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const WorldSkillObject := preload("res://main/player/SkillObject.gd")
var _basic_skills: BasicSkills
var _swordsoul: SwordSoulSkills
var _berserker: BerserkerSkills
var _soulbender: SoulBenderSkills
var _ghost_step: GhostStep
var _asura: AsuraSkills
var _buffs: Buffs
const Handling := preload("res://main/player/GhostKnight_male/HandlingSword.gd")
var _handling: Handling
var _frenzy_normal: FrenzyNormal
var _draw_released_early := false
var _draw_extra_ms := 0.0
var _draw_ex_elapsed := 0.0
var _draw_ex_limit := 0.0
var _draw_follow_queued := false
var _draw_follow_used := false
var _backstrike_side := 0.0

func _ready() -> void:
	_setup()
	if not Engine.is_editor_hint():
		_buffs = Buffs.new(self)
		_basic_skills = BasicSkills.new(self)
		_basic_skills.bind_sword_buffs(_buffs)
		_swordsoul = SwordSoulSkills.new(self)
		_handling = Handling.new(self, _buffs, _native_skill_timeline(SwordSoulSkills.EFFECTS_PATH).skills[Handling.KEY])
		_berserker = BerserkerSkills.new(self)
		_soulbender = SoulBenderSkills.new(self)
		_asura = AsuraSkills.new(self)
		_frenzy_normal = FrenzyNormal.new(self)
		_ghost_step = GhostStep.new(self)
		_frenzy_normal.set_spirit_stages(_ghost_step.step_source)
		_frenzy_normal.set_eye_stages(_native_skill_timeline(AsuraSkills.EFFECTS_PATH).skills[AsuraSkills.Eye.SKILL])
		_skill_warmup = SkillWarmup.new()
		add_child(_skill_warmup)
		_skill_warmup.setup(self, _native_skill_timeline(SwordSoulSkills.EFFECTS_PATH).skills, {
			FrenzyNormal.SKILL_KEY: _frenzy_normal.data, AsuraSkills.WAVEMARK: _asura._wm_data,
			2: _soulbender._object_data,
		})
	_refresh_name_tag()

func _native_skill_active() -> bool:
	return (_basic_skills != null and _basic_skills.active) \
		or (_swordsoul != null and (_swordsoul.active or _swordsoul.holding_rain())) \
		or (_berserker != null and _berserker.active) \
		or (_soulbender != null and _soulbender.active) \
		or (_ghost_step != null and _ghost_step.active) \
		or (_asura != null and _asura.active)

func _process_native_skill(delta: float) -> bool:
	if _charging_skill_key == SwordSoulSkills.DRAW_EX:
		_draw_ex_elapsed += delta * 1000.0
		if _draw_ex_elapsed >= _draw_ex_limit:
			release_skill_key(SwordSoulSkills.DRAW_EX)
	if _charging_skill_key == SwordSoulSkills.DRAW and animated_sprite.frame >= _charge_hold_frame:
		_draw_extra_ms = maxf(0.0, _draw_extra_ms - delta * 1000.0)
	if _draw_released_early and animated_sprite.frame >= _charge_hold_frame and _draw_extra_ms <= 0.0:
		_draw_released_early = false
		_charging_skill_key = ""
		_finish_charge_release()
	if _draw_follow_queued and animated_sprite.frame >= 7:
		_draw_follow_queued = false
		_draw_follow_used = true
		# 实测追击约在第一刀后 300ms。复用相同的身体帧序列，直接跳至出刀，独立登记命中。
		_play_animation(State.SkillActive)
		_charge_release_from = 2
		_finish_charge_release()
	if _berserker != null:
		_berserker.survival.tick(delta)
	if _buffs != null:
		_buffs.tick(delta)
		_handling.tick(delta)
	if _asura != null:
		_asura.aura.tick(delta)
		_asura.waves.tick(delta)
		_asura.elements.tick(delta)
		_asura.shock.tick(delta)
		_asura.thunder.tick(delta)
		_asura.vajra.tick(delta)
		_asura.judgment.tick()
		_asura.eye.tick(delta)
	if _soulbender != null:
		_soulbender.tick_fire(delta)
	if _ghost_step != null and _ghost_step.process(delta):
		return true
	if _swordsoul != null and _swordsoul.process(delta):
		return true
	if _berserker != null and _berserker.process(delta):
		return true
	if _soulbender != null and _soulbender.process(delta):
		return true
	if _asura != null and _asura.process(delta):
		return true
	return _basic_skills.process(delta) if _basic_skills != null else false

## 逆转反击的工程窗口取本次背击硬直。判定先于费用和冷却，未成功施放时不改变朝向。
## 后跳斩只替换空中的姿势。原后跳时钟继续决定位置、落地时刻和收招帧。
func _body_can_advance() -> bool:
	if is_backstepping and _swordsoul != null and _swordsoul.key == SwordSoulSkills.BACK_CUT \
			and animated_sprite.frame >= animated_sprite.sprite_frames.get_frame_count(animated_sprite.animation) - 1:
		return false
	return super._body_can_advance()

func _land_backstep(remaining: float) -> void:
	if _swordsoul != null and _swordsoul.key == SwordSoulSkills.BACK_CUT:
		_change_state(State.Backstep)
	super._land_backstep(remaining)

func _can_start_active_skill(skill_key: String, cancel_attack: bool) -> bool:
	if skill_key == SwordSoulSkills.BACK_CUT:
		return _swordsoul != null and _swordsoul.can_back_cut()
	if _asura != null and not _asura.ready_for(skill_key):
		return false
	if _ghost_step != null:
		if not _ghost_step.ready_for(skill_key):
			return false
		if skill_key == GhostStep.FLASH:
			return true
	if skill_key == SwordSoulSkills.HITBACK:
		return current_state == State.Damage1 and not is_zero_approx(_backstrike_side)
	return super._can_start_active_skill(skill_key, cancel_attack)

func is_skill_hotbar_enabled(skill_key: String) -> bool:
	if skill_key == SwordSoulSkills.POWER:
		return _swordsoul != null and _swordsoul.in_flow_stance() and is_skill_available(skill_key)
	if skill_key == SwordSoulSkills.BACK_CUT:
		return _can_start_active_skill(skill_key, false) and is_skill_available(skill_key)
	if _asura != null and not _asura.ready_for(skill_key):
		return false
	if skill_key == SoulBenderSkills.DESCENT and _soulbender != null and not _soulbender.descent_ready():
		return false
	if _ghost_step != null and not _ghost_step.ready_for(skill_key):
		return false
	if _berserker != null and not _berserker.has_required_buff(skill_key):
		return false
	if _swordsoul != null and _swordsoul.in_flow_stance() and skill_key != SwordSoulSkills.FLOWMIND \
			and skill_key not in SwordSoulSkills.BRANCHES:
		return false
	if skill_key == SwordSoulSkills.HITBACK and not _can_start_active_skill(skill_key, false):
		return false
	return super.is_skill_hotbar_enabled(skill_key)

func _key_chain_window_open(skill_key: String) -> bool:
	if super._key_chain_window_open(skill_key):
		return true
	if skill_key != SwordSoulSkills.COMBO:
		return false
	var anim := animated_sprite.animation
	if anim != _skill_anim_queue[_skill_combo_step]:
		return false
	# 道场短剑：首段隔 270ms 未接、292ms 已接，第二段隔 320ms 未接、349ms 已接。
	# 工程映射到切分后的 Attack2/1 帧，随攻速播放。无人续按时仍播完整收招。
	if anim == &"weaponcomboshort1":
		return animated_sprite.frame >= 7
	if anim == &"weaponcomboshort2":
		return animated_sprite.frame > 8 or (animated_sprite.frame == 8 and animated_sprite.frame_progress >= 0.5)
	# 光剑连按约 222ms 未接，422ms 已接。
	return animated_sprite.frame == animated_sprite.sprite_frames.get_frame_count(anim) - 1 \
		and not _has_attack_box_on(anim, animated_sprite.frame)

func _try_cast_skill(skill: SkillData) -> void:
	if skill != null and skill.skill_id == Handling.KEY and _buffs != null and _buffs.has("handlingsword"):
		_handling.finish()
		return
	if _ghost_step != null and _ghost_step.begin(skill):
		return
	# 直接指令没有快捷栏的松键回调，按轻点处理，避免停留在 EX 的 100000ms 控制帧。
	if skill != null and skill.skill_id == SwordSoulSkills.DRAW_EX and is_skill_available(skill.skill_id):
		if _start_charge_skill(skill.skill_id, skill, _get_skills_json()[skill.skill_id].charge):
			release_skill_key(skill.skill_id)
		return
	if _swordsoul != null and _swordsoul.begin(skill):
		return
	if _berserker != null and _berserker.begin(skill):
		return
	if _soulbender != null and _soulbender.begin(skill):
		return
	if _asura != null and _asura.begin(skill):
		return
	var mastery := 0
	if skill != null and skill.skill_id == "skill/swordman/tripleslash.skl" and _swordsoul != null:
		mastery = _swordsoul.mastery_level()
	if _basic_skills != null and _basic_skills.begin(skill, mastery):
		return
	super._try_cast_skill(skill)

func _start_charge_skill(skill_key: String, skill: SkillData, chg: Dictionary) -> bool:
	if skill_key == SwordSoulSkills.DRAW and current_state == State.SkillActive and current_skill_data != null \
			and current_skill_data.skill_id == skill_key and not _draw_follow_used and animated_sprite.frame >= 2 \
			and _get_weapon_type() in ["katana", "beamsword"] and _swordsoul.mastery_level() >= 7:
		_draw_follow_queued = true
		return true
	if not super._start_charge_skill(skill_key, skill, chg):
		return false
	if skill_key == SwordSoulSkills.DRAW:
		_draw_extra_ms = _swordsoul.draw_delay_ms()
	if skill_key == SwordSoulSkills.DRAW_EX:
		_draw_ex_elapsed = 0.0
		_draw_ex_limit = float(chg.max_ms)
		_swordsoul.start_draw_charge_sound()
	return true

func release_skill_key(skill_key: String) -> bool:
	if skill_key == SwordSoulSkills.DRAW_EX and _charging_skill_key == skill_key and _swordsoul != null:
		_swordsoul.stop_draw_charge_sound()
		_swordsoul.draw_ex_ratio = clampf(_draw_ex_elapsed / maxf(1.0, _draw_ex_limit), 0.0, 1.0)
	# 轻点也要完成准备帧。TP 每级延长 40ms，按住经过的时间计入准备阶段。
	if skill_key == SwordSoulSkills.DRAW and _charging_skill_key == skill_key \
			and (animated_sprite.frame < _charge_hold_frame or _draw_extra_ms > 0.0):
		if _draw_extra_ms <= 0.0:
			_charging_skill_key = ""
		_draw_released_early = true
		return true
	if _swordsoul != null:
		_swordsoul.release(skill_key)
	if _berserker != null:
		_berserker.release(skill_key)
	if _soulbender != null:
		_soulbender.release(skill_key)
	if _asura != null:
		_asura.release(skill_key)
	if _basic_skills != null:
		_basic_skills.release(skill_key)
	return super.release_skill_key(skill_key)

func _on_anim_finished(state: State) -> void:
	if state == State.SkillActive and current_skill_data != null and current_skill_data.skill_id == Handling.KEY:
		_handling.begin()
	if _ghost_step != null and _ghost_step.animation_finished():
		return
	if _swordsoul != null and _swordsoul.animation_finished():
		return
	if _berserker != null and _berserker.animation_finished():
		return
	if _soulbender != null and _soulbender.animation_finished():
		return
	if _asura != null and _asura.animation_finished():
		return
	if _basic_skills != null and _basic_skills.animation_finished():
		return
	super._on_anim_finished(state)

func _sync_equipment_frame() -> void:
	if _berserker != null and _berserker.transformed(str(animated_sprite.animation), animated_sprite.frame):
		# 化身帧的编号属于特效 IMG，不可把它当成皮肤、武器帧。下段由正常装备同步恢复。
		for layers: Dictionary in _equip_layer_sprites.values():
			for sprite: Sprite2D in layers.values():
				if is_instance_valid(sprite):
					sprite.visible = false
		return
	super._sync_equipment_frame()

func _on_animated_frame_changed() -> void:
	super._on_animated_frame_changed()
	if _frenzy_normal != null:
		_frenzy_normal.rebind_equipment_if_needed()
	if _basic_skills != null:
		_basic_skills.frame_changed()
	if _swordsoul != null:
		_swordsoul.frame_changed()
	if _berserker != null:
		_berserker.frame_changed()
	if _soulbender != null:
		_soulbender.frame_changed()
	if _asura != null:
		_asura.frame_changed()
	_dispatch_normal_attack_frame()

func _dispatch_normal_attack_frame() -> void:
	if current_state not in _get_attack_states() and current_state != State.JumpAttack:
		return
	if _asura != null:
		_asura.normal_attack_frame_changed()

func _get_max_combo() -> int:
	if _asura != null and _asura.eye.enabled:
		return 3
	if _frenzy_normal != null and _frenzy_normal.dash_strike:
		return 1
	return 4 if _frenzy_normal != null and _frenzy_normal.enabled() else super._get_max_combo()

func _normal_attack_animation(state: State) -> String:
	var name: String = _frenzy_normal.animation_for(state) if _frenzy_normal != null else ""
	return name if not name.is_empty() else super._normal_attack_animation(state)

func _play_animation(state: State) -> void:
	if _swordsoul != null and state == State.SkillActive and current_skill_data != null \
			and current_skill_data.skill_id == SwordSoulSkills.CHARGE_EX and not _skill_anim_queue.is_empty():
		_swordsoul.face_charge_ex(_skill_anim_queue.front())
	super._play_animation(state)
	if _swordsoul != null and state == State.SkillActive:
		_swordsoul.animation_started()
	if _frenzy_normal != null:
		_frenzy_normal.animation_started()
	_dispatch_normal_attack_frame()

func _rebuild_equip_nodes() -> void:
	if _frenzy_normal != null:
		_frenzy_normal.before_equipment_rebuild()
	super._rebuild_equip_nodes()
	if _ghost_step != null:
		_ghost_step.rebind()
	if _berserker != null:
		_berserker.sync_share_layers()

func _play_attack_swing_sfx() -> void:
	if _frenzy_normal != null and _frenzy_normal.enabled():
		return # 狂暴在其首个原武器盒帧派发，不套旧三刀起手音与人声。
	super._play_attack_swing_sfx()

func _play_normal_frame_audio() -> void:
	if _frenzy_normal != null and _frenzy_normal.frame_audio():
		return
	super._play_normal_frame_audio()

func _try_advance_attack_combo() -> void:
	if _frenzy_normal != null and _frenzy_normal.try_advance_combo():
		return
	super._try_advance_attack_combo()

func _capture_hit_feedback() -> Dictionary:
	if _soulbender != null and _soulbender.key == SoulBenderSkills.DARK_SLASH:
		var anim := str(animated_sprite.animation)
		var strike := _soulbender.dark_attack(anim)
		return HitFeedback.for_player(self, anim, strike.source, true) if not strike.is_empty() else {}
	if _soulbender != null and _soulbender.key == SoulBenderSkills.Hell.SKILL:
		return HitFeedback.for_player(self, "slashofhell", _soulbender.hell.data.melee.source, true)
	if _ghost_step != null and _ghost_step.key == GhostStep.TRIPLE:
		var stab := _ghost_step.triple_attack(animated_sprite.frame)
		return HitFeedback.for_player(self, "triplestab", str(stab.source))
	if _soulbender != null and _soulbender.key == SoulBenderSkills.KALLA:
		return _soulbender.kalla_feedback()
	if _ghost_step != null and _ghost_step.key == GhostStep.WHIP:
		return HitFeedback.for_player(self, str(animated_sprite.animation), _ghost_step.whip.hit_atk, true)
	if _berserker != null and _berserker.active and _berserker.key in [BerserkerSkills.FATALBLOOD, BerserkerSkills.BLOODSNATCH]:
		return _berserker.blood_feedback()
	if _berserker != null and _berserker.active and _berserker.key == BerserkerSkills.BLOODRIVEN:
		return _berserker.riven_feedback()
	if _berserker != null and _berserker.active and _berserker.key == BerserkerSkills.HELL:
		return _berserker.hell_feedback()
	if _berserker != null and _berserker.active and _berserker.key in [BerserkerSkills.HAND, BerserkerSkills.HAND_EX]:
		return _berserker.hand_feedback()
	if current_state == State.SkillActive and current_skill_data != null and current_skill_data.skill_id == SwordSoulSkills.ILLUSION:
		var source := ""
		if _swordsoul != null and animated_sprite.animation == &"illusionslashfinal":
			source = "character/swordman/attackinfo/" + _swordsoul.stage_attack(str(animated_sprite.animation), animated_sprite.frame) + ".atk"
		return HitFeedback.for_player(self, str(animated_sprite.animation), source, true)
	if _frenzy_normal != null and _frenzy_normal.is_current():
		return _frenzy_normal.feedback()
	return super._capture_hit_feedback()

func _change_state(state: State) -> void:
	if _ghost_step != null:
		_ghost_step.changing_state(state)
	if state != State.Damage1:
		if state == State.SkillActive and current_state == State.Damage1 and current_skill_data != null \
				and current_skill_data.skill_id == SwordSoulSkills.HITBACK and not is_zero_approx(_backstrike_side):
			playable.facing_right = _backstrike_side > 0.0
			animated_sprite.flip_h = not playable.facing_right
			hit_timer = 0.0
		_backstrike_side = 0.0
	if state != State.SkillActive:
		_draw_released_early = false
		_draw_follow_queued = false
		_draw_follow_used = false
		if _swordsoul != null:
			_swordsoul.clear_cast_presentation()
		if _basic_skills != null and _basic_skills.active:
			_basic_skills.finish(false)
		if _swordsoul != null and _swordsoul.active:
			_swordsoul.finish(false)
		if _berserker != null and _berserker.active:
			_berserker.finish(false)
		if _soulbender != null and _soulbender.active:
			_soulbender.finish(false)
		if _asura != null and _asura.active:
			_asura.finish(false)
	if state == State.Dead:
		# 24349/25 procappend：主人死亡时在吉格处发动终结。先清空原来的协战体及其余技能。
		var end_zig := _soulbender != null and _soulbender.zig.assisting()
		var last_point := _soulbender.zig.current_point() if end_zig else Vector2.ZERO
		if _buffs != null:
			_buffs.clear()
		_clear_job_objects()
		if end_zig:
			_soulbender.zig.finish_at(last_point)
	super._change_state(state)

func _on_attack_landed(target: Node, damage: float, snapshot: Dictionary = {}) -> void:
	super._on_attack_landed(target, damage, snapshot)
	if _handling != null and damage > 0.0:
		_handling.landed(target)

func _on_attack_contact(target: Node) -> void:
	if _basic_skills != null: _basic_skills.request_grab(target)

func _native_normal_damage(animation: String, base: float, percent: float) -> float:
	if _soulbender != null:
		base += _soulbender.hero_attack()
	var result := super._native_normal_damage(animation, base, percent)
	if _buffs != null and _buffs.has("kalla") and animation.begins_with("spirit"):
		result += float(_frenzy_normal.stage_of(animation).get("kalla_bonus", 0))
	return result

func _skill_uses_segment_ledger() -> bool:
	return current_state == State.SkillActive and current_skill_data != null \
		and (current_skill_data.skill_id in [GhostStep.WHIP, GhostStep.TRIPLE, SoulBenderSkills.KALLA, SoulBenderSkills.Hell.SKILL, SoulBenderSkills.DARK_SLASH] or SwordSoulSkills.MELEE_SKILLS.has(current_skill_data.skill_id) \
			or current_skill_data.skill_id in [BerserkerSkills.RAGE, BerserkerSkills.BLOODSWORD,
				BerserkerSkills.HAND, BerserkerSkills.HAND_EX, BerserkerSkills.HELL, BerserkerSkills.BLOODRIVEN,
				BerserkerSkills.FATALBLOOD, BerserkerSkills.BLOODSNATCH])

func _attack_hitbox_enabled(anim_name: String) -> bool:
	if anim_name == "waveeyewing":
		return false # 光翼由 AsuraEye 跟随独立轨道判定一次。
	if anim_name == "shockwaveareasmash" and _asura != null and _asura.key == AsuraSkills.Shock.SKILL:
		return false # AsuraShock 已接管该动作原始攻击盒。
	# 布雷德只借 grab 伸手，攻击由独立阵体执行。
	if anim_name == "grab" and _soulbender != null and _soulbender.key == SoulBenderSkills.PHANTOM:
		return false
	if anim_name == "grab" and _berserker != null and _berserker.hand_locked():
		return false
	return super._attack_hitbox_enabled(anim_name)

func _before_skill_sample(anim_name: String, frame: int) -> void:
	if _soulbender != null and growtype_index == 2:
		_attack_box_node().damage += _soulbender.hero_attack()
		if _soulbender.key == SoulBenderSkills.DARK_SLASH:
			_soulbender.before_dark_hit(anim_name)
	if _soulbender != null and _soulbender.key == SoulBenderSkills.Hell.SKILL:
		_soulbender.hell.before_sample()
	if _soulbender != null and _soulbender.key == SoulBenderSkills.KALLA:
		_soulbender.before_kalla_hit()
	if _ghost_step != null and anim_name in ["ghostsidewind", "triplestab"]:
		_ghost_step.before_melee_hit(frame)
	if _swordsoul != null:
		_swordsoul.before_sample(anim_name, frame)


func _normal_attack_uses_segment_ledger(anim_name: String) -> bool:
	return current_state in _get_attack_states() and (anim_name in ["Attack1", "Attack2", "Attack3"] \
		or (_frenzy_normal != null and not _frenzy_normal.stage_of(anim_name).is_empty()))

func _has_skill_super_armor() -> bool:
	if _basic_skills != null and _basic_skills.automatic_guarding() and is_zero_approx(_backstrike_side):
		return true
	return _swordsoul != null and (_swordsoul.flow_armor_active() or _swordsoul.meteor_active())

func skill_camera_offset_x() -> float:
	if _soulbender != null and _soulbender.active:
		return _soulbender.camera_offset_x()
	return _swordsoul.meteor_camera_offset_x() if _swordsoul != null else 0.0

func _consume_damage_protection() -> bool:
	return _swordsoul != null and not is_zero_approx(_backstrike_side) and _swordsoul.consume_backstrike_protection()

func get_attrs() -> Dictionary:
	var attrs := super.get_attrs()
	if _basic_skills != null:
		_basic_skills.apply_sword_attrs(attrs)
	if _berserker != null:
		_berserker.apply_buff_attrs(attrs)
	if _soulbender != null:
		_soulbender.wards.apply_attrs(attrs)
		_soulbender.hero_attrs(attrs)
	if _asura != null:
		_asura.apply_attrs(attrs)
	return attrs

func _on_damage_received(damage: float, knockback: Vector2, incoming: Dictionary = {}) -> void:
	if current_state == State.SkillActive and current_skill_data != null and current_skill_data.skill_id == SwordSoulSkills.HITBACK \
			and _swordsoul != null and _swordsoul.passive_level("hitbackex") > 0:
		return
	if current_state != State.Damage1:
		_backstrike_side = float(incoming.get("backstrike_side", 0.0)) if growtype_index == 1 else 0.0
	if _basic_skills != null:
		if growtype_index == 1:
			damage = _basic_skills.auto_guard_damage(damage, incoming)
		_basic_skills.guard_contact()
	var old_hp: float = stats.hp
	if _soulbender != null and damage > 0.0 and current_state not in [State.Damage1, State.Dead]:
		damage = _soulbender.wards.reduce(damage, incoming)
		if damage <= 0.0:
			return
	if _berserker != null and damage > 0.0 and current_state not in [State.Damage1, State.Dead]:
		var limited := _berserker.survival.limit_hp(old_hp - damage, incoming, true)
		damage = old_hp - limited
	var attacker := HitFeedback.source_actor(incoming) as BaseEnemy
	if attacker != null and attacker.ailments.active.has("dotarea"):
		damage *= clampf(1.0 - float(attacker.ailments.active.dotarea.power) / 100.0, 0.0, 1.0)
	super._on_damage_received(damage, knockback, incoming)
	if _asura != null and stats.hp > 0.0 and stats.hp < old_hp:
		_asura.aura.on_damaged()
	if _ghost_step != null and stats.hp > 0.0 and stats.hp < old_hp:
		_ghost_step.on_damaged()
	if _soulbender != null and stats.hp > 0.0 and stats.hp < old_hp:
		_soulbender.wards.on_damaged()
	if _berserker != null and stats.hp > 0.0 and stats.hp < old_hp:
		_berserker.on_damaged()
	if current_state != State.Damage1:
		_backstrike_side = 0.0

## 转职切换：基类重建指令表后，刷新头顶名字为新职业名
func set_growtype(idx: int) -> void:
	if idx < 0 or idx >= _get_growtype_names().size():
		idx = 0
	if idx == growtype_index:
		return
	if _frenzy_normal != null:
		_frenzy_normal.stop()
	if _basic_skills != null:
		_basic_skills.finish()
	if _swordsoul != null:
		_swordsoul.finish()
	if _berserker != null:
		_berserker.finish()
	if _soulbender != null:
		_soulbender.finish()
	if _ghost_step != null:
		_ghost_step.finish()
	if _asura != null:
		_asura.finish()
	if _buffs != null:
		_buffs.clear()
	_clear_job_objects()
	super.set_growtype(idx)
	if _berserker != null:
		_berserker.prepare_buff_effects()

func _clear_job_objects() -> void:
	if _soulbender != null:
		_soulbender.clear_flames()
	if _swordsoul != null:
		_swordsoul.clear_world_objects()
	if _asura != null:
		_asura.clear_world_objects()
	for child: Node in get_children():
		if child.is_queued_for_deletion():
			continue
		if child is JobAttackObject:
			child.stop()
			child.queue_free()
		elif child is WorldSkillObject:
			child.retire()

## 技能槽位 → 技能 key（当前仅槽 0 = 上挑；其余留空待后续技能）
func _get_skill_key(slot: int) -> String:
	match slot:
		0: return "skill/swordman/upperslash.skl"
	return ""

## 转职列表（[0]=基础，[1..5]=转职；growtype 槽对应 _skills.json 的 growtype 字段）
func _get_growtype_names() -> Array:
	return get_native_skill_catalog().get("professions", ["鬼剑士", "剑魂", "鬼泣", "狂战士", "阿修罗"])

## 里·鬼剑术（weaponcombo）5 武器变体：武器类型 → 段名前缀。
## 短剑 short / 太刀 blade / 钝器 blunt / 巨剑 heavy / 光剑 light（勿按英文直觉误配）。
const WEAPONCOMBO_GROUPS := {
	"ssword": "weaponcomboshort",
	"katana": "weaponcomboblade",
	"club": "weaponcomboblunt",
	"hsword": "weaponcomboheavy",
	"beamsword": "weaponcombolight",
}

## 技能动画名筛选（覆盖基类恒等钩子）：里·鬼剑术按当前装备武器取对应变体子集，
## 其余技能保持原样（恒等）。段名是 `animation` 数组的 16 条，但按前缀分组（blunt4 位序错乱）。
func _filter_skill_animation_names(skill: SkillData) -> Array:
	var all: Array = skill.animation_names.duplicate() if skill else []
	if skill and skill.skill_id == SwordSoulSkills.ILLUSION and _swordsoul != null:
		return _swordsoul.illusion_queue(all)
	# 第二次上挑仅剑魂佩戴短剑；只裁掉后段，首段仍走原有通用入口。
	if skill and skill.skill_id == "skill/swordman/upperslash.skl":
		if growtype_index != 1 or _get_weapon_type() != "ssword" or _swordsoul == null or _swordsoul.mastery_level() < 3:
			all.erase("upperslashafter")
	if skill and skill.skill_id.contains("weaponcombo"):
		var wt := _get_weapon_type()
		# 单一事实源（2026-10-02）：WEAPONCOMBO_GROUPS 是唯一映射；未知武器**不猜分组**，报出后不筛选
		if not WEAPONCOMBO_GROUPS.has(wt):
			push_warning("里·鬼剑术：未知武器类型 '%s'（不在 WEAPONCOMBO_GROUPS）→ 不做武器筛选" % wt)
			return all
		var prefix: String = WEAPONCOMBO_GROUPS[wt]
		var picked: Array = []
		for a in all:
			if String(a).begins_with(prefix):
				picked.append(a)
		if not picked.is_empty():
			return picked
		push_warning("里·鬼剑术：武器分组 '%s' 在动画列表里没有匹配段（数据不一致）" % prefix)
	return all

func _animation_speed_scale(state: State, animation: String = "") -> float:
	var rate := super._animation_speed_scale(state, animation)
	if state == State.SkillActive and _swordsoul != null and animation in _swordsoul.illusion_swings:
		return rate * _swordsoul.illusion_segment_rate()
	return rate

## 短剑精通 Lv3 的剑气与本体共用一次挥击账本。武器奥义按实际精通等级计算。
func _short_combo_mastered() -> bool:
	return _swordsoul != null and _get_weapon_type() == "ssword" and _swordsoul.mastery_level() >= 3

func _update_attack_hitbox(anim_name: String, local_frame: int) -> void:
	if box_painter != null:
		var enhanced := anim_name.begins_with("weaponcomboshort") and _short_combo_mastered()
		box_painter.extra_attack_box_field = "mastery_attack_box" if enhanced else ""
	super._update_attack_hitbox(anim_name, local_frame)

func _get_skill_effect_variant(skill: SkillData) -> String:
	if skill and skill.skill_id == SwordSoulSkills.COMBO:
		if _short_combo_mastered():
			return "shortswordmastery"
		return _get_weapon_type()
	return ""

## 普攻挥击音效：按当前装备武器类型分派（katana→kata 组 / ssword→minswd / club→stick / hsword→sqrswd / beamsword→beamswd）
func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_male/sound/weapon/"
	match _get_weapon_type():
		"ssword":
			return [
				base + "minswda_01.ogg", base + "minswda_02.ogg", base + "minswda_03.ogg",
				base + "minswdb.ogg",
			]
		"club":
			return [
				base + "sticka_01.ogg", base + "sticka_02.ogg", base + "stickb_01.ogg",
			]
		"hsword":
			return [
				base + "sqrswda_01.ogg", base + "sqrswda_02.ogg", base + "sqrswdb.ogg",
			]
		"beamsword":
			return [
				base + "beamswda_01.ogg", base + "beamswda_02.ogg", base + "beamswda_03.ogg",
				base + "beamswdb.ogg",
			]
		"katana":
			return [
				base + "kata_01.ogg", base + "kata_02.ogg", base + "kata_03.ogg",
				base + "katb.ogg",
			]
		# 单一事实源：未知武器不冒充太刀音，报出并不出声
		_:
			push_warning("男鬼挥击音：未知武器类型 '%s'（不在武器分组表）→ 无声" % _get_weapon_type())
			return []

## 攻击喊声（sounds_char_swordman.npk 的 sm_atk 组）：按连段精确匹配——
## 第 1/2/3 击分别用 sm_atk_01/02/03（DNF 原版每段固定喊声），跳攻用 sm_jumpatk 随机
func _get_attack_voice_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_male/sound/char/"
	match current_state:
		State.Attack1:
			return [base + "sm_atk_01.ogg"]
		State.Attack2:
			return [base + "sm_atk_02.ogg"]
		State.Attack3:
			return [base + "sm_atk_03.ogg"]
		State.JumpAttack:
			return [base + "sm_jumpatk_01.ogg", base + "sm_jumpatk_02.ogg"]
	return []

## 普攻命中音效：按武器类型分派（kata_hit / minswd_hit / stick_hit / sqrswd_hit / beamswd_hit 组）
func _get_attack_hit_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_male/sound/weapon/"
	match _get_weapon_type():
		"ssword":
			return [
				base + "minswda_hit_01.ogg", base + "minswda_hit_02.ogg", base + "minswda_hit_03.ogg",
				base + "minswdb_hit.ogg",
			]
		"club":
			return [
				base + "sticka_hit_01.ogg", base + "sticka_hit_02.ogg", base + "stickb_hit_01.ogg",
			]
		"hsword":
			return [
				base + "sqrswda_hit_01.ogg", base + "sqrswda_hit_02.ogg", base + "sqrswdb_hit.ogg",
			]
		"beamsword":
			return [
				base + "beamswda_hit_01.ogg", base + "beamswda_hit_02.ogg",
				base + "beamswdb_hit.ogg",
			]
		"katana":
			return [
				base + "kata_hit_01.ogg", base + "kata_hit_02.ogg", base + "katb_hit.ogg",
			]
		# 单一事实源：未知武器不冒充太刀音，报出并不出声
		_:
			push_warning("男鬼命中音：未知武器类型 '%s'（不在武器分组表）→ 无声" % _get_weapon_type())
			return []
