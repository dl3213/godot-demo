extends RefCounted
## 女鬼/女枪基础主动控制；身体原盒沿既有许可，RX78 AI/爆炸独立控制，不伪造抓取。
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
var player: BasePlayerCharacter
var active: bool = false
var key: String = ""
var definition: Dictionary = {}
var runtime: Dictionary = {}
var stage: int = 0
var elapsed_ms: float = 0.0
var stage_ms: float = 0.0
var queued: bool = false
var released: bool = false
var hold_action: String = ""
var _events: Dictionary = {}
var _objects: Array[Dictionary] = []
var _texture_cache: Dictionary = {}
var _horizontal_time: float = 0.0
var _initial_z: float = 0.0
var _rapid_started: float = -1.0
var _next_pulse: float = 0.0
var _aim: String = "front"
var _shots: int = 0
var _rapid_audio: Array[Dictionary] = []
var _rapid_visual_phase := ""

func _init(owner_player: BasePlayerCharacter) -> void:
	player = owner_player
	_prepare_resources()

func _prepare_resources() -> void:
	var path: String = player.get_script().resource_path.get_base_dir().path_join("native_skill_effects.json")
	var timeline: Dictionary = player._native_skill_timeline(path)
	var tracks: Array = []
	var ids: Dictionary = {}
	for id: String in timeline.get("basic_audio_ids", []):
		ids[id] = true
	for unresolved: Dictionary in timeline.get("unresolved_basic_image_templates", []):
		push_warning("86基础技能IMG模板尚未解析武器参数：%s → %s；该枪焰层不绘制" % [unresolved.ani, unresolved.img])
	for skill_key: String in timeline.get("skills", {}):
		if supports(skill_key):
			if str(timeline.skills[skill_key].get("basic_runtime", {}).get("handler", "")) == "buff":
				player._buff_cast_indicator.prepare_icon(skill_key)
			_collect(timeline.skills[skill_key], tracks, ids)
			for alias: String in player._get_skills_json()[skill_key].animation:
				for sounds: Array in player._anim_clips_data.get(alias, {}).get("sounds", {}).values():
					for id: String in sounds:
						ids[id] = true
	var preparer: Node2D = Renderer.new()
	preparer.call("use_texture_cache", _texture_cache)
	preparer.call("prepare_tracks", player, tracks)
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("use_texture_cache", _texture_cache)
		preparer.free()
	else:
		player._native_effect_player = preparer
		player._effect_root.add_child(preparer)
		preparer.set_process(false)
	player._get_audio_map()
	for id: String in ids:
		for event: Dictionary in player._animation_audio_events.get(id, []):
			if not bool(event.get("silent", false)):
				var pack: String = str(event.get("npk", ""))
				if pack.is_empty():
					DnfRuntimeAssets.sound_stream_any(player._sound_char_code(), str(event.file), player._char_name)
				else:
					DnfRuntimeAssets.packed_sound_stream(pack, str(event.file), player._char_name)

func _collect(value: Variant, tracks: Array, ids: Dictionary) -> void:
	if value is Dictionary:
		if value.has("ani") and value.has("frames"):
			tracks.append(value)
			for frame: Dictionary in value.frames:
				for id: String in frame.get("sounds", []):
					ids[id] = true
		elif value.has("id") and (value.has("frame") or value.has("delay_ms")):
			ids[str(value.id)] = true
		else:
			if value.has("pulse_audio"):
				ids[str(value.pulse_audio)] = true
			for id: String in value.get("rapid_start_audio", []):
				ids[id] = true
			for child: Variant in value.values():
				_collect(child, tracks, ids)
	elif value is Array:
		for child: Variant in value:
			_collect(child, tracks, ids)

