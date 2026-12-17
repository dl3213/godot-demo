extends "res://main/player/SkillControllerBase.gd"
## 86基础技能控制：原身体/武器盒与独立OBJ/ANI判定分开，工程控制映射见来源清单。
## 公共骨架（校验/扣费/进入 SkillActive/收招）由 SkillControllerBase 提供。
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const HitObject := preload("res://main/player/GhostKnight_male/MaleSkillObject.gd")
const Grab := preload("res://main/player/SkillGrab.gd")
const COLLISION_PATH := "res://main/player/GhostKnight_male/native_basic_object_collisions.json"
const PREFIX: String = "skill/swordman/"
var definition: Dictionary = {}
var runtime: Dictionary = {}
var stage_ms: float = 0.0
var waiting: bool = false
var released: bool = false
var wait_ms: float = 0.0
var hold_action: String = ""
var peak_z: float = 0.0
var _events: Dictionary = {}
var _objects: Array[Dictionary] = []
var _input_frame: int = -1
var _hop_charge: float = 0.0
var _hop_distance: float = 0.0
var _release_ms: float = -1.0
var _texture_cache: Dictionary = {}
var _horizontal_time: float = 0.0
var _collision_data: Dictionary = {}
var _grab: Grab
var _grab_packet: HitBox
var _cast_revision: int = 0

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	_grab = Grab.new(owner_player)
	player.tree_exiting.connect(_grab.release)
	_collision_data = ConfigStore.read_dict_optional(COLLISION_PATH)
	_prepare_impact_resources()

func _prepare_impact_resources() -> void:
	# 特效生成/落地关键帧不能第一次解整张IMG；加载玩家时完成，仅读取当前配置的 NPK 来源。
	var timeline: Dictionary = player._native_skill_timeline("res://main/player/GhostKnight_male/native_skill_effects.json")
	var definitions: Array = []
	var sounds: Dictionary = {}
	for skill_key: String in timeline.get("skills", {}):
		if str(timeline.skills[skill_key].get("basic_runtime", {}).get("handler", "")) in ["buff", "khazan"]:
			player._buff_cast_indicator.prepare_icon(skill_key)
	_collect_tracks(_collision_data.get("objects",{}),definitions)
	for obj: Dictionary in _collision_data.get("objects",{}).values():
		_collect_tracks(obj.get("variants",{}),definitions)
	for slug: String in ["normalwave", "hopsmash", "khazan", "vaneslash", "tripleslash", "moonlightslash", "upperslash", "gorecross"]:
		var skill: Dictionary = timeline.get("skills", {}).get(PREFIX + slug + ".skl", {})
		_collect_tracks(skill, definitions)
		_collect_audio_events(skill, sounds)
	for track: Dictionary in definitions:
		for frame: Dictionary in track.get("frames", []):
			for id: String in frame.get("sounds", []):
				sounds[id] = true
	for id: String in ["R_MINERALSWDA", "R_KATANAA", "R_STICKA", "R_SQUARESWDA", "R_BEAMSWDA"]:
		sounds[id] = true
	var preparer: Node2D = Renderer.new()
	preparer.call("use_texture_cache", _texture_cache)
	preparer.call("prepare_tracks", player, definitions)
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("use_texture_cache", _texture_cache)
		preparer.free()
	else:
		player._native_effect_player = preparer
		player._effect_root.add_child(preparer)
		preparer.set_process(false)
	player._get_audio_map()
	for id: String in sounds:
		for event: Dictionary in player._animation_audio_events.get(id, []):
			if not bool(event.get("silent", false)):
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

const AUTO_GUARD := PREFIX + "autoguard.skl"
const OVERDRIVE := PREFIX + "overdrive.skl"
const Buffs := preload("res://main/player/SkillBuffs.gd")
var _sword_buffs: Buffs
var _overdrive_attack := 0.0
var _automatic_guard := false

func bind_sword_buffs(buffs: Buffs) -> void:
	_sword_buffs = buffs
	buffs.removed.connect(_remove_sword_buff)

func _remove_sword_buff(id: String) -> void:
	if id == "overdrive":
		player.stats.attack -= _overdrive_attack
		_overdrive_attack = 0.0

func _sword_levels(id: String) -> Array:
	var path: String = player._get_skills_json()[id].effect.native_timeline
	return player._native_skill_timeline(path).skills[id].basic_runtime.source.level_one

