extends SceneTree
## 三角色技能时序、原生轨道、朝向、音效及打断；只读角色档。
var fails: int = 0
var audio: Array[String] = []
var audio_files: Array[String] = []
var known_audio: Dictionary = {}

func record_audio(stream: AudioStream, _volume: float, _pan: float, channel: String) -> void:
	audio.append(channel)
	var name: String = "unknown"
	for file: String in known_audio:
		if known_audio[file] == stream:
			name = file
			break
	audio_files.append(name)

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", label)

func duration(frames: SpriteFrames, animation: String) -> float:
	var result: float = 0.0
	for i in frames.get_frame_count(animation):
		result += frames.get_frame_duration(animation, i) / frames.get_animation_speed(animation)
	return result

func collect_tracks(value: Variant, result: Array, seen: Dictionary) -> void:
	if value is Dictionary:
		if value.has("ani") and value.has("frames"):
			var key: String = JSON.stringify(value)
			if not seen.has(key):
				seen[key] = true
				result.append(value)
		else:
			for child: Variant in value.values():
				collect_tracks(child, result, seen)
	elif value is Array:
		for child: Variant in value:
			collect_tracks(child, result, seen)

func run() -> void:
	root.size = Vector2i(1119, 600)
	var holder: Node2D = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var bus: Node = root.get_node("EventBus")
	bus.sfx_play_stream.connect(record_audio.bind("sfx"))
	bus.voice_play_stream.connect(record_audio.bind("voice"))
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var path: String = "res://main/player/%s/%s.json" % [role, role]
		var before: String = ConfigStore.read_text(path).sha256_text()
		var player: Node2D = (load("res://main/player/%s/%s.tscn" % [role, role]) as PackedScene).instantiate()
		holder.add_child(player)
		player.position = Vector2(560, 350)
		for i in 80:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		# 职业筛选启用后，剑魂专属用剑魂测试；全量循环再按各技能归属切换。
		player.call("set_growtype", 1)
		var animator: AnimatedSprite2D = player.get("animated_sprite")
		animator.pause()
		var source: Dictionary = ConfigStore.read_dict("res://main/player/%s/native_skill_effects.json" % role)
		var manifest: Dictionary = ConfigStore.read_dict("res://main/player/%s/npk/86幻境技能特效来源.manifest.json" % role)
		var missing: Array = manifest.get("missing_source_imgs", [])
		var renderer: Node2D = (load("res://main/player/NativeSkillEffects.gd") as GDScript).new() as Node2D
		player.get_node("Equipment/SkillEffects").add_child(renderer)
		# 每条有效轨道逐帧读取，覆盖多IMG切换/镜像缩放/RGBA/空帧；源缺失辅助IMG另有清单。
		var visited: int = 0
		var all_tracks: Array = []
		collect_tracks(source.get("skills", source), all_tracks, {})
		for definitions: Array in [all_tracks]:
			for definition: Dictionary in definitions:
				renderer.call("play_tracks", player, [definition])
				renderer.set_process(false)
				var time: float = float(definition.start_ms)
				for frame: Dictionary in definition.frames:
					renderer.call("update_at", time + 0.1)
					var track: Dictionary = renderer.get("tracks")[0]
					var sprite: Sprite2D = track.sprite
					if str(frame.img).is_empty() or int(frame.get("rgba", [255,255,255,255])[3]) == 0:
						check(not sprite.visible or is_zero_approx(sprite.modulate.a), role + " native blank frame")
					if not str(frame.img).is_empty() and str(frame.img) not in missing:
						var expected: Array = DnfRuntimeAssets.img_frames_by_path(str(frame.img), role)
						check(int(frame.index) < expected.size(), role + " native source frame exists")
						if int(frame.index) < expected.size() and int(expected[int(frame.index)].width) > 1 and int(expected[int(frame.index)].height) > 1:
							check(sprite.visible and sprite.texture != null and sprite.texture.get_width() == int(expected[int(frame.index)].width), role + " native texture displayed")
							var metadata: Dictionary = expected[int(frame.index)]
							var image: Image = metadata.image
							var pixels: PackedByteArray = image.get_data()
							if int(frame.blend) == 2 and bool(metadata.get("luminance_alpha", false)):
								for pixel in range(3, pixels.size(), 4):
									pixels[pixel] = 255
							if sprite.texture != null:
								check(sprite.texture.get_image().get_data() == pixels, role + " native pixels match source with declared blend")
							if not bool(definition.get("detached", false)):
								var right: Vector2 = sprite.position
								animator.flip_h = true
								renderer.call("update_at", time + 0.1)
								check(sprite.position.is_equal_approx(Vector2(-right.x,right.y)), role + " facing mirrors effect position")
								animator.flip_h = false
					check(sprite.position.is_finite(), role + " finite effect position")
					check(is_finite(sprite.rotation) and absf(sprite.rotation) < TAU * 10.0, role + " native rotation is radians, not integer bits")
					check(sprite.z_index >= 0, role + " rear layers remain above the scene floor")
					if int(definition.layer) < 10000:
						check(sprite.get_parent().get_parent() == player.get_node("Equipment") and sprite.get_parent().get_index() == 0, role + " rear effect draws before skin at equal z")
					time += maxf(1.0, float(frame.delay))
					visited += 1
		print("NATIVE FRAMES ", role, " count=", visited)
		renderer.call("stop")
		renderer.queue_free()
		var sample: Array = {"GhostKnight_male": ["upperslash", "upperslash"], "GhostKnight_female": ["liftslash", "lift_slash"], "Gunner_female": ["fastknee", "fastknee"]}[role]
		var directory: String = "assets/dnf/%s/effect/%s/" % [role, sample[0]]
		var raw: Array = DnfRuntimeAssets.img_frames("swordman" if role != "Gunner_female" else "gunner", str(sample[0]), str(sample[1]), role)
		var frames: SpriteFrames = player.call("_load_effect_frames", directory, str(sample[1]))
		check(frames != null, role + " effect available")
		if frames != null:
			check(frames.get_frame_count(str(sample[1])) == raw.size(), role + " blank frames keep timing")
			check(is_equal_approx(duration(frames, str(sample[1])), float(raw.size()) / 15.0), role + " FPS uses relative duration 1")
			var repeat: SpriteFrames = player.call("_load_effect_frames", directory, str(sample[1]), [1,1], [], true)
			check(repeat != null and repeat.get_frame_count(str(sample[1])) == 2, role + " two explicit repeated frames")
			var one: SpriteFrames = player.call("_load_effect_frames", directory, str(sample[1]), [1], [], true)
			check(one != null and one.get_frame_count(str(sample[1])) == 1, role + " one explicit frame")
		if role == "GhostKnight_male":
			await illusion(player)
			await charge_variants(player)
		if role == "GhostKnight_female":
			player.call("_get_audio_map")
			var events: Dictionary = player.get("_animation_audio_events")
			var silence: float = 0.0
			for event: Dictionary in events.get("R_SW_LIFTSLASH", []):
				if bool(event.get("silent", false)):
					silence += float(event.weight)
			check(is_equal_approx(silence, 50.0), "native empty audio tags keep their silent probability")
			events["SMOKE_SILENT"] = [{"silent":true,"weight":1.0}]
			audio.clear()
			player.call("_emit_skill_audio_id", "SMOKE_SILENT")
			check(audio.is_empty(), "native silence does not play an empty sound path")
			events.erase("SMOKE_SILENT")
			var data: SkillData = player.call("_build_skill_data", "skill/atswordman/devilslash.skl")
			var selected: Array = player.call("_filter_skill_animation_names", data)
			check(selected.size() == 5 and selected.back() == "devilslash3degree", "devilslash plays one body variant and finish")
			data = player.call("_build_skill_data", "skill/atswordman/halfmoon.skl")
			selected = player.call("_filter_skill_animation_names", data)
			check(selected == ["halfmoon1","halfmoon2","halfmoon3"], "halfmoon does not replay magic variant")
		# 真正施放每个接入原生轨道的技能并自动播完各段，不能只验证离线帧表能解码。
		var skills: Dictionary = player.call("_get_skills_json")
		var casts: int = 0
		for key: String in skills:
			# 条件基础技能由smoke_male_basic_skills实际模拟地面/空中/倒地及连段；
			# 本门禁上方仍逐帧对拍它们的全部轨道，不能按统一Stay施放模型误测。
			if bool(skills[key].get("native_basic_presentation", false)) or bool(skills[key].get("native_female_basic_presentation", false)):
				continue
			if not skills[key].get("effect", {}).has("native_timeline"):
				var names: Array = skills[key].get("animation", [])
				if not names.is_empty() and player.get("_anim_clips_data").has(str(names[0])):
					check(key.ends_with("/backstep.skl"), role + " every connected non-backstep skill audited " + key)
				continue
			player.call("_change_state", player.State.Stay)
			var owners: Array = skills[key].get("growtype", [])
			check(not owners.is_empty(), role + " connected skill has native job ownership " + key)
			if not owners.is_empty():
				player.call("set_growtype", int(owners[0]))
			player.get("stats").mp = 100000.0
			root.get_node("SkillManager").get("_cooldowns").clear()
			var skill: SkillData = player.call("_build_skill_data", key)
			player.call("_try_cast_skill", skill)
			check(player.get("current_skill_data") == skill, role + " actually casts " + key)
			var stages: int = player.get("_skill_anim_queue").size()
			for stage in stages:
				animator.pause()
				var clip: Dictionary = player.get("_anim_clips_data")[str(animator.animation)]
				check(animator.sprite_frames.get_frame_count(animator.animation) == int(clip.count), role + " body has every declared frame " + str(animator.animation))
				var timeline: Node2D = player.get("_native_effect_player")
				timeline.set_process(false)
				var selected: Dictionary = source.skills[key]
				selected = selected.get("weapons", {}).get(str(player.call("_get_weapon_type")), selected)
				check(selected.get("animations", {}).has(str(animator.animation)), role + " explicit native stage " + str(animator.animation))
				if str(animator.animation) == "halfmoon1":
					var tracks: Array = timeline.get("tracks")
					check(not tracks.is_empty() and is_equal_approx(float(tracks.back().anchor.y), -50.0), "female native effect uses body anchor, not canvas origin")
				timeline.call("update_at", float(timeline.get("elapsed_ms")) + duration(animator.sprite_frames, str(animator.animation)) * 1000.0)
				if skill.key_chain:
					player.set("_skill_combo_timer", 0.3)
					player.call("_try_cast_skill", skill)
				else:
					player.call("_on_anim_finished", player.State.SkillActive)
			player.call("_change_state", player.State.Stay)
			casts += 1
		print("NATIVE CASTS ", role, " count=", casts)
		check(ConfigStore.read_text(path).sha256_text() == before, role + " role JSON unchanged")
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("SKILL EFFECTS DONE fail=", fails)
	quit(fails)

