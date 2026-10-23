extends SceneTree
## 男鬼基础主动表现门禁：真实施放/条件/连段/声音/打断/独立对象，30/60/144FPS。
var fails: int = 0
var audio: Array[AudioStream] = []
var player: BasePlayerCharacter
var basic: RefCounted
const PREFIX: String = "skill/swordman/"

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func recorded(stream: AudioStream, _volume: float, _pan: float) -> void:
	audio.append(stream)

func heard_audio(id: String) -> bool:
	return audio_count(id) > 0

func audio_count(id: String) -> int:
	player.call("_get_audio_map")
	var candidates: Array[AudioStream] = []
	for event: Dictionary in player.get("_animation_audio_events").get(id, []):
		if not bool(event.get("silent", false)):
			var pack: String = str(event.get("npk", ""))
			var stream: AudioStream = DnfRuntimeAssets.packed_sound_stream(pack, str(event.file), "GhostKnight_male") if not pack.is_empty() else DnfRuntimeAssets.sound_stream_any("swordman", str(event.file), "GhostKnight_male")
			if stream != null and not candidates.has(stream):
				candidates.append(stream)
	var result: int = 0
	for stream: AudioStream in audio:
		if candidates.has(stream):
			result += 1
	return result

func reset() -> void:
	var shadow: Node2D = player.get("_normal_attack_afterimage")
	if is_instance_valid(shadow):
		shadow.call("clear")
	basic.call("finish", false)
	player.skill_playing = false
	player.current_skill_data = null
	player.is_jumping = false
	player.jump_z = 0.0
	player.jump_velocity = 0.0
	player.animated_sprite.position.y = 0.0
	player.visual_root.position.y = 0.0
	player.position = Vector2(560, 350)
	player.call("_change_state", player.State.Stay)
	player.stats.mp = 100000
	root.get_node("SkillManager").get("_cooldowns").clear()
	audio.clear()

func cast(slug: String) -> void:
	player.try_cast_skill_key(PREFIX + slug + ".skl")

func wave_objects() -> Array:
	var result: Array = []
	for object: Dictionary in basic.get("_objects"):
		if is_instance_valid(object.node):
			var tracks: Array = object.node.get("tracks")
			if not tracks.is_empty() and str(tracks[0].definition.ani).contains("/normalwave"):
				result.append(object)
	return result

func advance(seconds: float, fps: int) -> void:
	var remaining: float = seconds
	while remaining > 0.0000001:
		var step: float = minf(remaining, 1.0 / float(fps))
		player.call("_process", step)
		remaining -= step