func _complete_sword_buff() -> void:
	var row: Array = runtime.source.level_one
	if key == OVERDRIVE:
		# 刷新会先同步移除旧值，不能把增益后的攻击当作新基准。
		_sword_buffs.apply("overdrive", float(row[0]), 1.0, 0.0, key)
		_overdrive_attack = float(row[2])
		player.stats.attack += _overdrive_attack
	elif key == AUTO_GUARD:
		_sword_buffs.apply("autoguard", float(row[1]), 1.0, 0.0, key)

func apply_sword_attrs(attrs: Dictionary) -> void:
	if _sword_buffs != null and _sword_buffs.has("overdrive"):
		attrs["panel physical attack"] = float(attrs.get("panel physical attack", 0.0)) + _overdrive_attack
		attrs["physical critical hit"] = float(attrs.get("physical critical hit", 0.0)) + float(_sword_levels(OVERDRIVE)[3]) * 0.1

func automatic_guarding() -> bool:
	return active and _automatic_guard

func auto_guard_damage(damage: float, incoming: Dictionary, roll: int = -1) -> float:
	if damage <= 0.0 or not is_zero_approx(float(incoming.get("backstrike_side", 0.0))):
		return damage
	if not automatic_guarding():
		if active or not _sword_buffs.has("autoguard") or player.current_state not in [player.State.Stay, player.State.Move]:
			return damage
		var guard := PREFIX + "guard.skl"
		if not player.is_skill_available(guard):
			return damage
		if (randi_range(0, 99) if roll < 0 else roll) >= int(_sword_levels(AUTO_GUARD)[0]):
			return damage
		# 被动触发复用格挡姿势和受击轨道，不再次扣费或改变手动格挡冷却。
		begin(player._build_skill_data(guard), 0, true)
		if not automatic_guarding():
			return damage
	var magic: bool = incoming.get("visual", {}).get("attack_type") == "[magic]"
	return damage * (1.0 - float(runtime.source.level_one[3 if magic else 2]) * 0.01)

func supports(skill_key: String) -> bool:
	return skill_key in [AUTO_GUARD, OVERDRIVE, PREFIX+"gorecross.skl"] or bool(player._get_skills_json().get(skill_key, {}).get("native_basic_presentation", false))

func begin(skill: SkillData, mastery_level: int = 0, automatic: bool = false) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		if skill.skill_id == key and _is_chain():
			queued = true
		return true
	var entry: Dictionary = player._get_skills_json()[skill.skill_id]
	var data: Dictionary = player._native_skill_timeline(str(entry.effect.native_timeline)).get("skills", {}).get(skill.skill_id, {})
	var behavior: Dictionary = data.get("basic_runtime", {})
	var handler: String = str(behavior.get("handler", "normal"))
	var state: int = player.current_state
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if handler in ["falling", "air_chain"]:
		if not player.is_jumping or player.is_backstepping or player._jump_prepare_left > 0.0 or state not in [player.State.Jump, player.State.JumpAttack]:
			return true
	elif handler == "dash_chain":
		if state != player.State.Dash:
			return true
	elif handler == "crouch":
		if state != player.State.Down:
			return true
	elif state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		return true
	if not automatic and not _resource_error(skill).is_empty():
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	if not automatic and not _check_and_pay(skill):
		return true
	_automatic_guard = automatic
	definition = data
	runtime = behavior
	stage_ms = 0.0
	waiting = false
	released = false
	_grab.reset()
	_cast_revision += 1
	peak_z = player.jump_z
	_hop_charge = 0.0
	_hop_distance = 0.0
	_input_frame = Engine.get_process_frames()
	_events.clear()
	player.velocity = Vector2.ZERO
	_enter_skill_active(skill)
	# 仅扩展本次施放的队列，保持基础技能定义为三段。后两刀仍须逐次追加。
	var extension: Dictionary = runtime.get("mastery_chain", {})
	if not extension.is_empty():
		if int(player.config.get("passive_levels", {}).get(extension.tp, 0)) > 0:
			# TP 为一次性 +2，PVF 的 5/7 段表在终结动作之前重复前两次普通斩击。
			player._skill_anim_queue.insert(2, player._skill_anim_queue[0])
			player._skill_anim_queue.insert(3, player._skill_anim_queue[1])
		if mastery_level >= int(extension.level) and player._get_weapon_type() in extension.weapons:
			for animation: String in extension.animations:
				player._skill_anim_queue.append(animation)
		player._skill_anim_total = player._skill_anim_queue.size()
	hold_action = ""
	for action: String in player.get_hotbar():
		if player.get_hotbar()[action] == key and Input.is_action_pressed(action):
			hold_action = action
	if hold_action.is_empty():
		hold_action = "jump" if handler == "crouch" else "attack" if handler == "guard" else "skill_z"
	_release_ms = -1.0 if Input.is_action_pressed(hold_action) else 0.0
	_play_stage(false)
	if handler in ["buff", "khazan"]:
		player._buff_cast_indicator.begin(key)
	if not automatic:
		player.skill_used.emit(key)
	return true

