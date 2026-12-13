extends SceneTree
var fails := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)
func run() -> void:
	root.get_node("Global").current_character_id = "swordman"
	var room: Node2D = load("res://main/scene/TrainingRoom/TrainingRoom.tscn").instantiate()
	root.add_child(room)
	current_scene = room
	for i in 75: await process_frame
	var targets: Array[Node] = []
	for i in 3:
		var goblin := room.get_node("Actors/Goblin%d" % (i+1)) as Goblin
		targets.append(goblin)
		check(goblin.stats.hp_max == 2000, "training goblin has durable local HP")
		check(goblin.hurt_box.collision_layer == CombatLayers.ENEMY_HURT, "real goblin target collision layer")
		check(is_zero_approx(goblin.hurt_box.invincible_time), "goblin permits consecutive attacks")
		goblin.ai_state_machine.set_process(false)
		goblin.set_physics_process(false)
		goblin.hit_box.get_node("CollisionShape2D").disabled = true
	var dummy := room.get_node("Actors/TrainingDummy")
	check(is_zero_approx(dummy.hurt_box.invincible_time), "static sandbag also permits consecutive attacks")
	check(not room.has_node("Controls"), "no training controls or statistics added")
	var player: BasePlayerCharacter = room.get("_player_instance")
	player.set_process(false)
	room.set_process(false)
	var target: Goblin = targets[0]
	# 以真实HurtBox中心对准已有检测带，避免把身体根和脚底混成同一原点。
	player.position = target.hurt_box.get_node("CollisionShape2D").global_position - Vector2(50,0)
	player.stats.mp = 100000
	root.get_node("SkillManager").get("_cooldowns").clear()
	for i in 3: await physics_frame
	var before := target.stats.hp
	player.try_cast_skill_key("skill/swordman/vaneslash.skl")
	var basic: RefCounted = player.get("_basic_skills")
	var grab: RefCounted = basic.get("_grab")
	var captured := false
	for i in 180:
		player._hitstop_until_ms = 0
		player._refresh_anim_speed()
		player._process(1.0/60)
		await process_frame
		if grab.call("is_holding"):
			captured = true
			check(grab.get("target") == target.hurt_box and grab.get("moved") == target, "Vane selects the real goblin HurtBox")
	check(captured, "training goblin triggers actual Vane followup")
	check(not grab.call("is_holding"), "裂波斩收招后释放目标")
	check(target.stats.hp < before and target.stats.hp > 0, "target survives the test combo and takes real damage")
	var original: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	root.add_child(original)
	check(original.stats.hp_max == 40, "Lorien goblin HP unchanged")
	original.queue_free()
	room.queue_free()
	await process_frame
	var bgm: AudioStreamPlayer2D = root.get_node("AudioManager").bgm_player
	bgm.stop()
	bgm.stream = null
	await create_timer(0.15).timeout
	print("TRAINING GOBLINS DONE fail=", fails)
	quit(fails)