func check_upper_cancel(fps: int) -> void:
	var upper: String = PREFIX + "upperslash.skl"
	var manager: Node = root.get_node("SkillManager")
	# 当前上挑工程配置可为零消耗/零冷却；仅测试内存副本覆盖为非零，验证取消不绕门禁。
	var skills: Dictionary = player._get_skills_json()
	var original: Dictionary = skills[upper]
	skills[upper] = original.duplicate(true)
	skills[upper].mp_cost = 6
	skills[upper].cooldown = 2.0
	for hit in range(1, player._get_max_combo() + 1):
		var attack: int = player._attack_states_of_hit(hit, player._get_max_combo())[0]
		for phase in [0, 1, 2]:
			reset()
			player.combo_step = hit
			player.set("_attack_hit", hit)
			player.call("_change_state", attack)
			var count: int = player.animated_sprite.sprite_frames.get_frame_count(player.animated_sprite.animation)
			var frame: int = 0 if phase == 0 else int(count / 2) if phase == 1 else count - 1
			player.animated_sprite.set_frame_and_progress(frame, 0.3)
			player.combo_step = hit + 1
			var mp: float = player.stats.mp
			var cost: float = player._build_skill_data(upper).mp_cost
			player.try_cast_skill_key(upper)
			check(player.current_state == player.State.SkillActive and str(player.animated_sprite.animation) == "Up_Attack", "upper cancels normal hit/phase %s/%s immediately fps=%s" % [hit,phase,fps])
			check(player.animated_sprite.frame == 0 and player.current_skill_data.skill_id == upper, "cancel starts the actual upper body from frame zero")
			check(not player.box_painter.attack_active, "upper startup does not retain the cancelled normal attack hitbox")
			check(player.combo_step == 0 and player.get("_attack_hit") == 0 and is_zero_approx(player.combo_timer), "cancel clears the queued normal combo")
			check(is_equal_approx(player.stats.mp, mp-cost) and manager.is_on_cooldown(upper), "cancel charges target skill once")
			player.try_cast_skill_key(upper)
			check(is_equal_approx(player.stats.mp, mp-cost), "upper cannot cancel/restart itself or double charge")
			advance(2.0, fps)
			check(player.current_state == player.State.Stay and player.combo_step == 0, "cancelled normal animation never resumes after upper")
	for denied: String in ["mp", "cooldown", "other_skill"]:
		reset()
		player.combo_step = 1
		player.set("_attack_hit", 1)
		player.call("_change_state", player.State.Attack1)
		player.animated_sprite.set_frame_and_progress(0, 0.4)
		player.combo_step = 2
		if denied == "mp":
			player.stats.mp = 0
		elif denied == "cooldown":
			manager.start_cooldown(upper, 20.0)
		var mp: float = player.stats.mp
		player.try_cast_skill_key(PREFIX + "khazan.skl" if denied == "other_skill" else upper)
		check(player.current_state == player.State.Attack1 and player.combo_step == 2 and player.animated_sprite.frame == 0 and is_equal_approx(player.animated_sprite.frame_progress, 0.4), denied + " keeps current normal attack and queued hit")
		check(is_equal_approx(player.stats.mp, mp), denied + " does not consume MP")
		var shadow: Node2D = player.get("_normal_attack_afterimage")
		check(not is_instance_valid(shadow) or not shadow.get("active"), denied + " cannot create a cancellation afterimage")
	for forbidden: int in [player.State.Damage1, player.State.Dead, player.State.Down, player.State.JumpAttack]:
		reset()
		player.call("_change_state", forbidden)
		player.try_cast_skill_key(upper)
		check(player.current_state == forbidden, "upper normal cancel does not open protected/air states " + str(forbidden))
	reset()
	player.combo_step = 1
	player.set("_attack_hit", 1)
	player.call("_change_state", player.State.Attack1)
	await process_frame
	player._skill_input.clear()
	Input.action_press("skill_z")
	player.call("_process", 1.0/float(fps))
	check(player.current_state == player.State.SkillActive and player.current_skill_data.skill_id == upper, "real Z input cancels normal attack through the shared skill entry")
	Input.action_release("skill_z")
	await process_frame
	reset()
	player.combo_step = 1
	player.set("_attack_hit", 1)
	player.call("_change_state", player.State.Attack1)
	var commands: Dictionary = player._skill_command_table.duplicate(true)
	player._skill_command_table["Z"] = PREFIX + "khazan.skl"
	player._skill_input.clear()
	Input.action_press("skill_z")
	player.call("_process", 1.0/float(fps))
	check(player.current_state == player.State.Attack1, "Z does not grant cancellation to a different bound skill")
	Input.action_release("skill_z")
	player._skill_command_table = commands
	await process_frame
	reset()
	skills[upper] = original