func release(skill_key: String) -> void:
	if active and skill_key == key:
		released = true
		if _release_ms < 0.0:
			_release_ms = stage_ms

func _is_chain() -> bool:
	return str(runtime.get("handler", "")) in ["chain", "dash_chain", "air_chain"]

func _profession_allowed(professions: Array) -> bool:
	for profession: Variant in professions:
		if int(profession) == player.growtype_index: return true
	return false

func process(delta: float) -> bool:
	# 被抓对象被释放后 is_holding() 已经为假，仍须在下一次伤害采样前退出抓取阶段。
	if active and stage == 1 and str(runtime.get("handler", "")) == "grab" and _grab.target_dead():
		finish()
	# 独立对象离开施法动作后继续播放；切场景随宿主销毁。
	var grab_done := false
	for i in range(_objects.size() - 1, -1, -1):
		var object: Dictionary = _objects[i]
		var collision: HitObject = object.get("collision")
		if is_instance_valid(collision):
			collision.advance(delta)
			if str(object.get("tag","")) == "vane" and _grab.is_holding():
				if collision.age_ms >= collision.attack_start_ms+float(collision.source.control.rotation_ms) and not object.get("smash_sent",false):
					object.smash_sent = true
					_hit_grab_target("smash")
				grab_done = collision.finished
		object.remaining -= delta * 1000.0
		if not is_instance_valid(object.node) or float(object.remaining) <= 0.0:
			if is_instance_valid(object.node):
				object.node.queue_free()
			_objects.remove_at(i)
	if grab_done and active and str(runtime.get("handler","")) == "grab": finish()
	if not active:
		# X第一击仍为原始前冲/跳攻，追加X才进入连突刺/空中连斩。
		if Input.is_action_just_pressed("attack") and player.current_state == player.State.Dash:
			begin(player._build_skill_data(PREFIX + "dashattackmultihit.skl"))
		elif Input.is_action_just_pressed("attack") and player.is_jumping and not player.is_backstepping:
			begin(player._build_skill_data(PREFIX + "jumpattackmulti.skl"))
		elif player.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z") and player.is_jumping and not player.is_backstepping:
			begin(player._build_skill_data(PREFIX + "ashenfork.skl"))
		elif player.is_skill_command_enabled() and Input.is_action_just_pressed("jump") and player.current_state == player.State.Down:
			begin(player._build_skill_data(PREFIX + "quickstanding.skl"))
		return active
	if player._hitstop_scale() <= 0.0:
		return true
	var handler: String = str(runtime.handler)
	var dt_ms: float = delta * 1000.0
	elapsed_ms += dt_ms
	stage_ms += dt_ms
	if _is_chain() and Engine.get_process_frames() > _input_frame and (Input.is_action_just_pressed("attack") or Input.is_action_just_pressed(hold_action)):
		_input_frame = Engine.get_process_frames()
		queued = true
	if handler == "chain":
		if bool(runtime.get("direction_control", false)):
			var direction := Input.get_axis("left", "right")
			if not is_zero_approx(direction) and player.animated_sprite.flip_h != (direction < 0.0):
				player.animated_sprite.flip_h = direction < 0.0
				player._on_animated_frame_changed()  # 装备、刀光和本帧判定同步转向，不重启动作或位移时钟。
		_advance_chain(delta)
		return true
	if handler == "cross" and not _profession_allowed(runtime.get("third_professions",[3])) and player.animated_sprite.frame > int(runtime.get("base_end_frame",10)):
		finish()
		return true
	if handler in ["guard", "crouch"]:
		if _automatic_guard:
			# 用格挡本级的击退时间作为自动持防窗口，避免依赖 X 是否按住。
			if elapsed_ms >= float(runtime.source.level_one[1]):
				finish()
			return true
		var min_ms: float = float(runtime.source.static_data[0]) if handler == "crouch" else 0.0
		var max_ms: float = float(runtime.source.level_one[0]) if handler == "crouch" else INF
		if (released or not Input.is_action_pressed(hold_action)) and elapsed_ms >= min_ms or elapsed_ms >= max_ms:
			finish()
		return true
	if handler in ["buff", "khazan"] and stage == 0:
		var cast_ms: float = float(runtime.source.casting_ms) / maxf(player.get_speed_rate("cast speed"), 0.001)
		player._buff_cast_indicator.update_cast(elapsed_ms, cast_ms)
		player._advance_body_animation(delta)
		if elapsed_ms >= cast_ms:
			player._buff_cast_indicator.complete()
			if runtime.has("sword_buff"):
				_complete_sword_buff()
			stage = 1
			_play_stage()
		return true
	if handler == "wave" and player.animated_sprite.frame == 0:
		var hold_ms: float = _wave_hold_ms()
		if elapsed_ms >= hold_ms:
			player.animated_sprite.set_frame_and_progress(1, 0.0)
			player._body_clock.restart(player.animated_sprite)
			# 只消耗本帧仍在施法等待的部分，余下时间进入挥剑，不额外停一整帧。
			player._advance_body_animation(minf(dt_ms, elapsed_ms - hold_ms) / 1000.0)
		return true
	if handler == "hop" and stage == 0:
		var data: Array = runtime.source.static_data
		var minimum: float = float(data[0])
		var maximum: float = maxf(minimum + 1.0, float(data[1]))
		if not Input.is_action_pressed(hold_action) and _release_ms < 0.0:
			_release_ms = stage_ms - dt_ms
		if (released or not Input.is_action_pressed(hold_action)) and stage_ms >= minimum or stage_ms >= maximum:
			var release_time: float = _release_ms if _release_ms >= 0.0 else maximum
			_hop_charge = clampf((release_time - minimum) / (maximum - minimum), 0.0, 1.0)
			stage = 1
			_play_stage()
		return true
	if handler in ["falling", "air_chain"]:
		peak_z = maxf(peak_z, player.jump_z)
		var old_z: float = player.jump_z
		player._advance_normal_jump(delta)
		if handler == "falling":
			player.playable.move_native_horizontal(player._facing_sign(), maxf(0.0,old_z-player.jump_z) * float(runtime.get("falling_horizontal_ratio",1.0)))
		player.animated_sprite.position.y = -player.jump_z
		if is_instance_valid(player.visual_root):
			player.visual_root.position.y = -player.jump_z
		if not player.is_jumping:
			if handler == "falling" and peak_z >= float(runtime.source.static_data[0]):
				_spawn_collision_object("ashenfork",definition.get("contact_animations", {}).get("landing", []))
			finish()
			return true
		if active and handler == "air_chain" and player._has_move_input():
			player._apply_air_movement(delta)
	else:
		player._advance_body_animation(delta)
		if active and handler == "hop":
			_update_hop_visual()
	if not active:
		return true
	if waiting:
		if queued and stage + 1 < player._skill_anim_total:
			stage += 1
			_play_stage()
		else:
			wait_ms -= dt_ms
			if wait_ms <= 0.0:
				finish()
	return true

