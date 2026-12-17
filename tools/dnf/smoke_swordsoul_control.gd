extends SceneTree
## 剑魂控制器门禁：流心架势 / 刺·跃·升分支 / 暴风式连打加速。
## 判据：SWORDSOUL CONTROL DONE fail=0（且无 Parse Error / SCRIPT ERROR）。

const PREFIX: String = "skill/swordman/"
var fails: int = 0
var player: BasePlayerCharacter
var control: RefCounted
var voice_count := 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func reset() -> void:
	# 手动推进只走玩家时钟，独立飓风不能串到下一帧率的靶子。
	player.call("_clear_job_objects")
	if control != null and bool(control.get("active")):
		control.call("finish", false)
	clear_player_hitstop()
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	player.position = Vector2(560, 350)
	player.call("_change_state", player.State.Stay)
	player.stats.mp = 0.0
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

func check_early_branch(fps: int) -> void:
	for action: String in ["jump", "attack", "skill_z"]:
		reset()
		cast("flowmind")
		await process_frame
		advance(0.2, fps)
		await press(action, fps)
		advance(0.12, fps)
		var expected: String = {"jump":"TWO_JUMP", "attack":"ONE", "skill_z":"THREE_READY"}[action]
		check(phase_name() == expected, "起手约200ms接 %s → %s [%d] 实际 %s" % [action, expected, fps, phase_name()])
	reset()
	cast("flowmind")
	cast("flowmindtwo")
	cast("flowmindone")
	var manager: Node = root.get_node("SkillManager")
	var leap := PREFIX + "flowmindtwo.skl"
	check(not manager.is_on_cooldown(leap), "起手预输入不提前进入冷却")
	advance(0.35, fps)
	check(phase_name() == "TWO_JUMP" and not manager.is_on_cooldown(leap) and
		not manager.is_on_cooldown(PREFIX + "flowmindone.skl"), "起手预输入只触发首个分支，施放后无冷却 [%d]" % fps)
	reset()
	var before_voices := voice_count
	cast("flowmind")
	cast("flowmindtwo")
	manager.start_cooldown(leap, 10.0)
	advance(0.35, fps)
	check(phase_name() == "STANCE", "预输入执行前重新检查冷却 [%d]" % fps)
	check(voice_count == before_voices + 1, "冷却拦截只发架势喊声，不提前播放跃的喊声 [%d]" % fps)
	reset()
	cast("flowmind")
	cast("flowmindtwo")
	reset()
	await enter_stance(fps)
	check(not manager.is_on_cooldown(leap), "取消的预输入不延续到下次起手")

func check_meteor_release(fps: int, full: bool) -> void:
	reset()
	var key := PREFIX + "swordman_meteorsword.skl"
	check(player.assign_hotbar_skill("skill_e", key), "流星落绑定 [%d]" % fps)
	Input.action_press("skill_e")
	player.try_cast_skill_key(key)
	var stage := "meteorswordchargefinish" if full else "meteorswordcharge"
	var step := 1.0 / float(fps)
	for i in 2 * fps:
		if animation() == stage:
			break
		advance(step, fps)
	check(animation() == stage, "流星落进入 %s [%d]" % [stage, fps])
	if not full:
		advance(0.22, fps)
	Input.action_release("skill_e")
	player.release_skill_key(key)
	advance(step, fps)
	var power := float(control.get("_meteor_power"))
	check(animation() == "meteorswordup", "流星落松键即起跳 %s [%d]" % [stage, fps])
	check(is_equal_approx(power, 1.25) if full else power > 1.0 and power < 1.25,
		"流星落蓄力倍率 %s %f [%d]" % [stage, power, fps])
	advance(0.5, fps)
	check(is_instance_valid(control.get("_meteor_marker")), "流星落空中标记 [%d]" % fps)
	if full:
		advance(1.0, fps)
		check(is_instance_valid(control.get("_skill_flash")), "流星落剑雨压暗 [%d]" % fps)
	player.call("_change_state", player.State.Damage1)
	check(not is_instance_valid(control.get("_meteor_marker")) and not is_instance_valid(control.get("_skill_flash")) \
		and is_zero_approx(player.jump_z) and is_zero_approx(control.call("meteor_camera_offset_x")) \
		and is_equal_approx(control.get("_meteor_power"), 1.0) and int(control.get("_rain_left")) == 0,
		"流星落中断清理 %s [%d]" % [stage, fps])

func check_charge_ex(fps: int, direction: float, wall: bool) -> void:
	reset()
	var clamp_before: bool = player.playable.viewport_clamp
	player.playable.viewport_clamp = wall
	player.playable.facing_right = direction > 0
	player.animated_sprite.flip_h = direction < 0
	if wall:
		player.position.x = player.get_viewport_rect().size.x - 120.0 if direction > 0 else 120.0
	var origin := player.position.x
	var peak := 0.0
	var returned := false
	var accelerated := false
	var damage: Dictionary = {}
	cast("chargecrashex")
	for tick in 3 * fps:
		var anim := animation()
		var travel := (player.position.x - origin) * direction
		peak = maxf(peak, travel)
		if anim == "chargecrashexshoulder" and player.animated_sprite.frame in [4, 5]:
			accelerated = accelerated or travel > 168.0
		if anim == "chargecrashexupper" and player.animated_sprite.frame == 0:
			returned = absf(travel) < 0.2
		var area := player._attack_box_node()
		if area._segment_active:
			damage[anim] = area.damage / player.stats.attack
			if anim == "chargecrashexupper":
				check(is_equal_approx(area.knockback.y, -80.0), "破军斩龙击上挑浮空列 [%d]" % fps)
		if player.current_state != player.State.SkillActive:
			break
		advance(1.0 / float(fps), fps)
	check(absf(peak - (80.0 if wall else 300.0)) < 0.2 and returned and (wall or accelerated),
		"斩龙击减速、折返 [%d/%s/%s] %.2f" % [fps, direction, wall, peak])
	check(absf((player.position.x - origin) * direction - 62.125) < 0.2,
		"斩龙击上挑位移 [%d/%s/%s] %.2f" % [fps, direction, wall, player.position.x - origin])
	check(damage == {"chargecrashexshoulder":1.0, "chargecrashexpick":1.5, "chargecrashexupper":1.25},
		"斩龙击副本三段倍率 [%d] %s" % [fps, damage])
	player.playable.viewport_clamp = clamp_before
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false

