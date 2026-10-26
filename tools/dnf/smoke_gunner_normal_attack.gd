extends SceneTree
## 实际女枪五武器连射：排队X、完整首尾、无秒级缺帧等待、真实子弹次数和打断。
const Clock := preload("res://common/DnfAnimationClock.gd")
var fails: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func draw_seconds(player: BasePlayerCharacter, animation: String, rate: int) -> float:
	var values: Array = player.get("_anim_clips_data")[animation].delay
	var seconds: float = 0.0
	for i in values.size() - 1:
		seconds += Clock.Speed.animation_frame_ms(int(values[i]), float(rate) / 1000.0) * 0.001
	return seconds

func bullet_count(holder: Node) -> int:
	var count: int = 0
	for child: Node in holder.get_children():
		if child is Bullet:
			count += 1
	return count

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var path: String = "res://main/player/Gunner_female/Gunner_female.json"
	var before: String = ConfigStore.read_text(path).sha256_text()
	var player: BasePlayerCharacter = load("res://main/player/Gunner_female/Gunner_female.tscn").instantiate()
	holder.add_child(player)
	for i in 80:
		await process_frame
	player.set_process(false)
	player.set_physics_process(false)
	root.get_node("GameHUD").set_process(false)
	var weapons: Dictionary = player.call("_get_equip_db").weapon
	var types: Dictionary = {}
	for id: String in weapons:
		player.call("switch_equip_part", "weapon", id)
		var type: String = player.call("_get_weapon_type")
		if types.has(type):
			continue
		types[type] = true
		for i in 5:
			await process_frame
		for fps in [30, 60, 144]:
			player.skill_playing = false
			player.current_skill_data = null
			player.is_jumping = false
			player.set("_hitstop_until_ms", 0)
			player.combo_step = 1
			player.set("_attack_hit", 1)
			player.call("_change_state", player.State.Attack1)
			var sprite: AnimatedSprite2D = player.animated_sprite
			var max_hits: int = player.call("_get_max_combo")
			var control = player.get("_normal_attack")
			var rate: Dictionary = control.rates()
			var expected: float = draw_seconds(player, "Attack1", rate.draw) + draw_seconds(player, "Attack2", rate.draw)
			expected += float((max_hits - 1) * (int(rate.pre) + int(rate.post))) * 0.001
			expected += float(int(rate.pre) + int(rate.post) + 100000 / int(rate.reload)) * 0.001
			for ms: int in player.get("_anim_clips_data").normal_reload.delay:
				expected += Clock.Speed.animation_frame_ms(ms, float(rate.reload) / 1000.0) * 0.001
			check(max_hits == {"revolver":4, "automatic":6, "musket":3, "hcannon":2, "bowgun":7}[type], type + " native shot count")
			if type == "automatic":
				check(rate == {"draw":1170, "reload":899, "pre":54, "post":54}, "matches 86 female automatic 950 sample")
			var count_before: int = bullet_count(holder)
			var elapsed: float = 0.0
			var phases: Dictionary = {}
			while player.current_state in player.call("_get_attack_states") and elapsed < 5.0:
				phases[int(control.phase)] = true
				if player.combo_step < max_hits:
					player.call("_queue_attack_combo")
				player.call("_advance_body_animation", 1.0 / fps)
				elapsed += 1.0 / fps
			check(player.current_state == player.State.Stay, type + " complete final shot and reload")
			check(phases.size() == 5, type + " all five source phases")
			check(absf(elapsed - expected) <= 1.0 / fps + 0.0001, type + " consumes delta across gun timers and frames " + str([elapsed,expected]))
			check(bullet_count(holder) - count_before == max_hits, type + " exactly one bullet per shot")
			# 未缓存下一击时等待输入；命中/受击后不能继续旧连射。
			player.combo_step = 1
			player.set("_attack_hit", 1)
			player.call("_change_state", player.State.Attack1)
			var draw: float = draw_seconds(player, "Attack1", rate.draw)
			count_before = bullet_count(holder)
			player.call("_advance_body_animation", draw + float(rate.pre) * 0.001 - 0.00001)
			check(bullet_count(holder) == count_before, type + " no early bullet during pre-wait")
			check(control.active and control.phase == 1 and sprite.frame == 0, type + " original shooting hold")
			player.call("_advance_body_animation", 0.00002)
			check(bullet_count(holder) == count_before + 1 and sprite.frame == 1, type + " bullet at exact pre-wait boundary")
			check(not control.pending_audio.is_empty(), type + " native delayed group events queued")
			player.call("_change_state", player.State.Damage1)
			count_before = bullet_count(holder)
			player.call("_advance_body_animation", 2.0)
			check(bullet_count(holder) == count_before and control.pending_audio.is_empty(), type + " damage stops old attack and delayed audio")
			player.call("_change_state", player.State.Attack1)
			player.call("_advance_body_animation", draw + float(int(rate.pre) + int(rate.post) + maxi(250000 / int(rate.reload),125)) * 0.001 + 0.00001)
			check(player.current_state == player.State.Stay and control.shots == 1, type + " no extra shot; original continuation expiry")
			for child: Node in holder.get_children():
				if child != player:
					child.queue_free()
			await process_frame
		# 五武器都穿过真实Area/HurtBox链；手炮须靠两帧静态近距盒命中。
		var target := HurtBox.new()
		var shape := CollisionShape2D.new()
		var rectangle := RectangleShape2D.new()
		rectangle.size = Vector2(24,80)
		shape.shape = rectangle
		target.add_child(shape)
		target.collision_layer = CombatLayers.ENEMY_HURT
		target.collision_mask = CombatLayers.PLAYER_ATTACK
		var received := {"hits":0}
		target.damage_received.connect(func(_d: float,_k: Vector2): received.hits += 1)
		holder.add_child(target)
		target.global_position = player.global_position + Vector2(180,0)
		await physics_frame
		player.call("_change_state",player.State.Attack1)
		player.call("_advance_body_animation",0.5)
		await create_timer(0.36).timeout
		check(int(received.hits) > 0, type + " actual projectile hits target")
		player.call("_change_state",player.State.Stay)
		for child: Node in holder.get_children():
			if child != player:
				child.queue_free()
		await process_frame
		print("GUNNER NORMAL VERIFIED ", type)
	check(types.size() == 5, "five weapon types")
	# 实际输入通道和按下方向的身体选择，不只测试内部排队API。
	player.call("switch_equip_part", "weapon", "gg_auto0402")
	var normal = player.get("_normal_attack")
	for down in [false, true]:
		player.call("_change_state", player.State.Stay)
		if down:
			Input.action_press("down")
		await process_frame
		Input.action_press("attack")
		player.call("_handle_input")
		Input.action_release("attack")
		check(normal.active and normal.phase == 0, "X enters native draw")
		var rate: Dictionary = normal.rates()
		player.call("_advance_body_animation", draw_seconds(player, "Attack1", rate.draw) + 0.001)
		check(str(player.animated_sprite.animation) == ("attack1shootdown" if down else "attack1shootup"), "direction selects exact source shooting body")
		var age: float = normal.age_ms
		player.set("_hitstop_until_ms", Time.get_ticks_msec() + 10000)
		player.call("_advance_body_animation", 0.1)
		check(is_equal_approx(age, normal.age_ms), "hit stop freezes native wait")
		player.set("_hitstop_until_ms", 0)
		Input.action_release("down")
		await process_frame
		player.call("_change_state", player.State.Stay)
	player.set_speed_bonus_percent("normal_smoke", {"attack speed":50.0})
	player.call("_change_state", player.State.Attack1)
	var boosted: Dictionary = normal.rates()
	check(boosted.draw > 1170 and boosted.reload > 899 and boosted.pre < 54, "attack bonus changes draw and waits through native formulas")
	player.call("_advance_body_animation", draw_seconds(player, "Attack1", boosted.draw) + 0.001)
	check(is_equal_approx(player.animated_sprite.speed_scale, 1.0), "shoot recoil remains constant under attack bonus")
	player.call("_advance_body_animation", 0.04)
	player.call("switch_equip_part", "weapon", "gg_musket0303")
	check(not normal.active and normal.pending_audio.is_empty() and player.current_state == player.State.Stay, "weapon change discards old gun phase and sounds")
	player.set_speed_bonus_percent("normal_smoke", {})
	check(normal.config.defaults.automatic.string[3] == "G_SMALLGUNA", "actual 86 automatic A audio group")
	check(normal.config.audio_groups.G_SMALLGUNA.size() == 4, "complete original group including 100/200/700ms events")
	var native: Dictionary = normal.config.projectiles
	check(native.revolver.up.tracks[0].frames[0].img == native.automatic.up.tracks[0].frames[0].img, "86 revolver/automatic really share Pistol IMG")
	check(str(native.musket.up.tracks[0].frames[0].img).ends_with("/musket.img") and is_equal_approx(float(native.musket.up.tracks[0].frames[0].rate[0]),1.3), "musket original IMG and 1.3 scale")
	check(str(native.bowgun.up.tracks[0].frames[0].img).ends_with("/bowgun.img") and native.bowgun.up.tracks[0].frames.size() == 1, "bowgun uses its exact single-frame arrow")
	check(native.hcannon.up.x_speed == 0 and native.hcannon.up.tracks[0].frames[0].img == "", "handcannon is stationary invisible attack object")
	check(str(native.hcannon.up.flash_tracks[0].frames[0].img).ends_with("handcannon041.img") and str(native.hcannon.down.flash_tracks[0].frames[0].img).ends_with("handcannon042.img"), "normal cannon variant (0,4) resolved by native code")
	check(native.revolver.up.x_speed == 800 and native.automatic.up.x_speed == 700 and native.bowgun.up.x_speed == 750, "weapon PTL base velocities remain distinct")
	check(player.get("_bullet_frames_cache").size() == 1 and normal.projectile_assets.size() == 15, "all up/down/air bullets, muzzle flashes and shell resources preheated")
	check(ConfigStore.read_text(path).sha256_text() == before, "test does not persist equipment")
	var audio: Node = root.get_node("AudioManager")
	for sound: Node in audio.find_children("*", "AudioStreamPlayer", true, false):
		(sound as AudioStreamPlayer).stop()
		(sound as AudioStreamPlayer).stream = null
	holder.queue_free()
	await process_frame
	DnfRuntimeAssets.clear_cache()
	await create_timer(0.15).timeout
	print("GUNNER NORMAL DONE fail=", fails)
	quit(fails)