func _play_stage(restart: bool = true) -> void:
	waiting = false
	queued = false
	stage_ms = 0.0
	_horizontal_time = 0.0
	if restart:
		_events.clear()
	player._skill_combo_step = stage
	if restart:
		player._play_animation(player.State.SkillActive)
	if str(runtime.handler) == "hop" and stage == 1:
		var data: Array = runtime.source.static_data
		player._set_anim_speed(player.get_speed_rate("attack speed") * lerpf(float(data[6]), float(data[7]), _hop_charge) / 100.0)
	# 接段保留上一刀尚未消散的轨道，不在新刀开始时硬切掉尾迹。
	if str(runtime.handler) == "cross" and not _profession_allowed(runtime.get("third_professions",[3])):
		var first_two: Array = []
		for track: Dictionary in definition.get("animations",{}).get("gorecross",[]):
			if str(track.ani).get_file() in ["slash1.ani","slash2.ani"]: first_two.append(track)
		player._native_effect_player.play_tracks(player,first_two)
	else:
		player._play_skill_effect(player._get_skill_effect_cfg(key), stage if str(runtime.handler) == "chain" else 0)
	frame_changed()
	if str(runtime.handler) == "khazan" and stage == 1:
		_spawn_khazan()

func frame_changed() -> void:
	if not active:
		return
	if _try_chain_transition():
		return
	var animation: String = str(player.animated_sprite.animation)
	var frame: int = player.animated_sprite.frame
	if str(runtime.handler) == "hop" and stage == 1:
		_update_hop_visual()
		if frame >= 4 and not _events.has("hop_impact"):
			_events.hop_impact = true
			CombatCamera.request(player,"hopsmash_landing")
			if _profession_allowed(runtime.get("impact_professions",[3])):
				_spawn_collision_object("hopsmash",definition.get("contact_animations", {}).get("landing", []))
	if str(runtime.handler) == "cross":
		if not _profession_allowed(runtime.get("third_professions",[3])) and frame > int(runtime.get("base_end_frame",10)):
			finish()
			return
		if frame == 7 and not _events.has("cross_wave"):
			_events.cross_wave = true
			_spawn_cross_wave()
		if frame == 14 and _profession_allowed(runtime.get("third_professions",[3])) and not _events.has("cross_third"):
			_events.cross_third = true
			_spawn_collision_object("gorecross",[],Vector2.INF,"gore_third")
	for event: Dictionary in runtime.get("frame_audio", {}).get(animation, []):
		var token: String = "%s:%s:%s" % [animation, event.frame, event.id]
		if int(event.frame) == frame and not _events.has(token):
			_events[token] = true
			player._emit_skill_audio_id(str(event.id))
	var swing: int = int(runtime.get("weapon_swing", {}).get(animation, -1))
	if frame == swing and not _events.has("swing"):
		_events.swing = true
		var sounds: Dictionary = {"ssword":"R_MINERALSWDA", "katana":"R_KATANAA", "club":"R_STICKA", "hsword":"R_SQUARESWDA", "beamsword":"R_BEAMSWDA"}
		var weapon: String = player._get_weapon_type()
		if sounds.has(weapon):
			player._emit_skill_audio_id(str(sounds[weapon]))
	if str(runtime.handler) == "wave" and frame == int(runtime.spawn_frame) and not _events.has("wave"):
		_events.wave = true
		var list: Array = _wave_tracks("wave").duplicate(true)
		# 本轮只接视觉飞行；几何、命中/贯穿和原生对象运动另行核定。
		for track: Dictionary in list:
			var duration: float = _track_duration(track)
			track.travel = [float(runtime.source.static_data[0]) * duration / 1000.0, 0.0]
			track.lifetime_ms = duration
		_spawn_collision_object("wave",list)

