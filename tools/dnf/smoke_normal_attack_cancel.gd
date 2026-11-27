extends SceneTree
## 三角色普攻取消/快捷栏亮灰共用权限；女鬼女枪16项，失败不吞普攻，换绑/换人无残留。
var fails: int = 0
var player: BasePlayerCharacter
var bar: Control
var emitted: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func observe_trigger(_action: String, _slot: Control) -> void:
	emitted += 1

func reset() -> void:
	for action: String in ["up", "down", "left", "right", "skill_z", "jump", "skill_q", "skill_w"]:
		Input.action_release(action)
	var basic: RefCounted = player.get("_basic_skills")
	if basic != null:
		basic.call("finish", false)
	player.skill_playing = false
	player.current_skill_data = null
	player.is_jumping = false
	player.is_backstepping = false
	player.set("_hitstop_until_ms", 0)
	player.set("_jump_prepare_left", 0.0)
	player.set("_charging_skill_key", "")
	player.set("_charge_hold_frame", -1)
	player.jump_z = 0
	player.jump_velocity = 0
	player.combo_step = 0
	player.set("_attack_hit", 0)
	player.combo_timer = 0
	player.stats.mp = player.stats.mp_max
	root.get_node("SkillManager").get("_cooldowns").clear()
	var shadow: Node = player.get("_normal_attack_afterimage")
	if is_instance_valid(shadow):
		shadow.call("advance", 1.0)
	player.call("_change_state", player.State.Stay)

func start_attack(hit: int, late: bool = false) -> void:
	player.combo_step = hit + 1
	player.set("_attack_hit", hit)
	var sequence: Array = player.call("_attack_states_of_hit", hit, player.call("_get_max_combo"))
	player.call("_change_state", sequence.back() if late else sequence.front())
	if late:
		var sprite: AnimatedSprite2D = player.animated_sprite
		sprite.set_frame_and_progress(sprite.sprite_frames.get_frame_count(sprite.animation) - 1, 0.8)

func check_cancels(keys: Array, fps: int) -> void:
	for key: String in keys:
		for hit in [1, int(player.call("_get_max_combo"))]:
			for late in [false, true]:
				reset()
				start_attack(hit, late)
				var skill: SkillData = player._build_skill_data(key)
				var mp: float = player.stats.mp
				player.try_cast_skill_key(key)
				var backstep: bool = key.ends_with("/backstep.skl")
				check(player.current_state == (player.State.Backstep if backstep else player.State.SkillActive), key + " cancels normal hit/phase at " + str(fps))
				if not backstep:
					check(player.current_skill_data != null and player.current_skill_data.skill_id == key, key + " enters requested skill")
				check(player.combo_step == 0 and player.get("_attack_hit") == 0 and player.combo_timer == 0.0, key + " clears old queued normal attack")
				check(is_equal_approx(player.stats.mp, mp - skill.mp_cost), key + " charges once")
				var shadow: Node = player.get("_normal_attack_afterimage")
				check(is_instance_valid(shadow) and shadow.get("active"), key + " captures cancelled pose")
				player.call("_process", 1.0 / fps)
				check(player.current_state not in player.call("_get_attack_states"), key + " never resumes old normal attack")
				await process_frame
		# All entries must validate the target before cancelling the old animation.
		for reason: String in ["mp", "cooldown"]:
			reset()
			start_attack(1)
			var skill: SkillData = player._build_skill_data(key)
			if reason == "mp":
				skill.mp_cost = player.stats.mp + 1.0
			else:
				root.get_node("SkillManager").start_cooldown(key, 2.0)
			var state: int = player.current_state
			var frame: int = player.animated_sprite.frame
			player.call("_try_cast_skill", skill)
			check(player.current_state == state and player.animated_sprite.frame == frame and player.combo_step == 2, key + " " + reason + " preserves old attack and buffer")
			var shadow: Node = player.get("_normal_attack_afterimage")
			check(not is_instance_valid(shadow) or not shadow.get("active"), reason + " has no cancellation shadow")

func check_bar(allowed: String, denied: String) -> void:
	reset()
	check(player.is_skill_available(allowed) and player.is_skill_available(denied), "UI fixtures are both implemented and in current profession")
	player.assign_hotbar_skill("skill_q", allowed)
	player.assign_hotbar_skill("skill_w", denied)
	var slot: Control = bar.get_node("Slots/SlotQ")
	var blocked: Control = bar.get_node("Slots/SlotW")
	slot.refresh_cast_state()
	blocked.refresh_cast_state()
	check(slot.cast_enabled and blocked.cast_enabled, "idle restores both available icons")
	check(slot.get_node("Icon").texture == slot.get("_normal_texture"), "idle icon is original colored frame")
	start_attack(1)
	await process_frame
	check(slot.cast_enabled and not blocked.cast_enabled, "only normal-cancel skill is enabled during attack")
	check(slot.get_node("Icon").texture == slot.get("_normal_texture"), "cancel skill keeps colored icon")
	check(blocked.get_node("Icon").texture != null and blocked.get_node("Icon").texture == blocked.get("_disabled_texture"), "blocked skill uses original gray NPK frame")
	var before: int = emitted
	bar.trigger_slot("skill_w")
	check(emitted == before and player.current_state in player.call("_get_attack_states"), "gray slot neither casts nor flashes")
	check(blocked.modulate == Color.WHITE, "blocked slot has no input flash")
	bar.trigger_slot("skill_q")
	check(emitted == before + 1 and player.current_state == player.State.SkillActive, "bright slot really interrupts through HUD")
	await process_frame
	check(blocked.cast_enabled and blocked.get_node("Icon").texture == blocked.get("_normal_texture"), "ending normal attack restores icon without hotbar reload")
	# A rebound physical key never inherits the previous skill's permission.
	reset()
	player.assign_hotbar_skill("skill_q", denied)
	start_attack(1)
	bar.trigger_slot("skill_q")
	check(player.current_state in player.call("_get_attack_states"), "rebound Q has no leftover cancellation privilege")
	reset()
	player.is_jumping = true
	player.call("_change_state", player.State.JumpAttack)
	slot.refresh_cast_state()
	blocked.refresh_cast_state()
	check(not slot.cast_enabled and not blocked.cast_enabled, "air normal attack does not advertise grounded cancels")