func supports(skill_key: String) -> bool:
	return bool(player._get_skills_json().get(skill_key, {}).get("native_female_basic_presentation", false))

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		if key == skill.skill_id and str(runtime.handler) == "chain" and player.animated_sprite.frame >= int(runtime.get("queue_frame", 0)):
			queued = true
		return true
	var entry: Dictionary = player._get_skills_json()[skill.skill_id]
	var data: Dictionary = player._native_skill_timeline(str(entry.effect.native_timeline)).skills[skill.skill_id]
	var behavior: Dictionary = data.basic_runtime
	var handler: String = str(behavior.handler)
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if handler == "air_drop":
		if not player.is_jumping or player.is_backstepping or player._jump_prepare_left > 0.0:
			return true
	elif handler == "crouch":
		if player.current_state != player.State.Down:
			return true
	elif handler == "counter":
		if player.current_state != player.State.Damage1 or player.is_jumping:
			return true
	elif (player.current_state not in [player.State.Stay, player.State.Move, player.State.Dash] and not cancel_attack) or player.is_jumping:
		return true
	if not player.is_skill_available(skill.skill_id) or not player._skill_has_body_anim(skill):
		return true
	var manager: Node = player._skill_manager()
	if player.stats.mp < skill.mp_cost or manager != null and manager.is_on_cooldown(skill.skill_id):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	var old_mp: float = player.stats.mp
	player.stats.mp -= skill.mp_cost
	player.mp_changed.emit(old_mp, player.stats.mp, player.stats.mp_max)
	if manager != null:
		manager.start_cooldown(skill.skill_id, skill.cooldown)
	key = skill.skill_id
	definition = data
	runtime = behavior
	active = true
	stage = 0
	elapsed_ms = 0.0
	stage_ms = 0.0
	queued = false
	released = false
	_rapid_started = -1.0
	_next_pulse = 0.0
	_shots = 0
	_rapid_audio.clear()
	_rapid_visual_phase = ""
	_initial_z = player.jump_z
	_aim = "up" if bool(runtime.get("aim_up", false)) and Input.is_action_pressed("up") else "front"
	_events.clear()
	hold_action = ""
	for action: String in player.get_hotbar():
		if player.get_hotbar()[action] == key and Input.is_action_pressed(action):
			hold_action = action
	if hold_action.is_empty() and Input.is_action_pressed("skill_z"):
		hold_action = "skill_z"
	player.current_skill_data = skill
	player._skill_anim_queue.assign(skill.animation_names)
	if handler == "direction":
		var pick: int = 2 if Input.is_action_pressed("up") else 3 if Input.is_action_pressed("down") else 1
		player._skill_anim_queue.assign([skill.animation_names[0], skill.animation_names[pick]])
	elif handler == "rapid":
		var first: int = 2 if _aim == "up" else 0
		player._skill_anim_queue.assign([skill.animation_names[first], skill.animation_names[first + 1]])
	player._skill_anim_total = player._skill_anim_queue.size()
	player._skill_combo_step = 0
	player.skill_playing = true
	player.velocity = Vector2.ZERO
	player._change_state(player.State.SkillActive)
	_play_stage(false)
	if handler == "buff":
		player._buff_cast_indicator.begin(key)
	player.skill_used.emit(key)
	return true

func release(skill_key: String) -> void:
	if active and key == skill_key:
		released = true