func check_stun(holder: Node2D) -> void:
	reset()
	var target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	target.position = Vector2(350, 390)
	holder.add_child(target)
	target.take_damage(1.0)
	control.call("_try_charge_stun", target.hurt_box, 400)
	check(not target.is_stunned(), "眩晕千分率400不包含上界")
	control.call("_try_charge_stun", target.hurt_box, 399)
	var effect := target._stun_effect
	check(target.is_stunned() and target.stun_level == 60 and is_equal_approx(target._stun_timer.wait_time, 2.0),
		"首级肩撞眩晕等级、时长")
	check(is_instance_valid(effect) and effect.get_parent() == target and effect.get("tracks").size() == 2,
		"眩晕星星双层跟随目标")
	target.take_damage(1.0)
	var reaction: AIState = target.ai_state_machine.get("_current_state")
	reaction.update(target, 0.5)
	check(target.ai_state_machine.get_current_type() == AIStateMachine.StateType.DAMAGE, "后续受击不提前清眩晕")
	target._stun_timer.timeout.emit()
	reaction.update(target, 0.01)
	check(not target.is_stunned() and target.ai_state_machine.get_current_type() != AIStateMachine.StateType.DAMAGE \
		and effect.is_queued_for_deletion(), "眩晕结束恢复行动并移除星星")
	target.take_damage(1.0)
	var row: Array = control.call("_limit_row")
	control.call("_sky_contact", target.hurt_box, "hsword", row, {})
	check(target.in_forced_hit_stun() and not target.is_stunned() and is_equal_approx(target._forced_hit_timer.wait_time, 1.25),
		"天剑指定1250ms硬直，与异常眩晕分开")
	target.take_damage(1.0)
	reaction = target.ai_state_machine.get("_current_state")
	reaction.update(target, 0.5)
	check(target.ai_state_machine.get_current_type() == AIStateMachine.StateType.DAMAGE, "普通剑不能提前覆盖天剑硬直")
	target._forced_hit_timer.stop()
	reaction.update(target, 0.01)
	check(target.ai_state_machine.get_current_type() != AIStateMachine.StateType.DAMAGE, "天剑硬直结束解除控制")
	control.call("_try_stab_stun", target.hurt_box, 330)
	check(not target.is_stunned(), "流心刺眩晕千分率330不包含上界")
	control.call("_try_stab_stun", target.hurt_box, 329)
	check(target.is_stunned() and target.stun_level == 22 and is_equal_approx(target._stun_timer.wait_time, 3.0),
		"首级钝器刺眩晕等级和时长不能沿用破军")
	target.free()

func check_mind_weapons(holder: Node2D) -> void:
	reset()
	var target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(target)
	var hurt := target.hurt_box
	var statuses := target.ailments.active
	control.call("_mind_status", hurt, "beamsword", 100)
	control.call("_mind_status", hurt, "katana", 53)
	control.call("_mind_status", hurt, "club", 100)
	check(statuses.is_empty() and not target.is_stunned(), "破空斩异常概率不包含上界")
	control.call("_mind_status", hurt, "beamsword", 99)
	check(statuses.has("lightning") and statuses.lightning.level == 87 and statuses.lightning.remaining == 2000
		and statuses.lightning.power == 479, "破空斩光剑感电由脚本取五分之一")
	control.call("_mind_status", hurt, "katana", 52)
	check(statuses.has("bleeding") and statuses.bleeding.level == 87 and statuses.bleeding.remaining == 2400
		and statuses.bleeding.power == 943, "破空斩太刀首级出血")
	control.call("_mind_status", hurt, "club", 99)
	check(target.is_stunned() and target.stun_level == 87 and is_equal_approx(target._stun_timer.wait_time, 4.5), "钝器破空斩眩晕")
	target.free()
	for ms: int in [0, 100, 200, 1500]:
		var power: float = control.call("_mind_charge_ratio", "hsword", ms)
		check(is_equal_approx(power, 1.0 + mini(200, ms) / 2000.0) and control.call("_mind_charge_ratio", "ssword", ms) == 1.0,
			"仅巨剑在200ms内获得至多10%加成 " + str(ms))
	player.switch_equip_part("weapon", "101000027")
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	target = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(target)
	for fps: int in [30, 60, 144]:
		reset()
		var feet := player.global_position + Vector2(0, 47)
		target.global_position = feet + Vector2(191, 0)
		dummy.global_position = feet + Vector2(80, 0)
		Input.action_press("skill_w")
		var key := PREFIX + "swordman_swordofmind.skl"
		check(player.assign_hotbar_skill("skill_w", key), "破空斩绑定快捷栏")
		cast("swordman_swordofmind")
		advance(0.2, fps)
		check(animation() == "swordofmindchargeattract" and target.global_position == feet + Vector2(191, 0), "短剑选择吸附姿势且不吸范围外目标")
		target.global_position = feet + Vector2(180, 0)
		advance(0.5, fps)
		check(absf(target.global_position.x - feet.x - 161.0) < 0.01 and dummy.global_position == feet + Vector2(80, 0),
			"短剑吸附不移动固定靶，吸附距离与帧率无关 " + str(fps))
		Input.action_release("skill_w")
		player.release_skill_key(key)
		advance(0.05, fps)
		check(phase_name() == "SWORD_ATTACK", "吸附结束应进入斩击")
	reset()
	target.free()
	dummy.free()
	player.switch_equip_part("weapon", "101040374")