func check_inputs(allowed: String) -> void:
	reset()
	await process_frame
	start_attack(1)
	player._skill_roster_loaded = false
	player._build_skill_command_table()
	var z_key := str(player._skill_command_table.get("Z",""))
	var z_cancels: bool = not z_key.is_empty() and player._can_cancel_normal_attack(z_key)
	Input.action_press("skill_z")
	player.call("_process", 1.0 / 60.0)
	if z_cancels:
		check(player.current_skill_data != null and str(player.current_skill_data.skill_id) == z_key, "hand cast Z cancels normal attack with " + z_key)
	else:
		check(player.current_state in player._get_attack_states() and player.current_skill_data == null, "Z without cancel permission leaves the normal attack")
	Input.action_release("skill_z")
	reset()
	await process_frame
	start_attack(1)
	var backstep_cancels: bool = player._can_cancel_normal_attack(player._backstep_skill_key())
	Input.action_press("down")
	Input.action_press("jump")
	player.call("_process", 1.0 / 60.0)
	check(player.is_backstepping == backstep_cancels, "down+C follows the backstep cancel permission")
	reset()
	await process_frame
	start_attack(1)
	Input.action_press("jump")
	player.call("_process", 1.0 / 60.0)
	check(player.current_state in player.call("_get_attack_states") and not player.is_jumping, "plain C still cannot cancel")
	reset()
	await process_frame
	start_attack(1)
	var skill: SkillData = player._build_skill_data(allowed)
	skill.mp_cost = 6.0
	skill.cooldown = 2.0
	var mp: float = player.stats.mp
	player.call("_try_cast_skill", skill)
	player.call("_try_cast_skill", skill)
	check(is_equal_approx(player.stats.mp, mp - 6.0) and root.get_node("SkillManager").is_on_cooldown(allowed), "nonzero MP/CD charged once on cancel")

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var hud: Node = root.get_node("GameHUD")
	bar = hud.get_node("SkillBar")
	bar.skill_triggered.connect(observe_trigger)
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var path: String = "res://main/player/%s/%s.json" % [role, role]
		var before: String = ConfigStore.read_text(path).sha256_text()
		player = load("res://main/player/%s/%s.tscn" % [role, role]).instantiate()
		holder.add_child(player)
		for i in 80:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		player.set_growtype(0)
		hud.ensure_bound(player)
		var job: String = "swordman" if role == "GhostKnight_male" else "atswordman" if role == "GhostKnight_female" else "atgunner"
		var allowed: String = "skill/" + job + "/" + ("upperslash" if job == "swordman" else "liftslash" if job == "atswordman" else "aerialknee") + ".skl"
		var denied: String = "skill/" + job + "/jumppowerup.skl"
		if job != "swordman":
			var keys: Array = []
			for key: String in player._get_skills_json():
				if player._get_skills_json()[key].get("cancel_normal_attack", false):
					keys.append(key)
			check(keys.size() == 8, role + " exactly eight authorized defaults")
			for fps in [30, 60, 144]:
				await check_cancels(keys, fps)
			for state: int in [player.State.Damage1, player.State.Dead, player.State.Down, player.State.JumpAttack]:
				reset()
				player.call("_change_state", state)
				player.try_cast_skill_key(allowed)
				check(player.current_state == state, "normal cancel never opens protected state " + str(state))
			await check_inputs(allowed)
		await check_bar(allowed, denied)
		check(ConfigStore.read_text(path).sha256_text() == before, "test does not persist player data")
		hud.clear_player()
		check(bar.get_node("Slots/SlotQ/Icon").texture == null and bar.get_node("Slots/SlotQ").player == null, "unbind clears icons and old actor")
		player.queue_free()
		await process_frame
		print("NORMAL CANCEL VERIFIED ", role)
	var audio: Node = root.get_node("AudioManager")
	for sound: Node in audio.find_children("*", "AudioStreamPlayer", true, false):
		(sound as AudioStreamPlayer).stop()
		(sound as AudioStreamPlayer).stream = null
	holder.queue_free()
	await process_frame
	DnfRuntimeAssets.clear_cache()
	await create_timer(0.15).timeout
	print("NORMAL CANCEL DONE fail=", fails)
	quit(fails)
