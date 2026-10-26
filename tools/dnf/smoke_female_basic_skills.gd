extends SceneTree
## 两角色真实基础施放、条件、连段位移、逐帧资源及生命周期；不测试未接入伤害机制。
var fails: int = 0
var player: BasePlayerCharacter
var basic: RefCounted
var audio_count: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func record(_stream: AudioStream, _volume: float, _pan: float) -> void:
	audio_count += 1

func reset() -> void:
	Input.action_release("up")
	Input.action_release("down")
	Input.action_release("left")
	Input.action_release("right")
	Input.action_release("skill_z")
	basic.call("finish", false)
	for object: Dictionary in basic.get("_objects"):
		if is_instance_valid(object.node):
			object.node.queue_free()
	basic.get("_objects").clear()
	player.skill_playing = false
	player.current_skill_data = null
	player.is_jumping = false
	player.is_backstepping = false
	player.jump_z = 0.0
	player.jump_velocity = 0.0
	player.animated_sprite.position.y = 0.0
	player.visual_root.position.y = 0.0
	player.position = Vector2(400, 350)
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	player.call("_change_state", player.State.Stay)
	player.stats.mp = 100000
	root.get_node("SkillManager").get("_cooldowns").clear()
	audio_count = 0

func advance(seconds: float, fps: int) -> void:
	var left: float = seconds
	while left > 0.00000001:
		var step: float = minf(left, 1.0 / float(fps))
		player.call("_process", step)
		left -= step

func prepare_condition(handler: String) -> void:
	if handler == "crouch":
		player.call("_change_state", player.State.Down)
	elif handler == "counter":
		player.call("_change_state", player.State.Damage1)
	elif handler == "air_drop":
		player.is_jumping = true
		player.jump_z = 100.0
		player.set("_jump_prepare_left", 0.0)
		player.call("_change_state", player.State.Jump)