func check_mastery_status(holder: Node2D) -> void:
	reset()
	var previous: Dictionary = player.config.passive_levels
	var levels: Dictionary = previous.duplicate(true)
	player.config.passive_levels = levels
	var target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(target)
	var hurt := target.hurt_box
	var active := target.ailments.active
	var combo := PREFIX + "weaponcombo.skl"
	var draw := PREFIX + "momentaryslash.skl"
	var rapid := PREFIX + "rapidmoveslash.skl"
	levels.weaponmasteryup = 0
	levels.lightswordmastery = 2
	control.call("_try_mastery_status", hurt, combo, "beamsword", false, 0)
	check(active.is_empty(), "光剑精通不足三级不触发里鬼感电")
	levels.lightswordmastery = 1
	levels.weaponmasteryup = 1
	control.call("_try_mastery_status", hurt, combo, "beamsword", false, 500)
	check(active.is_empty(), "里鬼感电千分率上界不命中")
	control.call("_try_mastery_status", hurt, combo, "beamsword", false, 499)
	check(active.has("lightning") and active.lightning.level == 29 and active.lightning.remaining == 1500 \
		and active.lightning.power == 103, "光剑精通一加二按三级感电结算")
	target.ailments.clear()
	levels.weaponmasteryup = 0
	levels.lightswordmastery = 7
	control.call("_try_mastery_status", hurt, draw, "beamsword", false, 0)
	control.call("_try_mastery_status", hurt, rapid, "beamsword", false, 0)
	check(active.is_empty(), "拔刀首击和低于九级的猛龙不附感电")
	control.call("_try_mastery_status", hurt, draw, "beamsword", true, 999)
	check(active.has("lightning") and active.lightning.level == 41 and active.lightning.remaining == 15504 \
		and active.lightning.power == 157, "光剑拔刀追加斩感电")
	target.ailments.clear()
	levels.lightswordmastery = 9
	control.call("_try_mastery_status", hurt, rapid, "beamsword", false, 588)
	check(active.is_empty(), "猛龙感电千分率上界不命中")
	control.call("_try_mastery_status", hurt, rapid, "beamsword", false, 587)
	check(active.has("lightning") and active.lightning.level == 47 and active.lightning.remaining == 9197 \
		and active.lightning.power == 175, "猛龙九级精通感电")
	target.ailments.clear()
	player.switch_equip_part("weapon", "101020036")
	levels.blademastery = 7
	control.call("_try_mastery_status", hurt, draw, "katana", false, 0)
	control.call("_try_mastery_status", hurt, draw, "katana", true, 912)
	check(active.is_empty(), "太刀首击及追击千分率上界均不触发出血")
	control.call("_try_mastery_status", hurt, draw, "katana", true, 911)
	check(active.has("bleeding") and active.bleeding.level == 41 and active.bleeding.remaining == 9000 \
		and active.bleeding.power == 325, "太刀拔刀追加斩出血")
	target.free()
	player.switch_equip_part("weapon", "101040374")
	player.config.passive_levels = previous

func check_meteor_events(holder: Node2D) -> void:
	reset()
	var timeline: Dictionary = control.call("_timeline", PREFIX + "swordman_meteorsword.skl")
	var camera := Camera2D.new()
	holder.add_child(camera)
	camera.make_current()
	for idx in range(20, 27):
		var obj := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd").new()
		player.add_child(obj)
		obj.setup(player, timeline.attack_objects[str(idx)], Vector2(-500, -1000), 1.0)
		obj.update_at(89.0)
		var shake: CombatCamera = camera.get_node_or_null("CombatCamera")
		check(shake == null or shake.amplitude == 0, "落剑震屏不提前")
		obj.update_at(90.0)
		shake = camera.get_node_or_null("CombatCamera")
		check(shake != null and shake.amplitude == 3 and shake.duration_ms == 50.0, "落剑空挥震屏 " + str(idx))
		if shake != null:
			shake.advance(15)
			obj.update_at(91.0)
			check(shake.elapsed_ms == 15.0, "同一帧不重复震屏")
			shake.clear()
		obj.free()
	camera.free()
	var group := {}
	var row: Array = control.call("_limit_row")
	var target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(target)
	target.stats.hp = 50000
	var hurt := target.hurt_box
	var status := target.ailments
	control.call("_sky_contact", hurt, "ssword", row, group, 57)
	check(not target.has_abnormal_status(), "天剑硬直不算异常，百分率不含上界")
	control.call("_sky_contact", hurt, "ssword", row, group, 56)
	target.move_ai_towards(target.position + Vector2(80, 0), 0.02)
	check(status.active.has("hold") and target.velocity == Vector2.ZERO and group.size() == 1, "短剑束缚和同一目标去重")
	check(is_equal_approx(control.call("_flow_target_multiplier", hurt, {"skill_key":PREFIX+"flowmindone.skl"}), 1.2),
		"束缚计入流心刺异常增伤")
	status.advance_ms(1000)
	check(not target.has_abnormal_status(), "束缚到期")
	control.call("_rain_contact", hurt, 31)
	check(not target.has_abnormal_status(), "普通落剑出血概率上界")
	control.call("_rain_contact", hurt, 30)
	status.advance_ms(499)
	check(target.stats.hp == 50000 and status.active.bleeding.level == 82, "太刀普通落剑首次出血前")
	control.call("_rain_contact", hurt, 0)
	status.advance_ms(1)
	check(target.stats.hp == 49475, "刷新出血不推迟结算")
	status.advance_ms(1999)
	check(target.stats.hp == 47900 and not target.has_abnormal_status(), "跨帧出血补齐所有周期")
	control.call("_sky_contact", hurt, "katana", row, group, 56)
	status.advance_ms(1000)
	check(target.stats.hp == 45406 and not target.has_abnormal_status(), "太刀天剑出血独立于普通落剑")
	control.call("_sky_contact", hurt, "beamsword", row, group, 56)
	status.advance_ms(500)
	check(target.stats.hp == 45406 and status.active.has("lightning"), "光剑感电不空扣")
	var hit := HitBox.new()
	player.add_child(hit)
	hit.damage = 10
	hurt.receive_hit(hit)
	check(target.stats.hp == 44149, "感电随有效命中结算一次")
	status.advance_ms(500)
	hurt.receive_hit(hit)
	check(target.stats.hp == 44139 and not target.has_abnormal_status(), "感电到期无附加伤害")
	hit.free()
	control.call("_sky_contact", hurt, "club", row, group, 56)
	check(target.is_stunned() and target.stun_level == 85, "钝器天剑眩晕")
	for i in range(2, 12):
		var other: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(other)
		control.call("_sky_contact", other.hurt_box, "katana", row, group, 0)
		check(other.in_forced_hit_stun() == (i <= 10), "天剑控制目标 " + str(i))
		other.ailments.advance_ms(1000)
		check(other.stats.hp == 1 and not other._dead, "沙包不被出血击杀")
		other.free()
	target.stats.hp = 1
	control.call("_rain_contact", hurt, 0)
	status.advance_ms(2000)
	check(target._dead and status.active.is_empty() and not target.is_stunned(), "出血致死清理所有异常")
	target.free()