func _try_chain_transition() -> bool:
	var frames: Array = runtime.get("chain_frames", [])
	if not active or not queued or stage + 1 >= player._skill_anim_total or stage >= frames.size() or player.animated_sprite.frame < int(frames[stage]):
		return false
	stage += 1
	_play_stage()
	return true

func _spawn_cross_wave() -> void:
	var tracks: Array = []
	var detached_paths: Array[String] = []
	var release_ms := 0.0
	for i in 7: release_ms += float(player._anim_clips_data.gorecross.delay[i])
	for source: Dictionary in definition.animations.gorecross:
		if str(source.ani).get_file() not in ["slash1.ani","slash2.ani"]: continue
		detached_paths.append(str(source.ani))
		var track: Dictionary = source.duplicate(true)
		var remaining: float = release_ms
		var tail: Array = []
		for frame: Dictionary in track.frames:
			if remaining >= float(frame.delay):
				remaining -= float(frame.delay)
				continue
			frame.delay = float(frame.delay) - remaining
			remaining = 0.0
			tail.append(frame)
		track.frames = tail
		track.start_ms = 0.0
		tracks.append(track)
	player._native_effect_player.remove_animation_tracks(detached_paths)
	# 单个新版十字飞行对象；视觉与原对象判定使用同一个出生点、朝向和150px/s时钟。
	_spawn_collision_object("gorecross",tracks,Vector2.INF,"cross_wave")

func _advance_chain(delta: float) -> void:
	_try_chain_transition()
	var left: float = delta
	# 每个身体帧边界积分，接段时重置该段X运动；一帧跨段也不丢剩余delta。
	while active and left > 0.000000001 and player.animated_sprite.is_playing():
		var sprite: AnimatedSprite2D = player.animated_sprite
		var frame_left: float = player._body_clock.frame_seconds(sprite, sprite.frame) * (1.0 - sprite.frame_progress)
		var step: float = minf(left, maxf(0.000000001, frame_left))
		_advance_horizontal(step)
		player._advance_body_animation(step)
		left = maxf(0.0, left - step)
	if active and waiting:
		if _try_chain_transition():
			return
		wait_ms -= left * 1000.0
		if wait_ms <= 0.0:
			finish()

