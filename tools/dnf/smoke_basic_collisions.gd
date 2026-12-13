extends SceneTree
## 第一批身体/武器盒：真实物理、多帧去重、左右/范围/换段/重播/退出及实际施放。
var fails := 0
var hits := 0
var player: BasePlayerCharacter
var target: HurtBox
var holder: Node2D

func _initialize() -> void: call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func settle() -> void:
	for i in 3: await physics_frame
	await process_frame

func hit(_damage: float, _knockback: Vector2) -> void: hits += 1

func run() -> void:
	CombatLog.enabled = false
	if DisplayServer.get_name() == "headless":
		# 快进施放时混音线程仍按墙钟播放。测试只核对事件流，避免退出时残留 OGG 播放实例。
		var bus: Node = root.get_node("EventBus")
		var manager: Node = root.get_node("AudioManager")
		for event: String in ["sfx_play_stream", "voice_play_stream"]:
			var listener := Callable(manager, "_on_" + event)
			if bus.is_connected(event, listener):
				bus.disconnect(event, listener)
			bus.connect(event, func(stream: AudioStream, _volume: float, _pan: float) -> void:
				check(stream != null and stream.get_length() > 0.0, "碰撞回放音频流可解码"))
	holder = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	target = HurtBox.new()
	target.invincible_time = 0.0
	target.collision_layer = CombatLayers.ENEMY_HURT
	target.collision_mask = CombatLayers.PLAYER_ATTACK
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(4,4)
	target.add_child(shape)
	target.damage_received.connect(hit)
	holder.add_child(target)
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		player = load("res://main/player/%s/%s.tscn" % [role,role]).instantiate()
		holder.add_child(player)
		for i in 65: await process_frame
		player.set_process(false)
		player.position = Vector2(400,300)
		var area := player._attack_box_node()
		check(area != null, role+" authored HitArea")
		# Isolate collision clocks from hitstop/audio; full training regression keeps feedback connected.
		area.hit_resolved.disconnect(player._on_attack_landed)
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://main/player/%s/native_basic_collision.manifest.json" % role))
		for entry: Dictionary in manifest.aliases:
			var alias: String = entry.alias
			player.current_state = player.State.SkillActive
			player._melee_play_id += 1
			player.animated_sprite.play(alias)
			player._body_clock.restart(player.animated_sprite)
			for frame in player.animated_sprite.sprite_frames.get_frame_count(alias):
				player.animated_sprite.set_frame_and_progress(frame,0.0)
				player._update_attack_hitbox(alias,frame)
				var expected: bool = entry.enabled and player._has_attack_box_on(alias,frame)
				check(player.box_painter.attack_active == expected,role+" exact active frames "+alias+str(frame))
			if entry.enabled and not bool(entry.get("query_only",false)) and player._has_attack_box_data(alias):
				await physical_window(alias,role)
		await casts(role)
		if role == "Gunner_female":
			for alias: String in ["Attack1","Attack2","attack1shootdown","attack2shootdown","basic_attack1","basic_trytread"]:
				check(not player._attack_hitbox_enabled(alias),"no gun barrel/grab free melee "+alias)
		player.queue_free()
		await process_frame
	print("BASIC COLLISIONS DONE fail=",fails)
	quit(0 if fails == 0 else 1)

func physical_window(alias: String, role: String) -> void:
	for left: bool in [false,true]:
		player.animated_sprite.flip_h = left
		player._melee_play_id += 1
		var frame := 0
		while not player._has_attack_box_on(alias,frame): frame += 1
		player.animated_sprite.set_frame_and_progress(frame,0.0)
		player._update_attack_hitbox(alias,frame)
		var rects := player.box_painter.attack_rects(alias,frame,player._facing_sign())
		rects.append_array(player.box_painter.weapon_rects(alias,frame,player._facing_sign()))
		var point := player.to_global(rects[0].get_center())
		target.position = point
		hits = 0
		await settle()
		check(hits == 1,role+" physical initial "+alias+str(left)+" hits="+str(hits))
		# Moving out and back into the same active segment must not issue another hit.
		target.position = point+Vector2(2000,0)
		await settle()
		target.position = point
		await settle()
		check(hits == 1,role+" reentry dedup "+alias)
		player._melee_play_id += 1
		player._update_attack_hitbox(alias,frame)
		await settle()
		check(hits == 2,role+" replay while overlapping "+alias+" hits="+str(hits)+" overlap="+str(player._attack_box_node().get_overlapping_areas().size())+" ledger="+str(player._attack_box_node().get("_segment_key")))
		player.current_state = player.State.Stay
		player._update_attack_hitbox(alias,frame)
		# Emulate a pending old physics signal after cancel, still at the old contact point.
		target.receive_hit(player._attack_box_node())
		await settle()
		check(hits == 2 and not player.box_painter.attack_active,role+" no stale/cancel hit "+alias)
		player.current_state = player.State.SkillActive
		target.position = Vector2(-4000,-4000)

func casts(role: String) -> void:
	var cases: Array
	match role:
		"GhostKnight_male": cases = [["hardattack",1],["tripleslash",3],["moonlightslash",2],["gorecross",3]]
		"GhostKnight_female": cases = [["darkslash",2],["gorecross",3],["chainslash",3],["liftslash",1]]
		_: cases = [["aerialknee",1],["windmill",1],["fastknee",1]]
	var prefix: String = "skill/"+{"GhostKnight_male":"swordman","GhostKnight_female":"atswordman","Gunner_female":"atgunner"}[role]+"/"
	var basic: RefCounted = player.get("_basic_skills")
	target.get_child(0).shape.size = Vector2(1800,600)
	target.position = player.position
	for fps: int in [30,60,144]:
		for item: Array in cases:
			player.position = Vector2(400,300)
			target.position = player.position
			player._hitstop_until_ms = 0
			player._refresh_anim_speed()
			basic.call("finish",false)
			player.skill_playing = false
			player.current_skill_data = null
			player._change_state(player.State.Stay)
			player.stats.mp = 100000
			root.get_node("SkillManager").get("_cooldowns").clear()
			hits = 0
			var key: String = prefix+item[0]+".skl"
			player.try_cast_skill_key(key)
			check(player.current_state == player.State.SkillActive,role+" real cast "+key)
			for tick in fps*5:
				if player.current_state != player.State.SkillActive: break
				player.try_cast_skill_key(key) # Queue only the same native chain when allowed.
				player._hitstop_until_ms = 0
				player._refresh_anim_speed()
				player._process(1.0/fps)
				await physics_frame
				await process_frame
			check(hits == item[1],role+" real "+item[0]+" fps="+str(fps)+" hits="+str(hits)+" expected="+str(item[1]))
			await settle()
	target.get_child(0).shape.size = Vector2(4,4)
	target.position = Vector2(-4000,-4000)
