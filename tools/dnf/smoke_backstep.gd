extends SceneTree
## 86后跳三职业真实角色：帧率、方向、技能入口、三速隔离、受击/碰墙不补距。
var fails: int = 0
const CASES := {
	"GhostKnight_male": [285.5307306, 27.1759327, 0.38070764, 92.5500275],
	"GhostKnight_female": [309.5975235, 31.9502089, 0.41279670, 106.2538701],
	"Gunner_female": [312.5244163, 32.5571703, 0.41669922, 101.2995808],
}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func reset(player: Node2D, right: bool = true) -> void:
	for action in ["left", "right", "up", "down", "jump", "attack"]:
		Input.action_release(action)
	player.set("is_jumping", false)
	player.set("is_backstepping", false)
	player.set("_backstep_landing", false)
	player.set("_jump_landing", false)
	player.set("_jump_prepare_left", 0.0)
	player.set("_hitstop_until_ms", 0)
	player.set("jump_z", 0.0)
	player.set("skill_playing", false)
	player.set("current_skill_data", null)
	player.get("playable").set("facing_right", right)
	player.get("playable").set("running", false)
	player.set("facing_right", right)
	player.position = Vector2(500, 350)
	player.call("_change_state", player.State.Stay)
	player.call("_refresh_anim_speed")

func verify_motion(player: Node2D, role: String) -> void:
	var values: Array = CASES[role]
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	var phases: Dictionary = player.get("_anim_clips_data").Backstep.backstep_phases
	for fps in [30, 60, 144]:
		for right in [true, false]:
			reset(player, right)
			var start: Vector2 = player.position
			player.call("_start_backstep")
			check(absf(float(player.get("jump_velocity")) - float(values[0])) < 0.002, role + " native skill169 force200 v0")
			check(float(player.get("jump_gravity")) == -1500.0, role + " world gravity, not ordinary jump-speed gravity")
			check(absf(float(player.get("BACKSTEP_HEIGHT")) - float(values[1])) < 0.002, role + " derived peak")
			check(absf(float(player.get("BACKSTEP_DURATION")) - float(values[2])) < 0.0001, role + " derived airtime")
			check(absf(float(player.get("BACKSTEP_DISTANCE")) - float(values[3])) < 0.002, role + " derived free distance")
			check(sprite.frame == int(phases.air_start) and is_equal_approx(float(player.get("_anim_speed_normal")), 1.0), "backstep starts on native air section at constant animation rate")
			check(sprite.flip_h == not right, "backstep keeps body facing while moving backward")
			var peak: float = 0.0
			for i in int(ceil((float(values[2]) + 0.35) * fps)):
				player.call("_process", 1.0 / float(fps))
				peak = maxf(peak, float(player.get("jump_z")))
				check(absf(player.position.y - start.y) < 0.001, "backstep Y remains fixed")
			check(absf(player.position.x - start.x - (-1.0 if right else 1.0) * float(values[3])) < 0.06, "%s/%d/facing%s real integrated distance" % [role, fps, right])
			check(peak <= float(values[1]) + 0.002 and peak > float(values[1]) - 0.25, "peak does not shrink with render FPS")
			check(not player.get("is_jumping") and player.get("current_state") == player.State.Stay, "landing completes without root snap")
	# 速度类型正确：攻速/施放和普通跳跃力/速度不改变后跳；重量仍参与起跳计算。
	reset(player)
	var attrs: Dictionary = player.get("_chr_attributes")
	var original: Dictionary = attrs.initial_value.duplicate()
	attrs.initial_value["jump power"] = 999
	attrs.initial_value["jump speed"] = 200
	player.call("set_speed_bonus_percent", "backstep_attack_test", {"attack speed": 100.0, "cast speed": 100.0})
	player.call("_start_backstep")
	check(absf(float(player.get("BACKSTEP_HEIGHT")) - float(values[1])) < 0.002, "backstep ignores normal Jump J/S and attack/cast speed")
	check(is_equal_approx(float(player.get("_anim_speed_normal")), 1.0), "attack/cast buff never speeds backstep poses")
	player.call("remove_speed_bonus", "backstep_attack_test")
	attrs.initial_value = original.duplicate()
	reset(player)
	attrs.initial_value["weight"] = float(original.weight) + 5000.0
	player.call("_start_backstep")
	check(float(player.get("BACKSTEP_HEIGHT")) < float(values[1]) and float(player.get("BACKSTEP_DISTANCE")) < float(values[3]), "effective weight changes airtime/height/distance")
	attrs.initial_value = original.duplicate()
	# 实际↓+C通常仍按住↓，后跳不能因此斜退，也不能随反向输入改朝向。
	reset(player)
	player.call("_start_backstep")
	Input.action_press("down")
	Input.action_press("right")
	for i in int(ceil(float(values[2]) * 60.0)):
		player.call("_process", 1.0 / 60.0)
	check(absf(player.position.y - 350.0) < 0.001 and player.get("playable").get("facing_right"), "held directional input cannot steer or rotate backstep")
	check(absf(500.0 - player.position.x - float(values[3])) < 0.06, "held diagonal input does not normalize backstep distance")
	Input.action_release("down")
	Input.action_release("right")
	# 中途移速变化只影响剩余水平步长，不能重算/补足整段目标距离。
	reset(player)
	player.call("_start_backstep")
	player.call("_process", float(values[2]) * 0.5)
	player.call("set_speed_bonus_percent", "backstep_move_test", {"move speed": 100.0})
	player.call("_process", float(values[2]) * 0.5 + 0.000001)
	check(absf(absf(player.position.x - 500.0) - 1.5 * float(values[3])) < 0.06, "mid-air Move buff applies only to remaining time")
	player.call("remove_speed_bonus", "backstep_move_test")
	# hit stop冻结后跳；受击取消水平推进，后续落地不补偿未走距离。
	reset(player)
	player.call("_start_backstep")
	player.call("_process", 0.1)
	var point: Vector2 = player.position
	var z: float = player.get("jump_z")
	player.set("_hitstop_until_ms", Time.get_ticks_msec() + 10000)
	player.call("_process", 0.3)
	check(player.position.is_equal_approx(point) and is_equal_approx(float(player.get("jump_z")), z), "hitstop freezes both backstep axes")
	player.set("_hitstop_until_ms", 0)
	player.call("_change_state", player.State.Damage1)
	for i in 90:
		player.call("_process", 1.0 / 60.0)
	check(absf(player.position.x - point.x) < 0.002 and not player.get("is_backstepping"), "damage cancels backstep without later compensation")
	# 用户锁定所有手搓指令；↓+C仅保普通C跳，快捷栏后跳继续使用原控制器。
	reset(player)
	Input.action_press("down")
	Input.action_press("jump")
	player.call("_handle_input")
	check(player.get("current_state") == player.State.Jump and not player.get("is_backstepping"), "locked down+C falls through to ordinary jump")
	Input.action_release("down")
	Input.action_release("jump")
	reset(player)
	player.call("try_cast_skill_key", player.call("_backstep_skill_key"))
	check(player.get("current_state") == player.State.Backstep and player.get("is_backstepping") and not player.get("skill_playing"), "skill bar backstep invokes motion, not stationary SkillActive")
	reset(player)