func check_more_normal_cancels(fps: int) -> void:
	for slug: String in ["backstep", "guard", "hardattack", "tripleslash", "vaneslash"]:
		for hit in range(1, player._get_max_combo() + 1):
			for late: bool in [false, true]:
				reset()
				player.combo_step = hit
				player.set("_attack_hit", hit)
				player.call("_change_state", player._attack_states_of_hit(hit, player._get_max_combo())[0])
				if late:
					var last: int = player.animated_sprite.sprite_frames.get_frame_count(player.animated_sprite.animation) - 1
					player.animated_sprite.set_frame_and_progress(last, 0.4)
				player.combo_step = hit + 1
				var key: String = PREFIX + slug + ".skl"
				player.try_cast_skill_key(key)
				if slug == "backstep":
					check(player.current_state == player.State.Backstep and player.is_backstepping, "backstep cancels normal attack with native physical backstep")
				else:
					check(player.current_state == player.State.SkillActive and basic.get("key") == key, slug + " cancels normal hit %s phase %s at %s" % [hit,late,fps])
				check(player.combo_step == 0 and player.get("_attack_hit") == 0, slug + " clears buffered normal combo")
				advance(3.0, fps)
				check(player.current_state == player.State.Stay and player.combo_step == 0, slug + " never resumes the cancelled normal attack")
		# 非零MP/CD门禁同样作用于MaleBasicSkills独立施放入口。
		var skills: Dictionary = player._get_skills_json()
		var key: String = PREFIX + slug + ".skl"
		var original: Dictionary = skills[key]
		skills[key] = original.duplicate(true)
		skills[key].mp_cost = 6
		for blocked: String in ["mp", "cooldown"]:
			reset()
			player.combo_step = 1
			player.set("_attack_hit", 1)
			player.call("_change_state", player.State.Attack1)
			player.combo_step = 2
			if blocked == "mp":
				player.stats.mp = 0
			else:
				root.get_node("SkillManager").start_cooldown(key, 20.0)
			var old_mp: float = player.stats.mp
			player.try_cast_skill_key(key)
			check(player.current_state == player.State.Attack1 and player.combo_step == 2 and is_equal_approx(player.stats.mp, old_mp), slug + " denied by " + blocked + " preserves attack")
			var shadow: Node2D = player.get("_normal_attack_afterimage")
			check(not is_instance_valid(shadow) or not shadow.get("active"), slug + " denied by " + blocked + " creates no afterimage")
		skills[key] = original
	reset()
	player.combo_step = 1
	player.set("_attack_hit", 1)
	player.call("_change_state", player.State.Attack1)
	await process_frame
	Input.action_press("down")
	Input.action_press("jump")
	player.call("_process", 1.0 / float(fps))
	check(player.current_state == player.State.Backstep and player.is_backstepping, "real down+C cancels normal attack")
	Input.action_release("down")
	Input.action_release("jump")
	await process_frame
	advance(2.0, fps)
	reset()
	player.combo_step = 1
	player.set("_attack_hit", 1)
	player.call("_change_state", player.State.Attack1)
	Input.action_press("jump")
	player.call("_process", 1.0 / float(fps))
	check(player.current_state == player.State.Attack1 and not player.is_jumping, "plain C cannot cancel normal attack")
	Input.action_release("jump")
	await process_frame
	reset()


func check_cancel_afterimage(fps: int) -> void:
	for flipped: bool in [false, true]:
		for slug: String in ["upperslash", "backstep", "guard", "hardattack", "tripleslash", "vaneslash"]:
			reset()
			player.animated_sprite.flip_h = flipped
			player.call("_change_state", player.State.Attack2)
			player.animated_sprite.frame = 3
			player.call("_on_animated_frame_changed")
			var originals: Array[Dictionary] = []
			for part: Node in player.visual_root.get_children():
				for layer: Node in part.get_children():
					if layer is Sprite2D and layer.is_visible_in_tree() and layer.texture != null and str(part.name).to_lower() in player.EQUIP_RENDER_ORDER:
						originals.append({"texture": layer.texture, "position": layer.position, "flip": layer.flip_h})
			cast(slug)
			var shadow: Node2D = player.get("_normal_attack_afterimage")
			check(shadow != null and shadow.get("active"), "successful cancel generates frozen pose " + slug)
			check(shadow.get_parent() == player.visual_root and shadow.get_index() < player.visual_root.get_node("Skin").get_index(), "afterimage follows the render anchor behind the new pose")
			var pose: Node2D = shadow.get("_pose")
			check(pose.get_child_count() == originals.size() and originals.size() > 0, "capture includes only visible equipment layers")
			var frozen: Array[Dictionary] = []
			for i in mini(pose.get_child_count(), originals.size()):
				var copy: Sprite2D = pose.get_child(i)
				check(copy.texture == originals[i].texture and copy.position == originals[i].position and copy.flip_h == flipped, "frozen texture/offset/facing belongs to the interrupted normal attack")
				frozen.append({"texture": copy.texture, "position": copy.position, "flip": copy.flip_h})
			advance(0.3, fps)
			check(is_equal_approx(shadow.scale.x, 1.1), "native 600ms scale is independent of skill/body speed")
			var material: ShaderMaterial = shadow.get("_material")
			check(is_equal_approx(float(material.get_shader_parameter("tone")), 191.0 / 255.0), "native grey truncates at midpoint")
			check(is_equal_approx(float(material.get_shader_parameter("opacity")), 85.0 / 255.0), "white parameter fades over 450ms")
			for i in frozen.size():
				var copy: Sprite2D = pose.get_child(i)
				check(copy.texture == frozen[i].texture and copy.position == frozen[i].position and copy.flip_h == frozen[i].flip, "new skill cannot advance or mirror the frozen pose")
			advance(0.31, fps)
			check(not shadow.get("active") and not shadow.visible and pose.get_child_count() == 0, "600ms cleanup releases snapshot texture references")
	reset()
	cast("upperslash")
	var shadow: Node2D = player.get("_normal_attack_afterimage")
	check(not shadow.get("active"), "casting from idle does not create a cancellation afterimage")
	reset()
	player.animated_sprite.flip_h = false