func charge_variants(player: Node2D) -> void:
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	var equipment: Dictionary = player.get("_equipment_config")
	var original_path: String = str(equipment.weapon.get("equ_path", ""))
	for weapon: String in ["ssword", "katana", "club", "hsword", "beamsword"]:
		equipment.weapon.equ_path = "equipment/character/swordman/weapon/%s/test.equ" % weapon
		player.call("_change_state", player.State.Stay)
		var key: String = "skill/swordman/momentaryslash.skl"
		root.get_node("SkillManager").get("_cooldowns").clear()
		check(player.call("try_cast_skill_key", key), "charge input accepted " + weapon)
		animator.pause()
		var timeline: Node2D = player.get("_native_effect_player")
		timeline.set_process(false)
		var charge: Array = timeline.get("tracks")
		check(charge.size() == 1 and bool(charge[0].definition.get("loop", false)), "one looping charge effect " + weapon)
		timeline.call("update_at", 2100.0)
		check(not charge.is_empty() and int(charge[0].index) >= 0, "charge survives long hold " + weapon)
		check(player.call("release_skill_key", key), "charge releases " + weapon)
		timeline.set_process(false)
		var released: Array = timeline.get("tracks")
		var color: String = "blue" if weapon == "beamsword" else "red" if weapon == "katana" else "white"
		check(released.size() == 2, "release replaces charge with two layers " + weapon)
		for track: Dictionary in released:
			check(str(track.definition.ani).contains("momentaryslash_" + color), "one native weapon color " + weapon)
		# 同一身体的破空拔刀必须选到自己的ANI，不能串普通拔刀。
		player.call("_change_state", player.State.Stay)
		var ex: SkillData = player.call("_build_skill_data", "skill/swordman/momentaryslashex.skl")
		player.call("_try_cast_skill", ex)
		animator.pause()
		timeline.set_process(false)
		for track: Dictionary in timeline.get("tracks"):
			check(str(track.definition.ani).contains("/momentaryslashex/"), "shared body keeps skill-specific effects")
		player.call("_change_state", player.State.Stay)
		root.get_node("SkillManager").get("_cooldowns").clear()
		player.call("try_cast_skill_key", key)
		player.call("_change_state", player.State.Damage1)
		check(str(player.get("_charging_skill_key")).is_empty() and timeline.get("tracks").is_empty(), "damage clears charge input and effect")
		# 每种武器真实走里鬼的队列，并核对空白组不会继承上一武器轨道。
		player.call("_change_state", player.State.Stay)
		var combo: SkillData = player.call("_build_skill_data", "skill/swordman/weaponcombo.skl")
		player.call("_try_cast_skill", combo)
		animator.pause()
		timeline.set_process(false)
		var names: Array = player.get("_skill_anim_queue")
		for stage in names.size():
			for track: Dictionary in timeline.get("tracks"):
				if weapon == "katana":
					check(not str(track.definition.ani).contains("reslash_blunt"), "katana has no blunt overlay")
			if weapon == "beamsword":
				check(timeline.get("tracks").is_empty(), "unbound light group has no inherited overlay")
			player.set("_skill_combo_timer", 0.3)
			player.call("_try_cast_skill", combo)
	equipment.weapon.equ_path = original_path
	player.call("_change_state", player.State.Stay)

