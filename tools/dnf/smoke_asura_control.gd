extends SceneTree
## 阿修罗控制器门禁：波动刻印起手 + 30s 增益；邪光斩起手 + 剑气飞行/命中一次。
## 判据：ASURA CONTROL DONE fail=0。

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

func find_skill_object() -> Node2D:
	for child in player.get_children():
		var script: Script = child.get_script()
		if script != null and str(script.resource_path).ends_with("SkillObject.gd"):
			return child
	return null

## 退出前停掉 AudioManager 声部并释放流，避免退出时仍报 resources still in use。
func cleanup_audio() -> void:
	var manager: Node = root.get_node_or_null("AudioManager")
	if manager == null:
		return
	for node: Node in manager.find_children("*", "AudioStreamPlayer", true, false):
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null

func poll_done(fps: int, limit: int = 500) -> void:
	var guard := 0
	while bool(control.get("active")) and guard < limit:
		player.call("_process", 1.0 / float(fps))
		clear_player_hitstop()
		guard += 1

func advance(seconds: float, fps: int) -> void:
	var remaining: float = seconds
	while remaining > 0.0000001:
		var step: float = minf(remaining, 1.0 / float(fps))
		player.call("_process", step)
		clear_player_hitstop()
		remaining -= step

## 命中会给攻方挂 hit stop；测试手动 `_process` 推进、墙钟几乎不走，必须显式清掉。
func clear_player_hitstop() -> void:
	if player == null:
		return
	if player._hitstop_timer != null:
		player._hitstop_timer.stop()
	player._hitstop_until_ms = 0
	player.call("_refresh_anim_speed")

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 120:
		await process_frame
	player.set_process(false)
	player.set_growtype(4)
	control = player.get("_asura")
	check(control != null, "阿修罗控制器已挂载")
	if control == null:
		print("ASURA CONTROL DONE fail=", fails + 1)
		quit(1)
		return

	for fps: int in [30, 60, 144]:
		reset()
		cast("wavemark")
		check(phase_name() == "WM_CAST" and animation() == "wave", "波动刻印起手 [%d]" % fps)
		poll_done(fps)
		var buffs: RefCounted = player.get("_buffs")
		check(buffs.call("has", "wavemark"), "波动刻印增益已挂上 [%d]" % fps)
		var left: float = float(buffs.call("remaining_ms", "wavemark"))
		check(left > 29000.0 and left <= 30000.0, "波动刻印持续 30s（剩余 %.0f）[%d]" % [left, fps])
		advance(30.2, fps)
		check(not buffs.call("has", "wavemark"), "波动刻印 30s 到期 [%d]" % fps)
		reset()

		# 邪光斩：剑气飞出 350px，命中每个目标一次
		reset()
		var mob: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob)
		if mob.ai_state_machine != null:
			mob.ai_state_machine.set_process(false)
		mob.position = player.position + Vector2(220, 0)
		mob.stats.hp = 100000.0
		mob.stats.hp_max = 100000.0
		var hits: Array = []
		mob.damage_taken.connect(func(amount: float, _source) -> void: hits.append(amount))
		var atk: float = player.stats.attack
		await physics_frame
		cast("grandwave")
		check(phase_name() == "GW_CAST" and animation() == "wave", "邪光斩起手 [%d]" % fps)
		var wave: Node2D = null
		for child in player.get_children():
			var script: Script = child.get_script()
			if script != null and str(script.resource_path).ends_with("SkillObject.gd"):
				wave = child
				break
		check(wave != null, "邪光斩生成剑气对象 [%d]" % fps)
		var start_x: float = wave.global_position.x if wave != null else 0.0
		var max_x: float = start_x
		var g := 0
		while bool(control.get("active")) and g < 500:
			player.call("_process", 1.0 / float(fps))
			clear_player_hitstop()
			if wave != null and is_instance_valid(wave):
				max_x = maxf(max_x, wave.global_position.x)
			g += 1
		check(max_x - start_x > 300.0, "剑气前进 ≥300px（实际 %.1f）[%d]" % [max_x - start_x, fps])
		check(hits.size() == 1, "剑气只命中一次（实际 %d）[%d]" % [hits.size(), fps])
		if hits.size() >= 1:
			check(absf(float(hits[0]) - atk) < 0.01, "剑气伤害 = 攻击力 %.1f（实际 %s）[%d]" % [atk, str(hits), fps])
		check(mob.stats.hp < 100000.0, "剑气造成扣血 [%d]" % fps)
		mob.queue_free()
		await process_frame
		reset()

		# 无双波：轻点 = 普通版；按住 ≥540ms = 强版
		reset()
		Input.action_release("skill_z")
		var mob2: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob2)
		if mob2.ai_state_machine != null:
			mob2.ai_state_machine.set_process(false)
		mob2.position = player.position + Vector2(180, 0)
		mob2.stats.hp = 100000.0
		mob2.stats.hp_max = 100000.0
		var hits2: Array = []
		mob2.damage_taken.connect(func(amount: float, _source) -> void: hits2.append(amount))
		await physics_frame
		cast("standalonewave")
		check(phase_name() == "SW_READY" and animation() == "standalonewaveready", "无双波蓄力站姿 [%d]" % fps)
		player.call("_process", 1.0 / float(fps))
		clear_player_hitstop()
		check(phase_name() == "SW_BASIC" and animation() == "standalonewavebasic", "轻点释放普通版 [%d]" % fps)
		var blast: Node2D = find_skill_object()
		check(blast != null, "普通版生成爆炸波 [%d]" % fps)
		var blast_x: float = blast.global_position.x if blast != null else 0.0
		player.position.x += 40.0
		player.call("_process", 1.0 / float(fps))
		clear_player_hitstop()
		if blast != null and is_instance_valid(blast):
			check(absf(blast.global_position.x - blast_x) < 1.0, "爆炸波不跟随玩家 [%d]" % fps)
		poll_done(fps, 800)
		check(hits2.size() == 1, "普通无双波只命中一次（实际 %d）[%d]" % [hits2.size(), fps])
		if hits2.size() >= 1:
			check(absf(float(hits2[0]) - atk) < 0.01, "普通无双波伤害 = 攻击力 [%d]" % fps)
		check(mob2.global_position.x < 460.0, "普通无双波把目标吸向中心（实际 %.1f）[%d]" % [mob2.global_position.x, fps])
		mob2.queue_free()
		await process_frame
		reset()

		# 强版：按住 Z 蓄力 0.7s 后松手
		var mob3: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob3)
		if mob3.ai_state_machine != null:
			mob3.ai_state_machine.set_process(false)
		mob3.position = player.position + Vector2(180, 0)
		mob3.stats.hp = 100000.0
		mob3.stats.hp_max = 100000.0
		var hits3: Array = []
		mob3.damage_taken.connect(func(amount: float, _source) -> void: hits3.append(amount))
		await physics_frame
		Input.action_press("skill_z")
		cast("standalonewave")
		check(phase_name() == "SW_READY", "无双波开始蓄力 [%d]" % fps)
		advance(0.7, fps)
		check(phase_name() == "SW_READY", "按住 0.7s 仍在蓄力 [%d]" % fps)
		var strong_pull_start: float = mob3.global_position.x
		Input.action_release("skill_z")
		player.call("_process", 1.0 / float(fps))
		clear_player_hitstop()
		check(phase_name() == "SW_STRONG" and animation() == "standalonewavestrong", "满蓄力释放强版 [%d]" % fps)
		advance(0.35, fps)
		check(mob3.global_position.x < strong_pull_start - 20.0, "强无双波把目标吸向中心（实际 %.1f）[%d]" % [mob3.global_position.x, fps])
		poll_done(fps, 800)
		check(hits3.size() == 1, "强无双波只命中一次（实际 %d）[%d]" % [hits3.size(), fps])
		if hits3.size() >= 1:
			check(absf(float(hits3[0]) - atk * 1.5) < 0.01, "强无双波伤害 = 攻击力 ×1.5 [%d]" % fps)
		mob3.queue_free()
		await process_frame
		reset()

		# 不动明王阵：需要波动刻印；8 次阵体 + 1 次终爆
		reset()
		var mob4: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob4)
		if mob4.ai_state_machine != null:
			mob4.ai_state_machine.set_process(false)
		mob4.position = player.position + Vector2(200, 0)
		mob4.stats.hp = 100000.0
		mob4.stats.hp_max = 100000.0
		var hits4: Array = []
		mob4.damage_taken.connect(func(amount: float, _source) -> void: hits4.append(amount))
		await physics_frame
		cast("wavespinarea")
		check(not bool(control.get("active")), "没有波动刻印时拒绝不动明王阵 [%d]" % fps)
		var buffs4: RefCounted = player.get("_buffs")
		buffs4.call("apply", "wavemark", 30000.0, 1.0, 0.0, PREFIX + "wavemark.skl")
		cast("wavespinarea")
		check(phase_name() == "WS_CAST" and animation() == "wavespinareabomb", "不动明王阵起手 [%d]" % fps)
		var field: Node2D = find_skill_object()
		check(field != null, "不动明王阵生成阵体 [%d]" % fps)
		var field_x: float = field.global_position.x if field != null else 0.0
		player.position.x += 50.0
		player.call("_process", 1.0 / float(fps))
		clear_player_hitstop()
		if field != null and is_instance_valid(field):
			check(absf(field.global_position.x - field_x) < 1.0, "阵体不跟随玩家 [%d]" % fps)
		check(hits4.size() == 1, "阵体首次命中（实际 %d）[%d]" % [hits4.size(), fps])
		poll_done(fps, 2000)
		check(hits4.size() == 9, "8 次阵体 + 1 次终爆（实际 %d）[%d]" % [hits4.size(), fps])
		var ws_total := 0.0
		for value: Variant in hits4:
			ws_total += float(value)
		check(absf(ws_total - atk * 10.0) < 0.01, "阵体总伤害 = 8×攻击 + 终爆×2（实际 %.1f）[%d]" % [ws_total, fps])
		mob4.queue_free()
		await process_frame
		reset()

		# 波动爆发：一次伤害 + 朝面向击飞；范围外不受影响
		reset()
		var mob5: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob5)
		if mob5.ai_state_machine != null:
			mob5.ai_state_machine.set_process(false)
		mob5.position = player.position + Vector2(150, 0)
		mob5.stats.hp = 100000.0
		mob5.stats.hp_max = 100000.0
		var phys0: bool = mob5.is_physics_processing()
		var ai0: bool = mob5.ai_state_machine.is_processing() if mob5.ai_state_machine != null else false
		var hits5: Array = []
		mob5.damage_taken.connect(func(amount: float, _source) -> void: hits5.append(amount))
		var far: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(far)
		if far.ai_state_machine != null:
			far.ai_state_machine.set_process(false)
		far.position = player.position + Vector2(400, 0)
		far.stats.hp = 100000.0
		far.stats.hp_max = 100000.0
		var far_hits: Array = []
		far.damage_taken.connect(func(amount: float, _source) -> void: far_hits.append(amount))
		await physics_frame
		var near_start: float = mob5.global_position.x
		var far_start: float = far.global_position.x
		cast("releasewave")
		check(phase_name() == "RW_CAST" and animation() == "wave", "波动爆发起手 [%d]" % fps)
		poll_done(fps, 800)
		check(hits5.size() == 1, "波动爆发只命中一次（实际 %d）[%d]" % [hits5.size(), fps])
		if hits5.size() >= 1:
			check(absf(float(hits5[0]) - atk) < 0.01, "波动爆发伤害 = 攻击力 [%d]" % fps)
		check(mob5.global_position.x - near_start > 150.0, "范围内目标被朝面向击飞（位移 %.1f）[%d]" % [mob5.global_position.x - near_start, fps])
		check(mob5.is_physics_processing() == phys0, "击飞后恢复 physics [%d]" % fps)
		check((mob5.ai_state_machine.is_processing() if mob5.ai_state_machine != null else false) == ai0, "击飞后恢复 AI [%d]" % fps)
		check(far_hits.is_empty(), "范围外目标不被命中 [%d]" % fps)
		check(absf(far.global_position.x - far_start) < 1.0, "范围外目标不被推 [%d]" % fps)
		mob5.queue_free()
		far.queue_free()
		await process_frame
		await process_frame
		reset()

	cleanup_audio()
	print("ASURA CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
