extends SceneTree
## 阿修罗控制器门禁：刻印常驻/逐印30秒/MP与属性清理；其余已接技能行为。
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
		var aura: RefCounted = control.get("aura")
		var flags: Dictionary = player.config.passive_levels
		flags.forceofthunderer = 0
		var blast_key := PREFIX + "standalonewave.skl"
		cast("standalonewave")
		check(not bool(control.get("active")), "无增益不能直接施放")
		cast("dotarea")
		check(phase_name() == "DOT_CAST", "杀意波动走原生施放")
		poll_done(fps)
		check(player.get("_buffs").has("dotarea") and not player.is_skill_hotbar_enabled(blast_key), "只开杀意波动仍不可用")
		player.call("_on_damage_received", 2.0, Vector2.ZERO)
		player.call("_change_state", player.State.Stay)
		clear_player_hitstop()
		check(player.is_skill_hotbar_enabled(blast_key) and aura.get("stacks") == 1, "有效受击后开启无双波")
		for i in 5:
			aura.call("on_damaged")
		check(aura.get("stacks") == 5 and player.get("_buffs").has("mindflash_mp"), "挫折意志五层后再受击开启回蓝")
		player.get("_buffs").call("tick", 20.1)
		check(not player.is_skill_hotbar_enabled(blast_key) and aura.get("stacks") == 0, "挫折意志到期重新禁用")
		cast("dotarea")
		check(not player.get("_buffs").has("dotarea"), "复按关闭杀意波动")
		reset()
		var dummy: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(dummy)
		dummy.ai_state_machine.set_process(false)
		dummy.position = player.position + Vector2(180, 47)
		dummy.stats.hp_max = 100000
		dummy.stats.hp = 100000
		await physics_frame
		aura.call("toggle")
		aura.call("tick", 0.51)
		check(absf(dummy.stats.hp - 99937.6) < 0.02 and dummy.ailments.active.has("dotarea"), "杀意两次脉冲与减攻")
		aura.call("toggle")
		flags.forceofthunderer = 1
		aura.call("tick", 1.79)
		check(aura.get("_bolt") == null, "雷神之息不提前落雷")
		aura.call("tick", 0.02)
		var bolt: Node2D = aura.get("_bolt")
		check(is_instance_valid(bolt), "无杀意时按1800毫秒独立落雷")
		if is_instance_valid(bolt):
			bolt.call("advance", 0.17)
			check(dummy.stats.hp > 99937, "落雷前摇无攻击盒")
			bolt.call("advance", 0.5)
			check(absf(dummy.stats.hp - 98615.6) < 0.1, "原始多帧攻击盒只命中一次")
		flags.forceofthunderer = 0
		aura.call("clear")
		dummy.free()
		reset()
		cast("wavemark")
		check(phase_name() == "WM_CAST" and animation() == "basic_throw1", "波动刻印起手 [%d]" % fps)
		poll_done(fps)
		var buffs: RefCounted = player.get("_buffs")
		check(buffs.call("has", "wavemark"), "波动刻印增益已挂上 [%d]" % fps)
		check(is_inf(float(buffs.call("remaining_ms", "wavemark"))), "刻印增益常驻不是30秒 [%d]" % fps)
		check(int(control.call("wavemark_state").count) == 1, "首次生成1印 [%d]" % fps)
		player.set_growtype(4)
		check(bool(buffs.call("has", "wavemark")), "重复设置当前转职保留增益 [%d]" % fps)
		check(is_equal_approx(player.get_speed_bonus_percent("cast speed"), 1.2), "每印施放1.2%% [%d]" % fps)
		# 独立推进刻印时钟，隔离角色MP回复和身体动作的施放时间。
		var mp_start: float = player.stats.mp
		for _i in fps * 10:
			control.call("process", 1.0 / float(fps))
		check(int(control.call("wavemark_state").count) == 2, "每10秒加印 [%d]" % fps)
		check(is_equal_approx(mp_start, player.stats.mp), "维护不扣MP [%d]" % fps)
		control.call("process", 20.0)
		var state: Dictionary = control.call("wavemark_state")
		check(int(state.count) == 3 and float(state.seal_birth_ms[0]) >= 9999.99,
			"30秒仅首印到期，先到期再生成自然3印 [%d]" % fps)
		check(is_equal_approx(float(state.intelligence_bonus), 42.0), "3印智力来源快照42 [%d]" % fps)
		control.call("process", 70.0)
		check(bool(control.call("wavemark_state").enabled) and int(control.call("wavemark_state").count) == 3,
			"100秒仍常驻且自然最多3印 [%d]" % fps)
		var born_before: Array = control.call("wavemark_state").seal_birth_ms
		control.call("_activate_wavemark")
		check(control.call("wavemark_state").seal_birth_ms == born_before, "复按不关闭不重置旧印 [%d]" % fps)
		player.skill_used.emit(PREFIX + "grandwave.skl")
		check(int(control.call("wavemark_state").count) == 3, "未确证技能不硬加印 [%d]" % fps)
		player.skill_used.emit(PREFIX + "normalwave.skl")
		player.skill_used.emit(PREFIX + "normalwave.skl")
		player.skill_used.emit(PREFIX + "normalwave.skl")
		check(int(control.call("wavemark_state").count) == 5, "源地裂额外加印并封顶5 [%d]" % fps)
		check(is_equal_approx(player.get_speed_bonus_percent("cast speed"), 6.0), "5印施放6%% [%d]" % fps)
		buffs.call("clear")
		check(not bool(control.call("wavemark_state").enabled) and is_zero_approx(player.get_speed_bonus_percent("cast speed")),
			"外部clear同步清理印和施放速度 [%d]" % fps)
		control.call("_activate_wavemark")
		player.stats.mp = 0.0
		control.call("process", 0.2)
		check(bool(control.call("wavemark_state").enabled) and buffs.call("has", "wavemark") and is_zero_approx(player.stats.mp),
			"零MP时继续维持刻印 [%d]" % fps)
		player.stats.mp = 100000.0
		control.call("_activate_wavemark")
		player.died.emit()
		check(is_zero_approx(player.get_speed_bonus_percent("cast speed")), "死亡同步恢复施放速度 [%d]" % fps)
		control.call("_activate_wavemark")
		player.set_growtype(1)
		check(not bool(control.call("wavemark_state").enabled) and is_zero_approx(player.get_speed_bonus_percent("cast speed")),
			"换职同步清理 [%d]" % fps)
		player.set_growtype(4)
		reset()


		# 冰火波动剑各自用65534出手。收招转身不改变场上判定，极冰三秒后在原处碎裂。
		for slug: String in ["icewave", "firewave", "icewaveex", "firewaveex"]:
			var victim: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
			holder.add_child(victim)
			var dx := 300 if slug == "firewaveex" else (85 if slug == "firewave" else 150)
			victim.position = player.position + Vector2(dx, 47)
			var records: Array[float] = []
			victim.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: records.append(amount))
			await physics_frame
			control.call("_activate_wavemark")
			cast(slug)
			check(phase_name() == "ELEMENT_CAST" and animation() == "wave", slug + " 进入原动作")
			check(int(control.call("wavemark_state").count) == 2, slug + " 只生成一印")
			advance(0.12, fps)
			check(records.is_empty(), slug + " 起手不提前命中")
			advance(0.65, fps)
			player.animated_sprite.flip_h = true
			advance(1.3, fps)
			print("element ", slug, " ", fps, " ", records)
			match slug:
				"icewave":
					check(714.0 in records, "冰刃首级冰柱命中")
				"firewave":
					check(records == [2873.0, 2873.0, 2873.0], "爆炎三次独立攻击")
				"icewaveex":
					check(records.count(1579.0) >= 2 and 1994.0 not in records, "极冰双路先出冰柱")
				"firewaveex":
					check(5166.0 in records and records.count(1476.0) >= 3 and 8607.0 not in records, "极炎先挥剑后火场")
					check(victim.ailments.active.has("burn"), "极炎火场施加灼伤")
			advance(3.6, fps)
			if slug == "icewaveex":
				check(records.count(1994.0) >= 2, "极冰延后碎裂 %s" % str(records))
			if slug == "firewaveex":
				check(records.count(1476.0) == 14 and records.count(8607.0) == 1, "极炎每300毫秒加一次终爆 %s" % str(records))
			check(control.elements.objects.is_empty() and not bool(control.get("active")), slug + " 收尾清理")
			player.animated_sprite.flip_h = false
			victim.free()
			reset()

		var held: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(held)
		held.position = player.position + Vector2(154, 47)
		var shock_hits: Array[float] = []
		held.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: shock_hits.append(amount))
		await physics_frame
		cast("shockwavearea")
		check(phase_name() == "SHOCK_CAST", "邪光波动阵进入蓄势")
		advance(0.18, fps)
		check(shock_hits.is_empty(), "邪光波动阵蓄势无伤害")
		advance(1.1, fps)
		check(not control.active and shock_hits.size() > 1 and shock_hits.size() < 9, "收招后仍在拘束 %s" % str(shock_hits))
		var bystander: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(bystander)
		bystander.position = held.position + Vector2(75, 0)
		var splash: Array[float] = []
		bystander.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: splash.append(amount))
		await physics_frame
		advance(2.2, fps)
		check(shock_hits.size() == 9 and is_equal_approx(shock_hits[0], player.stats.attack * 4.39) and is_equal_approx(shock_hits[8], player.stats.attack * 6.76), "邪光波动阵各段伤害 %s" % str(shock_hits))
		check(splash == [5268.0], "后进入者只受扩散 %s" % str(splash))
		bystander.free()
		held.free()
		reset()

		for early: bool in [true, false]:
			var charged: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
			holder.add_child(charged)
			charged.position = player.position + Vector2(160, 47)
			var arcs: Array[float] = []
			charged.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: arcs.append(amount))
			await physics_frame
			control.call("_activate_wavemark")
			cast("swordman_indaramang")
			check(phase_name() == "NET_CAST", "天雷波动剑起手")
			advance(0.8, fps)
			check(arcs.is_empty(), "天雷初次计时间隔")
			advance(1.4, fps)
			check(control.thunder.net_active() and arcs.size() >= 2, "天雷波动珠附着 %s" % str(arcs))
			if early:
				cast("swordman_indaramang")
				check(not control.thunder.net_active() and not control.active, "复按独立引爆")
			advance(5.0, fps)
			check(int(control.call("wavemark_state").count) == 2, "天雷只在初次施放加印")
			check(not arcs.is_empty() and arcs[-1] > player.stats.attack * 75.0, "天雷终爆 %s" % str(arcs))
			check(arcs.size() < 6 if early else arcs.size() == 11, "天雷自动或手动终结次数 %s" % str(arcs))
			charged.free()
			reset()

		var lightning_target: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(lightning_target)
		lightning_target.position = player.position + Vector2(165, 47)
		var strikes: Array[float] = []
		lightning_target.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: strikes.append(amount))
		await physics_frame
		cast("swordman_vajra")
		check(phase_name() == "VAJRA_CAST", "降魔杵起手")
		advance(0.94, fps)
		check(strikes.is_empty(), "雷云生成期不打击")
		advance(1.9, fps)
		check(strikes.size() == 6, "降魔杵三枚小杵各有落地与破碎 %s" % str(strikes))
		strikes.clear()
		cast("swordman_vajra")
		check(phase_name() == "VAJRA_END" and animation() == "vajrafinish", "复按终结动作")
		advance(1.10, fps)
		check(is_equal_approx(control.vajra._base.x, lightning_target.position.x), "云移动到前方165")
		advance(6.8, fps)
		check(strikes.any(func(v: float) -> bool: return v >= player.stats.attack * 128.65), "降魔杵落雷终爆 %s" % str(strikes))
		check(control.vajra.mode == 0 and control.thunder._attacks.is_empty(), "雷云及独立攻击完整收尾")
		lightning_target.free()
		reset()

		var eye: RefCounted = control.eye
		var eye_key := PREFIX + "waveeye.skl"
		cast("waveeye")
		check(not control.active and not player.is_skill_hotbar_enabled(eye_key), "不开杀意不能觉醒")
		cast("dotarea")
		poll_done(fps)
		cast("waveeye")
		advance(0.8, fps)
		check(phase_name() == "EYE_CAST" and not eye.enabled, "一觉读条时不提前替换")
		poll_done(fps)
		check(eye.enabled and not player.is_skill_hotbar_enabled(eye_key), "觉醒开启且不能重复施放")
		var watched: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(watched)
		watched.position = player.position + Vector2(150, 47)
		var seen: Array[float] = []
		watched.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: seen.append(amount))
		await physics_frame
		for slug: String in ["normalwave","icewave","firewave"]:
			seen.clear()
			cast(slug)
			check(phase_name() == "EYE_ALTER" and animation() == eye.ALTER[PREFIX + slug + ".skl"], "觉醒变招 %s %s" % [slug, animation()])
			advance(1.1, fps)
			check(not seen.is_empty() and eye.objects.is_empty(), "觉醒变招命中 %s %s" % [slug, str(seen)])
			check(control.elements.objects.is_empty(), "变招无原始冰火波")
		check(watched.ailments.active.has("eye_slow_pct") and watched.ailments.active.has("eye_accuracy_pct"), "觉醒领域近身减速")
		for i in 3:
			player._change_state(player._get_attack_states()[i])
			check(animation() == "waveeyeattack%d" % (i+1) and player._get_max_combo() == 3, "一觉三刀")
			check(not player.get("_frenzy_normal").renderer.tracks.is_empty(), "一觉刀光")
		seen.clear()
		advance(0.23, fps)
		check(eye.objects.size() == 2, "末击生成一组刺轮")
		advance(2.0, fps)
		check(seen.size() >= 5 and eye.objects.is_empty(), "刺轮停留后滚走 %s" % str(seen))
		eye.age_ms = 36950
		advance(0.25, fps)
		check(is_instance_valid(eye._screen), "终结天眼展开")
		advance(2.1, fps)
		check(is_instance_valid(eye._shards), "终结玻璃破碎")
		seen.clear()
		advance(0.9, fps)
		check(seen.size() == 1 and is_equal_approx(seen[0],64978), "终结单击 %s" % str(seen))
		check(not eye.enabled and not player.get("_buffs").has("waveeye") and not control.supports(PREFIX+"normalwave.skl"), "觉醒到期还原")
		player._change_state(player.State.Attack1)
		check(not animation().begins_with("waveeye"), "还原普通攻击")
		watched.free()
		reset()

		var judged: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(judged)
		judged.position = player.position + Vector2(350, 47)
		var judgment_hits: Array[float] = []
		judged.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: judgment_hits.append(amount))
		await physics_frame
		cast("swordman_lightninggod")
		check(phase_name() == "GOD_CAST", "二觉起手")
		advance(0.4, fps)
		check(judgment_hits.is_empty(), "雷神出现前无伤害")
		advance(1.0, fps)
		check(judgment_hits.size() == 1 and not control.active, "雷神独立首击")
		advance(0.9, fps)
		check(control.judgment._cycles[0].swords.size() == 8, "八把小剑")
		advance(4.0, fps)
		check(judgment_hits.size() == 24, "雷神中心命中数 %d %s" % [fps, str(judgment_hits)])
		check(control.judgment._cycles.is_empty() and control.thunder._attacks.is_empty(), "终爆与遮罩回收")
		judged.free()
		reset()

		for seal_count in [0, 2]:
			var subject: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
			holder.add_child(subject)
			subject.position = player.position + Vector2(154, 47)
			var impacts: Array[float] = []
			subject.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: impacts.append(amount))
			await physics_frame
			if seal_count > 0:
				control.call("_activate_wavemark")
				control.call("_add_wavemark_seal")
			cast("reflectguard")
			check(phase_name() == "ORB_CAST", "鬼印珠进入正确动作")
			advance(0.15, fps)
			check(impacts.is_empty(), "出手第八帧前无伤害")
			advance(3.5, fps)
			check(int(control.call("wavemark_state").count) == 0, "鬼印珠消耗刻印")
			check(impacts.size() == 11 + seal_count, "鬼印珠 %d印 %d帧 命中%s" % [seal_count, fps, impacts])
			if not impacts.is_empty():
				check(is_equal_approx(impacts.back(), player.stats.attack * (2.7 + 0.9 * seal_count)), "鬼印珠终爆独立伤害")
			subject.free()
			reset()

		# 邪光斩：区分普通和满蓄力、持续多段和离体清理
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
		var waves: RefCounted = control.get("waves")
		advance(0.18, fps)
		check(waves.get("_moving").size() == 1, "生成修罗邪光斩")
		if waves.get("_moving").is_empty():
			quit(1)
			return
		var wave: Node2D = waves.get("_moving").front()
		var start_x: float = wave.global_position.x
		check(wave.get("definition").source_ani.ends_with("/grandwavefullcharge1.ani"), "已学修罗邪光斩按地下城蓄气表出招")
		advance(1.8, fps)
		check(wave.global_position.x > start_x + 285.0, "满蓄力射程按技能等级计算")
		check(hits.size() >= 2 and hits[0] == 532.0, "邪光斩多段伤害 %s [%d]" % [hits, fps])
		check(mob.stats.hp < 100000.0, "剑气造成扣血 [%d]" % fps)
		reset()
		flags.grandwavecharge = 0
		mob.position = player.position + Vector2(175.0, 0.0)
		await physics_frame
		hits.clear()
		cast("grandwave")
		advance(0.18, fps)
		wave = waves.get("_moving").front()
		check(wave.get("definition").source_ani.ends_with("/grandwave1.ani"), "未学修罗邪光斩使用普通剑气")
		player.call("_process", 1.5)
		check(not hits.is_empty() and hits[0] == 492.0, "大帧不漏中途目标 %s" % [hits])
		reset()
		flags.grandwavecharge = 1
		mob.position = player.position + Vector2(250.0, 0.0)
		await physics_frame
		hits.clear()
		control.call("_activate_wavemark")
		cast("grandwave")
		advance(0.18, fps)
		wave = waves.get("_moving").front()
		check(int(control.call("wavemark_state").count) == 2, "满蓄力加印")
		start_x = wave.global_position.x
		player.call("_change_state", player.State.Damage1)
		advance(0.32, fps)
		check(not bool(control.get("active")) and wave.global_position.x > start_x, "中断后离体剑气继续")
		check(hits.size() == 1, "中断后首次命中 [%d]" % fps)
		var wave_hit: HitBox = wave.get("hit_box")
		if fps == 30:
			player.call("_change_state", player.State.Dead)
		else:
			player.set_growtype(1)
		check(is_instance_valid(wave) and wave.is_queued_for_deletion() and not wave.visible
			and is_instance_valid(wave_hit) and not bool(wave_hit.get("_segment_active")),
			"死亡或换职立即回收剑气并关闭判定 [%d]" % fps)
		player.set_growtype(4)
		mob.queue_free()
		await process_frame
		reset()

		# 无双波：轻点 = 普通版；按住 ≥540ms = 强版
		reset()
		# dungeon static[0]=300；PVP 的 500 不得覆盖副本范围。
		var range_inside := Node2D.new()
		range_inside.position = player.position + Vector2(280, 0)
		range_inside.add_to_group("enemy")
		holder.add_child(range_inside)
		var range_outside := Node2D.new()
		range_outside.position = player.position + Vector2(400, 0)
		range_outside.add_to_group("enemy")
		holder.add_child(range_outside)
		control.call("_start_standalonewave_pull", false)
		control.call("_advance_standalonewave_pull", 0.4)
		check(range_inside.position.x < player.position.x + 260.0, "无双波副本 300px 内吸附 [%d]" % fps)
		check(is_equal_approx(range_outside.position.x, player.position.x + 400.0), "无双波不使用 PVP 500px 吸附范围 [%d]" % fps)
		control.call("_release_pull")
		range_inside.free()
		range_outside.free()
		Input.action_release("skill_z")
		var mob2: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob2)
		if mob2.ai_state_machine != null:
			mob2.ai_state_machine.set_process(false)
		mob2.position = player.position + Vector2(180, 0)
		mob2.stats.hp = 100000.0
		mob2.stats.hp_max = 100000.0
		var hits2: Array = []
		mob2.hurt_box.damage_received.connect(func(amount: float, _push: Vector2) -> void: hits2.append(amount))
		buffs.call("apply", "dotarea", 5000.0)
		buffs.call("apply", "mindflash", 5000.0)
		await physics_frame
		cast("standalonewave")
		check(phase_name() == "SW_READY" and animation() == "standalonewaveready", "无双波蓄力站姿 [%d]" % fps)
		player.call("_process", 1.0 / float(fps))
		clear_player_hitstop()
		check(phase_name() == "SW_READY", "无双波最短启动时间")
		advance(0.30, fps)
		check(phase_name() == "SW_BASIC" and animation() == "standalonewavebasic", "轻点释放普通版 [%d]" % fps)
		var blast: Node2D = control.get("_blast")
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
			check(absf(float(hits2[0]) - atk * 34.56) < 0.01, "无双波冲击波首级加一名吸附目标 [%d]" % fps)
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
		mob3.hurt_box.damage_received.connect(func(amount: float, _push: Vector2) -> void: hits3.append(amount))
		buffs.call("apply", "dotarea", 5000.0)
		buffs.call("apply", "mindflash", 5000.0)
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
			check(absf(float(hits3[0]) - atk * 34.56) < 0.01, "强无双波同样按吸附数量计算 [%d]" % fps)
		mob3.queue_free()
		await process_frame
		reset()

		# 不动明王阵：需要波动刻印；按一印、三印实机分段验证
		reset()
		var mob4: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob4)
		if mob4.ai_state_machine != null:
			mob4.ai_state_machine.set_process(false)
		mob4.position = player.position + Vector2(160, 0)
		mob4.stats.hp = 100000.0
		mob4.stats.hp_max = 100000.0
		var hits4: Array = []
		mob4.damage_taken.connect(func(amount: float, _source) -> void: hits4.append(amount))
		await physics_frame
		cast("wavespinarea")
		check(not bool(control.get("active")), "没有波动刻印时拒绝不动明王阵 [%d]" % fps)
		var buffs4: RefCounted = player.get("_buffs")
		control.call("_activate_wavemark")
		cast("wavespinarea")
		check(phase_name() == "WS_CAST" and animation() == "wavespinareabomb", "不动明王阵起手 [%d]" % fps)
		var spin: RefCounted = control.get("spin")
		check(int(control.call("wavemark_state").count) == 0 and buffs4.has("wavemark"), "使用刻印保留生成时钟")
		advance(0.65, fps)
		var field: Node2D = spin.get("field")
		check(is_instance_valid(field) and hits4.is_empty(), "起阵无全屏提前命中")
		advance(0.95, fps)
		check(spin.get("beads").size() == 1, "一印对应一珠")
		advance(2.85, fps)
		check(hits4.size() == 3, "一印绕行近侧命中 %s [%d]" % [hits4, fps])
		advance(0.22, fps)
		check(spin.get("bombs").size() == 1 and hits4.size() == 3, "收缩前240毫秒无终爆")
		poll_done(fps, 2000)
		check(not bool(spin.get("active")) and field.is_queued_for_deletion(), "引导结束回收")
		reset()
		control.call("_activate_wavemark")
		for n in 2:
			control.call("_add_wavemark_seal")
		hits4.clear()
		cast("wavespinarea")
		player.call("_process", 1.6)
		check(spin.get("beads").size() == 3, "三印大帧起阵不丢珠")
		advance(2.87, fps)
		var total: int = hits4.size()
		check(total == 11, "三印分别命中")
		advance(0.7, fps)
		check(hits4.has(4004.0), "原爆炸盒命中 %s" % [hits4])
		control.call("finish")
		check(spin.get("bombs").is_empty(), "中断收回爆炸对象")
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
		control.call("_activate_wavemark")
		cast("releasewave")
		check(int(control.call("wavemark_state").count) == 2, "波动爆发加印")
		check(phase_name() == "RW_CAST" and animation() == "basic_throw1", "波动爆发起手 [%d]" % fps)
		poll_done(fps, 800)
		check(hits5.size() == 1, "波动爆发只命中一次（实际 %d）[%d]" % [hits5.size(), fps])
		if hits5.size() >= 1:
			check(absf(float(hits5[0]) - 4004.0) < 0.01, "波动爆发地下城首级伤害 [%d]" % fps)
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