func _advance_horizontal(delta: float) -> void:
	var motion: Dictionary = runtime.get("horizontal_motion", {})
	if motion.is_empty():
		return
	var data: Array = runtime.source.static_data
	var speed: float = float(data[int(motion.velocity_index)])
	var acceleration: float = float(data[int(motion.acceleration_index)])
	var end: float = _horizontal_time + delta
	if acceleration < 0.0:
		end = minf(end, speed / -acceleration)
	var start: float = minf(_horizontal_time, end)
	var distance: float = speed * (end - start) + acceleration * (end * end - start * start) * 0.5
	_horizontal_time += delta
	player.playable.move_native_horizontal(player._facing_sign(), maxf(0.0, distance))

func _wave_hold_ms() -> float:
	# STATE24先从总casting扣除起手帧，而非第一帧等完总casting后再重复播放起手。
	var clip: Dictionary = player._anim_clips_data.get("basic_wave", {})
	var delays: Array = clip.get("delay", [])
	var remaining: float = float(runtime.source.casting_ms)
	for frame: Variant in runtime.get("casting_prepare_frames", []):
		if int(frame) >= 0 and int(frame) < delays.size():
			remaining -= float(delays[int(frame)])
	return float(int(maxf(0.0, remaining) * 1000.0 / maxf(1.0, player.get_speed_raw("cast speed"))))

func _wave_tracks(kind: String) -> Array:
	var objects: Dictionary = definition.get("objects", {})
	return objects.get(kind + "_by_profession", {}).get(str(player.growtype_index), objects.get(kind, []))

func animation_finished() -> bool:
	if not active:
		return false
	var handler: String = str(runtime.handler)
	if handler in ["guard", "crouch", "falling"] or handler in ["buff", "khazan"] and stage == 0:
		return true
	if handler == "grab" and stage == 0:
		if is_instance_valid(_grab.pending):
			confirm_grab(_grab.pending)
			if stage == 1: return true
		finish()
	elif _is_chain() and stage + 1 < player._skill_anim_total:
		if queued:
			stage += 1
			_play_stage()
		else:
			waiting = true
			wait_ms = player.SKILL_COMBO_WINDOW * 1000.0
	elif handler == "hop" and stage == 0:
		stage = 1
		_play_stage()
	elif handler == "grab" and stage == 1 and _grab.is_holding():
		return true
	else:
		finish()
	return true

func confirm_grab(target: Node) -> void:
	if not active or str(runtime.handler) != "grab" or stage != 0 or not _grab.confirm(target):
		return
	_start_grab_followup()
	_hit_grab_target("upper")

func request_grab(target: Node) -> void:
	if not active or str(runtime.get("handler","")) != "grab" or stage != 0 or is_instance_valid(_grab.pending):
		return
	_grab.request(target, _cast_revision, confirm_grab)

func _start_grab_followup() -> void:
	if not active or str(runtime.handler) != "grab" or stage != 0:
		return
	stage = 1
	_play_stage()
	# 原程序按施法者朝向的固定XYZ生成，不使用碰到的目标X拼玩家Y。
	var origin: Array = _collision_data.objects.vane.origin_xyz
	var point := player.global_position + Vector2((float(origin[0]) - player._fx_dnf_k.x) * player._facing_sign(), float(origin[1]) - float(origin[2]) - player._fx_dnf_k.y)
	_grab.hold_at(point)
	_spawn_collision_object("vane",[],point,"vane")

func finish(change_state: bool = true) -> void:
	if not active:
		return
	if stage == 0 and str(runtime.get("handler", "")) in ["buff", "khazan"]: player._buff_cast_indicator.cancel()
	if str(runtime.get("handler", "")) == "hop":
		player.jump_z = 0.0
		player.animated_sprite.position.y = 0.0
		if is_instance_valid(player.visual_root):
			player.visual_root.position.y = 0.0
	_cast_revision += 1
	_grab.release()
	for object: Dictionary in _objects:
		if str(object.get("tag","")) == "vane" and is_instance_valid(object.get("collision")):
			object.collision.stop()
	if is_instance_valid(_grab_packet): _grab_packet.set_attack_segment(false,"")
	super.finish(change_state)

