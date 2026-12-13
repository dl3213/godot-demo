extends "res://main/player/SkillControllerBase.gd"
## 鬼影步、鬼影鞭、鬼影闪。等级表及独立接触对象见 import_ghost_step.py。
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const EFFECTS := "res://main/player/GhostKnight_male/native_skill_effects.json"
const STEP := "skill/swordman/ghoststep.skl"
const WHIP := "skill/swordman/ghostsidewind.skl"
const TRIPLE := "skill/swordman/triplestab.skl"
const FLASH := "skill/swordman/ghoststepslash.skl"
# 道场双方向录像的工程映射。伤害帧独立于第一帧触碰和两层刀光。
const FLASH_HIT_MS := 1650.0
const FLASH_END_MS := 2550.0
const FOOT := Vector2(0, 47)

var step_source: Dictionary
var ghost: Dictionary
var whip: Dictionary
var triple: Dictionary
var flash: Dictionary
var buffs: RefCounted
var dash_ms := 0.0
var _cast_ms := 0.0
var _spirit: Node2D
var _form := ""
var _form_ms := 0.0
var _pull: Array[Node2D] = []
var _tp_guard := 0.0
var _contacts: Array[HurtBox] = []
var _sweep: Node2D
var _range := 1.0
var _swing_advanced := -1

func _init(actor: BasePlayerCharacter) -> void:
	super(actor)
	var sources: Dictionary = actor._native_skill_timeline(EFFECTS).get("skills", {})
	step_source = sources.get(STEP, {})
	ghost = step_source.get("ghost", {})
	whip = sources.get(WHIP, {}).get("whip", {})
	triple = sources.get(TRIPLE, {}).get("triple", {})
	flash = sources.get(FLASH, {}).get("flash", {})
	buffs = actor.get("_buffs")
	buffs.connect("removed", _removed)
	buffs.connect("expired", _expired)
	actor._attack_box_node().hit_resolved.connect(_whip_contact)

func _tp(slug: String, data: Dictionary) -> int:
	return clampi(int(player.config.get("passive_levels", {}).get(slug, 0)), 0, int(data.tp_max))

func _protected_dash() -> bool:
	if player.current_state != player.State.Dash or not buffs.has("ghoststep") or ghost.is_empty():
		return false
	var cycle := float(ghost.startup_ms + ghost.dash_ms + ghost.recovery_ms)
	return fmod(dash_ms, cycle) >= float(ghost.startup_ms) and fmod(dash_ms, cycle) < float(ghost.startup_ms + ghost.dash_ms)

func ready_for(id: String) -> bool:
	match id:
		STEP: return not ghost.is_empty()
		WHIP: return not whip.is_empty() and buffs.has("ghoststep")
		TRIPLE: return not triple.is_empty() and buffs.has("ghoststep")
		FLASH: return not flash.is_empty() and _protected_dash()
	return true

func begin(skill: SkillData) -> bool:
	if skill == null or skill.skill_id not in [STEP, WHIP, FLASH, TRIPLE]:
		return false
	var cancel := player._can_cancel_normal_attack(skill.skill_id)
	if active or not player._can_start_active_skill(skill.skill_id, cancel) or not _check_and_pay(skill):
		return true
	if cancel:
		player._cancel_normal_attack()
	player.velocity = Vector2.ZERO
	if skill.skill_id == WHIP:
		_range = float(whip.range_pct) * 0.01 * (1.0 + _tp("ghostsidewindex", whip) * float(whip.tp_range) * 0.01)
		player.box_painter.attack_range_rates["ghostsidewind"] = _range
	_enter_skill_active(skill)
	player.skill_used.emit(key)
	_play_tracks()
	if key == STEP:
		_cast_ms = float(ghost.cast_ms) / maxf(0.01, player.get_speed_rate("cast speed"))
		player._buff_cast_indicator.begin(key)
	return true

func _play_tracks() -> void:
	player._play_skill_effect(player._get_skill_effect_cfg(key), stage)
	if key == WHIP and is_instance_valid(player._native_effect_player):
		player._native_effect_player.scale = Vector2.ONE * _range

func _next() -> void:
	stage = 1
	player._skill_combo_step = stage
	player._play_animation(player.State.SkillActive)
	_play_tracks()

func _activate() -> void:
	buffs.call("apply", "ghoststep", float(ghost.duration_ms), 1.0 + float(ghost.attack_pct) * 0.01, 0.0, STEP)
	player.set_speed_bonus_percent("ghoststep", {"move speed": float(ghost.move_pct)})
	player._hurt_box_node().intercept_hit = _guard
	player._emit_skill_audio_id("GHOSTSTEP_APPEAR")
	_show("appear")