func run() -> void:
	root.size = Vector2i(1119, 600)
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	root.get_node("EventBus").sfx_play_stream.connect(recorded)
	root.get_node("EventBus").voice_play_stream.connect(recorded)
	var source_path: String = "res://main/player/GhostKnight_male/GhostKnight_male.json"
	var before: String = ConfigStore.read_text(source_path).sha256_text()
	player = (load("res://main/player/GhostKnight_male/GhostKnight_male.tscn") as PackedScene).instantiate()
	holder.add_child(player)
	for i in 80:
		await process_frame
	player.set_process(false)
	player.set_physics_process(false)
	root.get_node("GameHUD").set_process(false)
	basic = player.get("_basic_skills")
	# 冷启动后即可施放：释放、接段关键帧不再首次解整IMG。
	var prepared: Dictionary = basic.get("_texture_cache")
	check(not prepared.is_empty(), "impact textures prepared during character setup")
	var prepared_before: int = prepared.size()
	player.set_growtype(0)
	for slug: String in ["normalwave", "hopsmash", "khazan", "vaneslash", "tripleslash", "moonlightslash", "upperslash", "gorecross"]:
		reset()
		cast(slug)
		advance(0.3 if slug == "normalwave" else 0.9,144)
		for object: Dictionary in basic.get("_objects"):
			check(is_same(object.node.get("_cache"),prepared), "independent effect reuses the prepared texture objects")
			object.node.call("update_at",100.0)
		advance(3.0,144)
		check(prepared.size() == prepared_before, slug + " first cast requires no new texture creation")
	var source: Dictionary = ConfigStore.read_dict("res://main/player/GhostKnight_male/npk/86幻境男鬼基础技能表现来源.manifest.json")
	var sounds: Dictionary = ConfigStore.read_dict("res://config/dnf_audio_map.json").events
	var verified_audio: Dictionary = {}
	for id: String in source.audio_ids:
		check(sounds.has(id), "native sound ID mapped " + id)
		for event: Dictionary in sounds.get(id, []):
			if bool(event.get("silent", false)):
				continue
			var file: String = str(event.file)
			if not verified_audio.has(file):
				verified_audio[file] = true
				var pack: String = str(event.get("npk", ""))
				var stream: AudioStream = DnfRuntimeAssets.packed_sound_stream(pack, file, "GhostKnight_male") if not pack.is_empty() else DnfRuntimeAssets.sound_stream_any("swordman", file, "GhostKnight_male")
				check(stream != null, "actual native sound stream exists " + file)
	var catalog: Dictionary = player.get_native_skill_catalog()
	var skills: Dictionary = player.call("_get_skills_json")
	var all: Array = catalog.common + catalog.pages.sp.jobs["0"].nodes
	var active_count: int = 0
	var passive_count: int = 0
	for record: Dictionary in all:
		var key: String = str(record.skill_key)
		if str(skills[key].type) == "[active]":
			active_count += 1
			for profession in 5:
				player.set_growtype(profession)
				var belongs: bool = false
				for owner: Variant in catalog.skills[key].professions:
					belongs = belongs or int(owner) == profession
				check(player.is_skill_available(key) == belongs, key + " obeys native profession ownership")
		else:
			passive_count += 1
			check(not player.is_skill_implemented(key), key + " passive is not disguised as a body animation")
	check(active_count == 18 and passive_count == 11, "18 active/contextual + 11 passive entries")
	player.set_growtype(0)
	for fps in [30,60,144]:
		await process_frame
		await check_upper_cancel(fps)
		await check_more_normal_cancels(fps)
		check_cancel_afterimage(fps)
		reset()
		cast("upperslash")
		check(player._anim_clips_data.Up_Attack.delay == [50.0,50.0,50.0,50.0,50.0,50.0,50.0,50.0,150.0], "upper body restores original 86 frame delays instead of nine 100ms frames")
		check(heard_audio("UPPER_SLASH_01"), "upper slash starts with the native slash sound")
		advance(1.5,fps)
		reset()
		cast("gorecross")
		advance(0.14,fps)
		var weapon_id: Dictionary = {"ssword":"R_MINERALSWDA", "katana":"R_KATANAA", "club":"R_STICKA", "hsword":"R_SQUARESWDA", "beamsword":"R_BEAMSWDA"}
		check(audio_count("GORECROSS_ATK3") == 1, "cross first slash uses the user confirmed third-cut sound once")
		check(not heard_audio(str(weapon_id[player._get_weapon_type()])), "cross first slash no longer adds generic weapon swing")
		advance(0.4,fps)
		check(audio_count("GORECROSS_ATK3") == 2 and not heard_audio("SWD_BAL_END"), "cross second slash uses the same sound without the old replacement")
		advance(1.2,fps)
		check(audio_count("GORECROSS_ATK3") == 3, "cross three cuts play the same sound exactly three times")
		reset()
		cast("hardattack")
		check(basic.get("active"), "ghost slash starts")
		check(audio.size() == 2, "ghost slash voice and weapon swing once, no duplicated frame zero")
		advance(2.0, fps)
		check(not basic.get("active") and player.current_state == player.State.Stay, "ghost slash finishes at %s active=%s state=%s" % [fps,basic.get("active"),player.current_state])
		for slug in ["tripleslash", "moonlightslash"]:
			reset()
			cast(slug)
			var count: int = 3 if slug == "tripleslash" else 2
			for stage in count:
				check(basic.get("stage") == stage, slug + " native basic stage count expected=" + str(stage) + " actual=" + str(basic.get("stage")))
				var clip: String = str(player.animated_sprite.animation)
				check(not clip.ends_with("4") and not clip.ends_with("5") and not clip.contains("full"), "no advanced extra stages")
				var duration: float = 0.0
				var frames: SpriteFrames = player.animated_sprite.sprite_frames
				if stage + 1 < count:
					cast(slug)
					var renderer: Node = player.get("_native_effect_player")
					var old_tracks: int = renderer.get("tracks").size()
					for frame in 3:
						duration += player._body_clock.frame_seconds(player.animated_sprite,frame)
					advance(duration + 0.00001,fps)
					check(basic.get("stage") == stage + 1, slug + " buffered chain enters at source frame 3 without recovery delay")
					check(renderer.get("tracks").size() > old_tracks, slug + " next slash preserves previous effect tail")
				else:
					advance(1.5,fps)
			advance(1.0,fps)
			check(not basic.get("active"), slug + " chain terminates")
		for right: bool in [true, false]:
			reset()
			player.playable.facing_right = right
			player.facing_right = right
			player.animated_sprite.flip_h = not right
			cast("tripleslash")
			var start_x: float = player.position.x
			advance(0.2,fps)
			check(absf(player.position.x - start_x - player._facing_sign()*100.0) < 0.05, "triple slash X integrates source 600/-1000 in both directions at " + str(fps))
			advance(1.5,fps)
		player.playable.facing_right = true
		player.facing_right = true
		player.animated_sprite.flip_h = false
		reset()
		cast("ashenfork")
		check(not basic.get("active"), "silver falling blade rejected on ground")
		cast("jumpattackmulti")
		check(not basic.get("active"), "aerial combo rejected on ground")
		cast("dashattackmultihit")
		check(not basic.get("active"), "extra thrust requires dash")
		cast("quickstanding")
		check(not basic.get("active"), "quick standing requires down")
		for slug in ["ashenfork", "jumpattackmulti"]:
			reset()
			player.call("_start_jump")
			advance(0.25,fps)
			cast(slug)
			check(basic.get("active"), slug + " casts airborne")
			advance(2.0,fps)
			check(not player.is_jumping and not basic.get("active"), slug + " lands without lock")
			check(is_zero_approx(player.visual_root.position.y), "air skill resets visual height")
		reset()
		player.call("_change_state",player.State.Dash)
		cast("dashattackmultihit")
		check(str(player.animated_sprite.animation) == "basic_dashattack", "thrust starts with native dash attack")
		cast("dashattackmultihit")
		advance(1.15,fps)
		check(basic.get("stage") == 1, "extra attack enters thrust stage")
		advance(1.5,fps)
		check(not basic.get("active"), "dash thrust finishes")
		for slug in ["jumppowerup", "magicalattackup", "superarmoroncast", "khazan"]:
			reset()
			cast(slug)
			advance(0.1,fps)
			check(str(player.animated_sprite.animation) == ("basic_throw1" if slug == "khazan" else "basic_summon1"), slug + " uses its own casting pose")
			advance(2.0,fps)
			check(not basic.get("active"), slug + " finishes casting")
		reset()
		cast("normalwave")
		advance(0.04,fps)
		check(player.animated_sprite.frame == 0, "wave waits only for native residual casting time")
		advance(0.07,fps)
		check(player.animated_sprite.frame > 0 and player.animated_sprite.frame < 3, "wave prepares visibly instead of freezing for total casting time")
		check(wave_objects().is_empty(), "wave does not launch before the native third frame")
		advance(0.18,fps)
		var objects: Array = wave_objects()
		check(not objects.is_empty(), "wave spawns independent native effect")
		if not objects.is_empty():
			var effect: Node2D = objects.back().node
			check(not effect.get("follow_owner_clock"), "projectile does not inherit later body speed")
		advance(2.0,fps)
		check(not basic.get("active"), "wave releases movement")
		for facing in [-1.0, 1.0]:
			for charged in [false, true]:
				reset()
				player.animated_sprite.flip_h = facing < 0.0
				if charged:
					Input.action_press("skill_z")
				cast("hopsmash")
				var peak: float = 0.0
				var previous_z: float = 0.0
				var descending: bool = false
				# 下落沿身体时间连续推进，不能到落地帧一次清掉大段高度。
				var max_height: float = 120.0 if charged else 50.0
				var max_rate: float = player.get_speed_rate("attack speed") * (1.0 if charged else 1.5)
				var landing_span: float = 0.0
				for frame in [2,3]:
					landing_span += float(player._anim_clips_data.basic_hopsmash.delay[frame]) / 1000.0
				var descent_bound: float = 2.0 * max_height * max_rate / landing_span / float(fps) + 2.0
				for tick in fps * 3:
					advance(1.0 / float(fps), fps)
					peak = maxf(peak, player.jump_z)
					if str(player.animated_sprite.animation) == "basic_hopsmash" and player.animated_sprite.frame >= 2:
						if descending:
							check(player.jump_z <= previous_z + 0.01 and previous_z - player.jump_z <= descent_bound, "continuous mountain crash descent fps=%s delta=%s" % [fps,previous_z-player.jump_z])
						descending = true
					previous_z = player.jump_z
				Input.action_release("skill_z")
				var distance: float = 200.0 if charged else 50.0
				check(is_equal_approx(player.position.x, 560.0 + facing * distance), "mountain crash distance charge=%s fps=%s actual=%s" % [charged,fps,player.position.x])
				check(peak > (80.0 if charged else 30.0), "mountain crash shows native two phase height")
				check(not basic.get("active") and is_zero_approx(player.jump_z) and is_zero_approx(player.visual_root.position.y), "mountain crash lands and releases visual height")
		player.animated_sprite.flip_h = false
		reset()
		cast("vaneslash")
		var renderer: Node2D = player.get("_native_effect_player")
		check(renderer.get("tracks").size() == 2, "vane try has native upper and dust layers")
		renderer.set_process(false)
		renderer.call("update_at",150.0)
		var visible: bool = false
		for track: Dictionary in renderer.get("tracks"):
			visible = visible or track.sprite.visible
		check(visible, "vane first segment displays native effect after its source blank frame")
		advance(0.6,fps)
		check(basic.get("active") and basic.get("stage") == 1 and basic.get("_grab_target") == null, "vane empty cast advances presentation without a fake target")
		check(str(player.animated_sprite.animation) == "basic_vaneslash", "vane followup body is played")
		check(renderer.get("tracks").size() == 1 and str(renderer.get("tracks")[0].definition.ani).ends_with("/vaneslash/smash.ani"), "vane followup has native smash layer")
		var vane_count: int = 0
		for object: Dictionary in basic.get("_objects"):
			if str(object.get("tag", "")) == "vane":
				vane_count += 1
				check(float(object.remaining) < 3000.0, "preview ring does not hold a placeholder for ten seconds")
				var tracks: Array = object.node.get("tracks")
				check(tracks.size() == 1 and str(tracks[0].definition.ani).ends_with("/vaneslash.ani"), "normal no-grab alternative is not mixed with the main ring")
				var ring: Node2D = object.node
				for frame: Dictionary in tracks[0].definition.frames:
					check(float(frame.delay) <= 70.0, "empty-cast ring has no artificial wait for body recovery")
				ring.call("update_at",890.0)
				check(tracks[0].index == 12, "vane ring reaches the last expansion frame")
				ring.call("update_at",920.0)
				check(tracks[0].index == 13 and tracks[0].sprite.visible, "vane ring continues straight into disappearance without a static control frame")
				var original: Array = basic.get("definition").objects.vane[0].frames
				check(original.size() == 20 and float(original[13].delay) == 10000.0, "vane preview does not rewrite source hold data")
		check(vane_count == 1, "vane followup creates one native ring")
		advance(3.0,fps)
		check(not basic.get("active"), "complete vane presentation ends")
		reset()
		cast("vaneslash")
		basic.call("confirm_grab",holder)
		check(str(player.animated_sprite.animation) == "basic_vaneslash", "confirmed contact reaches throw body")
		advance(3.0,fps)
		check(not basic.get("active"), "wave wheel followup finishes")
		reset()
		cast("hardattack")
		player.call("_change_state",player.State.Damage1)
		check(not basic.get("active") and player.current_skill_data == null, "damage cancels basic presentation")
		check(player.current_state == player.State.Damage1, "cancel preserves incoming damage state")
		print("BASIC ACTIONS FPS=",fps," complete")
	# 按住格挡和蹲伏；无需模拟碰撞或改动伤害规则。
	reset()
	Input.action_press("attack")
	cast("guard")
	advance(1.0,60)
	check(basic.get("active") and player.animated_sprite.frame == 0,"guard holds without advancing ten second ANI")
	Input.action_release("attack")
	player.release_skill_key(PREFIX+"guard.skl")
	advance(0.05,60)
	check(not basic.get("active"),"guard releases immediately")
	reset()
	player.call("_change_state",player.State.Down)
	Input.action_press("jump")
	cast("quickstanding")
	advance(0.1,60)
	player.release_skill_key(PREFIX+"quickstanding.skl")
	advance(0.1,60)
	check(basic.get("active"),"quick standing respects native minimum duration")
	Input.action_release("jump")
	advance(0.2,60)
	check(not basic.get("active"),"quick standing releases after minimum")
	# 基础黄色与阿修罗蓝白素材分开，重复施放和切回基础均不能串缓存。
	for profession in [0,1,2,3,4,0]:
		reset()
		player.set_growtype(profession)
		cast("normalwave")
		check(is_equal_approx(float(basic.call("_wave_hold_ms")),71.0), "native residual hold is 50ms scaled by cast700")
		advance(0.3,144)
		var waves: Array = wave_objects()
		check(not waves.is_empty(), "wave launches in every supported profession")
		if not waves.is_empty():
			var path: String = str(waves.back().node.get("tracks")[0].definition.ani)
			check(path.ends_with("normalwavefire_light/light_normalwavefire.ani") if profession == 4 else path == "passiveobject/unclebang_shared_passive_object/swordman/animation/normalwave/normalwave.ani", "same family yellow/blue wave selection profession=" + str(profession))
			var chosen: Array = waves.back().node.get("tracks")[0].definition.frames
			check(chosen.size() == 5, "wave keeps the original five-frame form")
			for frame: Dictionary in chosen:
				check(str(frame.img).ends_with("/light_hadouken_hadou.img") if profession == 4 else str(frame.img).ends_with("/hadouken_hadou.img"), "wave uses the same family source, not legacy NormalWave1/2")
				check(int(frame.delay) == 65 and is_equal_approx(float(frame.pos[0]),-100.0) and is_equal_approx(float(frame.pos[1]),-231.0), "wave timing and source anchor stay unchanged")
		check((basic.get("definition") as Dictionary).get("objects", {}).get("cast", []).is_empty(), "no extra legacy slash/flame layer")
		advance(2.0,144)
	player.set_growtype(0)
	# 首次技能按键不能被同一帧再次消费，造成三段斩自动追加。
	reset()
	await process_frame
	Input.action_press("skill_z")
	cast("tripleslash")
	advance(0.01,60)
	check(not basic.get("queued"), "initial cast key is not consumed as a second slash")
	Input.action_release("skill_z")
	await process_frame
	advance(2.0,60)
	check(not basic.get("active") and basic.get("stage") == 0, "single press only plays the first slash")
	# 法阵离开召唤动作后继续；再次召唤只留当前法阵，到期停止循环。
	reset()
	cast("khazan")
	check(str(player.animated_sprite.animation) == "basic_throw1", "khazan starts with native forward hand pose instead of raised-hand summon")
	check(str(player._anim_clips_data.basic_throw1.pvf_path).ends_with("/throw1.ani"), "khazan forward hand pose comes from the 86 source ANI")
	advance(2.0,60)
	var old_circle: Node2D = null
	for object: Dictionary in basic.get("_objects"):
		if str(object.get("tag", "")) == "khazan":
			old_circle = object.node
	check(is_instance_valid(old_circle), "summoned circle survives casting recovery")
	reset()
	cast("khazan")
	advance(2.0,60)
	check(old_circle.is_queued_for_deletion(), "replacement summon retires the previous circle")
	var circle_count: int = 0
	for object: Dictionary in basic.get("_objects"):
		if str(object.get("tag", "")) != "khazan":
			continue
		circle_count += 1
		var circle: Node2D = object.node
		circle.set_process(false)
		circle.call("update_at",61000.0)
		for track: Dictionary in circle.get("tracks"):
			check(not track.sprite.visible, "circle and disappearance stop after native lifetime")
	check(circle_count == 1, "one circle per caster after replacement")
	check(heard_audio("SM_GHOST_KAZHAN") and heard_audio("GHOST_KAJAN"), "khazan has separate caster voice and object sound")
	for object: Dictionary in basic.get("_objects"):
		if str(object.get("tag", "")) != "khazan":
			continue
		var circle: Node2D = object.node
		circle.call("update_at",0.0)
		var ghosts: Array = []
		for track: Dictionary in circle.get("tracks"):
			check(is_equal_approx(float(track.definition.offset[0]),122.0), "khazan object has native forward offset instead of caster center")
			if str(track.definition.ani).get_file() in ["khazan1.ani", "khazan2.ani"]:
				ghosts.append(track)
				check(is_zero_approx(track.sprite.modulate.a), "khazan ghost starts transparent")
		circle.call("update_at",520.0)
		for track: Dictionary in ghosts:
			check(is_equal_approx(track.sprite.modulate.a,90.0/255.0), "khazan ghost gradually appears halfway")
		circle.call("update_at",1500.0)
		for track: Dictionary in ghosts:
			check(is_equal_approx(track.sprite.modulate.a,180.0/255.0), "khazan ghost stays at native alpha180 after animation loop")
		var old_world: Vector2 = ghosts[0].sprite.global_position
		player.position.x += 80.0
		circle.call("update_at",1500.0)
		check(ghosts[0].sprite.global_position.is_equal_approx(old_world), "summoned khazan is fixed after caster walks away")
	basic.call("process",62.0)
	check((basic.get("_objects") as Array).is_empty(), "expired independent objects are released")
	reset()
	cast("hopsmash")
	advance(0.08,60)
	player.set_growtype(1)
	check(not basic.get("active") and player.current_state == player.State.Stay and is_zero_approx(player.jump_z), "profession change releases an active basic skill and height")
	check(ConfigStore.read_text(source_path).sha256_text() == before,"runtime never rewrites character configuration")
	reset()
	player.call("_change_state", player.State.Attack2)
	player.animated_sprite.frame = 3
	player.call("_cancel_normal_attack")
	var final_shadow: Node2D = player.get("_normal_attack_afterimage")
	var final_pose: Node2D = final_shadow.get("_pose")
	var old_texture: Texture2D = (final_pose.get_child(0) as Sprite2D).texture
	player.call("_rebuild_equip_nodes")
	check(not final_shadow.is_queued_for_deletion() and final_shadow.get("active") and final_shadow.get_index() < player.visual_root.get_node("Skin").get_index(), "equipment rebuild preserves the active old pose and rear ordering")
	check((final_pose.get_child(0) as Sprite2D).texture == old_texture, "equipment rebuild does not replace a captured texture")
	holder.queue_free()
	await process_frame
	check(not is_instance_valid(final_shadow), "player removal releases the active afterimage and its viewport")
	# 手动推进动画远快于真实混音；退出前释放仍在播放的声音，等待音频线程回收。
	audio.clear()
	for node: Node in root.get_node("AudioManager").find_children("*", "AudioStreamPlayer", true, false):
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("MALE BASIC SKILLS DONE fail=",fails)
	quit(fails)
