extends SceneTree
## 狂战士控制器门禁：暴怒狂斩四段循环 / 按键加速 / 跳跃取消。
## 判据：BERSERKER CONTROL DONE fail=0。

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
	var buffs: RefCounted = player.get("_buffs")
	if buffs != null:
		buffs.call("clear")
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	player.position = Vector2(300, 350)
	player.call("_change_state", player.State.Stay)
	player.stats.mp = 100000
	player.stats.hp = player.stats.hp_max
	root.get_node("SkillManager").get("_cooldowns").clear()

func cast(slug: String) -> void:
	player.try_cast_skill_key(PREFIX + slug + ".skl")

func phase_name() -> String:
	return str(control.call("phase_name"))

func animation() -> String:
	return str(player.animated_sprite.animation)

func advance(seconds: float, fps: int) -> void:
	var remaining: float = seconds
	while remaining > 0.0000001:
		var step: float = minf(remaining, 1.0 / float(fps))
		player.call("_process", step)
		remaining -= step

func press(action: String, fps: int) -> void:
	Input.action_press(action)
	player.call("_process", 1.0 / float(fps))
	Input.action_release(action)
	await process_frame

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 120:
		await process_frame
	player.set_process(false)
	player.set_growtype(3)
	control = player.get("_berserker")
	check(control != null, "狂战控制器已挂载")
	if control == null:
		print("BERSERKER CONTROL DONE fail=", fails + 1)
		quit(1)
		return

	for fps: int in [30, 60, 144]:
		# 1) 起手 → 四段循环 → 收招
		reset()
		cast("swordman_rage")
		check(phase_name() == "RAGE_START" and animation() == "ragestartbody_body", "暴怒狂斩起手 [%d]" % fps)
		await process_frame
		var guard := 0
		while phase_name() != "RAGE_LOOP" and bool(control.get("active")) and guard < 300:
			player.call("_process", 1.0 / float(fps))
			guard += 1
		check(phase_name() == "RAGE_LOOP" and animation() == "rageloop01body_body", "起手接第一段循环 [%d]" % fps)
		var base_speed: float = player._animation_speed_scale(player.State.SkillActive, animation())
		check(is_equal_approx(player.animated_sprite.speed_scale, base_speed), "初始速度 = 攻击速度 ×100%% [%d]" % fps)
		await press("attack", fps)
		check(int(control.get("_speed_step")) == 1, "按 X 加速一级 [%d]" % fps)
		check(is_equal_approx(player.animated_sprite.speed_scale, base_speed * 1.3), "一级速度 = ×130%% [%d]" % fps)
		for i in 6:
			await press("attack", fps)
		check(int(control.get("_speed_step")) == 5, "加速上限 5 级 [%d]" % fps)
		check(is_equal_approx(player.animated_sprite.speed_scale, base_speed * 2.5), "五级速度 = ×250%% [%d]" % fps)
		advance(3.0, fps)
		check(not bool(control.get("active")), "四段循环播完收招 [%d]" % fps)

		# 2) 跳跃取消（源 nut：E_JUMP_COMMAND → STATE_STAND）
		reset()
		cast("swordman_rage")
		advance(0.2, fps)
		await press("jump", fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "跳跃取消暴怒狂斩 [%d]" % fps)

		# 2b) 崩山裂地斩：按住前方向 → 400px 跃击（源 static 5/6/7 = 200/400/50）
		reset()
		Input.action_press("right")
		cast("outragebreak")
		check(phase_name() == "OUTRAGE_READY" and animation() == "outragebreakready", "崩山裂地斩起手 [%d]" % fps)
		var guard2 := 0
		while phase_name() != "OUTRAGE_LEAP" and bool(control.get("active")) and guard2 < 300:
			player.call("_process", 1.0 / float(fps))
			guard2 += 1
		var leap_start: float = player.position.x
		check(phase_name() == "OUTRAGE_LEAP" and animation() == "outragebreakslash", "起手接跃击 [%d]" % fps)
		advance(0.35, fps)
		check(player.jump_z > 100.0, "跃击腾空（jump_z=%.1f）[%d]" % [player.jump_z, fps])
		var guard3 := 0
		while player.jump_z > 0.0 and guard3 < 200:
			player.call("_process", 1.0 / float(fps))
			guard3 += 1
		Input.action_release("right")
		var leap_distance: float = player.position.x - leap_start
		check(leap_distance > 350.0 and leap_distance < 450.0, "按住前方向跃击约 400px（实测 %.1f）[%d]" % [leap_distance, fps])
		var guard4 := 0
		while bool(control.get("active")) and guard4 < 400:
			player.call("_process", 1.0 / float(fps))
			guard4 += 1
		check(not bool(control.get("active")) and not player.is_jumping, "跃击落地收招 [%d]" % fps)

		# 2c) 致命血陨：空挥 → 第三击走落空分支（源 nut 子状态 3）
		reset()
		var fb_start: float = player.position.x
		cast("swordman_fatalblood")
		check(phase_name() == "FATAL_HIT1" and animation() == "fatalblood1hit_body", "致命血陨第一击 [%d]" % fps)
		var g5 := 0
		while phase_name() == "FATAL_HIT1" and g5 < 400:
			player.call("_process", 1.0 / float(fps))
			g5 += 1
		check(phase_name() == "FATAL_HIT2" and animation() == "fatalblood2hit_body", "第二击前冲 [%d]" % fps)
		var g6 := 0
		while phase_name() == "FATAL_HIT2" and g6 < 400:
			player.call("_process", 1.0 / float(fps))
			g6 += 1
		check(phase_name() == "FATAL_HIT3_FAIL" and animation() == "fatalblood3hitfail_body", "未命中走第三击落空版 [%d]" % fps)
		var g7 := 0
		while bool(control.get("active")) and g7 < 600:
			player.call("_process", 1.0 / float(fps))
			g7 += 1
		var fb_distance: float = player.position.x - fb_start
		check(fb_distance > 88.0 and fb_distance < 100.0, "空挥总位移约 95px（47+48，实测 %.1f）[%d]" % [fb_distance, fps])

		# 2d) 命中分支 → 第三击正版（距离 54）
		reset()
		var fb_hit_start: float = player.position.x
		cast("swordman_fatalblood")
		var g8 := 0
		while phase_name() == "FATAL_HIT1" and g8 < 400:
			player.call("_process", 1.0 / float(fps))
			g8 += 1
		control.set("_hit_confirmed", true)
		var g9 := 0
		while phase_name() == "FATAL_HIT2" and g9 < 400:
			player.call("_process", 1.0 / float(fps))
			g9 += 1
		check(phase_name() == "FATAL_HIT3" and animation() == "fatalblood3hit_body", "命中后走第三击正版 [%d]" % fps)
		var g10 := 0
		while bool(control.get("active")) and g10 < 600:
			player.call("_process", 1.0 / float(fps))
			g10 += 1
		var fb_hit_distance: float = player.position.x - fb_hit_start
		check(fb_hit_distance > 94.0 and fb_hit_distance < 108.0, "命中总位移约 101px（47+54，实测 %.1f）[%d]" % [fb_hit_distance, fps])

		# 2e) 鲜血暴掠：无方向 → 原地抓取；未命中直接结束
		reset()
		var bs_start: float = player.position.x
		cast("swordman_bloodsnatch")
		check(phase_name() == "BS_CAST" and animation() == "bloodsnatchcast_body", "鲜血暴掠起手 [%d]" % fps)
		var g11 := 0
		while phase_name() == "BS_CAST" and g11 < 300:
			player.call("_process", 1.0 / float(fps))
			g11 += 1
		check(phase_name() == "BS_CATCH" and animation() == "bloodsnatchdashcatch_body", "无方向 → 原地抓取 [%d]" % fps)
		var g12 := 0
		while bool(control.get("active")) and g12 < 400:
			player.call("_process", 1.0 / float(fps))
			g12 += 1
		check(absf(player.position.x - bs_start) < 5.0, "原地抓取不位移 [%d]" % fps)

		# 2f) 按住前方向 → 66+154 冲刺；命中 → 旋转+收招（+50+50）
		reset()
		var bsh_start: float = player.position.x
		Input.action_press("right")
		cast("swordman_bloodsnatch")
		var g13 := 0
		while phase_name() == "BS_CAST" and g13 < 300:
			player.call("_process", 1.0 / float(fps))
			g13 += 1
		check(phase_name() == "BS_DASH" and animation() == "bloodsnatchdash_body", "按住前方向 → 冲刺 [%d]" % fps)
		var g14 := 0
		while phase_name() == "BS_DASH" and g14 < 300:
			player.call("_process", 1.0 / float(fps))
			g14 += 1
		check(phase_name() == "BS_DASH_CATCH" and animation() == "bloodsnatchcatch_body", "冲刺接抓取 [%d]" % fps)
		control.set("_hit_confirmed", true)
		var g15 := 0
		while bool(control.get("active")) and g15 < 500:
			player.call("_process", 1.0 / float(fps))
			g15 += 1
		Input.action_release("right")
		var bsh_distance: float = player.position.x - bsh_start
		check(bsh_distance > 300.0 and bsh_distance < 340.0, "冲刺抓取+旋转总位移约 320px（66+154+50+50，实测 %.1f）[%d]" % [bsh_distance, fps])

		# 2g) 血魔·弑天：按住蓄力 → 松手 → 跃击 300px
		reset()
		var br_start: float = player.position.x
		Input.action_press("skill_z")
		cast("swordman_bloodriven")
		check(phase_name() == "BR_CAST" and animation() == "bloodrivencast", "血魔·弑天起手 [%d]" % fps)
		var g16 := 0
		while phase_name() == "BR_CAST" and g16 < 400:
			player.call("_process", 1.0 / float(fps))
			g16 += 1
		check(phase_name() == "BR_CHARGE" and animation() == "bloodrivencharge", "按住进入蓄力 [%d]" % fps)
		advance(0.3, fps)
		check(phase_name() == "BR_CHARGE", "按住 0.3s 仍在蓄力 [%d]" % fps)
		Input.action_release("skill_z")
		await process_frame
		var g17 := 0
		while phase_name() != "BR_JUMP" and bool(control.get("active")) and g17 < 500:
			player.call("_process", 1.0 / float(fps))
			g17 += 1
		check(phase_name() == "BR_JUMP" and animation() == "bloodrivenjump", "松手后进入跃击 [%d]" % fps)
		var g18 := 0
		while bool(control.get("active")) and g18 < 500:
			player.call("_process", 1.0 / float(fps))
			g18 += 1
		var br_distance: float = player.position.x - br_start
		check(br_distance > 280.0 and br_distance < 320.0, "跃击约 300px（实测 %.1f）[%d]" % [br_distance, fps])

		# 2h) 不按住 → 跳过蓄力直接跃击
		reset()
		cast("swordman_bloodriven")
		var g19 := 0
		while phase_name() == "BR_CAST" and g19 < 400:
			player.call("_process", 1.0 / float(fps))
			g19 += 1
		check(phase_name() == "BR_CHANGE", "不按住 → 跳过蓄力直接进位 [%d]" % fps)
		var g20 := 0
		while bool(control.get("active")) and g20 < 500:
			player.call("_process", 1.0 / float(fps))
			g20 += 1

		# 2g) 抓取组件：命中后目标被拉到身前，收招恢复地面 Y
		var fake := HurtBox.new()
		fake.position = Vector2(400, 350)
		holder.add_child(fake)
		reset()
		Input.action_press("right")
		cast("swordman_bloodsnatch")
		var g21 := 0
		while phase_name() != "BS_DASH_CATCH" and bool(control.get("active")) and g21 < 400:
			player.call("_process", 1.0 / float(fps))
			g21 += 1
		control.call("_on_hit_landed", fake, 0.0)
		await process_frame
		var grab: RefCounted = control.get("_grab")
		check(grab.get("target") == fake, "命中后抓到目标 [%d]" % fps)
		var g22 := 0
		while phase_name() != "BS_SPIN" and bool(control.get("active")) and g22 < 400:
			player.call("_process", 1.0 / float(fps))
			g22 += 1
		player.call("_process", 1.0 / float(fps))
		check(absf(fake.global_position.x - player.global_position.x) < 90.0, "旋斩期间目标被拉到身前 [%d]" % fps)
		var g23 := 0
		while bool(control.get("active")) and g23 < 500:
			player.call("_process", 1.0 / float(fps))
			g23 += 1
		Input.action_release("right")
		check(grab.get("target") == null, "收招释放目标 [%d]" % fps)
		check(absf(fake.global_position.y - 350.0) < 2.0, "释放后目标恢复地面 Y [%d]" % fps)
		fake.queue_free()

		# 2i) 嗜血：扣 5% HP、攻击 ×1.1、10s 到期还原
		reset()
		var hp0: float = player.stats.hp
		var atk0: float = player.stats.attack
		cast("sacrifice")
		check(phase_name() == "BSAC_CAST" and animation() == "staysacrifice", "嗜血起手 [%d]" % fps)
		var g24 := 0
		while bool(control.get("active")) and g24 < 400:
			player.call("_process", 1.0 / float(fps))
			g24 += 1
		var buffs: RefCounted = player.get("_buffs")
		check(buffs.call("has", "sacrifice"), "嗜血增益已挂上 [%d]" % fps)
		check(absf((hp0 - player.stats.hp) - player.stats.hp_max * 0.05) < 1.0, "嗜血消耗 5%% 最大 HP（实扣 %.1f）[%d]" % [hp0 - player.stats.hp, fps])
		check(is_equal_approx(player.stats.attack, atk0 * 1.1), "嗜血攻击 ×1.1 [%d]" % fps)
		advance(10.2, fps)
		check(not buffs.call("has", "sacrifice"), "嗜血 10s 到期 [%d]" % fps)
		check(is_equal_approx(player.stats.attack, atk0), "到期后攻击还原 [%d]" % fps)

		# 2j) HP 不足 5% → 拒绝施放
		reset()
		player.stats.hp = player.stats.hp_max * 0.04
		var low_hp: float = player.stats.hp
		cast("sacrifice")
		check(not bool(control.get("active")) and is_equal_approx(player.stats.hp, low_hp), "HP 不足 5%% 拒绝嗜血且不扣血 [%d]" % fps)

		# 2k) 血之狂暴：10s 增益 + 每秒扣 1% 最大 HP
		reset()
		var fhp0: float = player.stats.hp
		var fmax: float = player.stats.hp_max
		cast("frenzy")
		check(phase_name() == "FRENZY_CAST" and animation() == "frenzy1", "血之狂暴起手 [%d]" % fps)
		var g25 := 0
		while bool(control.get("active")) and g25 < 400:
			player.call("_process", 1.0 / float(fps))
			g25 += 1
		var buffs2: RefCounted = player.get("_buffs")
		check(buffs2.call("has", "frenzy"), "血之狂暴增益已挂上 [%d]" % fps)
		advance(2.0, fps)
		var drained: float = fhp0 - player.stats.hp
		check(drained > fmax * 0.015 and drained < fmax * 0.025, "血之狂暴 2s 扣约 2%% 最大 HP（实扣 %.2f）[%d]" % [drained, fps])
		advance(8.2, fps)
		check(not buffs2.call("has", "frenzy"), "血之狂暴 10s 到期 [%d]" % fps)
		var hp_at_expiry: float = player.stats.hp
		advance(1.0, fps)
		check(is_equal_approx(hp_at_expiry, player.stats.hp), "到期后停止扣血 [%d]" % fps)

		# 2l) 嗜魂封魔斩：需要血之狂暴；把前方目标吸到近身
		reset()
		cast("bloodyrave")
		check(not bool(control.get("active")), "没有血之狂暴时拒绝嗜魂封魔斩 [%d]" % fps)

		var dummy := Node2D.new()
		dummy.position = player.position + Vector2(120, 0)
		dummy.add_to_group("enemy")
		holder.add_child(dummy)
		var buffs3: RefCounted = player.get("_buffs")
		buffs3.call("apply", "frenzy", 5000.0, 1.0, 0.0)
		var before_x: float = dummy.position.x
		cast("bloodyrave")
		check(phase_name() == "BVR_INHALE" and animation() == "bloodyraveinhale", "嗜魂封魔斩起手 [%d]" % fps)
		advance(0.45, fps)
		check(dummy.position.x < before_x - 20.0, "前方目标被吸向玩家 [%d]" % fps)
		var g26 := 0
		while bool(control.get("active")) and g26 < 500:
			player.call("_process", 1.0 / float(fps))
			g26 += 1
		check(not bool(control.get("active")), "嗜魂封魔斩收招 [%d]" % fps)
		check(dummy.position.x < before_x - 60.0, "目标被吸到近身处 [%d]" % fps)
		dummy.free()

		# 2m) 浴血之怒：10% HP 门槛 / 消耗
		reset()
		var boom_hp: float = player.stats.hp
		cast("swordman_bloodboom")
		check(phase_name() == "BOOM_CAST" and animation() == "bloodboom", "浴血之怒起手 [%d]" % fps)
		var floor_obj: Node2D = null
		for child in player.get_children():
			var script: Script = child.get_script()
			if script != null and str(script.resource_path).ends_with("SkillObject.gd"):
				floor_obj = child
				break
		check(floor_obj != null and (floor_obj.get("tracks") as Array).size() > 0, "浴血之怒生成世界地面对象 [%d]" % fps)
		if floor_obj != null:
			var floor_x: float = floor_obj.global_position.x
			player.position.x += 60.0
			player.call("_process", 1.0 / float(fps))
			check(absf(floor_obj.global_position.x - floor_x) < 1.0, "地面对象不跟随玩家 [%d]" % fps)
		var g27 := 0
		while bool(control.get("active")) and g27 < 500:
			player.call("_process", 1.0 / float(fps))
			g27 += 1
		check(absf((boom_hp - player.stats.hp) - player.stats.hp_max * 0.10) < 1.0, "浴血之怒消耗 10%% 最大 HP（实扣 %.1f）[%d]" % [boom_hp - player.stats.hp, fps])
		reset()
		player.stats.hp = player.stats.hp_max * 0.05
		var low2: float = player.stats.hp
		cast("swordman_bloodboom")
		check(not bool(control.get("active")) and is_equal_approx(player.stats.hp, low2), "HP 不足 10%% 拒绝浴血之怒 [%d]" % fps)

		# 3) 不接管其它职业技能
		reset()
		player.set_growtype(1)
		cast("flowmind")
		check(not bool(control.get("active")), "剑魂技能不进狂战控制器 [%d]" % fps)
		player.set_growtype(3)
		reset()

	print("BERSERKER CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