func _update_hop_visual() -> void:
	if stage != 1:
		return
	# 86 STATE36：ccC08A/ccC0B7取静态距离2/3、高度4/5；cb4a03按身体帧2/4切两段。
	# 首段前进20%并减速上升，次段前进余下80%并加速下落（11aefe0/11af480）。
	var delays: Array = player._anim_clips_data[str(player.animated_sprite.animation)].get("delay", [])
	if delays.size() < 5:
		return
	var frame: int = player.animated_sprite.frame
	var time: float = 0.0
	for i in frame:
		time += float(delays[i])
	time += float(delays[frame]) * player.animated_sprite.frame_progress
	var top: float = float(delays[0]) + float(delays[1])
	var land: float = top + float(delays[2]) + float(delays[3])
	var values: Array = runtime.source.static_data
	var distance: float = float(int(lerpf(float(values[2]), float(values[3]), _hop_charge)))
	var height: float = float(int(lerpf(float(values[4]), float(values[5]), _hop_charge)))
	var fraction: float
	var z: float
	if time < top:
		var t: float = clampf(time / maxf(1.0, top), 0.0, 1.0)
		fraction = 0.2 * t
		z = height * (2.0 * t - t * t)
	else:
		var t: float = clampf((time - top) / maxf(1.0, land - top), 0.0, 1.0)
		fraction = 0.2 + 0.8 * t
		z = height * (1.0 - t * t)
	var requested: float = distance * fraction
	player.playable.move_native_horizontal(player._facing_sign(), maxf(0.0, requested - _hop_distance))
	_hop_distance = requested
	player.jump_z = maxf(0.0, float(int(z)))
	player.animated_sprite.position.y = -player.jump_z
	if is_instance_valid(player.visual_root):
		player.visual_root.position.y = -player.jump_z

func consume_khazan() -> bool:
	for i in range(_objects.size() - 1, -1, -1):
		var item := _objects[i]
		if item.get("tag") != "khazan" or not is_instance_valid(item.node) or item.node.is_queued_for_deletion():
			continue
		item.node.hide()
		item.node.queue_free()
		_objects.remove_at(i)
		return true
	return false

func _spawn_khazan() -> void:
	var data: Dictionary = definition.get("objects", {})
	var tracks: Array = data.get("appear", []).duplicate(true)
	var lifetime: float = float(runtime.source.level_one[1])
	var appear_ms: float = 0.0
	var disappear_ms: float = 0.0
	for track: Dictionary in data.get("disappear", []):
		disappear_ms = maxf(disappear_ms, _track_duration(track))
	for track: Dictionary in tracks:
		if str(track.ani).get_file().begins_with("khazanareaappear"):
			appear_ms = maxf(appear_ms, _track_duration(track))
	for track: Dictionary in tracks:
		if str(track.ani).get_file() in ["khazan1.ani", "khazan2.ani"]:
			track.loop = true
			track.lifetime_ms = lifetime + disappear_ms
			var alpha: float = float(runtime.ghost_alpha)
			track.alpha_curve = [[0.0, 0.0], [appear_ms, alpha], [lifetime, alpha], [lifetime + disappear_ms, 0.0]]
	for track: Dictionary in data.get("stay", []).duplicate(true):
		track.start_ms = appear_ms
		track.loop = true
		track.lifetime_ms = maxf(1.0, lifetime - appear_ms)
		tracks.append(track)
	for track: Dictionary in data.get("disappear", []).duplicate(true):
		track.start_ms = lifetime
		tracks.append(track)
	for track: Dictionary in tracks:
		var offset: Array = runtime.spawn_offset
		var original: Array = track.get("offset", [0.0, 0.0])
		track.offset = [float(original[0]) + float(offset[0]), float(original[1]) + float(offset[1])]
	for event: Dictionary in runtime.get("spawn_audio", []):
		player._emit_skill_audio_id(str(event.id))
	_spawn_tracks(tracks, "khazan")

func _track_duration(track: Dictionary) -> float:
	var result: float = 0.0
	for frame: Dictionary in track.get("frames", []):
		result += maxf(1.0, float(frame.delay))
	return result

func guard_contact() -> void:
	if active and str(runtime.handler) == "guard":
		_spawn_tracks(definition.get("contact_animations", {}).get("guard", []))