func process(delta: float) -> bool:
	for i in range(_objects.size() - 1, -1, -1):
		if is_instance_valid(_objects[i].node) and str(_objects[i].get("tag", "")) == "robot":
			_objects[i].node.advance(delta)
			if _objects[i].node.finished: _objects[i].remaining = 0.0
		_objects[i].remaining -= delta * 1000.0
		if not is_instance_valid(_objects[i].node) or float(_objects[i].remaining) <= 0.0:
			if is_instance_valid(_objects[i].node):
				_objects[i].node.queue_free()
			_objects.remove_at(i)
	if not active:
		if player.is_skill_command_enabled() and Input.is_action_just_pressed("jump") and player.current_state == player.State.Down:
			var prefix: String = "atswordman" if player._char_name == "GhostKnight_female" else "atgunner"
			begin(player._build_skill_data("skill/" + prefix + "/quickstanding.skl"))
		return active
	if player._hitstop_scale() <= 0.0:
		return true
	var handler: String = str(runtime.handler)
	if handler == "chain" and player.animated_sprite.frame >= int(runtime.get("queue_frame", 0)):
		if Input.is_action_just_pressed("attack") or not hold_action.is_empty() and Input.is_action_pressed(hold_action):
			queued = true
	# 每个帧边界消费剩余delta；跨段不再丢掉一帧或重复推进身体时钟。
	var left: float = delta
	while active and left > 0.000000001:
		var sprite: AnimatedSprite2D = player.animated_sprite
		var boundary: float = player._body_clock.frame_seconds(sprite, sprite.frame) * (1.0 - sprite.frame_progress)
		if not sprite.is_playing():
			boundary = left
		var step: float = minf(left, maxf(0.000000001, boundary))
		if handler in ["buff", "summon"] and stage == 0:
			var wait: float = float(runtime.source.casting_ms) / maxf(player.get_speed_rate("cast speed"), 0.001)
			step = minf(step, maxf(0.000000001, (wait - stage_ms) / 1000.0))
		_horizontal(step)
		elapsed_ms += step * 1000.0
		stage_ms += step * 1000.0
		if handler == "buff" and stage == 0:
			player._buff_cast_indicator.update_cast(stage_ms, float(runtime.source.casting_ms) / maxf(player.get_speed_rate("cast speed"), 0.001))
		_visual_height()
		player._advance_body_animation(step)
		left = maxf(0.0, left - step)
		if not active:
			break
		if handler in ["buff", "summon"] and stage == 0 and stage_ms >= float(runtime.source.casting_ms) / maxf(player.get_speed_rate("cast speed"), 0.001) - 0.0001:
			if handler == "buff": player._buff_cast_indicator.complete()
			if handler == "summon":
				if runtime.has("robot"):
					var robot: Node2D = load("res://main/player/Gunner_female/GunnerRobot.tscn").instantiate()
					player._effect_root.add_child(robot)
					robot.setup(player, runtime.robot, _texture_cache)
					_objects.append({"node":robot,"remaining":float(runtime.robot.lifetime_ms)+3000.0,"tag":"robot"})
				for event: Dictionary in runtime.get("objects", {}).get(str(sprite.animation), []):
					if bool(event.get("on_finish", false)):
						_spawn_tracks(event.tracks)
				finish()
			else:
				_next_stage()
		elif handler == "crouch":
			var minimum: float = float(runtime.source.static_data[0])
			var maximum: float = float(runtime.source.level_one[0])
			if stage_ms >= maximum or stage_ms >= minimum and (released or hold_action.is_empty() or not Input.is_action_pressed(hold_action)):
				finish()
		elif handler == "rapid" and stage == 1:
			var firing_ms: float = elapsed_ms - _rapid_started
			_update_rapid_visual(firing_ms)
			while firing_ms >= _next_pulse:
				_pulse()
				_next_pulse += maxf(1.0, float(runtime.interval_ms))
			for i in range(_rapid_audio.size() - 1, -1, -1):
				if elapsed_ms >= float(_rapid_audio[i].at):
					player._emit_skill_audio_id(str(_rapid_audio[i].id))
					_rapid_audio.remove_at(i)
			if firing_ms >= float(runtime.maximum_ms) or firing_ms >= float(runtime.interval_ms) and (released or hold_action.is_empty() or not Input.is_action_pressed(hold_action) or Input.is_action_just_pressed("jump")):
				finish()
		elif handler == "chain" and queued and runtime.has("transition_frame") and sprite.frame >= int(runtime.transition_frame):
			_next_stage()
	return true

func _horizontal(delta: float) -> void:
	var motion: Dictionary = runtime.get("horizontal_motion", {})
	if motion.is_empty():
		return
	var source: Array = runtime.source.static_data
	var speed: float = float(source[int(motion.velocity_index)])
	var acceleration: float = float(source[int(motion.acceleration_index)])
	var end: float = _horizontal_time + delta
	if acceleration < 0.0:
		end = minf(end, speed / -acceleration)
	var start: float = minf(_horizontal_time, end)
	var distance: float = speed * (end - start) + acceleration * (end * end - start * start) * 0.5
	_horizontal_time += delta
	player.playable.move_native_horizontal(player._facing_sign(), maxf(0.0, distance))