func run() -> void:
	root.size = Vector2i(1119, 600)
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	root.get_node("EventBus").sfx_play_stream.connect(record)
	root.get_node("EventBus").voice_play_stream.connect(record)
	var total: int = 0
	for role: String in ["GhostKnight_female", "Gunner_female"]:
		var manifest: Dictionary = ConfigStore.read_dict("res://main/player/" + role + "/native_basic_presentation.manifest.json")
		var path: String = "res://main/player/%s/%s.json" % [role, role]
		var before: String = ConfigStore.read_text(path).sha256_text()
		player = (load("res://main/player/%s/%s.tscn" % [role, role]) as PackedScene).instantiate()
		holder.add_child(player)
		for i in 80:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		root.get_node("GameHUD").set_process(false)
		basic = player.get("_basic_skills")
		player.set_growtype(0)
		var timeline: Dictionary = ConfigStore.read_dict("res://main/player/" + role + "/native_skill_effects.json")
		check(basic != null and not basic.get("_texture_cache").is_empty(), role + " preheated")
		var cache_count: int = basic.get("_texture_cache").size()
		var events: Dictionary = ConfigStore.read_dict("res://config/dnf_audio_map.json").events
		for id: String in manifest.audio_ids:
			for event: Dictionary in events.get(id, []):
				if not bool(event.get("silent", false)):
					check(DnfRuntimeAssets.packed_sound_stream(str(event.npk), str(event.file), role) != null, role + " actual sound " + id)
		for fps: int in [30, 60, 144]:
			for key: String in manifest.skills:
				reset()
				var behavior: Dictionary = timeline.skills[key].basic_runtime
				var handler: String = str(behavior.handler)
				check(player.is_skill_available(key), role + " base icon enabled " + key)
				prepare_condition(handler)
				player.try_cast_skill_key(key)
				check(basic.get("active") and basic.get("key") == key, role + " enters " + key)
				var left: float = 6.0
				while basic.get("active") and left > 0.0:
					if handler == "chain" and player.animated_sprite.frame >= int(behavior.get("queue_frame", 0)):
						player.try_cast_skill_key(key)
					advance(1.0 / float(fps), fps)
					var alias: String = str(player.animated_sprite.animation)
					var collision: Dictionary = player._anim_clips_data.get(alias, {}).get("native_basic_collision", {})
					var expected: bool = bool(collision.get("enabled", false)) and player._has_attack_box_on(alias, player.animated_sprite.frame)
					check(player.box_painter.attack_active == expected, key + " only authorized original body/weapon frames")
					left -= 1.0 / float(fps)
				check(not basic.get("active") and not player.skill_playing, key + " completes fps " + str(fps))
				check(player.jump_z == 0.0 and player.visual_root.position.y == 0.0, key + " no retained elevation")
				if key.ends_with("/chainslash.skl"):
					check(absf(player.position.x - 640.0) < 0.6, "three source segments each integrate 80px " + str(player.position.x))
				if handler in ["air_drop", "counter", "crouch"]:
					reset()
					player.try_cast_skill_key(key)
					check(not basic.get("active"), key + " denied when standing")
				# 成功与资源不足/冷却的状态差别；直接修改内存副本，不写真实技能档。
				reset()
				var skills: Dictionary = player._get_skills_json()
				var original: Dictionary = skills[key]
				skills[key] = original.duplicate(true)
				skills[key].mp_cost = 5
				prepare_condition(handler)
				player.stats.mp = 0
				player.try_cast_skill_key(key)
				check(not basic.get("active") and player.stats.mp == 0, key + " no MP cannot start")
				skills[key] = original
				reset()
				prepare_condition(handler)
				root.get_node("SkillManager").start_cooldown(key, 20.0)
				var mp: float = player.stats.mp
				player.try_cast_skill_key(key)
				check(not basic.get("active") and player.stats.mp == mp, key + " cooldown cannot start or consume MP")
			reset()
			var prefix: String = "skill/atswordman/" if role == "GhostKnight_female" else "skill/atgunner/"
			if role == "GhostKnight_female":
				for flip: bool in [false, true]:
					reset()
					player.animated_sprite.flip_h = flip
					player.playable.facing_right = not flip
					player.call("_change_state", player.State.Damage1)
					player.try_cast_skill_key(prefix + "spinslash.skl")
					player.animated_sprite.frame = 5
					player.call("_on_animated_frame_changed")
					var clip: Dictionary = player._anim_clips_data["basic_spinslash"]
					var actual: int = int(clip.frames[5])
					var angle: float = float(clip.image_rotation_frames[5]) * player._facing_sign()
					var rate: Vector2 = Vector2(float(clip.image_rate_frames[5][0]), float(clip.image_rate_frames[5][1]))
					var skin: Sprite2D = player._equip_layer_sprites.skin.body
					var b: Dictionary = player.body_coords[actual]
					for part: String in player._equip_layer_sprites:
						for layer: String in player._equip_layer_sprites[part]:
							var sprite: Sprite2D = player._equip_layer_sprites[part][layer]
							if not sprite.visible:continue
							var e: Dictionary = player._equip_layer_coords[part][layer][actual]
							var relative: Vector2 = Vector2(float(e.x)+float(e.w)/2.0-float(b.x)-float(b.w)/2.0,float(e.y)+float(e.h)/2.0-float(b.y)-float(b.h)/2.0)
							relative.x *= player._facing_sign()
							check((sprite.position - skin.position).is_equal_approx((relative * rate).rotated(angle)), "roll rotates whole equipped pose around common body center")
							check(is_equal_approx(sprite.rotation,angle), "roll mirrors source radians")
					basic.call("finish")
					check(is_zero_approx(skin.rotation) and skin.scale == Vector2.ONE, "end resets transforms")
				for direction: String in ["up", "down", ""]:
					reset()
					if not direction.is_empty():Input.action_press(direction)
					player.try_cast_skill_key(prefix + "snakeshadow.skl")
					var queue: Array = player.get("_skill_anim_queue")
					check(queue.size() == 2 and str(queue[1]).contains("up" if direction == "up" else "down" if direction == "down" else "side"), "one direction branch only")
				reset()
				player.call("_change_state", player.State.Attack1)
				player.try_cast_skill_key(prefix + "darkslash.skl")
				check(bool(basic.get("active")) == bool(player._get_skills_json()[prefix + "darkslash.skl"].get("cancel_normal_attack", false)), "normal cancel follows the character's explicit permission")
			else:
				reset()
				Input.action_press("up")
				player.try_cast_skill_key(prefix + "gatling.skl")
				check(str(player.animated_sprite.animation).contains("uprapid"), "gatling upward branch")
				advance(1.0, fps)
				check(not basic.get("active"), "one tap rapid ends")
				reset()
				Input.action_press("skill_z")
				player.try_cast_skill_key(prefix + "flamethrower.skl")
				advance(1.0, fps)
				check(basic.get("active"), "held flamethrower continues")
				player.release_skill_key(prefix + "flamethrower.skl")
				advance(0.4, fps)
				check(not basic.get("active"), "release terminates flamethrower")
			reset()
			await process_frame  # 清合成Input的just_pressed，避免手动多tick重用同一物理输入帧。
			player.try_cast_skill_key(prefix + ("darkslash.skl" if role == "GhostKnight_female" else "gatling.skl"))
			player.call("_change_state", player.State.Damage1)
			check(not basic.get("active") and not player.skill_playing, "damage cancels presentation")
			advance(1.0, fps)
			check(player.current_state != player.State.SkillActive, "no delayed resurrection after damage")
		reset()
		check(basic.get("_texture_cache").size() == cache_count, role + " no new textures needed on casts")
		check(ConfigStore.read_text(path).sha256_text() == before, role + " source and equipment untouched")
		print("FEMALE BASIC ROLE ", role, " skills=", manifest.skills.size(), " textures=", cache_count)
		total += manifest.skills.size()
		player.queue_free()
		await process_frame
	check(total == 25, "25 newly integrated active/conditional presentations")
	# 本门禁在少量真实音频帧内手动推进数百次施放；退出前排空混音线程，
	# 避免尚在AudioServer待处理队列的Ogg playback被误报为角色节点泄漏。
	for slots: Array in root.get_node("AudioManager").get("_poly_pan_slots").values():
		for slot: Dictionary in slots:
			slot.player.stop()
			slot.player.stream = null
	holder.queue_free()
	await process_frame
	DnfRuntimeAssets.clear_cache()
	await create_timer(0.15).timeout
	print("FEMALE BASIC DONE fail=", fails)
	quit(1 if fails else 0)