func verify_wall(player: CharacterBody2D, role: String, holder: Node2D) -> void:
	reset(player)
	var old_mask: int = player.collision_mask
	player.collision_mask = CombatLayers.ENEMY_BODY
	var wall := StaticBody2D.new()
	wall.collision_layer = CombatLayers.ENEMY_BODY
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(10, 1000)
	shape.shape = rectangle
	wall.add_child(shape)
	wall.position = Vector2(450, 350)
	holder.add_child(wall)
	await physics_frame
	player.call("_start_backstep")
	var flight: float = player.get("BACKSTEP_DURATION")
	var ideal: float = player.get("BACKSTEP_DISTANCE")
	player.call("_process", flight * 0.8)
	var blocked: float = player.position.x
	check(blocked > 500.0 - ideal * 0.8 + 1.0, role + " actual wall blocks backstep")
	holder.remove_child(wall)
	wall.free()
	await physics_frame
	player.call("_process", flight * 0.2 + 0.001)
	check(absf(player.position.x - blocked + ideal * 0.2) < 0.06, "removed wall allows only remaining time, no deferred distance")
	check(500.0 - player.position.x < ideal - 1.0, "landing never compensates blocked distance")
	player.collision_mask = old_mask
	reset(player)

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	for role: String in CASES:
		var json_path: String = "res://main/player/%s/%s.json" % [role, role]
		var before: String = ConfigStore.read_text(json_path).sha256_text()
		var data: Dictionary = ConfigStore.read_dict(json_path)
		check(not data.config.controller.has("backstep_distance") and not data.config.controller.has("backstep_height") and not data.config.controller.has("backstep_duration"), "obsolete backstep calibration removed")
		var player: CharacterBody2D = (load("res://main/player/%s/%s.tscn" % [role, role]) as PackedScene).instantiate()
		holder.add_child(player)
		for i in 80:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		player.set("_use_viewport_clamp", false)
		player.call("_sync_playable")
		verify_motion(player, role)
		await verify_wall(player, role, holder)
		check(ConfigStore.read_text(json_path).sha256_text() == before, "test never persists character configuration")
		print("BACKSTEP VERIFIED ", role)
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("BACKSTEP DONE fail=", fails)
	quit(fails)