func check_flow_targets(holder: Node2D, tp: int, powered: bool = false) -> void:
	reset()
	var original: Dictionary = player.config.passive_levels
	player.config.passive_levels = original.duplicate()
	player.config.passive_levels.flowmindoneex = tp
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	var actors: Array[Goblin] = []
	var hits: Array = [[], []]
	for i in 2:
		var actor: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		actor.position = player.position + Vector2(145, 47)
		holder.add_child(actor)
		actor.set_physics_process(false)
		actor.ai_state_machine.set_process(false)
		actor.stats.hp = 100000
		actor.damage_taken.connect(func(amount: float, _source) -> void: hits[i].append(amount))
		actors.append(actor)
	actors[0].apply_stun(22, 3000, null)
	await physics_frame
	await process_frame
	if powered:
		cast("flowmind")
		advance(0.5, 60)
		cast("flowmindpowerup")
		advance(0.35, 60)
		check(player.get("_buffs").has("flowmindpowerup"), "实际蓄气后再打双靶")
	cast("flowmindone")
	for i in 65:
		advance(1.0 / 60.0, 60)
		clear_player_hitstop()
	for i in 2:
		var expected := player.stats.attack * 0.7 * (1.0 + 0.1 * tp) * (1.2 + 0.03 * tp if i == 0 else 1.0)
		if powered:
			expected *= 1.3
		check(hits[i].size() == 4, "流心刺双靶各四击 " + str(hits))
		for value: float in hits[i]:
			check(is_equal_approx(value, expected), "异常状态增伤按目标独立结算 " + str(hits))
	if powered:
		player.get("_buffs").remove("flowmindpowerup")
	var info := {"skill_key": PREFIX + "flowmindthree.skl", "weapon":"hsword"}
	actors[0].airborne_height = 25.0
	check(is_equal_approx(control.call("_flow_target_multiplier", actors[0].hurt_box, info), 2.2)
		and is_equal_approx(control.call("_flow_target_multiplier", actors[1].hurt_box, info), 1.0),
		"升的巨剑增伤仅对浮空目标有效")
	info.weapon = "beamsword"
	check(is_equal_approx(control.call("_flow_target_multiplier", actors[0].hurt_box, info), 1.0),
		"光剑升的两段攻击不叠加其他武器的浮空增伤")
	for actor in actors:
		actor.free()
	player.config.passive_levels = original
	reset()

const JobObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")

func back_objects() -> Array[Node]:
	return player.get_children().filter(func(node: Node) -> bool:
		return node is JobObject and not node.is_queued_for_deletion())

func check_back_cut(holder: Node2D) -> void:
	var key := PREFIX + "backstepcutter.skl"
	var previous: Dictionary = player.config.passive_levels
	var levels := previous.duplicate(true)
	player.config.passive_levels = levels
	levels.weaponmasteryup = 0
	levels.swordman_stateoflimit = 1
	reset()
	player.set_growtype(0)
	player._start_backstep()
	check(not player.is_skill_available(key) and not player.is_skill_hotbar_enabled(key) \
		and not player.try_cast_skill_key(key), "未转职无法使用后跳斩")
	advance(0.8, 60)
	player.set_growtype(1)
	reset()
	check(player.is_skill_available(key) and not player.is_skill_hotbar_enabled(key), "地面显示技能但不允许单独使用")
	cast("backstepcutter")
	check(not player.skill_playing and back_objects().is_empty(), "地面按快捷键不出刀")
	for fps: int in [30, 60, 144]:
		for side: float in [-1.0, 1.0]:
			reset()
			player.playable.facing_right = side > 0
			player._start_backstep()
			advance(0.8, fps)
			var landing := player.position
			reset()
			player.playable.facing_right = side > 0
			player._start_backstep()
			advance(0.08, fps)
			var start := player.position
			check(player.is_skill_hotbar_enabled(key), "后跳腾空点亮快捷栏")
			var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
			holder.add_child(dummy)
			dummy.global_position = start + Vector2(side * 45, 47)
			var hits: Array[float] = []
			dummy.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: hits.append(amount))
			await physics_frame
			# 在空闲帧注入 X，避免 physics_frame 信号早于本次输入边沿。
			await process_frame
			if side > 0:
				Input.action_press("attack")
				player.call("_process", 1.0 / fps)
				Input.action_release("attack")
			else:
				cast("backstepcutter")
			check(animation() == "basic_jumpattack" and phase_name() == "BACK_CUT", "后跳斩使用跳跃斩动作")
			cast("backstepcutter")
			var attacks := back_objects()
			check(attacks.size() == 1 and not player.is_skill_hotbar_enabled(key), "后跳内只出刀一次")
			if not attacks.is_empty():
				var wave: JobObject = attacks[0]
				wave.set_process(false)
				await process_frame
				wave.advance(0.2)
				clear_player_hitstop()
				advance(0.21, fps)
				check(hits.size() == 2, "后跳斩近身本体和西岚剑气各一次 [%d/%d] 实际 %s" % [fps, side, hits])
				clear_player_hitstop()
				advance(0.65, fps)
				var distant: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
				holder.add_child(distant)
				distant.global_position = start + Vector2(side * 400, 47)
				var long_hits: Array[float] = []
				distant.hurt_box.damage_received.connect(func(amount: float, _kb: Vector2) -> void: long_hits.append(amount))
				await physics_frame
				wave.advance(0.55)
				check(long_hits.size() == 1 and hits.size() == 2, "落地后剑气穿过远靶只命中一次")
				distant.free()
				check(absf(wave.global_position.x - start.x - side * 525) < 0.1 and wave.renderer.visible,
					"落地后独立剑气仍按 700 前进，起始 %s 终点 %s" % [start, wave.global_position])
				wave.advance(3.26)
				check(wave.finished, "剑气按粒子寿命回收")
			check(player.position.distance_to(landing) < 0.1 and not player.skill_playing and not player.is_jumping \
				and player.current_state == player.State.Stay, "不改变后跳落点或卡在空中 [%d/%d]" % [fps, side])
			dummy.free()
			await process_frame
	reset()
	levels.swordman_stateoflimit = 0
	player._start_backstep()
	cast("backstepcutter")
	advance(0.8, 60)
	check(player.current_state == player.State.Stay and back_objects().is_empty(), "无极神剑术的光剑仅斩击")
	reset()
	player.switch_equip_part("weapon", "101030041")
	for level: int in [2, 3]:
		reset()
		levels.bluntmastery = level
		player._start_backstep()
		advance(0.06, 60)
		cast("backstepcutter")
		check(back_objects().is_empty(), "未启用西岚时起手不发剑气")
		advance(0.24, 60)
		var objects := back_objects()
		check(objects.size() == (1 if level == 3 else 0), "钝器精通 3 级起追加冲击波 " + str(level))
		if not objects.is_empty():
			var shock: JobObject = objects[0]
			check(shock.hit_box.damage == 144 and is_equal_approx(shock.hit_box.knockback.y, -73.2), "地下城钝器精通第三级伤害与浮空")
		advance(0.55, 60)
	reset()
	player.config.passive_levels = previous
	player.switch_equip_part("weapon", "101040374")

