extends SceneTree
## 鬼泣控制器门禁：幽魂降临·布雷德（方向偏移 + 腾空 + 斩击 + 落地）。
## 判据：SOULBENDER CONTROL DONE fail=0。

const PREFIX: String = "skill/swordman/"
var fails: int = 0
var player: BasePlayerCharacter
var control: RefCounted

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func reset() -> void:
	if control != null and bool(control.get("active")):
		control.call("finish", false)
	for child in player.get_children():
		var script: Script = child.get_script()
		if script != null and str(script.resource_path).ends_with("SkillObject.gd"):
			child.free()
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	player.jump_z = 0.0
	player.is_jumping = false
	player.animated_sprite.position.y = 0.0
	if is_instance_valid(player.visual_root):
		player.visual_root.position.y = 0.0
	player.position = Vector2(300, 350)
	player.call("_change_state", player.State.Stay)
	player.stats.mp = 100000
	root.get_node("SkillManager").get("_cooldowns").clear()

func cast(slug: String) -> void:
	player.try_cast_skill_key(PREFIX + slug + ".skl")

func phase_name() -> String:
	return str(control.call("phase_name"))

func animation() -> String:
	return str(player.animated_sprite.animation)

func poll_phase(target: String, limit: int = 500) -> void:
	var guard := 0
	while phase_name() != target and bool(control.get("active")) and guard < limit:
		player.call("_process", 1.0 / 60.0)
		guard += 1

func poll_done(limit: int = 600) -> void:
	var guard := 0
	while bool(control.get("active")) and guard < limit:
		player.call("_process", 1.0 / 60.0)
		guard += 1

func press(action: String) -> void:
	await process_frame
	advance(0.12, 60)  # 跨过控制器 80ms 输入保护窗，并让引擎帧前进
	Input.action_press(action)
	player.call("_process", 1.0 / 60.0)
	Input.action_release(action)
	await process_frame

func advance(seconds: float, fps: int) -> void:
	var remaining: float = seconds
	while remaining > 0.0000001:
		var step: float = minf(remaining, 1.0 / float(fps))
		player.call("_process", step)
		remaining -= step

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 120:
		await process_frame
	player.set_process(false)
	player.set_growtype(2)
	control = player.get("_soulbender")
	check(control != null, "鬼泣控制器已挂载")
	if control == null:
		print("SOULBENDER CONTROL DONE fail=", fails + 1)
		quit(1)
		return

	for fps: int in [30, 60, 144]:
		# 1) 无方向：原地起跳 → 斩击 → 落地
		reset()
		var start_x: float = player.position.x
		cast("swordman_bladephantomex")
		check(phase_name() == "BP_CAST" and animation() == "bladephantomex_cast_body", "布雷德起手 [%d]" % fps)
		poll_phase("BP_JUMP")
		check(phase_name() == "BP_JUMP" and animation() == "bladephantomex_jump_body", "起手接跳跃 [%d]" % fps)
		check(player.jump_z > 160.0 and player.jump_z < 180.0, "跳跃高度约 170（实测 %.1f）[%d]" % [player.jump_z, fps])
		check(absf(player.position.x - start_x) < 5.0, "无方向不偏移 [%d]" % fps)
		poll_phase("BP_SLASH")
		check(phase_name() == "BP_SLASH" and animation() == "bladephantomex_slash_body", "跳跃接斩击 [%d]" % fps)
		poll_done()
		check(not bool(control.get("active")) and is_zero_approx(player.jump_z) and not player.is_jumping, "斩击后落地收招 [%d]" % fps)

		# 2) 按住前方向：X 偏移 100
		reset()
		var fwd_start: float = player.position.x
		Input.action_press("right")
		cast("swordman_bladephantomex")
		poll_phase("BP_JUMP")
		Input.action_release("right")
		var fwd_distance: float = player.position.x - fwd_start
		check(fwd_distance > 95.0 and fwd_distance < 105.0, "按住前方向偏移约 100px（实测 %.1f）[%d]" % [fwd_distance, fps])
		poll_done()
		check(not bool(control.get("active")), "偏移后落地收招 [%d]" % fps)

		# 3) 按住后方向：X 偏移 -100
		reset()
		var back_start: float = player.position.x
		Input.action_press("left")
		cast("swordman_bladephantomex")
		poll_phase("BP_JUMP")
		Input.action_release("left")
		var back_distance: float = player.position.x - back_start
		check(back_distance < -95.0 and back_distance > -105.0, "按住后方向偏移约 -100px（实测 %.1f）[%d]" % [back_distance, fps])
		poll_done()

		# 4) 不接管其它职业技能
		reset()
		player.set_growtype(1)
		cast("flowmind")
		check(not bool(control.get("active")), "剑魂技能不进鬼泣控制器 [%d]" % fps)
		player.set_growtype(2)
		reset()

		# 5) 冥炎之卡洛：召唤 → 准备 → X 三段终结斩
		reset()
		cast("kalla")
		check(phase_name() == "K_CAST" and animation() == "kallaland", "卡洛召唤 [%d]" % fps)
		poll_phase("K_READY")
		check(phase_name() == "K_READY" and animation() == "kallafinishready", "召唤后进入终结准备 [%d]" % fps)
		await press("attack")
		check(phase_name() == "K_HIT1" and animation() == "kallafinish1", "按 X 第一斩 [%d]" % fps)
		await press("attack")
		check(bool(control.get("queued")), "第一斩预约第二斩 [%d]" % fps)
		poll_phase("K_HIT2")
		check(phase_name() == "K_HIT2" and animation() == "kallafinish2", "第二斩接上 [%d]" % fps)
		await press("attack")
		poll_phase("K_HIT3")
		check(phase_name() == "K_HIT3" and animation() == "kallafinish3", "第三斩接上 [%d]" % fps)
		poll_done()
		check(not bool(control.get("active")), "三段斩收招 [%d]" % fps)

		# 6) 卡洛准备窗口超时 → 自动收招
		reset()
		cast("kalla")
		poll_phase("K_READY")
		advance(2.2, fps)
		check(not bool(control.get("active")), "卡洛准备窗口超时自动收招 [%d]" % fps)

		# 7) 冥祭之沼：墓碑轨道摘成世界对象，不跟随玩家
		reset()
		cast("swordman_tombstoneswamp")
		check(phase_name() == "TB_CAST" and animation() == "tombstoneswamp_body", "冥祭之沼起手 [%d]" % fps)
		var tomb: Node2D = null
		for child in player.get_children():
			var script: Script = child.get_script()
			if script != null and str(script.resource_path).ends_with("SkillObject.gd"):
				tomb = child
				break
		check(tomb != null and (tomb.get("tracks") as Array).size() > 0, "墓碑轨道生成独立对象 [%d]" % fps)
		if tomb != null:
			var tomb_x: float = tomb.global_position.x
			player.position.x += 80.0
			player.call("_process", 1.0 / 60.0)
			check(absf(tomb.global_position.x - tomb_x) < 1.0, "对象不跟随玩家移动 [%d]" % fps)
		poll_done()
		check(not bool(control.get("active")), "冥祭之沼收招 [%d]" % fps)
		check(tomb != null and is_instance_valid(tomb), "收招后世界对象仍存活 [%d]" % fps)
		reset()

	print("SOULBENDER CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