func _play_stage(restart: bool = true) -> void:
	_events.clear()
	queued = false
	stage_ms = 0.0
	_horizontal_time = 0.0
	player._skill_combo_step = stage
	if restart:
		player._play_animation(player.State.SkillActive)
	var alias: String = str(player.animated_sprite.animation)
	var window: Array = runtime.get("playback_windows", {}).get(alias, [])
	if not window.is_empty():
		player.animated_sprite.set_frame_and_progress(int(window[0]), 0.0)
		player._body_clock.restart(player.animated_sprite)
	player._play_skill_effect(player._get_skill_effect_cfg(key), stage)
	if str(runtime.handler) == "rapid" and stage == 1 and _rapid_started < 0.0:
		_rapid_started = elapsed_ms
		for id: String in runtime.get("rapid_start_audio", []):
			player._emit_skill_audio_id(id)
		_update_rapid_visual(0.0)
	frame_changed()

func frame_changed() -> void:
	if not active:
		return
	var alias: String = str(player.animated_sprite.animation)
	var frame: int = player.animated_sprite.frame
	var window: Array = runtime.get("playback_windows", {}).get(alias, [])
	if not window.is_empty() and frame > int(window[1]):
		animation_finished()
		return
	for event: Dictionary in runtime.get("objects", {}).get(alias, []):
		if bool(event.get("on_finish", false)):
			continue
		var token: String = "%s:%d" % [alias, event.frame]
		if frame == int(event.frame) and not _events.has(token):
			_events[token] = true
			_spawn_tracks(event.tracks, bool(event.get("ground", false)))
	if bool(runtime.get("weapon_shot", false)) and stage == 1 and frame == int(runtime.get("shot_frame", 0)) and not _events.has("shot"):
		_events.shot = true
		_weapon_sound()

func _weapon_sound() -> void:
	var ids: Dictionary = {"revolver":"R_WREVOLVERA","automatic":"R_9MILLIA","bowgun":"R_BOWGUNA","hcannon":"R_HCANNONA","musket":"R_MUSKETA"}
	var weapon: String = player._get_weapon_type()
	if ids.has(weapon):
		player._emit_skill_audio_id(str(ids[weapon]))

func _pulse() -> void:
	var by_weapon: Dictionary = runtime.get("pulse_tracks_by_weapon", {})
	var variants: Array = runtime.get("pulse_variants", {}).get(_aim, [])
	_spawn_tracks(variants.pick_random() if not variants.is_empty() else by_weapon.get(player._get_weapon_type(), runtime.get("pulse_tracks", {}).get(_aim, [])))
	_spawn_tracks(runtime.get("projectiles", {}).get(_aim, {}).get("tracks", []))
	var id: String = str(runtime.get("pulse_audio", ""))
	if not id.is_empty():
		player._emit_skill_audio_id(id)
	for event: Dictionary in runtime.get("pulse_audio_group", []):
		_rapid_audio.append({"at":elapsed_ms + float(event.delay_ms), "id":event.id})
	_shots += 1

func _update_rapid_visual(firing_ms: float) -> void:
	var visual: Dictionary = runtime.get("rapid_visual", {})
	if visual.is_empty(): return
	if _rapid_visual_phase.is_empty():
		_rapid_visual_phase = "start"
		_spawn_tracks(visual.start, false, "rapid_flame")
	var start_ms := 0.0
	for frame: Dictionary in visual.start[0].frames: start_ms += float(frame.delay)
	if firing_ms >= start_ms and _rapid_visual_phase == "start":
		_rapid_visual_phase = "loop"
		var tracks: Array = visual.loop.duplicate(true)
		for track: Dictionary in tracks:
			track.loop = true
			track.lifetime_ms = float(runtime.maximum_ms)
		_spawn_tracks(tracks, false, "rapid_flame")

func animation_finished() -> bool:
	if not active:
		return false
	var handler: String = str(runtime.handler)
	if handler == "crouch" or handler in ["buff", "summon"] and stage == 0:
		return true
	if handler == "chain" and stage + 1 < player._skill_anim_total and not queued:
		finish()
	elif handler == "rapid" and stage == 1:
		_play_stage()
	elif handler == "grab_shoot" and stage == 1:
		_pulse()
		_weapon_sound()
		if _shots < int(runtime.shots):
			_play_stage()
		else:
			finish()
	else:
		_next_stage()
	return true