func illusion(player: Node2D) -> void:
	var skill: SkillData = player.call("_build_skill_data", "skill/swordman/illusionslash.skl")
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	var equipment: Dictionary = player.get("_equipment_config")
	var original_path: String = str(equipment.weapon.get("equ_path", ""))
	var timeline_path: String = "res://main/player/GhostKnight_male/native_skill_effects.json"
	var before: String = ConfigStore.read_text(timeline_path).sha256_text()
	var node: Dictionary = ConfigStore.read_dict(timeline_path).skills[skill.skill_id]
	var voices: Array = ["sm_hoanyoung_01.ogg", "sm_hoanyoung_02.ogg", "sm_hoanyoung_03.ogg", "sm_hoanyoung_04.ogg"]
	var swings: Dictionary = {
		"ssword": ["minswda_01.ogg", "minswda_02.ogg", "minswda_03.ogg"],
		"katana": ["kata_01.ogg", "kata_02.ogg", "kata_03.ogg"],
		"club": ["sticka_01.ogg", "sticka_02.ogg"],
		"hsword": ["sqrswda_01.ogg", "sqrswda_02.ogg"],
		"beamsword": ["beamswda_01.ogg", "beamswda_02.ogg", "beamswda_03.ogg"]}
	var finishes: Dictionary = {"ssword":"minswdb.ogg", "katana":"katb.ogg", "club":"stickb_01.ogg", "hsword":"sqrswdb.ogg", "beamsword":"beamswdb.ogg"}
	var expected_audio: Dictionary = ConfigStore.read_dict("res://config/dnf_audio_map.json").events
	# 从源ID展开实际文件，检查发出的就是项目NPK同一音频流，而非仅有正确事件次数。
	for mapping: Dictionary in [node.audio, node.weapon_audio.ssword, node.weapon_audio.katana, node.weapon_audio.club, node.weapon_audio.hsword, node.weapon_audio.beamsword]:
		for definitions: Array in mapping.values():
			for definition: Dictionary in definitions:
				for event: Dictionary in expected_audio[definition.id]:
					known_audio[event.file] = DnfRuntimeAssets.sound_stream_any("swordman", str(event.file), "GhostKnight_male")
	var cached_before: String = ""
	# 末尾再施放一次短剑，验证没有向缓存audio数组累加武器事件。
	for weapon: String in ["ssword", "katana", "club", "hsword", "beamsword", "ssword"]:
		equipment.weapon.equ_path = "equipment/character/swordman/weapon/%s/test.equ" % weapon
		player.call("_change_state", player.State.Stay)
		root.get_node("SkillManager").get("_cooldowns").clear()
		player.call("_try_cast_skill", skill)
		animator.pause()
		var timeline: Node2D = player.get("_native_effect_player")
		check(timeline != null, "illusion uses native tracks")
		if timeline == null:
			continue
		if cached_before.is_empty():
			cached_before = JSON.stringify(player.get("_native_effect_data")[timeline_path])
		var expected_count: int = 0
		for stage in 5:
			timeline.set_process(false)
			animator.pause()
			var start: float = timeline.get("elapsed_ms")
			audio.clear()
			audio_files.clear()
			var delay: float = 250.0 if stage == 4 else 100.0
			timeline.call("update_at", start + delay - 0.1)
			check(audio.is_empty(), "illusion audio waits for slash/release " + weapon)
			timeline.call("update_at", start + delay)
			check(audio.count("sfx") == (2 if stage == 4 else 1) and audio.count("voice") == 1, "illusion three-track channels " + weapon)
			if stage == 4:
				check(audio_files.has("hoanyoung_wave.ogg") and audio_files.has("sm_hoanyoung_fin.ogg") and audio_files.has(finishes[weapon]), "native wave, finish voice and weapon B " + weapon)
			else:
				var voice_count: int = 0
				var swing_count: int = 0
				for file: String in audio_files:
					voice_count += int(file in voices)
					swing_count += int(file in swings[weapon])
				check(voice_count == 1 and swing_count == 1, "correct HOANYOUNG voice and weapon A " + weapon)
			for file: String in audio_files:
				check(not file.contains("sworddance_bs") and file != "unknown", "no BS or unrelated audio " + weapon)
			timeline.call("update_at", start + delay)
			check(audio.size() == (3 if stage == 4 else 2), "illusion audio not duplicated " + weapon)
			expected_count += audio.size()
			var tracks: Array = timeline.get("tracks")
			check(not tracks.is_empty(), "illusion stage has original tracks")
			if stage == 4:
				var wave: Dictionary = {}
				for track: Dictionary in tracks:
					if str(track.definition.get("ani", "")).ends_with("/illusionslashwave.ani"): wave = track
				check(not wave.is_empty(), "one moving wave from native object")
				if not wave.is_empty():
					var sprite: Sprite2D = wave.sprite
					var origin: Vector2 = sprite.global_position
					player.position.x += 40.0
					timeline.call("update_at", start + delay)
					check(sprite.global_position.is_equal_approx(origin), "wave detached from player movement")
					player.position.x -= 40.0
			timeline.call("update_at", start + duration(animator.sprite_frames, str(animator.animation)) * 1000.0)
			player.call("_on_anim_finished", player.State.SkillActive)
		check(expected_count == 11, "five swings, four random voices, wave and finish voice " + weapon)
		player.call("_change_state", player.State.Damage1)
		audio.clear()
		timeline.call("update_at", float(timeline.get("elapsed_ms")) + 10000.0)
		check(timeline.get("tracks").is_empty() and audio.is_empty(), "damage cancels future native tracks and audio")
		check(JSON.stringify(player.get("_native_effect_data")[timeline_path]) == cached_before, "weapon audio merge never mutates cached data")
	# 未知武器不回退短剑，保留独立人物声；故意触发一次告警。
	equipment.weapon.equ_path = "equipment/character/swordman/weapon/smoke_unknown/test.equ"
	player.call("_change_state", player.State.Stay)
	player.call("_try_cast_skill", skill)
	animator.pause()
	var unknown_timeline: Node2D = player.get("_native_effect_player")
	unknown_timeline.set_process(false)
	audio.clear()
	unknown_timeline.call("update_at", 100.0)
	check(audio.count("sfx") == 0 and audio.count("voice") == 1, "unknown weapon has no invented swing")
	equipment.weapon.equ_path = original_path
	player.call("_change_state", player.State.Damage1)
	check(ConfigStore.read_text(timeline_path).sha256_text() == before, "illusion source timeline unchanged by casting")
	# 延迟特效用相同的攻速/顿帧时钟；不让墙钟越过冻结。
	player.call("_change_state", player.State.Stay)
	var config: Dictionary = {"dir":"assets/dnf/GhostKnight_male/effect/upperslash/", "anims":["upperslash"], "delays":[100]}
	player.set("_anim_speed_normal", 2.0)
	player.call("_play_skill_effect", config)
	player.set("_hitstop_until_ms", Time.get_ticks_msec()+10000)
	player.call("_advance_pending_effects", 1.0)
	check(player.get("_pending_effects").size() == 1, "hit stop freezes delayed start")
	player.set("_hitstop_until_ms", 0)
	player.call("_advance_pending_effects", 0.051)
	check(player.get("_pending_effects").is_empty(), "attack speed advances effect delay")
	# 真正播放无逐帧时长的旧轨道，必须按身体帧权重总和对齐，不能用count/FPS。
	player.set("current_skill_data", player.call("_build_skill_data", "skill/swordman/upperslash.skl"))
	player.get("_skill_anim_queue").assign(["Up_Attack", "upperslashafter"])
	animator.play("Up_Attack")
	animator.pause()
	config.delays = [0]
	player.call("_play_skill_effect", config)
	var legacy: AnimatedSprite2D = player.get("_effect_nodes")[0]
	check(is_equal_approx(duration(legacy.sprite_frames, "upperslash"), duration(animator.sprite_frames, "Up_Attack")), "legacy effect duration equals weighted body duration")
	config.phases = ["charge"]
	player.call("_play_skill_effect", config, 0, "charge")
	var cached: SpriteFrames = player.call("_load_effect_frames", str(config.dir), "upperslash")
	check(not cached.get_animation_loop("upperslash"), "charge loop does not pollute cached frames")