func _guard(_hit: HitBox) -> bool:
	return _protected_dash() or _tp_guard > 0.0 or key == FLASH

func on_damaged() -> void:
	if not buffs.has("ghoststep"):
		return
	var level := _tp("ghoststepex", ghost)
	if level > 0 and randf() * 100.0 < level * float(ghost.tp_chance):
		_tp_guard = level * float(ghost.tp_invincible_ms)

func rebind() -> void:
	if buffs.has("ghoststep"):
		_show("dash" if _protected_dash() else "stay")

func _removed(id: String) -> void:
	if id != "ghoststep":
		return
	dash_ms = 0.0
	_tp_guard = 0.0
	player.remove_speed_bonus("ghoststep")
	var hurt := player._hurt_box_node()
	if is_instance_valid(hurt) and hurt.intercept_hit == _guard:
		hurt.intercept_hit = Callable()
	if is_instance_valid(_spirit):
		_spirit.stop()
	_form = ""

func _expired(id: String) -> void:
	if id == "ghoststep":
		_show("fade")
		player._emit_skill_audio_id("GHOSTSTEP_DISAPPEAR")

func _show(form: String) -> void:
	if not is_instance_valid(_spirit):
		_spirit = Renderer.new()
		_spirit.name = "GhostStepSpirit"
		player.add_child(_spirit)
		_spirit.position = FOOT
		if is_instance_valid(player._native_effect_player):
			_spirit.use_texture_cache(player._native_effect_player.get("_cache"))
		_spirit.follow_owner_clock = false
	_form = form
	_form_ms = 0.0
	var layers: Array = ghost[form].duplicate(true)
	for layer: Dictionary in layers:
		layer.object_space = true
		var duration := float(layer.start_ms)
		for frame: Dictionary in layer.frames:
			duration += float(frame.delay)
			if form == "stay":
				frame.rgba[3] = roundi(float(frame.rgba[3]) * 0.2)
		_form_ms = maxf(_form_ms, duration)
	_spirit.play_tracks(player, layers)

func changing_state(state: BasePlayerCharacter.State) -> void:
	if state != player.State.SkillActive and active:
		finish(false)
	if state != player.State.Dash:
		dash_ms = 0.0
	if state != player.State.Attack1:
		player.get("_frenzy_normal").dash_strike = false

func _tick_step(delta: float) -> bool:
	_tp_guard = maxf(0.0, _tp_guard - delta * 1000.0)
	_form_ms -= delta * 1000.0
	if player.current_state == player.State.Dash:
		dash_ms += delta * 1000.0
		if Input.is_action_just_pressed("attack"):
			player.get("_frenzy_normal").dash_strike = true
			player.combo_step = 1
			player._attack_hit = 1
			player._change_state(player.State.Attack1)
			return true
	if _protected_dash() and _form != "dash":
		_show("dash")
	elif not _protected_dash() and _form == "dash":
		_show("dash_end")
	elif _form in ["appear", "dash_end"] and _form_ms <= 0.0:
		_show("stay")
	# 工程映射：道场 X 连击首个有效帧小幅前移，前冲攻击单独取较长步幅。
	if player.current_state in player._get_attack_states() and player._melee_play_id != _swing_advanced:
		var anim := str(player.animated_sprite.animation)
		if anim.begins_with("spirit") and player._has_attack_box_on(anim, player.animated_sprite.frame):
			_swing_advanced = player._melee_play_id
			player.playable.move_native_horizontal(player._facing_sign(), 78.0 if anim == "spiritdashattack" else 25.0)
	return false

func process(delta: float) -> bool:
	if buffs.has("ghoststep"):
		if _tick_step(delta):
			return true
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	elapsed_ms += delta * 1000.0
	if key == WHIP:
		_pull_forward(delta)
	_advance_body(delta)
	if key == STEP and stage == 0:
		player._buff_cast_indicator.update_cast(elapsed_ms, _cast_ms)
		if elapsed_ms >= _cast_ms:
			player._buff_cast_indicator.complete()
			_activate()
			_next()
	elif key == FLASH:
		if stage == 0 and elapsed_ms >= 240.0:
			_cross()
		if stage == 1 and elapsed_ms >= FLASH_HIT_MS:
			_strike()
		if elapsed_ms >= FLASH_END_MS:
			finish()
	return true

func animation_finished() -> bool:
	if not active:
		return false
	if key in [WHIP, TRIPLE] or (key == STEP and stage == 1):
		finish()
	return true