func check_sword_buffs(fps: int) -> void:
	reset()
	var buffs: RefCounted = player.get("_buffs")
	var basic: RefCounted = player.get("_basic_skills")
	var power := PREFIX + "flowmindpowerup.skl"
	var attack := player.stats.attack
	var crit := float(player.get_attrs().get("physical critical hit", 0))
	var guard_data: Dictionary = {"victim_stop_ms":0}
	check(not player.is_skill_hotbar_enabled(power), "架势外禁狂")
	cast("flowmindpowerup")
	check(not player.skill_playing and not buffs.has("flowmindpowerup"), "拒绝裸放流心狂")
	cast("flowmind")
	advance(0.5, fps)
	check(player.is_skill_hotbar_enabled(power), "流心开放狂")
	cast("flowmindpowerup")
	advance(0.29, fps)
	check(phase_name() == "POWER_CHARGE" and not buffs.has("flowmindpowerup"), "流心狂蓄气中")
	player._change_state(player.State.Stay)
	check(not buffs.has("flowmindpowerup"), "打断不加增益")
	reset()
	cast("flowmind")
	cast("flowmindpowerup")
	advance(1.0, fps)
	check(buffs.has("flowmindpowerup") and is_inf(buffs.remaining_ms("flowmindpowerup")) and not player.skill_playing, "起手预输入后蓄满收招")
	for slug: String in ["flowmindone","flowmindtwo","flowmindthree"]:
		check(is_equal_approx(control.flow_power(PREFIX+slug+".skl"), 1.3), "流心分支增伤 "+slug)
	check(control.flow_power(PREFIX+"rapidmoveslash.skl") == 1.0, "狂不增幅猛龙")
	reset()
	cast("overdrive")
	advance(0.05, fps)
	check(not buffs.has("overdrive") and basic.active, "破极读条中")
	player._change_state(player.State.Stay)
	check(not buffs.has("overdrive") and player.stats.attack == attack, "破极打断不生效")
	for i in 2:
		reset()
		voice_count = 0
		cast("overdrive")
		advance(1.8, fps)
		check(voice_count > 0 and not player.skill_playing, "破极人声及收招")
		check(buffs.remaining_ms("overdrive") > 598000 and player.stats.attack == attack+67.0, "破极刷新不叠加")
		check(is_equal_approx(float(player.get_attrs()["physical critical hit"]),crit+7.6), "破极物暴增加7.6")
	reset()
	cast("autoguard")
	advance(2.0, fps)
	check(not player.skill_playing and buffs.remaining_ms("autoguard") > 118000, "自动格挡持续120秒")
	check(basic.auto_guard_damage(100.0, {"backstrike_side":1.0}, 0) == 100.0, "背击不能触发")
	check(basic.auto_guard_damage(100.0, guard_data, 5) == 100.0, "5%概率上界")
	check(is_equal_approx(basic.auto_guard_damage(100.0, guard_data, 4), 60.0), "正面触发格挡")
	check(is_equal_approx(basic.auto_guard_damage(100.0, {"visual":{"attack_type":"[magic]"}}),85.0), "魔法减伤15%")
	var hp := player.stats.hp
	player._on_damage_received(10.0,Vector2.ZERO,guard_data)
	check(basic.automatic_guarding() and is_equal_approx(hp-player.stats.hp,6.0), "格挡减伤且无硬直打断")
	clear_player_hitstop()
	advance(0.3, fps)
	check(not basic.automatic_guarding() and not player.skill_playing, "自动格挡及时解锁")
	buffs.tick(120.0)
	check(not buffs.has("autoguard") and buffs.has("overdrive"), "格挡独立到期")
	buffs.tick(600.0)
	check(player.stats.attack == attack and buffs.has("flowmindpowerup"), "破极到期还原，狂常驻")
	reset()
	cast("overdrive")
	advance(1.8, fps)
	player.set_growtype(2)
	check(buffs.active_entries().is_empty() and player.stats.attack == attack, "换职清理剑魂增益")
	player.set_growtype(1)
	player.stats.hp = hp
	reset()
	print("SWORD BUFFS fps=",fps," fail=",fails)