func _spawn_tracks(definitions: Array, tag: String = "") -> void:
	if definitions.is_empty():
		return
	if not tag.is_empty():
		for i in range(_objects.size() - 1, -1, -1):
			if str(_objects[i].get("tag", "")) == tag:
				if is_instance_valid(_objects[i].node):
					_objects[i].node.queue_free()
				_objects.remove_at(i)
	var tracks: Array = definitions.duplicate(true)
	var life: float = 0.0
	for track: Dictionary in tracks:
		track.detached = true
		track.group = "basic_object"
		life = maxf(life, float(track.get("start_ms", 0.0)) + float(track.get("lifetime_ms", _track_duration(track))))
	var renderer: Node2D = Renderer.new()
	renderer.call("use_texture_cache", _texture_cache)
	player._effect_root.add_child(renderer)
	renderer.set("follow_owner_clock", false)
	renderer.call("play_tracks", player, tracks)
	_objects.append({"node": renderer, "remaining": life, "tag": tag})

func _spawn_collision_object(kind: String, visual_tracks: Array, point: Vector2 = Vector2.INF, tag: String = "") -> void:
	var data: Dictionary = _collision_data.get("objects",{}).get(kind,{}).duplicate(true)
	if data.is_empty(): return
	if not data.get("professions",[]).is_empty() and not _profession_allowed(data.professions): return
	if kind == "wave" and player.growtype_index != 4:
		data.merge(data.get("variants",{}).get("0",{}),true)
	if kind == "vane" and data.control.has("tp"):
		# 仅改变本次裂波旋转的采样次数。持续时间、抓取起手与终结击保持独立。
		var tp: Dictionary = data.control.tp
		var learned := int(player.config.get("passive_levels", {}).get(tp.skill, 0))
		data.control.hit_count = int(data.control.hit_count) + clampi(learned, 0, int(tp.max_level)) * int(tp.hits_per_level)
	if point == Vector2.INF: point = player.global_position
	var renderer := Renderer.new()
	player._effect_root.add_child(renderer)
	var collision := HitObject.new()
	renderer.add_child(collision)
	collision.setup(player,data,point,player._facing_sign())
	var tracks: Array = visual_tracks.duplicate(true)
	# 十字沿用身体时间轴的新版刀光，不再叠加低位旧版对象贴图；原生判定仍独立推进。
	if tracks.is_empty() and bool(data.get("render_source_animation", true)):
		tracks = [{"ani":data.ani,"frames":collision.frames.duplicate(true),"start_ms":0,"layer":10000}]
	for track: Dictionary in tracks:
		track.detached = true
		track.group = "basic_object"
		track.erase("travel")
		track.motion = data.get("motion",{})
		var offset: Array = track.get("offset",[0,0])
		track.offset = [float(offset[0])+(point.x-player.global_position.x)*player._facing_sign(),float(offset[1])+point.y-player.global_position.y]
		if kind == "vane":
			var root_offset: Vector2 = player._effect_root.global_position - player.global_position
			track.offset[0] += player._fx_dnf_k.x - root_offset.x * player._facing_sign()
			track.offset[1] += player._fx_dnf_k.y - root_offset.y
	renderer.use_texture_cache(_texture_cache)
	renderer.follow_owner_clock = false
	renderer.play_tracks(player,tracks)
	renderer.set_process(false)
	collision.renderer = renderer
	_objects.append({"node":renderer,"collision":collision,"remaining":collision.life_ms,"tag":tag})

func _hit_grab_target(phase: String) -> void:
	var target: Node = _grab.target
	if not target is HurtBox or not is_instance_valid(target) or not target.is_inside_tree(): return
	if not is_instance_valid(_grab_packet):
		_grab_packet = HitBox.new()
		_grab_packet.segment_ledger = true
		_grab_packet.collision_layer = CombatLayers.PLAYER_ATTACK
		_grab_packet.collision_mask = CombatLayers.ENEMY_HURT
		_grab_packet.hit_resolved.connect(_grab_packet_landed)
		player.add_child(_grab_packet)
	_grab_packet.damage = player.stats.attack if player.stats else 10.0
	_grab_packet.feedback_snapshot = HitFeedback.for_player(player, "", "character/swordman/attackinfo/vaneslash"+("upper" if phase == "upper" else "smash")+".atk", true)
	_grab_packet.set_attack_segment(true,"%d:%s" % [_cast_revision,phase])
	target.receive_hit(_grab_packet)

func _grab_packet_landed(target: Node, amount: float, feedback: Dictionary) -> void:
	if is_instance_valid(player) and is_instance_valid(_grab_packet):
		player._on_attack_landed(target, amount, feedback)