func triple_attack(frame: int) -> Dictionary:
	return triple.attacks[1 if frame >= int(triple.starts[2]) else 0]

func before_melee_hit(frame: int) -> void:
	if key == TRIPLE:
		# 三处独立攻击窗由身体 ANI 决定。前两刺共享首列倍率，最后一刺使用终结 ATK。
		var i := 1 if frame >= int(triple.starts[2]) else 0
		var attack := triple_attack(frame)
		var hit := player._attack_box_node()
		hit.damage *= float(triple.damage_pct[i]) * 0.01 * (1.0 + _tp("triplestabex", triple) * float(triple.tp_damage[i]) * 0.01)
		hit.knockback = Vector2(float(attack.push) * player._facing_sign() * 0.5, -float(attack.lift) * 0.2)
		return
	if key != WHIP:
		return
	var area := player._attack_box_node()
	area.damage *= float(whip.damage_pct[0 if frame < 3 else 1]) * 0.01 * (1.0 + _tp("ghostsidewindex", whip) * float(whip.tp_damage) * 0.01)

func _whip_contact(target: Node, _damage: float, _feedback: Dictionary) -> void:
	if key != WHIP or not is_instance_valid(target):
		return
	var actor := target.get_parent() as Node2D
	if actor != null and not actor.is_in_group("training_targets") and actor not in _pull:
		_pull.append(actor)

func _pull_forward(delta: float) -> void:
	# 工程映射：地下城 static data 前两项解释为身前停止距离、每秒牵引量。固定靶不搬动。
	var sign_x := player._facing_sign()
	for item: Variant in _pull:
		if not is_instance_valid(item) or item.is_queued_for_deletion():
			continue
		var actor: Node2D = item
		var distance := (actor.global_position.x - player.global_position.x) * sign_x
		if distance > float(whip.pull_stop):
			actor.global_position.x -= sign_x * minf(distance - float(whip.pull_stop), delta * float(whip.pull_speed))

func _cross() -> void:
	var dir := player._facing_sign()
	var point := player.global_position + FOOT
	_sweep = AttackObject.new()
	player.add_child(_sweep)
	_sweep.contact.connect(_mark)
	_sweep.setup(player, flash.sweep, point, dir)
	spawn_skill_object(flash.dust, point, dir)
	player.playable.move_native_horizontal(dir, float(flash.distance))
	_next()

func _mark(target: Node) -> void:
	var hurt := target as HurtBox
	if not active or key != FLASH or hurt == null or hurt in _contacts:
		return
	_contacts.append(hurt)
	var victim := hurt.get_parent() as BaseEnemy
	if victim != null:
		victim.force_hit_stun(ceili(FLASH_HIT_MS - elapsed_ms))
		_attach_status(hurt, flash.skull, "mark")
	else:
		spawn_skill_object(flash.skull, hurt.global_position)

func _strike() -> void:
	stage = 2
	var blade := HitBox.new()
	blade.collision_layer = 0
	blade.collision_mask = 0
	player.add_child(blade)
	blade.hit_resolved.connect(player._on_attack_landed)
	blade.feedback_snapshot = HitFeedback.for_player(player, "ghoststepslashmove", flash.finish_atk, true)
	blade.damage = player.stats.attack * float(flash.damage_pct) * 0.01 * (1.0 + _tp("ghoststepslashex", flash) * float(flash.tp_damage) * 0.01)
	if buffs.has("keiga"):
		var info: Dictionary = player._native_skill_timeline(EFFECTS).skills["skill/swordman/keiga.skl"].field
		blade.damage += player.stats.attack * float(info.bonus)
	for item: Variant in _contacts:
		if not is_instance_valid(item) or not item.is_inside_tree() or item.get_parent().is_queued_for_deletion():
			continue
		var target: HurtBox = item
		if target.owner_stats != null and target.owner_stats.hp <= 0.0:
			continue
		spawn_skill_object(flash.hit, target.global_position, player._facing_sign())
		target.receive_hit(blade, true)
	blade.queue_free()
	_contacts.clear()

func finish(change_state: bool = true) -> void:
	if key == STEP and stage == 0:
		player._buff_cast_indicator.cancel()
	if key == WHIP:
		_pull.clear()
		player.box_painter.attack_range_rates.erase("ghostsidewind")
		if is_instance_valid(player._native_effect_player):
			player._native_effect_player.scale = Vector2.ONE
	if is_instance_valid(_sweep):
		_sweep.stop()
		_sweep.queue_free()
	_sweep = null
	_contacts.clear()
	super.finish(change_state)