func run() -> void:
	var bus: Node = root.get_node("EventBus")
	bus.connect("voice_play_stream", func(_stream: AudioStream, _volume: float, _pan: float) -> void:
		voice_count += 1)
	if DisplayServer.get_name() == "headless":
		# 手动推进比真实时间快数百倍，快进时只检查声音事件，避免压满混音线程的声部。
		var manager: Node = root.get_node("AudioManager")
		for event: String in ["sfx_play_stream", "voice_play_stream"]:
			var listener := Callable(manager, "_on_" + event)
			if bus.is_connected(event, listener):
				bus.disconnect(event, listener)
			bus.connect(event, func(stream: AudioStream, _volume: float, _pan: float) -> void:
				check(stream != null and stream.get_length() > 0.0, "声音事件必须携带可播放的流"))
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 120:
		await process_frame
	player.set_process(false)
	player.set_growtype(1)
	player.switch_equip_part("weapon", "101040374")
	control = player.get("_swordsoul")
	check(control != null, "剑魂控制器已挂载")
	if control == null:
		print("SWORDSOUL CONTROL DONE fail=", fails + 1)
		quit(1)
		return
	var fx_cache: Dictionary = player._native_effect_player.get("_cache")
	for path: String in [BasePlayerCharacter.MOVE_SOUND_PATH, BasePlayerCharacter.DASH_SOUND_PATH,
			BasePlayerCharacter.JUMP_SOUND_PATH, BasePlayerCharacter.LANDING_SOUND_PATH]:
		var stream: AudioStream = player.call("_runtime_sfx_stream", path)
		check(stream != null and stream.get_length() > 0.0 and stream == DnfRuntimeAssets.common_sound_stream(
			path.get_file(), "GhostKnight_male"), "通用动作声音读取 sounds_effect.npk " + path.get_file())
	check(fx_cache.size() > 250, "剑魂控制器技能纹理已预热（缓存 %d 张）" % fx_cache.size())

	await check_back_cut(holder)
	check_stun(holder)
	check_mind_weapons(holder)
	check_mastery_status(holder)
	check_meteor_events(holder)
	await check_flow_targets(holder, 0)
	await check_flow_targets(holder, 5)
	await check_flow_targets(holder, 5, true)
	for fps: int in [30, 60, 144]:
		check_sword_buffs(fps)
		for direction: float in [-1.0, 1.0]:
			check_charge_ex(fps, direction, false)
			check_charge_ex(fps, direction, true)
		check_meteor_release(fps, false)
		check_meteor_release(fps, true)
		# 248 第 1 列首级为 1000ms，直接施放分支也应生效。霸体不等同于无敌。
		reset()
		cast("flowmind")
		check(not player._has_skill_super_armor(), "仅流心架势无霸体 [%d]" % fps)
		reset()
		cast("flowmindone")
		var flow_hp_before: float = player.stats.hp
		player._on_damage_received(1.0, Vector2.ZERO)
		check(is_equal_approx(player.stats.hp, flow_hp_before - 1.0) and phase_name() == "ONE" \
			and player.current_state == player.State.SkillActive, "流心霸体扣血但不打断 [%d]" % fps)
		clear_player_hitstop()
		advance(0.96, fps)
		check(player._has_skill_super_armor(), "霸体持续到动作结束后 [%d]" % fps)
		advance(0.08, fps)
		check(not player._has_skill_super_armor(), "流心霸体应到期 [%d]" % fps)
		reset()
		player.config.passive_levels.swordman_stateoflimit = 0
		cast("flowmindthree")
		check(not player._has_skill_super_armor(), "关闭极神剑术后流心无霸体 [%d]" % fps)
		player.config.passive_levels.swordman_stateoflimit = 1
		await check_early_branch(fps)
		# 1) 训练场中扣除镜头移动后的角色根位移，身体前倾由 ANI 自身表现。
		reset()
		var start_x: float = player.position.x
		await enter_stance(fps)
		await press("attack", fps)
		check(phase_name() == "ONE", "架势中 X → 流心刺 [%d]" % fps)
		check(animation() == "flowmindone", "流心刺身体 = flowmindone [%d]" % fps)
		advance(0.45, fps)
		var dash_distance: float = player.position.x - start_x
		check(absf(dash_distance - 28.0) < 0.1, "流心刺向前突进约 28px（实测 %.1f）[%d]" % [dash_distance, fps])
		advance(0.9, fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "流心刺播完回待机 [%d]" % fps)

		# 2) 架势 → 跃 → X。光剑实机两次 X 仍只有一刀，出刀后继续向前落地。
		reset()
		await enter_stance(fps)
		await press("jump", fps)
		check(phase_name() == "TWO_JUMP" and animation() == "flowmindtwojump", "架势中 C → 流心跃起跳 [%d]" % fps)
		check(player.is_jumping, "流心跃进入腾空 [%d]" % fps)
		advance(0.3, fps)
		check(absf(player.jump_z - 50.0) < 0.1 and absf(player.position.x - 760.0) < 0.1,
			"跃顶点高度与前进距离 %s / %.1f [%d]" % [player.position, player.jump_z, fps])
		await press("attack", fps)
		check(phase_name() == "TWO_ATK1" and animation() == "flowmindtwoattack1", "跃中 X → 第一斩 [%d]" % fps)
		advance(0.1, fps)
		await press("attack", fps)
		check(not bool(control.get("queued")) and phase_name() == "TWO_ATK1", "连续 X 不应叠加横斩 [%d]" % fps)
		advance(0.22, fps)
		check(phase_name() == "TWO_LAND" and absf(player.position.x - 860.0) < 0.1, "落点与收招 [%d]" % fps)
		advance(0.8, fps)
		check(not bool(control.get("active")), "跃两斩播完收招 [%d]" % fps)
		check(not player.is_jumping and is_zero_approx(player.jump_z), "跃收招时已落地 [%d]" % fps)

		reset()
		cast("flowmindtwo")
		Input.action_press("down")
		advance(0.3, fps)
		Input.action_release("down")
		check(absf(player.position.y - 375.0) < 0.1 and absf(player.jump_z - 50.0) < 0.1,
			"跃纵深与高度独立 [%d]" % fps)
		advance(0.8, fps)
		check(phase_name() == "STANCE" and animation() == "flowmindstay" and not player.is_jumping,
			"跃无追加时回到流心架势 [%d]" % fps)

		reset()
		cast("flowmindtwo")
		advance(0.2, fps)
		var z_before := player.jump_z
		cast("flowmindthree")
		check(phase_name() == "THREE_ATTACK" and animation() == "flowmindthreeattack" and
			is_equal_approx(z_before, player.jump_z) and z_before > 0.0, "快捷栏跃接升保持高度并跳过地面准备 [%d]" % fps)
		advance(1.2, fps)
		check(not player.is_jumping and not bool(control.get("active")), "跃接升落地恢复 [%d]" % fps)
		reset()
		cast("flowmindtwo")
		advance(0.2, fps)
		root.get_node("SkillManager").start_cooldown(PREFIX + "flowmindthree.skl", 10.0)
		cast("flowmindthree")
		check(phase_name() == "TWO_JUMP", "升在冷却时保留跃 [%d]" % fps)

		# 身体高速播完、物理还在空中：落地后没有第二次 animation_finished，也必须进入落地段。
		reset()
		cast("flowmindtwo")
		await process_frame
		advance(0.08, fps)
		await press("attack", fps)
		player.call("_set_anim_speed", 2.0)
		advance(0.35, fps)
		check(bool(control.get("_pending_land")) and player.is_jumping, "跃攻击先播完时登记等待落地 [%d]" % fps)
		advance(1.0, fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "跃单斩早完后落地解锁 [%d]" % fps)

		# 3) 架势 → 升（Z，需手搓开关允许）：腾空 + 攻击段
		reset()
		await enter_stance(fps)
		await press("skill_z", fps)
		check(phase_name() == "THREE_READY" and animation() == "flowmindthreeready", "架势中 Z → 流心升起手 [%d]" % fps)
		var three_start_x: float = player.position.x
		advance(0.18, fps)
		check(player.jump_z < 100.0, "流心升准备段不提前腾空（jump_z=%.1f）[%d]" % [player.jump_z, fps])
		advance(0.1, fps)
		check(animation() == "flowmindthreeattack", "升起手接攻击段 [%d]" % fps)
		check(player.animated_sprite.frame == 0, "flowmindthree preserves source hit frame [%d]" % fps)
		check(player.box_painter.attack_active, "flowmindthree source hitbox is active [%d]" % fps)
		player.call("_process", 1.0 / float(fps))
		check(player.animated_sprite.frame == 0 and player.box_painter.attack_active, "流心升腾空期间持续控制攻击帧 [%d]" % fps)
		var three_target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(three_target)
		three_target.set_process(false)
		three_target.set_physics_process(false)
		three_target.ai_state_machine.set_process(false)
		three_target.stats.hp = 100000.0
		var three_hits: Array = []
		three_target.damage_taken.connect(func(amount: float, _source) -> void: three_hits.append(amount))
		var three_area: HitBox = player.call("_attack_box_node")
		var three_shape: CollisionShape2D = three_area.get_node("CollisionShape2D")
		var three_hurt: CollisionShape2D = three_target.hurt_box.get_node("CollisionShape2D")
		three_target.global_position += three_shape.global_position - three_hurt.global_position
		await physics_frame
		await process_frame
		await physics_frame
		await process_frame
		check(three_hits.size() == 1, "流心升控制帧真实碰撞命中一次（实际 %d）[%d]" % [three_hits.size(), fps])
		three_target.free()
		clear_player_hitstop()
		advance(0.24, fps)
		check(absf(player.jump_z - 180.0) < 6.0, "升的光剑顶点 %.1f [%d]" % [player.jump_z, fps])
		advance(0.12, fps)
		check(player.is_jumping and not player.box_painter.attack_active, "升下降段不保留上斩判定 [%d]" % fps)
		advance(1.2, fps)
		check(absf(player.position.x - three_start_x - 45.0) < 0.1, "升的位移与伤害加成列独立 [%d]" % fps)
		check(not bool(control.get("active")) and player.current_state == player.State.Stay, "流心升播完回待机 [%d]" % fps)
		check(not player.is_jumping and is_zero_approx(player.jump_z), "流心升收招时已落地 [%d]" % fps)

		# 轻点只冲一段；新一次按键才续段，副本最多四段。
		reset()
		player.position.x = 100.0
		var rapid_start: float = player.position.x
		cast("rapidmoveslash")
		check(phase_name() == "RAPID" and animation() == "rapidmoveslashready1", "猛龙进入准备 [%d]" % fps)
		advance(3.0, fps)
		var rapid_distance: float = player.position.x - rapid_start
		check(absf(rapid_distance - 375.0) < 1.0, "猛龙单段突进 %.1fpx [%d]" % [rapid_distance, fps])
		check(not bool(control.get("active")), "猛龙播完收招 [%d]" % fps)
		reset()
		player.position.x = rapid_start
		var clamped: bool = player._use_viewport_clamp
		player._use_viewport_clamp = false
		cast("rapidmoveslash")
		for i in 4:
			var timeout := 2 * fps
			while bool(control.get("active")) and int(control.get("stage")) < i * 2 + 1 and timeout > 0:
				advance(1.0 / fps, fps)
				timeout -= 1
			check(int(control.get("stage")) == i * 2 + 1, "猛龙第 %d 段 [%d]" % [i + 1, fps])
			cast("rapidmoveslash")
		advance(1.5, fps)
		check(not bool(control.get("active")) and absf(player.position.x - rapid_start - 1500.0) < 2.0, "猛龙四段上限 %.1f [%d]" % [player.position.x - rapid_start, fps])
		player._use_viewport_clamp = clamped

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
		check(phase_name() == "HUNDRED" and animation() == "hundredswordready", "暴风式进入起手 [%d]" % fps)
		var base_speed: float = player._animation_speed_scale(player.State.SkillActive, animation())
		check(is_equal_approx(player.animated_sprite.speed_scale, base_speed), "暴风式起手不吃连打倍率 [%d]" % fps)
		control.call("begin", player.current_skill_data)
		check(int(control.get("hundred_step")) == 0, "暴风式准备阶段不能预存连打 [%d]" % fps)
		advance(3.0 / base_speed + 0.01, fps)
		check(control.get("_array_blades").size() == 24, "剑阵生成 24 把剑 [%d]" % fps)
		for i in 5:
			await press("attack", fps)
		check(int(control.get("hundred_step")) == 5, "连按 5 次到达 5 级 [%d]" % fps)
		var multiplier := 8.0
		if animation().begins_with("hundredswordmoveready"):
			multiplier *= 250.0 / (200.0 if animation().ends_with("4") else 190.0)
		check(is_equal_approx(player.animated_sprite.speed_scale, multiplier), "5 级速度 = 固定 800%% [%d]" % fps)
		await press("attack", fps)
		check(int(control.get("hundred_step")) == 5, "超过 5 级不再提升 [%d]" % fps)
		advance(0.05, fps)
		check(bool(control.get("active")), "暴风式仍在序列中 [%d]" % fps)

		# 5) 道场中方向键不退架势，持续到再次按下流心或切入分支。
		reset()
		await enter_stance(fps)
		var origin := player.position
		await press("right", fps)
		advance(12.0, fps)
		check(phase_name() == "STANCE" and player.position == origin, "流心驻留不移动、不超时 [%d]" % fps)
		check(player.is_skill_hotbar_enabled(PREFIX + "flowmind.skl") and player.is_skill_hotbar_enabled(PREFIX + "flowmindone.skl") \
			and not player.is_skill_hotbar_enabled(PREFIX + "weaponcombo.skl"), "架势快捷栏仅允许解除与分支")
		cast("flowmind")
		check(not bool(control.get("active")) and player.current_state == player.State.Stay and player.is_skill_hotbar_enabled(PREFIX + "weaponcombo.skl"),
			"再次按流心退出并恢复快捷栏 [%d]" % fps)

		# 7) 暴风式剑阵：范围内目标被收拢，范围外不动
		reset()
		var inside: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		inside.add_to_group("enemy")
		inside.position = player.position + Vector2(100, 47)
		holder.add_child(inside)
		var rest_offset := inside.animated_sprite.offset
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
		advance(0.35, fps)
		check(is_equal_approx(inside.animated_sprite.offset.y, rest_offset.y - 35.0), "剑阵半程抬升 [%d]" % fps)
		advance(0.35, fps)
		check(is_equal_approx(inside.animated_sprite.offset.y, rest_offset.y - 70.0) and inside.position.y == 397.0
			and is_equal_approx(inside.airborne_height, 70.0), "抬升与行走轴分离 [%d]" % fps)
		var hp_before: float = inside.stats.hp
		var atk: float = player.stats.attack
		var slash_hits: Array[int] = []
		var last_anim := ""
		var g33 := 0
		while bool(control.get("active")) and g33 < 12 * fps:
			player.call("_process", 1.0 / float(fps))
			clear_player_hitstop()
			var now: String = str(player.animated_sprite.animation)
			if now.begins_with("hundredswordmoveslash") and now != last_anim:
				slash_hits.append(hits.size())
			last_anim = now
			g33 += 1
		check(slash_hits == range(2, 26), "插剑后24段斩击各命中一次（实际 %s）[%d]" % [str(slash_hits), fps])
		check(hits.size() == 26, "独立插剑 + 24段 + 上斩（实际 %d）[%d]" % [hits.size(), fps])
		check(hits.size() == 26 and is_equal_approx(hits[0], atk * 970.0 / 646.0) \
			and is_equal_approx(hits[1], atk) and is_equal_approx(hits[25], atk * 3877.0 / 646.0),
			"暴风式副本首级三列相对伤害 [%d]" % fps)
		check(bool(control.get("_finish_struck")), "收招最终一击只结算一次 [%d]" % fps)
		var hit_sum := 0.0
		for value: Variant in hits:
			hit_sum += float(value)
		check(is_equal_approx(hp_before - inside.stats.hp, hit_sum), "扣血总额 = 命中合计 %.1f（实际 %.1f）[%d]" % [hit_sum, hp_before - inside.stats.hp, fps])
		check(absf(inside.position.x - (player.position.x + 150.0)) < 30.0, "剑阵内目标被收拢到中心（实际 %.1f）[%d]" % [inside.position.x - player.position.x, fps])
		check(absf(outside.position.x - (player.position.x + 420.0)) < 1.0, "剑阵外目标不被抓 [%d]" % fps)
		check(absf(sandbag.position.x - (player.position.x + 80.0)) < 1.0, "静态训练沙包不被搬动 [%d]" % fps)
		check(inside.is_physics_processing() == phys0 and inside.ai_state_machine.is_processing() == ai0, "收招恢复目标 physics/AI [%d]" % fps)
		check(inside.animated_sprite.offset == rest_offset and is_zero_approx(inside.airborne_height)
			and not is_instance_valid(control.get("_array_field")), "收招还原高度并销毁地阵 [%d]" % fps)
		reset()
		inside.position = player.position + Vector2(115, 47)
		cast("hundredsword")
		advance(2.45 / base_speed, fps)
		check(is_instance_valid(control.get("_array_field")), "中断前地阵已显示 [%d]" % fps)
		player.call("_change_state", player.State.Damage1)
		check(inside.animated_sprite.offset == rest_offset and inside.is_physics_processing() == phys0 \
			and inside.ai_state_machine.is_processing() == ai0 and not is_instance_valid(control.get("_array_field")),
			"剑阵中断恢复高度、物理、AI并销毁地阵 [%d]" % fps)
		outside.free()
		sandbag.free()
		inside.queue_free()
		await process_frame

		# 8) 不接管其它职业技能
		reset()
		cast("tripleslash")
		check(not bool(control.get("active")), "非剑魂控制器技能不进本控制器 [%d]" % fps)
		reset()

	# 切角色/释放玩家也会离树，不能把剑阵内敌人的 physics/AI 留在暂停状态。
	var exit_target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(exit_target)
	exit_target.position = player.position + Vector2(100, 0)
	var exit_physics: bool = exit_target.is_physics_processing()
	var exit_ai: bool = exit_target.ai_state_machine.is_processing()
	cast("hundredsword")
	check(not exit_target.is_physics_processing(), "离树测试已抓取剑阵目标")
	holder.remove_child(player)
	check(exit_target.is_physics_processing() == exit_physics and exit_target.ai_state_machine.is_processing() == exit_ai, "玩家离树释放剑阵目标 physics/AI")
	holder.add_child(player)
	reset()
	exit_target.free()

	holder.queue_free()
	await process_frame
	for node: Node in root.get_node("AudioManager").find_children("*", "", true, false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
			node.stop()
			node.stream = null
	# --fixed-fps 会把引擎计时器压缩到数毫秒，音频线程仍按真实时间释放 OGG 声部。
	var drain_until := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < drain_until:
		OS.delay_msec(5)
		await process_frame
	print("SWORDSOUL CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
