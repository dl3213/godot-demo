extends SceneTree
var fails := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)
func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var player := load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate() as BasePlayerCharacter
	holder.add_child(player)
	for i in 65: await process_frame
	player.set_process(false)
	var skill := player._build_skill_data("skill/swordman/upperslash.skl")
	var weapon: Dictionary = player.get("_equipment_config").get("weapon", {}).duplicate(true)
	for type: String in ["ssword", "katana", "club", "hsword", "beamsword"]:
		# 改本测试的武器类别，动作门禁由真实装备路径解析；不持久化。
		player.get("_equipment_config")["weapon"] = {"equ_path":"equipment/character/swordman/weapon/"+type+"/test.equ"}
		for profession in 5:
			player.set_growtype(profession)
			player.skill_playing = false
			player.current_skill_data = null
			player._change_state(player.State.Stay)
			player.stats.mp = 100000
			root.get_node("SkillManager").get("_cooldowns").clear()
			player.try_cast_skill_key(skill.skill_id)
			var queue: Array = player.get("_skill_anim_queue").duplicate()
			var expected := profession == 1 and type == "ssword"
			check(queue.has("Up_Attack"), "all professions and weapons retain first upper")
			check(queue.has("upperslashafter") == expected, "upper queue sword soul short sword only")
			var seen_second := false
			for i in 150:
				player._hitstop_until_ms = 0
				player._process(1.0/60)
				seen_second = seen_second or str(player.animated_sprite.animation) == "upperslashafter"
				if not player.skill_playing: break
			check(seen_second == expected, "actual second body/FX/audio/collider stage gated")
	player.get("_equipment_config")["weapon"] = weapon
	var basic: RefCounted = player.get("_basic_skills")
	basic.call("_spawn_collision_object", "gorecross", [])
	var objects: Array = basic.get("_objects")
	check(not objects.is_empty(), "cross native collision still exists")
	check(objects[-1].node.get("tracks").is_empty(), "old lower cross renderer is absent")
	check(objects[-1].collision.frames.size() == 4, "cross original collision timeline retained")
	holder.queue_free()
	await process_frame
	print("UPPER STAGE DONE fail=", fails)
	quit(fails)
