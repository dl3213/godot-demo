extends SceneTree
## 剑魂控制器门禁：流心架势 / 刺·跃·升分支 / 暴风式连打加速。
## 判据：SWORDSOUL CONTROL DONE fail=0（且无 Parse Error / SCRIPT ERROR）。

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
	clear_player_hitstop()
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	player.position = Vector2(560, 350)
	player.call("_change_state", player.State.Stay)
	player.stats.mp = 100000
	root.get_node("SkillManager").get("_cooldowns").clear()

func cast(slug: String) -> void:
	player.try_cast_skill_key(PREFIX + slug + ".skl")

func phase_name() -> String:
	return str(control.call("phase_name"))

func animation() -> String:
	return str(player.animated_sprite.animation)

## 剑阵命中会给攻方挂 hit stop；测试用手动 `_process` 推进，墙钟几乎不走，不等它自然到期。
func clear_player_hitstop() -> void:
	if player == null:
		return
	if player._hitstop_timer != null:
		player._hitstop_timer.stop()
	player._hitstop_until_ms = 0
	player.call("_refresh_anim_speed")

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

func enter_stance(fps: int) -> void:
	cast("flowmind")
	check(phase_name() == "STANCE_START", "流心首发进入架势起手")
	await process_frame
	advance(0.9, fps)
	check(phase_name() == "STANCE", "流心起手播完进入架势驻留")
	check(animation() == "flowmindstay", "架势驻留帧 = flowmindstay")

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 120:
		await process_frame
	player.set_process(false)
	player.set_growtype(1)
	control = player.get("_swordsoul")
	check(control != null, "剑魂控制器已挂载")
	if control == null:
		print("SWORDSOUL CONTROL DONE fail=", fails + 1)
		quit(1)
		return
	var fx_cache: Dictionary = player._native_effect_player.get("_cache")
	check(fx_cache.size() > 250, "剑魂控制器技能纹理已预热（缓存 %d 张）" % fx_cache.size())

	for fps: int in [30, 60, 144]:
		# 1) 架势 → 刺（X）：向前突进（源 static [450, 300, -1500]）
		reset()
		var start_x: float = player.position.x
		await enter_stance(fps)
		await press("attack", fps)
		check(phase_name() == "ONE", "架势中 X → 流心刺 [%d]" % fps)
		check(animation() == "flowmindone", "流心刺身体 = flowmindone [%d]" % fps)
		advance(0.45, fps)
		var dash_distance: float = player.position.x - start_x
		check(dash_distance > 40.0 and dash_distance < 120.0, "流心刺向前突进约 67px（实测 %.1f）[%d]" % [dash_distance, fps])
		advance(0.9, fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "流心刺播完回待机 [%d]" % fps)

		# 2) 架势 → 跃（C）→ 追加 X：起跳高度/落地（源 static [300,200,...,300]）
		reset()
		await enter_stance(fps)
		await press("jump", fps)
		check(phase_name() == "TWO_JUMP" and animation() == "flowmindtwojump", "架势中 C → 流心跃起跳 [%d]" % fps)
		check(player.is_jumping, "流心跃进入腾空 [%d]" % fps)
		advance(0.3, fps)
		check(player.jump_z > 120.0, "跃在上升段达到高度（jump_z=%.1f）[%d]" % [player.jump_z, fps])
		await press("attack", fps)
		check(phase_name() == "TWO_ATK1" and animation() == "flowmindtwoattack1", "跃中 X → 第一斩 [%d]" % fps)
		advance(0.1, fps)
		await press("attack", fps)
		check(bool(control.get("queued")), "第一斩中再按 X 预约第二斩 [%d]" % fps)
		advance(0.6, fps)
		check(phase_name() == "TWO_ATK2" and animation() == "flowmindtwoattack2", "预算的第二斩接上 [%d]" % fps)
		advance(0.8, fps)
		check(not bool(control.get("active")), "跃两斩播完收招 [%d]" % fps)
		check(not player.is_jumping and is_zero_approx(player.jump_z), "跃收招时已落地 [%d]" % fps)

		# 3) 架势 → 升（Z，需手搓开关允许）：腾空 + 攻击段
		reset()
		await enter_stance(fps)
		await press("skill_z", fps)
		check(phase_name() == "THREE_READY" and animation() == "flowmindthreeready", "架势中 Z → 流心升起手 [%d]" % fps)
		advance(0.18, fps)
		check(player.jump_z > 200.0, "流心升腾空（jump_z=%.1f）[%d]" % [player.jump_z, fps])
		advance(0.1, fps)
		check(animation() == "flowmindthreeattack", "升起手接攻击段 [%d]" % fps)
		advance(1.2, fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "流心升播完回待机 [%d]" % fps)
		check(not player.is_jumping and is_zero_approx(player.jump_z), "流心升收招时已落地 [%d]" % fps)

		# 4) 猛龙断空斩：ready→move 交替，三段突进（源 static [2000,-5000,300]）
		reset()
		player.position.x = 100.0
		var rapid_start: float = player.position.x
		cast("rapidmoveslash")
		check(phase_name() == "RAPID" and animation() == "rapidmoveslashready1", "猛龙进入六段序列 [%d]" % fps)
		advance(3.0, fps)
		var rapid_distance: float = player.position.x - rapid_start
		check(rapid_distance > 900.0, "猛龙三段突进共 %.1fpx [%d]" % [rapid_distance, fps])
		check(not bool(control.get("active")), "猛龙播完收招 [%d]" % fps)

		# 5) 破空斩：按住蓄力、松手出招（源 static [1500] = 最长蓄力）
		reset()
		Input.action_press("skill_z")
		cast("swordman_swordofmind")
		check(phase_name() == "SWORD_CHARGE" and animation() == "swordofmindcharge", "破空斩进入蓄力 [%d]" % fps)
		advance(0.6, fps)
		check(phase_name() == "SWORD_CHARGE", "按住 0.6s 仍在蓄力 [%d]" % fps)
		Input.action_release("skill_z")
		await process_frame
		advance(0.1, fps)
		check(phase_name() == "SWORD_ATTACK" and animation() == "swordofmindchargeattack", "松手进入攻击段 [%d]" % fps)
		advance(1.2, fps)
		check(not bool(control.get("active")), "破空斩攻击段播完收招 [%d]" % fps)

		# 5b) 蓄力到上限自动出招
		reset()
		Input.action_press("skill_z")
		cast("swordman_swordofmind")
		advance(1.8, fps)
		check(phase_name() == "SWORD_ATTACK" or not bool(control.get("active")), "蓄力到 1.5s 上限自动出招 [%d]" % fps)
		Input.action_release("skill_z")
		await process_frame
		reset()

		# 6) 暴风式连打加速（hundredswordhit.nut: 150% → 800%，5 级）
		reset()
		cast("hundredsword")
		check(phase_name() == "HUNDRED" and animation() == "hundredswordready", "暴风式进入 12 段序列 [%d]" % fps)
		var base_speed: float = player._animation_speed_scale(player.State.SkillActive, animation())
		check(is_equal_approx(player.animated_sprite.speed_scale, base_speed * 1.5), "暴风式初始速度 = 攻击速度 ×150%% [%d]" % fps)
		for i in 5:
			await press("attack", fps)
		check(int(control.get("hundred_step")) == 5, "连按 5 次到达 5 级 [%d]" % fps)
		check(is_equal_approx(player.animated_sprite.speed_scale, base_speed * 8.0), "5 级速度 = 攻击速度 ×800%% [%d]" % fps)
		await press("attack", fps)
		check(int(control.get("hundred_step")) == 5, "超过 5 级不再提升 [%d]" % fps)
		advance(0.05, fps)
		check(bool(control.get("active")), "暴风式仍在序列中 [%d]" % fps)

		# 5) 架势窗口耗尽自动收招（工程窗口 3.0s）
		reset()
		await enter_stance(fps)
		advance(3.3, fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "架势窗口耗尽自动收招 [%d]" % fps)

		# 7) 暴风式剑阵：范围内目标被收拢，范围外不动
		reset()
		var inside: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		inside.add_to_group("enemy")
		holder.add_child(inside)
		inside.position = player.position + Vector2(100, 0)
		inside.stats.hp = 100000.0
		inside.stats.hp_max = 100000.0
		var hits: Array = []
		inside.damage_taken.connect(func(amount: float, _source) -> void: hits.append(amount))
		var phys0: bool = inside.is_physics_processing()
		var ai0: bool = inside.ai_state_machine.is_processing()
		var outside := Node2D.new()
		outside.add_to_group("enemy")
		holder.add_child(outside)
		outside.position = player.position + Vector2(420, 0)
		var sandbag := Node2D.new()
		sandbag.add_to_group("enemy")
		sandbag.add_to_group("training_targets")
		holder.add_child(sandbag)
		sandbag.position = player.position + Vector2(80, 0)
		cast("hundredsword")
		check(not inside.is_physics_processing() and not inside.ai_state_machine.is_processing(), "剑阵抓取暂停目标 physics/AI [%d]" % fps)
		var hp_before: float = inside.stats.hp
		var atk: float = player.stats.attack
		var slash_hits: Array[int] = []
		var last_anim := ""
		var g33 := 0
		while bool(control.get("active")) and g33 < 1200:
			player.call("_process", 1.0 / float(fps))
			clear_player_hitstop()
			var now: String = str(player.animated_sprite.animation)
			if now.begins_with("hundredswordmoveslash") and now != last_anim:
				slash_hits.append(hits.size())
			last_anim = now
			g33 += 1
		check(slash_hits == [1, 2, 3, 4, 5], "5 段斩击各结算一次命中（实际 %s）[%d]" % [str(slash_hits), fps])
		check(hits.size() >= 5 and absf(float(hits[0]) - atk) < 0.01, "剑阵命中伤害 = 攻击力 %.1f（实际 %s）[%d]" % [atk, str(hits), fps])
		# 测试是手动 _process 同步推进、没有物理帧，finish 的原生大盒不会触发 area 回调；
		# 因此这里恰好是 5 段 + 1 次收招终结击（真机里还会叠原生大盒打到的其他目标）。
		check(hits.size() == 6, "5 段 + 收招最终一击 = 6 次命中（实际 %d）[%d]" % [hits.size(), fps])
		check(hits.size() >= 6 and absf(float(hits[5]) - atk * 2.0) < 0.01, "收招最终一击 = 攻击力 ×2（实际 %s）[%d]" % [str(hits), fps])
		check(bool(control.get("_finish_struck")), "收招最终一击只结算一次 [%d]" % fps)
		var hit_sum := 0.0
		for value: Variant in hits:
			hit_sum += float(value)
		check(is_equal_approx(hp_before - inside.stats.hp, hit_sum), "扣血总额 = 命中合计 %.1f（实际 %.1f）[%d]" % [hit_sum, hp_before - inside.stats.hp, fps])
		check(absf(inside.position.x - (player.position.x + 150.0)) < 30.0, "剑阵内目标被收拢到中心（实际 %.1f）[%d]" % [inside.position.x - player.position.x, fps])
		check(absf(outside.position.x - (player.position.x + 420.0)) < 1.0, "剑阵外目标不被抓 [%d]" % fps)
		check(absf(sandbag.position.x - (player.position.x + 80.0)) < 1.0, "静态训练沙包不被搬动 [%d]" % fps)
		check(inside.is_physics_processing() == phys0 and inside.ai_state_machine.is_processing() == ai0, "收招恢复目标 physics/AI [%d]" % fps)
		outside.free()
		sandbag.free()
		inside.queue_free()
		await process_frame

		# 8) 不接管其它职业技能
		reset()
		cast("tripleslash")
		check(not bool(control.get("active")), "非剑魂控制器技能不进本控制器 [%d]" % fps)
		reset()

	print("SWORDSOUL CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
