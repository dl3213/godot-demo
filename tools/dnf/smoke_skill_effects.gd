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
	if OS.get_cmdline_user_args().has("--client"):
		var cfg := DnfRuntimeAssets.config()
		var source_root := str(cfg.get("client_root", ""))
		if source_root.is_empty() or not FileAccess.file_exists(source_root.path_join("Script.pvf")):
			print("FAIL 缺少有效的 client_root")
			quit(1)
			return
		cfg.npk_source = "client"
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
		if value.has("ani") and value.has("frames") and value.has("start_ms"):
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
	var swordsoul_frames := OS.get_cmdline_user_args().has("--swordsoul-frames")
	root.size = Vector2i(1119, 600)
	var holder: Node2D = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var bus: Node = root.get_node("EventBus")
	bus.sfx_play_stream.connect(record_audio.bind("sfx"))
	bus.voice_play_stream.connect(record_audio.bind("voice"))
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		if swordsoul_frames and role != "GhostKnight_male":
			continue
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
		var missing: Array = manifest.get("missing_source_imgs", []).duplicate()
		if role in ["GhostKnight_female", "Gunner_female"]:
			var female_jobs := ConfigStore.read_dict("res://main/player/%s/native_job_skills.manifest.json" % role)
			for img: String in female_jobs.missing_source_imgs:
				check(DnfRuntimeAssets.img_frames_by_path(img, role).is_empty(), "原包已补图，请重导 " + img)
				missing.append(img)
		if role == "GhostKnight_male":
			var jobs := ConfigStore.read_dict("res://main/player/GhostKnight_male/native_swordsoul_effects.manifest.json")
			for item: Dictionary in jobs.npk_unresolved:
				if item.get("candidates", []).is_empty():
					missing.append(item.img)
		var renderer: Node2D = (load("res://main/player/NativeSkillEffects.gd") as GDScript).new() as Node2D
		player.get_node("Equipment/SkillEffects").add_child(renderer)
		# 每条有效轨道逐帧读取，覆盖多IMG切换/镜像缩放/RGBA/空帧；源缺失辅助IMG另有清单。
		var visited: int = 0
		var all_tracks: Array = []
		var excluded: Dictionary = {}
		if swordsoul_frames:
			var catalog: Dictionary = player.call("get_native_skill_catalog").skills
			var selected: Dictionary = {}
			for key: String in catalog:
				var owners: Array = catalog[key].get("professions", [])
				if (owners.has(1.0) and not owners.has(0.0)) or key == "skill/swordman/tripleslash.skl":
					if player.call("is_skill_available", key) and source.skills.has(key):
						selected[key] = source.skills[key]
			print("SWORDSOUL FRAMES source=", DnfRuntimeAssets.npk_source(), " skills=", selected.size())
			check(selected.size() >= 17, "剑魂已接入主动技能及三段斩时间轴覆盖")
			collect_tracks(selected, all_tracks, {})
		else:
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
					var lifetime := float(definition.get("lifetime_ms", 0.0))
					if lifetime > 0.0 and time + 0.1 >= float(definition.start_ms) + lifetime:
						check(not sprite.visible and int(track.index) < 0, role + " 轨道在对象到期时隐藏 " + str(definition.ani))
						time += maxf(1.0, float(frame.delay))
						continue
					if str(frame.img).is_empty() or int(frame.get("rgba", [255,255,255,255])[3]) == 0:
						# 渐显轨道在首帧后 0.1ms 已有透明度，回到帧边界检查原始零值。
						if (bool(definition.get("interpolate_tint_scale", false)) or bool(frame.get("interpolate", false))) and not str(frame.img).is_empty():
							renderer.call("update_at", time)
						check(not sprite.visible or is_zero_approx(sprite.modulate.a), role + " native blank frame " + str(definition.ani))
					if str(frame.img) in missing:
						excluded[frame.img] = true
					if not str(frame.img).is_empty() and str(frame.img) not in missing:
						var expected: Array = DnfRuntimeAssets.img_frames_by_path(str(frame.img), role)
						check(int(frame.index) < expected.size(), role + " native source frame exists " + str(frame.img))
						if "/hundredsword/weapon" in str(frame.img) and not str(frame.img).ends_with("weapon0502.img") and int(frame.index) < expected.size():
							var blade: Dictionary = expected[int(frame.index)]
							check(int(blade.width) > 1 and int(blade.height) > 1, "暴风式选中了透明占位层 " + str(frame.img))
						if int(frame.index) < expected.size() and int(expected[int(frame.index)].width) > 1 and int(expected[int(frame.index)].height) > 1:
							check(sprite.visible and sprite.texture != null and sprite.texture.get_width() == int(expected[int(frame.index)].width), role + " native texture displayed " + str(definition.ani) + " " + str(frame.index))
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
								var original_flip: bool = sprite.flip_h
								animator.flip_h = true
								renderer.call("update_at", time + 0.1)
								# 锚点等固定朝向轨道应保持朝向和位置，其余轨道须跟随角色镜像。
								var fixed: bool = definition.has("flip_h_override")
								var expected_pos := right if fixed else Vector2(-right.x, right.y)
								check(sprite.position.is_equal_approx(expected_pos) and sprite.flip_h == (original_flip if fixed else not original_flip),
									role + " facing position and flip " + str(definition.ani))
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
		if swordsoul_frames:
			print("SWORDSOUL FRAMES known missing=", excluded.keys())
			check(excluded.is_empty(), "剑魂特效逐帧核对不可跳过未解析的图层")
			player.queue_free()
			await process_frame
			continue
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
			var owners: Array = player.call("get_native_skill_catalog").get("skills", {}).get(key, {}).get("professions", skills[key].get("growtype", []))
			check(not owners.is_empty(), role + " connected skill has native job ownership " + key)
			if not owners.is_empty():
				player.call("set_growtype", int(owners[0]))
			# 独立核对每招，上一招的自损不能让下一招因血量门槛被拒绝。
			player.get("stats").hp = player.get("stats").hp_max
			player.get("stats").mp = 100000.0
			root.get_node("SkillManager").get("_cooldowns").clear()
			var skill: SkillData = player.call("_build_skill_data", key)
			var nail_dummy: BaseEnemy
			if key in ["skill/atswordman/buckshot.skl","skill/atswordman/madness.skl"]:
				player.get("_job_skills").get("dark").set("souls",12)
			if key in preload("res://main/player/Gunner_female/GunnerJobSkills.gd").MODS:
				# 本门禁暂停了角色处理，改装前置由女枪回放通过真实施放 G-1 验证。
				player.get("_buffs").call("apply", "g1", 40000.0)
			if key == "skill/atswordman/rustynail.skl":
				nail_dummy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
				holder.add_child(nail_dummy)
				nail_dummy.global_position = player.global_position + Vector2(320 * float(player.call("_facing_sign")), 47)
				check(player.call("is_skill_hotbar_enabled", key), "鬼缚钉前方有沙袋才激活")
			if key == "skill/atswordman/magicswordshoot.skl":
				# 本门禁只核对附魔后的轨道，选择和解除由 smoke_female_job_skills 覆盖。
				player.get("_buffs").call("apply", "changesword", 0.0, 1.0, 0.0, "skill/atswordman/changesword.skl", true)
				check(player.call("is_skill_hotbar_enabled", key), "附魔后可以施放飓风魔剑")
			if key == "skill/atswordman/counterslash.skl":
				player.call("try_cast_skill_key", "skill/atswordman/guard.skl")
				# 本测试禁用了角色 process，按与下方多段回放相同的方式推进到持防段。
				player.call("_on_anim_finished", player.State.SkillActive)
				check(player.animated_sprite.animation == &"guard_ex", "招架进入持防动作")
				player.call("_on_damage_received", 1.0, Vector2.ZERO, {"victim_stop_ms":0})
				check(player.call("is_skill_hotbar_enabled", key), "成功招架后开放反击")
			if key == "skill/swordman/waveeye.skl":
				player.get("_buffs").call("apply", "dotarea", 5000.0)
			if key == "skill/swordman/standalonewave.skl":
				player.get("_buffs").call("apply", "dotarea", 5000.0)
				player.get("_buffs").call("apply", "mindflash", 5000.0)
			if key == "skill/swordman/wavespinarea.skl":
				player.get("_asura").call("_activate_wavemark")
			if key in ["skill/swordman/ghoststepslash.skl", "skill/swordman/ghostsidewind.skl", "skill/swordman/triplestab.skl"]:
				player.get("_ghost_step").call("_activate")
				if key.ends_with("/ghoststepslash.skl"):
					player.call("_change_state", player.State.Dash)
					player.get("_ghost_step").call("process", 0.55)
			if key in preload("res://main/player/GhostKnight_male/BerserkerSkills.gd").FRENZY_REQUIRED:
				player.get("_buffs").call("apply", "frenzy", 0.0, 1.0, 0.0, "skill/swordman/frenzy.skl", true)
			if key == "skill/swordman/hitback.skl":
				# 此处只核对条件施放后的原生轨道，完整的正背击判定由剑魂回放覆盖。
				player.get("stats").hp = player.get("stats").hp_max
				player.call("_on_damage_received", 1.0, Vector2.ZERO, {"backstrike_side":-1.0, "victim_stop_ms":0.0})
			var hp_before: float = player.get("stats").hp
			if key == "skill/swordman/diehard.skl":
				player.get("stats").hp = player.get("stats").hp_max * 0.2
			if key == "skill/swordman/backstepcutter.skl":
				player.call("_start_backstep")
			if key == "skill/swordman/flowmindpowerup.skl":
				player.call("try_cast_skill_key", "skill/swordman/flowmind.skl")
				player.call("_on_anim_finished", player.State.SkillActive)
			player.call("_try_cast_skill", skill)
			if key in ["skill/swordman/overdrive.skl", "skill/swordman/autoguard.skl"]:
				var basic: RefCounted = player.get("_basic_skills")
				check(player.current_skill_data == skill and basic.active, "剑魂增益起手 " + key)
				basic.call("process", 2.0)
				check(player.get("_buffs").has(key.get_file().get_basename()) and basic.stage == 1, "剑魂增益完成 " + key)
				player.call("_change_state", player.State.Stay)
				casts += 1
				continue
			if key == "skill/atswordman/dualweapon.skl":
				var controller: RefCounted = player.get("_job_skills")
				check(not player.skill_playing and controller.get("buffs").has("dualweapon"), "两仪功瞬发切换")
				casts += 1
				continue
			if key == "skill/atswordman/buckshot.skl":
				check(not player.skill_playing and not player.get("_native_effect_player").get("tracks").is_empty(), "释魂飞弹瞬发特效")
				casts += 1
				continue
			if key == "skill/swordman/backstepcutter.skl":
				check(player.current_skill_data == skill and player.animated_sprite.animation == &"basic_jumpattack", "后跳中出刀")
				for tick in 48:
					player.call("_process", 1.0 / 60.0)
				check(not player.is_backstepping and not player.skill_playing, "后跳斩落地收招")
				casts += 1
				continue
			if key == "skill/swordman/defaneblood.skl":
				# 瞬发附加状态不会进入 SkillActive，验证实际光环和生命保护而非待机帧。
				var protect: RefCounted = player.get("_berserker").get("survival")
				var aura: Node2D = protect.get("_aura")
				check(player.get("current_state") == player.State.Stay and player.get("_buffs").has("defaneblood"), "狂气涌动瞬发生效")
				check(is_instance_valid(aura) and not aura.get("tracks").is_empty(), "狂气涌动原生持续光环")
				player.get("_buffs").remove("defaneblood")
				casts += 1
				continue
			check(player.get("current_skill_data") == skill, role + " actually casts " + key)
			if key == "skill/swordman/diehard.skl":
				player.get("_berserker").call("process", 0.5)
				var green: Node2D = player.get("_berserker").get("survival").get("_green")
				check(is_instance_valid(green) and green.get("tracks")[0].definition.frames.size() == 18, "死亡抗拒完成读条并生成18帧恢复特效")
				player.get("_buffs").remove("diehard")
				player.get("stats").hp = hp_before
			var stages: int = player.get("_skill_anim_queue").size()
			for stage in stages:
				if player.get("current_state") != player.State.SkillActive:
					break # 武器筛选、条件分支可提前收招，不能把后续待机帧当成技能段。
				animator.pause()
				var clip: Dictionary = player.get("_anim_clips_data")[str(animator.animation)]
				check(animator.sprite_frames.get_frame_count(animator.animation) == int(clip.count), role + " body has every declared frame " + str(animator.animation))
				var timeline: Node2D = player.get("_native_effect_player")
				timeline.set_process(false)
				var selected: Dictionary = source.skills[key]
				selected = selected.get("weapons", {}).get(str(player.call("_get_weapon_type")), selected)
				if key == "skill/swordman/swordman_bloodsnatch.skl" and animator.animation == &"bloodsnatchcast_body":
					check(timeline.get("tracks").is_empty(), "鲜血暴掠抓取起手未挂轨道时不能继承上一技能")
				else:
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
			if is_instance_valid(nail_dummy):
				nail_dummy.queue_free()
			casts += 1
		print("NATIVE CASTS ", role, " count=", casts)
		check(ConfigStore.read_text(path).sha256_text() == before, role + " role JSON unchanged")
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	# 快进施放会在一个真实混音周期内排入大量音效。停止最后一批流并等混音线程回收。
	for slots: Array in root.get_node("AudioManager").get("_poly_pan_slots").values():
		for slot: Dictionary in slots:
			slot.player.stop()
			slot.player.stream = null
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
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
		animator.frame = 1
		timeline.call("update_at", 2100.0)
		check(not charge.is_empty() and int(charge[0].index) >= 0, "charge survives long hold " + weapon)
		check(player.call("release_skill_key", key), "charge releases " + weapon)
		timeline.set_process(false)
		var released: Array = timeline.get("tracks")
		var color: String = "blue" if weapon == "beamsword" else "red" if weapon == "katana" else "white"
		check(released.size() == 2, "release replaces charge with two layers " + weapon)
		for track: Dictionary in released:
			check(str(track.definition.ani).contains("momentaryslash_" + color), "one native weapon color " + weapon)
		# 破空拔刀必须选到自己的蓄力帧、攻击盒和特效。
		player.call("_change_state", player.State.Stay)
		var ex := "skill/swordman/momentaryslashex.skl"
		root.get_node("SkillManager").get("_cooldowns").clear()
		check(player.call("try_cast_skill_key", ex) and animator.animation == &"momentaryslashex", "破空拔刀独立身体")
		check(player.call("release_skill_key", ex), "破空拔刀松手")
		animator.pause()
		timeline.set_process(false)
		for track: Dictionary in timeline.get("tracks"):
			check(str(track.definition.ani).contains("/momentaryslashex/"), "shared body keeps skill-specific effects")
		player.call("_change_state", player.State.Stay)
		root.get_node("SkillManager").get("_cooldowns").clear()
		player.call("try_cast_skill_key", key)
		player.call("_change_state", player.State.Damage1)
		check(str(player.get("_charging_skill_key")).is_empty() and timeline.get("tracks").is_empty(), "damage clears charge input and effect")
		# 每种武器真实走里鬼队列，光剑各段只读自己的副手、发光和拖尾轨道。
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
				var light: Array = timeline.get("tracks")
				check(light.size() == [5, 5, 4][stage], "光剑里鬼有效轨道数")
				for track: Dictionary in light:
					check(str(track.definition.ani).contains("/weaponcombo/light%d-" % (stage + 1)),
						"光剑里鬼不继承其他段或其他武器的特效")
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
	var expected_audio: Dictionary = ConfigStore.read_dict("res://config/dnf_audio_map.json").events
	# 起手、续斩人物声由控制器在切段时发出。已采样武器的挥击跟随首帧，刀风独立计时。
	var starts := {"start":[{"id":"SM_HOANYOUNG_START"}, {"id":"R_SM_HOANYOUNG"}]}
	for mapping: Dictionary in [starts, node.audio] + node.weapon_audio.values() + node.weapon_frame_audio.values():
		for definitions: Array in mapping.values():
			for definition: Dictionary in definitions:
				for event: Dictionary in expected_audio[definition.id]:
					if event.has("npk"):
						known_audio[event.file] = DnfRuntimeAssets.packed_sound_stream(str(event.npk), str(event.file), "GhostKnight_male")
					else:
						known_audio[event.file] = DnfRuntimeAssets.sound_stream_any("swordman", str(event.file), "GhostKnight_male")
	var cached_before: String = ""
	# 末尾再施放一次短剑，验证没有向缓存audio数组累加武器事件。
	for weapon: String in ["ssword", "katana", "club", "hsword", "beamsword", "ssword"]:
		equipment.weapon.equ_path = "equipment/character/swordman/weapon/%s/test.equ" % weapon
		player.call("_change_state", player.State.Stay)
		root.get_node("SkillManager").get("_cooldowns").clear()
		audio.clear()
		audio_files.clear()
		player.call("_try_cast_skill", skill)
		animator.pause()
		var timeline: Node2D = player.get("_native_effect_player")
		check(timeline != null, "illusion uses native tracks")
		if timeline == null:
			continue
		if cached_before.is_empty():
			cached_before = JSON.stringify(player.get("_native_effect_data")[timeline_path])
		var expected_count: int = 0
		var swings_expected := 20 if weapon in ["beamsword", "katana"] else 10
		check(player.get("_skill_anim_total") == swings_expected + 1, "副本斩击次数 " + weapon)
		for stage in swings_expected + 1:
			timeline.set_process(false)
			animator.pause()
			var start: float = timeline.get("elapsed_ms")
			if stage == swings_expected:
				check(audio.is_empty(), "剑舞收招人声不能提前 " + weapon)
			else:
				var allowed: Array = ["sm_hoanyoung_start.ogg"] if stage == 0 else voices
				check(audio.count("voice") == 1 and audio_files[audio.find("voice")] in allowed, "剑舞起手与每次续斩人声 " + weapon + str(audio_files))
				check(audio.count("sfx") == 1 and audio_files[audio.find("sfx")] in swings[weapon],
					"剑舞首帧挥击 " + weapon + str(audio_files))
			expected_count += audio.size()
			audio.clear()
			audio_files.clear()
			var delay: float = 250.0 if stage == swings_expected else 100.0
			timeline.call("update_at", start + delay - 0.1)
			check(audio.is_empty(), "illusion audio waits for slash/release " + weapon)
			timeline.call("update_at", start + delay)
			if stage == swings_expected:
				check(audio == ["voice"] and audio_files == ["sm_hoanyoung_fin.ogg"], "剑舞收招仅发人声，不叠加武器挥击 " + weapon)
			else:
				check(audio == ["sfx"] and audio_files == ["hoanyoung_wave.ogg"], "剑舞刀风不重复挥击 " + weapon)
			for file: String in audio_files:
				check(not file.contains("sworddance_bs") and file != "unknown", "no BS or unrelated audio " + weapon)
			timeline.call("update_at", start + delay)
			check(audio.size() == 1, "illusion audio not duplicated " + weapon)
			expected_count += audio.size()
			var tracks: Array = timeline.get("tracks")
			check(not tracks.is_empty(), "illusion stage has original tracks")
			if stage == swings_expected:
				# 收招时身体只保留本地刀光，独立对象同时负责画面和判定。
				for track: Dictionary in tracks:
					check(not track.definition.get("world", false), "剑气不应重复挂在身体")
				animator.frame = 5
				var obj: Node2D = player.get_child(-1) as Node2D
				if obj != null and obj.get_script() == preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd"):
					var path := str(obj.get("definition").source_ani)
					check(path.ends_with("1_shockwave_dodge.ani" if weapon == "club" else "illusionslashwave.ani"), "武器收招对象 " + weapon)
					var origin := obj.global_position
					player.position.x += 40.0
					check(obj.global_position.is_equal_approx(origin), "独立攻击对象不随角色漂移")
					player.position.x -= 40.0
					obj.call("stop")
					obj.queue_free()
				else:
					check(false, "未生成收招对象 " + weapon)
			timeline.call("update_at", start + duration(animator.sprite_frames, str(animator.animation)) * 1000.0)
			audio.clear()
			audio_files.clear()
			player.call("_on_anim_finished", player.State.SkillActive)
		check(expected_count == 3 * swings_expected + 1, "斩击与收招音轨总数 " + weapon)
		player.call("_change_state", player.State.Damage1)
		audio.clear()
		timeline.call("update_at", float(timeline.get("elapsed_ms")) + 10000.0)
		check(timeline.get("tracks").is_empty() and audio.is_empty(), "damage cancels future native tracks and audio")
		check(JSON.stringify(player.get("_native_effect_data")[timeline_path]) == cached_before, "weapon audio merge never mutates cached data")
	# 未知武器不回退短剑，保留独立人物声和刀风，故意触发一次告警。
	equipment.weapon.equ_path = "equipment/character/swordman/weapon/smoke_unknown/test.equ"
	player.call("_change_state", player.State.Stay)
	root.get_node("SkillManager").get("_cooldowns").clear()
	audio.clear()
	audio_files.clear()
	player.call("_try_cast_skill", skill)
	animator.pause()
	var unknown_timeline: Node2D = player.get("_native_effect_player")
	unknown_timeline.set_process(false)
	unknown_timeline.call("update_at", 100.0)
	check(audio_files == ["sm_hoanyoung_start.ogg", "hoanyoung_wave.ogg"], "unknown weapon has no invented swing")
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