func _next_stage() -> void:
	if stage + 1 >= player._skill_anim_total:
		finish()
		return
	if bool(runtime.get("turn_between_stages", false)):
		if Input.is_action_pressed("left"):
			player.playable.facing_right = false
			player.animated_sprite.flip_h = true
		elif Input.is_action_pressed("right"):
			player.playable.facing_right = true
			player.animated_sprite.flip_h = false
	stage += 1
	_play_stage()

func _visual_height() -> void:
	var handler: String = str(runtime.handler)
	if handler not in ["air_drop", "counter"]:
		return
	var alias: String = str(player.animated_sprite.animation)
	var duration: float = 0.0
	for delay: Variant in player._anim_clips_data[alias].delay:
		duration += float(delay)
	duration /= maxf(player.get_speed_rate("attack speed"), 0.001)
	if handler == "air_drop":
		player.jump_z = maxf(0.0, _initial_z * (1.0 - stage_ms / maxf(1.0, duration / float(runtime.landing_divisor))))
	else:
		# SQR第一段前半向上500、后半向下500；仅呈现位移，不伪造反击目标。
		player.jump_z = maxf(0.0, minf(stage_ms, maxf(0.0, duration - stage_ms)) * 0.5) if stage == 0 else 0.0
	player.animated_sprite.position.y = -player.jump_z
	player.visual_root.position.y = -player.jump_z

func finish(change_state: bool = true) -> void:
	if not active:
		return
	_rapid_audio.clear()
	if str(runtime.get("handler", "")) == "rapid":
		for object: Dictionary in _objects:
			if str(object.get("tag", "")) == "rapid_flame" and is_instance_valid(object.node):
				object.node.call("stop")
				object.node.queue_free()
		if change_state and not _rapid_visual_phase.is_empty():
			_spawn_tracks(runtime.get("rapid_visual", {}).get("end", []))
		_rapid_visual_phase = ""
	if stage == 0 and str(runtime.handler) == "buff": player._buff_cast_indicator.cancel()
	if str(runtime.handler) in ["air_drop", "counter"]:
		player.jump_z = 0.0
		player.jump_velocity = 0.0
		player.is_jumping = false
		player.animated_sprite.position.y = 0.0
		player.visual_root.position.y = 0.0
	active = false
	key = ""
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	if not change_state and is_instance_valid(player._native_effect_player):
		player._native_effect_player.stop()
	if change_state:
		player._change_state(player.State.Move if player._has_move_input() else player.State.Stay)

func _spawn_tracks(definitions: Array, ground: bool = false, tag: String = "") -> void:
	if definitions.is_empty():
		return
	var tracks: Array = definitions.duplicate(true)
	var life: float = 0.0
	for track: Dictionary in tracks:
		track.detached = true
		track.group = "female_basic_object"
		if track.has("origin_xyz"):
			# Raw object ANI is relative to its native XYZ origin, not the body canvas anchor.
			var origin: Array = track.origin_xyz
			var root_offset: Vector2 = player._effect_root.global_position - player.global_position
			track.object_space = true
			# DNF物理原点到本项目身体中心的平移仍保留，但不能随ANI缩放倍率再放大。
			track.offset = [float(origin[0]) - player._fx_dnf_k.x - root_offset.x * player._facing_sign(), float(origin[1]) - float(origin[2]) - player._fx_dnf_k.y - root_offset.y]
		if ground:
			var offset: Array = track.get("offset", [0.0, 0.0])
			track.offset = [float(offset[0]), float(offset[1]) + player.jump_z]
		var duration: float = 0.0
		for frame: Dictionary in track.frames:
			duration += float(frame.delay)
		life = maxf(life, float(track.get("start_ms", 0.0)) + float(track.get("lifetime_ms", duration)))
	var renderer: Node2D = Renderer.new()
	renderer.call("use_texture_cache", _texture_cache)
	player._effect_root.add_child(renderer)
	renderer.set("follow_owner_clock", false)
	renderer.call("play_tracks", player, tracks)
	_objects.append({"node":renderer,"remaining":life,"tag":tag})
