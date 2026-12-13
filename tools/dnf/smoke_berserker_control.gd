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
		if script != null and (str(script.resource_path).ends_with("SkillObject.gd") or str(script.resource_path).ends_with("MaleNativeAttackObject.gd")):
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

func start_frenzy(fps: int) -> void:
	cast("frenzy")
	for tick in fps * 2:
		if not control.get("active"):
			break
		player.call("_process", 1.0 / fps)
	check(player.get("_buffs").call("has", "frenzy"), "直接施放血之狂暴 [%d]" % fps)
	for key: String in preload("res://main/player/GhostKnight_male/BerserkerSkills.gd").FRENZY_REQUIRED:
		check(player.is_skill_hotbar_enabled(key), "狂暴后快捷栏亮起 " + key)

func phase_name() -> String:
	return str(control.call("phase_name"))

func animation() -> String:
	return str(player.animated_sprite.animation)

func objects_by_id(id: int) -> Array[Node2D]:
	var nodes: Array[Node2D] = []
	for child: Node in player.get_children():
		if child.get_script() == preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd") and int(child.definition.get("object_id", 0)) == id:
			nodes.append(child)
	return nodes

func advance(seconds: float, fps: int) -> void:
	var remaining: float = seconds
	while remaining > 0.0000001:
		var step: float = minf(remaining, 1.0 / float(fps))
		player.call("_process", step)
		remaining -= step

## 手动时间推进时墙钟不走，命中后的顿帧需显式解除，避免把后续动作测试停在原地。
func clear_player_hitstop() -> void:
	if player._hitstop_timer != null:
		player._hitstop_timer.stop()
	player._hitstop_until_ms = 0
	player.call("_refresh_anim_speed")

func press(action: String, fps: int) -> void:
	Input.action_press(action)
	player.call("_process", 1.0 / float(fps))
	Input.action_release(action)
	await process_frame

## 原客户端 T 键暴怒狂斩对面前约 180px 的沙袋显示 6 Hit，原地重开狂暴后 Q 为 2 Hit。
## 在项目内重放同样的距离，分别核对独立对象和身体命中，避免总数偶合。
func replay_sandbag(holder: Node2D, fps: int, mirror: bool, miss: bool, sword: bool = false) -> void:
	reset()
	player.position = Vector2(760 if mirror else 300, 350)
	player.playable.facing_right = not mirror
	player.animated_sprite.flip_h = mirror
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	dummy.position = player.position + Vector2(-180 if mirror else 180, 450 if miss else 47)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", "")).get_file()))
	await physics_frame
	await process_frame
	var hud: Node = root.get_node("GameHUD")
	hud.call("ensure_bound", player)
	var slot := "skill_q" if sword else "skill_t"
	var slug := "bloodsword" if sword else "swordman_rage"
	if sword:
		start_frenzy(fps)
	check(player.assign_hotbar_skill(slot, PREFIX + slug + ".skl"), "绑定" + slug)
	hud.get_node("SkillBar").call("trigger_slot", slot)
	var step := 1.0 / float(fps)
	for tick in fps * 5:
		clear_player_hitstop()
		player.call("_process", step)
		for obj: Node2D in objects_by_id(20066 if sword else 24370):
			obj.call("advance", step)
		if not control.get("active") and tick > fps:
			break
	var label := "%s fps=%d mirror=%s miss=%s hits=%s" % [slug, fps, mirror, miss, hits]
	print(label)
	if sword:
		check(objects_by_id(20066).size() == 1, label + " 应只生成一次爆炸")
		check(hits.is_empty() if miss else (hits.size() == 2 and hits.back() == "bloodswordexplosion.atk"), label)
	else:
		check(objects_by_id(24370).size() == 5, label + " 应创建五个对象")
		check(hits.is_empty() if miss else (hits.size() == 6 and hits.count("rage_atk1.atk") == 1 and hits.count("ragelooplast.atk") == 4 and hits.back() == "rage_atk3.atk"), label)
	dummy.free()
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	reset()

func replay_rave(holder: Node2D, fps: int) -> void:
	reset()
	var key := PREFIX + "bloodyrave.skl"
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	dummy.position = player.position + Vector2(180, 47)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", ""))))
	await physics_frame
	await process_frame
	start_frenzy(fps)
	check(player.assign_hotbar_skill("skill_h", key), "绑定嗜魂封魔斩")
	Input.action_press("skill_h")
	player.try_cast_skill_key(key)
	advance(2.0, fps)
	check(phase_name() == "BVR_INHALE" and hits.is_empty() and objects_by_id(20041).is_empty(), "长按只吸附不提前挥斩 [%d]" % fps)
	Input.action_release("skill_h")
	player.release_skill_key(key)
	advance(0.85, fps)
	var strikes := objects_by_id(20041)
	check(strikes.size() == 1 and not control.get("active"), "松键一次只派发一个收招对象 [%d]" % fps)
	if strikes.size() == 1:
		var strike: Node2D = strikes.front()
		check(strike.definition.tracks.size() == 3 and strike.life_ms < 1000, "收招三层移除等待帧 [%d]" % fps)
		strike.call("advance", 0.4)
		check(hits.size() == 1 and hits.front().ends_with("/bloodyrave.atk"), "正前方180px实靶只命中一次 [%d] %s" % [fps, hits])
	check(control.get("_inhale_audio") == -1, "斩击后吸附音停止")
	reset()
	start_frenzy(fps)
	cast("bloodyrave")
	advance(0.7, fps)
	control.call("finish")
	advance(1.0, fps)
	check(objects_by_id(20041).is_empty() and control.get("_inhale_audio") == -1, "中断不生成斩击、不遗留吸附声 [%d]" % fps)
	dummy.free()
	reset()

func any_layer_visible() -> bool:
	for layers: Dictionary in player._equip_layer_sprites.values():
		for sprite: Sprite2D in layers.values():
			if is_instance_valid(sprite) and sprite.visible:
				return true
	return false

## 神迹新生：待沙包完全显形，距离约 180，V 致命血陨 4 Hit，Alt 鲜血暴掠 2 Hit。
func replay_blood(holder: Node2D, fps: int, fatal: bool, mirror: bool) -> void:
	reset()
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	player.position.x = 550
	var facing := -1.0 if mirror else 1.0
	var anchor := player.position + Vector2(180 * facing, 47)
	dummy.position = anchor
	var camera := Camera2D.new()
	holder.add_child(camera)
	camera.make_current()
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", "")).get_file()))
	await physics_frame
	await process_frame
	player.playable.facing_right = not mirror
	player.animated_sprite.flip_h = mirror
	cast("swordman_fatalblood" if fatal else "swordman_bloodsnatch")
	var apex := 0.0
	var flashed := false
	var burst := false
	for tick in fps * 4:
		clear_player_hitstop()
		player.call("_process", 1.0 / fps)
		apex = maxf(apex, player.jump_z)
		if is_instance_valid(control._blood_tint):
			var shake: CombatCamera = camera.get_node_or_null("CombatCamera")
			flashed = is_instance_valid(shake) and shake.amplitude == (10 if fatal else 5) and (
				is_instance_valid(control._blood_border) if fatal else control._blood_white)
		for obj in objects_by_id(24370):
			if obj.definition.subtype == 233:
				burst = absf(obj.global_position.x - (550 + 200 * facing)) < 1.0
				obj.call("advance", 1.0 / fps)
	var label := "fatal=%s fps=%s mirror=%s hits=%s apex=%.2f x=%.2f" % [
		fatal, fps, mirror, hits, apex, player.position.x]
	print(label)
	check(flashed and not is_instance_valid(control._blood_tint), "终结震屏和清理 " + label)
	check(dummy.position.is_equal_approx(anchor) and player.jump_z == 0.0 and not control.active, "收招 " + label)
	if fatal:
		check(hits == ["fatalblood1hit.atk", "fatalblood2hit.atk", "fatalblood3hit.atk", "fatalblood4hit.atk"],
			"致命血陨三刀四次判定 " + label)
		check(dummy.ailments.active.has("bleeding") and absf(player.position.x - 550 - 101 * facing) < 1.0, "出血与前冲 " + label)
	else:
		check(hits == ["bloodsnatch.atk", "bloodsnatch.atk"] and burst, "鲜血暴掠抓取和落地 " + label)
		check(apex > 117 and apex <= 120 and absf(player.position.x - 550 - 100 * facing) < 1.0, "腾空轨迹 " + label)
	camera.free()
	dummy.free()
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	reset()

func replay_blood_interrupt(holder: Node2D, fps: int) -> void:
	reset()
	var enemies: Array[Goblin] = []
	for index in 2:
		var actor: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(actor)
		actor.position = player.position + Vector2(310, 47 + index)
		actor.set_physics_process(true)
		actor.ai_state_machine.set_process(true)
		enemies.append(actor)
	cast("swordman_fatalblood")
	for tick in fps * 2:
		if phase_name() == "FATAL_HIT3":
			break
		player.call("_process", 1.0 / fps)
	check(not control._hit_confirmed and phase_name() == "FATAL_HIT3", "未命中但附近有目标时也进入终结 [%d]" % fps)
	reset()
	cast("swordman_bloodsnatch")
	for tick in fps * 2:
		if phase_name() == "BS_CATCH" and not control._hit_confirmed:
			for actor: Goblin in enemies:
				control.call("_on_hit_landed", actor.hurt_box, 0.0)
		if player.jump_z > 40:
			break
		player.call("_process", 1.0 / fps)
	check(player.jump_z > 40 and control._snatch_grabs.size() == 2, "双目标旋转离地 [%d]" % fps)
	for actor: Goblin in enemies:
		check(not actor.is_physics_processing() and not actor.ai_state_machine.is_processing(), "抓取时暂停怪物")
	control.call("finish")
	for actor: Goblin in enemies:
		check(actor.is_physics_processing() and actor.ai_state_machine.is_processing(), "中断后恢复怪物")
		actor.free()
	check(player.jump_z == 0 and control._snatch_grabs.is_empty() and objects_by_id(24370).is_empty(), "打断不生成爆炸")
	reset()

func replay_riven(holder: Node2D, fps: int, charged: bool, mirror: bool) -> void:
	reset()
	var key := PREFIX + "swordman_bloodriven.skl"
	player.position.x = 550.0 # 左右各留足 300px，不触发场地边界
	var camera := Camera2D.new()
	holder.add_child(camera)
	camera.make_current()
	var facing := -1.0 if mirror else 1.0
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	dummy.position = player.position + Vector2(180 * facing, 47)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", "")).get_file()))
	await physics_frame
	await process_frame
	player.playable.facing_right = not mirror
	player.animated_sprite.flip_h = mirror
	var hud := root.get_node("GameHUD")
	hud.call("ensure_bound", player)
	check(player.assign_hotbar_skill("skill_h", key), "绑定血魔弑天")
	if charged:
		Input.action_press("skill_h")
	hud.get_node("SkillBar").call("trigger_slot", "skill_h")
	var shake: CombatCamera = camera.get_node_or_null("CombatCamera")
	check(is_instance_valid(shake) and shake.amplitude == 1, "化身起手轻震")
	var shown: Dictionary = {}
	var restored := false
	var exploded := false
	var shaded := false
	var stun_shake := false
	var start := player.position.x
	for tick in fps * 4:
		clear_player_hitstop()
		player.call("_process", 1.0 / fps)
		var anim := animation()
		if anim == "bloodrivenchange":
			stun_shake = is_instance_valid(shake) and shake.amplitude == 4 and shake.duration_ms == 300.0
		if control.call("transformed", anim, player.animated_sprite.frame):
			check(not any_layer_visible(), "变身期间不能显示普通装扮 " + anim)
			var fx: Node2D = player._native_effect_player
			fx.call("update_at", float(control.elapsed_ms) * player._anim_speed_normal)
			for track: Dictionary in fx.tracks:
				if track.sprite.visible and str(track.definition.ani).ends_with("/" + anim + ".ani"):
					shown[anim] = true
		if anim == "bloodrivenfinish":
			restored = any_layer_visible()
			if is_instance_valid(control._br_shade) and control._br_shade.color.a > 0.58:
				shaded = is_instance_valid(shake) and shake.amplitude == 8 and shake.duration_ms == 800.0
		for obj in objects_by_id(24370):
			if obj.definition.subtype == 231:
				exploded = true
				check(is_equal_approx(obj.renderer.scale.x, 1.5 if charged else 1.0), "终爆的蓄力倍率")
				obj.call("advance", 1.0 / fps)
	Input.action_release("skill_h")
	advance(1.0, fps)
	check(stun_shake and shaded and control._br_shade == null, "变身和落地震屏，黑幕自动淡出")
	camera.free()
	var label := "bloodriven fps=%d charged=%s mirror=%s hits=%s stun=%s move=%.1f shown=%s" % [
		fps, charged, mirror, hits, dummy.is_stunned(), player.position.x - start, shown.keys()]
	print(label)
	check(dummy.is_stunned() == charged, "180px 仅蓄满眩晕 " + label)
	check(absf(player.position.x - start - facing * 300) < 1.0 and exploded, "落点 " + label)
	check(restored and shown.has("bloodrivencast") and shown.has("bloodrivenchange") and shown.has("bloodrivenjump")
		and shown.has("bloodrivencharge") == charged, "化身主图与收招装备 " + label)
	check(hits.count("bloodrivenmultihit.atk") == 4 and hits.count("bloodrivenexplosion.atk") == 1
		and hits.size() == 5, "默认攻速跃击四段和独立爆炸 " + label)
	dummy.free()
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	reset()

func replay_hellbenter(holder: Node2D, fps: int, mirror: bool) -> void:
	reset()
	var key := PREFIX + "hellbenter.skl"
	var buffs: RefCounted = player.get("_buffs")
	var base_speed := player.get_speed_bonus_percent("attack speed")
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	dummy.position = player.position + Vector2(-180 if mirror else 180, 47)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", ""))))
	await physics_frame
	await process_frame
	var hud := root.get_node("GameHUD")
	hud.call("ensure_bound", player)
	check(player.assign_hotbar_skill("skill_h", key), "绑定魔狱血刹")
	var bar := hud.get_node("SkillBar")
	bar.call("trigger_slot", "skill_h")
	advance(1.1, fps)
	check(hits.is_empty() and objects_by_id(20052).is_empty(), "召剑不得提前攻击")
	check(buffs.call("has", "hellbenter") and not control.active, "召剑后恢复自由行动")
	check(is_equal_approx(player.get_speed_bonus_percent("attack speed"), base_speed + 1.0), "首级召剑提供 1% 攻速")
	player.playable.facing_right = not mirror
	player.animated_sprite.flip_h = mirror
	var aura: Node2D = control.get("_hell_aura")
	if is_instance_valid(aura):
		aura.call("update_at", 1500.0)
		var sword: Sprite2D = aura.tracks[0].sprite
		var feet := player.position + Vector2(0, 47)
		var mark: Sprite2D = aura.tracks.back().sprite
		check(sword.global_position.distance_to(feet + Vector2(60 if mirror else -60, -80)) < 3.0, "背剑位于身后")
		check(mark.visible and mark.global_position.distance_to(feet + Vector2(0, -140)) < 4.0, "召剑印记位于头顶")
		check(sword.visible and sword.flip_h == mirror, "血剑保持显示并随角色转向")
	else:
		check(false, "召剑后必须有持久装饰")
	bar.call("trigger_slot", "skill_h")
	check(not buffs.call("has", "hellbenter") and control.get("_hell_aura") == null, "二次按键消耗召剑")
	check(is_equal_approx(player.get_speed_bonus_percent("attack speed"), base_speed), "终结还原攻速")
	var step := 1.0 / fps
	var loop_started := false
	var loop_stopped := false
	for tick in fps * 5:
		clear_player_hitstop()
		player.call("_process", step)
		for obj in objects_by_id(20052):
			obj.call("advance", step)
			if obj.definition.motion == 6:
				loop_started = loop_started or obj._loop_serial >= 0
				loop_stopped = obj.finished and obj._loop_serial == -1
		if tick == fps * 2:
			check(not control.active and hits.size() > 2 and hits.size() < 27, "终结后仍有独立多段命中")
			player.position.x += 50.0
			player.animated_sprite.flip_h = not mirror
	var label := "hellbenter fps=%d mirror=%s hits=%d" % [fps, mirror, hits.size()]
	print(label)
	check(hits.size() == 27 and hits.front() == "character/swordman/attackinfo/hellbenterfinish.atk"
		and hits.count("passiveobject/character/swordman/attackinfo/hellbenterfinish.atk") == 25
		and hits.back().ends_with("/hellbenterfinishfinal.atk"), label)
	check(loop_started and loop_stopped, "血柱循环声随对象起停")
	dummy.free()
	reset()
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	cast("hellbenter")
	advance(1.1, fps)
	buffs.call("tick", 121.0)
	check(not buffs.call("has", "hellbenter") and control.get("_hell_aura") == null, "召剑超时移除")
	cast("hellbenter")
	advance(1.1, fps)
	cast("hellbenter")
	advance(0.1, fps)
	control.call("finish")
	check(objects_by_id(20052).is_empty() and not buffs.call("has", "hellbenter"), "出刀前中断不生成血柱")
	reset()

func replay_marble(holder: Node2D, fps: int) -> void:
	reset()
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	dummy.position = player.position + Vector2(180, 47)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", "")).get_file()))
	await physics_frame
	await process_frame
	var key := PREFIX + "swordman_bloodmarble.skl"
	check(player.assign_hotbar_skill("skill_h", key), "绑定魔煞血陨")
	Input.action_press("skill_h")
	player.try_cast_skill_key(key)
	advance(1.0, fps)
	var marble: Node = control.get("_marble")
	check(is_instance_valid(marble) and not control.active, "血球创建后角色可自由行动")
	if is_instance_valid(marble):
		var origin: Vector2 = marble.origin
		player.position.x -= 60
		for tick in fps * 2:
			marble.call("_process", 1.0 / fps)
			for part in objects_by_id(24370):
				if part.definition.motion == 67:
					part.call("advance", 1.0 / fps)
		check(marble.stage == 11 and marble.origin == origin and is_equal_approx(marble.size_rate, 2.0), "满蓄力自动飞行且不跟随角色")
		check(hits.count("bloodmarbleextract.atk") == 3, "魔煞血陨 [%d] 180px 蓄力应吸取三次 %s" % [fps, hits])
		var position: Vector2 = marble.orb.global_position
		Input.action_release("skill_h")
		player.release_skill_key(key)
		clear_player_hitstop()
		player.try_cast_skill_key(key)
		check(marble.accelerated and not control.active, "再次按键加速已有血球")
		marble.call("_process", 0.001)
		check(marble.orb.global_position.distance_to(position) < 1.0, "血球加速不瞬移")
		for tick in fps * 2:
			if marble.is_queued_for_deletion():
				break
			marble.call("_process", 1.0 / fps)
		check(marble.stage == 13, "血球落地后转入终爆")
		for part in objects_by_id(24370):
			if part.definition.motion == 4:
				part.call("advance", 1.2)
		check(hits.count("bloodmarbleexplosion.atk") == 1, "终爆只打一次 %s" % [hits])
		marble.free()
	Input.action_release("skill_h")
	reset()
	cast("swordman_bloodmarble")
	advance(1.0, fps)
	marble = control.get("_marble")
	check(is_instance_valid(marble) and marble.stage == 11 and is_equal_approx(marble.size_rate, 1.0), "点按直接发射小血球")
	if is_instance_valid(marble):
		marble.free()
	dummy.free()
	reset()

func replay_hand(holder: Node2D, fps: int) -> void:
	reset()
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", ""))))
	for dx in [40, 180]:
		dummy.position = player.position + Vector2(dx, 47)
		var original := dummy.position
		await physics_frame
		await process_frame
		for slug: String in ["grabblastblood", "grabblastbloodex"]:
			reset()
			hits.clear()
			cast(slug)
			var id := 20017 if slug == "grabblastblood" else 20115
			for tick in fps * 2:
				clear_player_hitstop()
				player.call("_process", 1.0 / fps)
				for part in objects_by_id(id):
					part.call("advance", 1.0 / fps)
			var expected := ["character/swordman/attackinfo/" + slug + ".atk", "passiveobject/character/swordman/attackinfo/" + slug + ".atk"] if dx == 40 else []
			check(hits == expected, "%s [%d] 距离%d 抓取与喷发 %s" % [slug, fps, dx, hits])
			check(objects_by_id(id).size() == (1 if dx == 40 else 0), "%s 命中才生成喷发" % slug)
			check(dummy.position == original and not control.active, "%s 静态沙包不移位，收招完成" % slug)
	dummy.free()
	reset()

func replay_blast(holder: Node2D, fps: int) -> void:
	reset()
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	var hits: Array[String] = []
	dummy.hurt_box.damage_received.connect(func(_damage: float, _kb: Vector2) -> void:
		hits.append(str(dummy.hurt_box.current_hit_feedback.get("source_atk", "")).get_file()))
	var levels: Dictionary = player.config.passive_levels
	var old_tp: int = int(levels.bloodblastexp)
	for distance in [0, 100, 180]:
		dummy.position = player.position + Vector2(distance, 47)
		await physics_frame
		await process_frame
		for tp in [0, 1]:
			reset()
			hits.clear()
			levels.bloodblastexp = tp
			if distance == 100 and tp == 1:
				cast("sacrifice")
				advance(0.3, fps)
			cast("bloodblast")
			for id in [20031, 20009, 20010]:
				var parts := objects_by_id(id)
				check(parts.size() == 1, "怒气爆发生成对象 %d" % id)
				for part in parts:
					if distance == 100 and tp == 1:
						var bonus: Callable = part.get("hit_box").target_multiplier
						check(bonus.is_valid() and is_equal_approx(bonus.call(dummy.hurt_box, {}), 1.0), "未出血目标不加伤")
						dummy.ailments.apply("bleeding", 1, 1000, 0.0, player, null)
						check(bonus.is_valid() and is_equal_approx(bonus.call(dummy.hurt_box, {}), 1.05), "首级嗜血仅对出血目标增加5%")
						dummy.ailments.clear()
					for frame in fps * 3:
						part.call("advance", 1.0 / fps)
			var expected: int = (4 + tp) * (2 if distance == 0 else 1) if distance < 180 else 0
			check(hits.size() == expected, "怒气爆发 [%d] 距离%d 强化%d 应命中%d次 %s" % [fps, distance, tp, expected, hits])
			clear_player_hitstop()
			advance(1.5, fps)
			check(not control.active, "怒气爆发收招")
	levels.bloodblastexp = old_tp
	dummy.position = player.position + Vector2(0, 47)
	await physics_frame
	await process_frame
	var key := PREFIX + "bloodblastex.skl"
	check(player.assign_hotbar_skill("skill_h", key), "绑定血气爆发")
	for held in [false, true]:
		reset()
		hits.clear()
		if held:
			Input.action_press("skill_h")
		cast("bloodblastex")
		var sound_times: Array[int] = []
		for core in objects_by_id(20102):
			for track: Dictionary in core.definition.tracks:
				var ms := int(track.start_ms)
				for frame: Dictionary in track.frames:
					if "P_BLOODEXP" in frame.sounds:
						sound_times.append(ms)
						check(not track.get("loop", false), "血气爆发起爆声不能随血柱循环")
					ms += int(frame.delay)
		check(sound_times == [1000], "保留血气爆发首张图之前的原帧声音")
		var observed: Array[int] = []
		for second in 5:
			for frame in fps:
				clear_player_hitstop()
				player.call("_process", 1.0 / fps)
			observed.append(hits.size())
		Input.action_release("skill_h")
		clear_player_hitstop()
		advance(0.1, fps)
		var expected := [1, 8, 11, 14, 18] if held else [1, 8, 9, 9, 9]
		check(observed == expected, "血气爆发 [%d] 长按%s 各秒累计 %s" % [fps, held, observed])
		check(not control.active and control._burst_parts.is_empty(), "血气爆发结束清理")
	reset()
	hits.clear()
	cast("bloodblastex")
	advance(0.5, fps)
	clear_player_hitstop()
	control.call("finish")
	advance(2.0, fps)
	check(hits.size() == 1 and control._burst_parts.is_empty(), "血气爆发打断不继续喷发")
	dummy.free()
	reset()

func replay_buffs(fps: int) -> void:
	reset()
	var hp_max: float = player.stats.hp_max
	player.stats.hp_max = 1000.0
	player.stats.hp = 1000.0
	var attack: float = player.stats.attack
	var attrs: Dictionary = player.get_attrs()
	var speed: float = player.get_speed_bonus_percent("attack speed")
	var buffs: RefCounted = player.get("_buffs")
	cast("sacrifice")
	check(phase_name() == "BSAC_CAST" and animation() == "staysacrifice", "嗜血起手 [%d]" % fps)
	advance(0.3, fps)
	check(buffs.call("remaining_ms", "sacrifice") > 599600 and not control.get("active"), "嗜血短施放后立即自由行动，持续十分钟 [%d]" % fps)
	var aura: Node2D = control.get("_sacrifice_aura")
	check(is_instance_valid(aura) and not aura.get("tracks").is_empty(), "嗜血收招后保留血滴 [%d]" % fps)
	check(is_equal_approx(player.stats.hp, 800.0) and is_equal_approx(player.stats.attack, attack), "嗜血扣20%%，不加全局攻击 [%d]" % fps)
	check(player.assign_hotbar_skill("skill_h", PREFIX + "sacrifice.skl"), "绑定嗜血")
	Input.action_press("skill_h")
	cast("sacrifice")
	advance(1.0, fps)
	Input.action_release("skill_h")
	advance(0.2, fps)
	check(aura.is_queued_for_deletion() and control.get("_sacrifice_aura") != aura, "嗜血刷新只保留新血滴 [%d]" % fps)
	check(absf(player.stats.hp - 450.0) < 0.1, "长按一秒后松键停止扣血 [%d]" % fps)
	reset()
	player.stats.hp = 40.0
	cast("swordman_sacrifice")
	check(not control.get("active") and player.stats.hp == 40.0, "血气分流低于5%%拒绝 [%d]" % fps)
	cast("sacrifice")
	advance(0.4, fps)
	check(player.stats.hp == 1.0 and buffs.call("has", "sacrifice"), "嗜血低血量留1HP [%d]" % fps)
	reset()
	var passive: int = int(player.config.passive_levels.bloodyvigorous)
	player.config.passive_levels.bloodyvigorous = 0
	cast("swordman_sacrifice")
	advance(1.0, fps)
	check(is_equal_approx(player.get_speed_bonus_percent("attack speed"), speed), "无血气旺盛时分流不加速 [%d]" % fps)
	player.config.passive_levels.bloodyvigorous = passive
	reset()
	cast("swordman_sacrifice")
	advance(1.0, fps)
	check(player.stats.hp == 950.0 and is_equal_approx(player.stats.attack, attack + 22.0), "分流自施放扣5%%，首级力量+22 [%d]" % fps)
	var material: ShaderMaterial = control.get("_share_material")
	check(material != null and is_equal_approx(material.get_shader_parameter("strength"), 160.0 / 255.0), "分流红光已渐亮 [%d]" % fps)
	player.call("_rebuild_equip_nodes")
	var applied := 0
	for layers: Dictionary in player._equip_layer_sprites.values():
		for layer: Sprite2D in layers.values():
			if layer.material == material:
				applied += 1
	check(applied > 0 and material != null, "换装后新图层保留分流红光 [%d]" % fps)
	cast("reckless")
	var cutin: Node2D = control.get("_reckless_cutin")
	check(is_instance_valid(cutin) and cutin.get("life_ms") == 1028.0, "暴走立绘使用原生19帧时长 [%d]" % fps)
	if is_instance_valid(cutin):
		cutin.call("update_at", 300.0)
		var sprite: Sprite2D = cutin.get("renderer").get("tracks")[0].sprite
		check(sprite.texture != null and sprite.get_meta("native_layer") < 0 and is_equal_approx(sprite.global_position.x, player.global_position.x), "立绘位于人物后方且横向对齐 [%d]" % fps)
		cutin.call("update_at", 1028.0)
		check(cutin.is_queued_for_deletion(), "立绘原时长结束后清除 [%d]" % fps)
	advance(1.5, fps)
	check(is_equal_approx(player.stats.attack, attack + 77.0), "首级暴走和分流独立相加 [%d]" % fps)
	for hit in 6:
		control.call("on_damaged")
	check(is_equal_approx(player.stats.attack, attack + 87.0), "暴走受击五层封顶 [%d]" % fps)
	buffs.call("tick", 15.1)
	check(is_equal_approx(player.stats.attack, attack + 77.0), "受击层独立到期 [%d]" % fps)
	buffs.call("tick", 600.0)
	check(control.get("_share_material") == null and control.get("_sacrifice_aura") == null, "增益移除时清除外观 [%d]" % fps)
	check(is_equal_approx(player.stats.attack, attack) and is_equal_approx(player.get_speed_bonus_percent("attack speed"), speed), "增益到期恢复 [%d]" % fps)
	var saved: Variant = player.config.get("skill_levels")
	player.config.skill_levels = {"reckless": 20, "swordman_sacrifice": 20}
	for slug: String in ["swordman_sacrifice", "swordman_sacrifice", "reckless"]:
		cast(slug)
		advance(1.5, fps)
	check(is_equal_approx(player.stats.attack, attack + 677.0) and is_equal_approx(player.get_speed_bonus_percent("attack speed"), speed + 35.0), "道场20级力量231+446，攻速20+15，刷新不叠加 [%d]" % fps)
	check(player.get_attrs()["magical attack"] == attrs["magical attack"] - 139.0, "20级暴走智力降低139 [%d]" % fps)
	if saved == null:
		player.config.erase("skill_levels")
	else:
		player.config.skill_levels = saved
	player.set_growtype(1)
	check(is_equal_approx(player.stats.attack, attack) and is_equal_approx(player.get_speed_bonus_percent("attack speed"), speed), "转职移除双增益 [%d]" % fps)
	player.set_growtype(3)
	player.stats.hp_max = hp_max
	reset()

func replay_survival(fps: int) -> void:
	reset()
	var old_max: float = player.stats.hp_max
	var baseline: Dictionary = player.get_attrs()
	var base_attack: float = player.stats.attack
	var buffs: RefCounted = player.get("_buffs")
	var levels: Variant = player.config.get("skill_levels")
	var tp: Variant = player.config.passive_levels.get("diehardex")
	player.config.skill_levels = {"diehard": 20}
	player.config.passive_levels.diehardex = 0
	player.stats.hp_max = 20583.0
	player.stats.hp = 9240.0
	var heal := PREFIX + "diehard.skl"
	check(not player.is_skill_hotbar_enabled(heal), "高血量死亡抗拒灰显 [%d]" % fps)
	cast("diehard")
	check(not control.active and not buffs.call("has", "diehard"), "高血量拒绝死亡抗拒 [%d]" % fps)
	player.stats.hp = 948.0
	check(player.is_skill_hotbar_enabled(heal), "低血量允许死亡抗拒 [%d]" % fps)
	cast("diehard")
	advance(0.1, fps)
	check(control.active and player.stats.hp == 948.0, "死亡抗拒读条时不提前回血 [%d]" % fps)
	advance(0.95, fps)
	check(not control.active and player.stats.hp > 948.0 and player.stats.hp < 9240.0, "死亡抗拒分段回血且提前恢复行动 [%d]" % fps)
	check(is_instance_valid(control.survival._green) and control.survival._audio >= 0, "死亡抗拒绿球和专用循环音 [%d]" % fps)
	advance(2.2, fps)
	check(player.stats.hp == 9240.0 and control.survival._audio == -1, "实机20级回血8292后停止循环音 [%d]" % fps)
	check(buffs.call("remaining_ms", "diehard") > 38000.0 and player.get_attrs()["hit recovery"] == baseline["hit recovery"] + 746, "死亡抗拒回血后保留硬直增益 [%d]" % fps)
	check(player.get_attrs()["equipment physical defense"] == 15696.0 and player.stats.attack == base_attack, "未强化只增加装备物防和硬直 [%d]" % fps)
	reset()
	player.stats.hp_max = 10000.0
	player.stats.hp = 2800.0
	player.config.passive_levels.diehardex = 1
	player.config.skill_levels.diehard = 1
	check(player.is_skill_hotbar_enabled(heal), "一级强化门槛28%")
	cast("diehard")
	advance(3.3, fps)
	check(player.stats.hp == 3354.0 and player.stats.attack == base_attack + 37.0, "一级强化恢复和力量各增加10%")
	reset()
	player.stats.hp_max = 20583.0
	player.stats.hp = 9240.0
	cast("defaneblood")
	check(not control.active and buffs.call("has", "defaneblood") and player.stats.hp == 9240.0, "狂气涌动不锁动作不抬血 [%d]" % fps)
	cast("sacrifice")
	advance(0.5, fps)
	check(player.stats.hp == 9056.0, "道场44%%护血线限制嗜血 [%d]" % fps)
	reset()
	cast("defaneblood")
	player.call("_on_damage_received", 20000.0, Vector2.ZERO)
	check(player.stats.hp == 10291.0 and is_instance_valid(control.survival._impact), "满血狂气涌动拦截致命伤害并触发前景 [%d]" % fps)
	check(player.get_attrs()["all status resistance"] == 1000.0, "触线后异常抗性生效")
	clear_player_hitstop()
	player.call("_change_state", player.State.Stay)
	player.call("_on_damage_received", 100.0, Vector2.ZERO, {"ignore_die_hard": true})
	check(player.stats.hp == 10191.0, "忽略死亡抗拒标记穿透保护")
	clear_player_hitstop()
	reset()
	player.stats.hp_max = 1000.0
	player.stats.hp = 700.0
	start_frenzy(fps)
	advance(2.0, fps)
	cast("defaneblood")
	advance(8.5, fps)
	check(player.stats.hp == 480.0 and buffs.call("has", "frenzy"), "狂气涌动生效时阻止狂暴维护扣到保护线以下")
	advance(2.0, fps)
	check(not buffs.call("has", "defaneblood") and control.survival._aura == null, "十秒后清除护血线和外观")
	advance(8.0, fps)
	check(player.stats.hp == 405.0, "保护结束后狂暴重新按周期扣血")
	if levels == null:
		player.config.erase("skill_levels")
	else:
		player.config.skill_levels = levels
	if tp == null:
		player.config.passive_levels.erase("diehardex")
	else:
		player.config.passive_levels.diehardex = tp
	player.stats.hp_max = old_max
	reset()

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
		replay_blood_interrupt(holder, fps)
		for fatal in [false, true]:
			await replay_blood(holder, fps, fatal, false)
			await replay_blood(holder, fps, fatal, true)
		for charged in [false, true]:
			await replay_riven(holder, fps, charged, false)
			await replay_riven(holder, fps, charged, true)
		await replay_hellbenter(holder, fps, false)
		await replay_hellbenter(holder, fps, true)
		await replay_marble(holder, fps)
		await replay_hand(holder, fps)
		await replay_blast(holder, fps)
		await replay_rave(holder, fps)
		for sword: bool in [false, true]:
			await replay_sandbag(holder, fps, false, false, sword)
			await replay_sandbag(holder, fps, true, false, sword)
			await replay_sandbag(holder, fps, false, true, sword)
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
		start_frenzy(fps)
		Input.action_press("right")
		Input.action_press("up")
		player.stats.hp = 2000.0
		var start_y := player.position.y
		cast("outragebreak")
		check(is_equal_approx(player.stats.hp, 1140.0), "起手按地下城首级扣860HP [%d]" % fps)
		check(phase_name() == "OUTRAGE_READY" and animation() == "outragebreakready", "崩山裂地斩起手 [%d]" % fps)
		var guard2 := 0
		while phase_name() != "OUTRAGE_LEAP" and bool(control.get("active")) and guard2 < 300:
			player.call("_process", 1.0 / float(fps))
			guard2 += 1
		Input.action_release("up")
		var leap_start: float = player.position.x
		check(phase_name() == "OUTRAGE_LEAP" and animation() == "outragebreakslash", "起手接跃击 [%d]" % fps)
		advance(0.35, fps)
		check(player.jump_z > 100.0, "跃击腾空（jump_z=%.1f）[%d]" % [player.jump_z, fps])
		var guard3 := 0
		while player.jump_z > 0.0 and guard3 < 200:
			player.call("_process", 1.0 / float(fps))
			guard3 += 1
		Input.action_release("right")
		check(absf(player.position.y - start_y + 100.0) < 0.1, "起跳锁定向上偏移100 [%d]" % fps)
		var leap_distance: float = player.position.x - leap_start
		check(leap_distance > 350.0 and leap_distance < 450.0, "按住前方向跃击约 400px（实测 %.1f）[%d]" % [leap_distance, fps])
		var guard4 := 0
		while bool(control.get("active")) and guard4 < 400:
			player.call("_process", 1.0 / float(fps))
			guard4 += 1
		check(not bool(control.get("active")) and not player.is_jumping, "跃击落地收招 [%d]" % fps)
		var cracks := objects_by_id(20043)
		var eruptions := objects_by_id(20044)
		check(cracks.size() == 1 and eruptions.size() == 1, "落地生成裂地及喷发各一次 [%d]" % fps)
		if eruptions.size() == 1:
			var eruption: Node2D = eruptions[0]
			check(absf(eruption.global_position.y - start_y + 53.0) < 0.1, "喷发跟随新落点 [%d]" % fps)
			eruption.set_process(false)
			var target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
			holder.add_child(target)
			target.position = eruption.global_position - Vector2(0, 47)
			target.set_process(false)
			target.set_physics_process(false)
			target.ai_state_machine.set_process(false)
			target.stats.hp = 100000
			await physics_frame
			var pulses: Array = []
			eruption.struck.connect(func(enemy: Node) -> void: pulses.append(enemy))
			eruption.call("advance", 0.499)
			check(pulses.is_empty(), "喷发未到500ms不命中 [%d]" % fps)
			eruption.call("advance", 0.760)
			check(pulses.size() == 6, "喷发长帧补判六次，实际%d [%d]" % [pulses.size(), fps])
			target.free()

		# 结束模拟方向键所在的输入帧，避免后续待机被识别成连续双击冲刺。
		await process_frame
		reset()
		start_frenzy(fps)
		cast("bloodsword")
		check(phase_name() == "SWORD_MAKE", "血气之刃凝剑 [%d]" % fps)
		advance(1.8, fps)
		check(objects_by_id(20066).size() == 1 and not bool(control.get("active")), "血气之刃空挥只爆炸一次并收招 [%d]" % fps)
		reset()
		start_frenzy(fps)
		cast("bloodsword")
		for tick in fps * 2:
			if phase_name() == "SWORD_CHARGE":
				break
			player.call("_process", 1.0 / float(fps))
		check(phase_name() == "SWORD_CHARGE" and objects_by_id(20066).is_empty(), "突刺尚未命中不提前引爆 [%d]" % fps)
		control.call("_on_hit_landed", null, 1.0)
		advance(1.0 / float(fps), fps)
		check(objects_by_id(20066).size() == 1 and not bool(control.get("active")), "血气之刃命中立即引爆收招 [%d]" % fps)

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

		replay_buffs(fps)
		replay_survival(fps)

		# 2k) 血之狂暴：源水平伸手，开启扣220HP、每10s扣75HP，持续开关。
		reset()
		var original_hp_max: float = player.stats.hp_max
		player.stats.hp_max = 1000.0
		player.stats.hp = 1000.0
		var fhp0: float = player.stats.hp
		cast("frenzy")
		check(phase_name() == "FRENZY_CAST" and animation() == "basic_throw2", "血之狂暴从源水平伸手动作起手 [%d]" % fps)
		check(int(player.anim_frame_seq.get(animation(), [0])[0]) == 165, "狂暴施法首帧是 Throw2 的165而非 Frenzy1 的188 [%d]" % fps)
		check(is_equal_approx(fhp0 - player.stats.hp, 220.0), "血之狂暴开启扣源首级220HP [%d]" % fps)
		var g25 := 0
		while bool(control.get("active")) and g25 < 400:
			player.call("_process", 1.0 / float(fps))
			g25 += 1
		var buffs2: RefCounted = player.get("_buffs")
		check(buffs2.call("has", "frenzy"), "血之狂暴增益已挂上 [%d]" % fps)
		var frenzy_key: String = PREFIX + "frenzy.skl"
		var frenzy_skill: SkillData = player.call("_build_skill_data", frenzy_key)
		var manager: Node = root.get_node("SkillManager")
		check(is_zero_approx(frenzy_skill.cooldown) and not manager.call("is_on_cooldown", frenzy_key), "血之狂暴开启后无冷却 [%d]" % fps)
		var hp_after_cast: float = player.stats.hp
		advance(2.0, fps)
		check(is_equal_approx(player.stats.hp, hp_after_cast), "狂暴维护不把每10s扣血摊成每秒扣血 [%d]" % fps)
		advance(7.8, fps)
		check(is_equal_approx(player.stats.hp, hp_after_cast), "狂暴首个维护周期未满时不扣血 [%d]" % fps)
		advance(0.3, fps)
		check(buffs2.call("has", "frenzy"), "血之狂暴超过 10s 仍保持开启 [%d]" % fps)
		check(is_equal_approx(hp_after_cast - player.stats.hp, 75.0), "首个10s维护周期扣源首级75HP [%d]" % fps)
		advance(10.0, fps)
		check(is_equal_approx(hp_after_cast - player.stats.hp, 150.0), "第二个维护周期再次扣75HP [%d]" % fps)
		player.stats.mp = 0.0
		var off_hp: float = player.stats.hp
		cast("frenzy")
		check(not buffs2.call("has", "frenzy") and not bool(control.get("active")), "复按主动关闭血之狂暴 [%d]" % fps)
		check(is_zero_approx(player.stats.mp) and not manager.call("is_on_cooldown", frenzy_key), "零MP可关闭且无冷却 [%d]" % fps)
		check(is_equal_approx(player.stats.hp, off_hp), "关闭不重复消耗开启220HP [%d]" % fps)
		var hp_after_off: float = player.stats.hp
		advance(10.1, fps)
		check(is_equal_approx(hp_after_off, player.stats.hp), "主动关闭后停止周期扣血 [%d]" % fps)
		reset()
		player.stats.hp = 100.0
		cast("frenzy")
		check(is_equal_approx(player.stats.hp, 1.0), "低HP开启沿用项目最低1HP规则 [%d]" % fps)
		advance(11.5, fps)
		check(not buffs2.call("has", "frenzy"), "已经保底时首个维护周期关闭 [%d]" % fps)
		reset()
		player.stats.hp = 220.0 + 75.0 + 2.0
		start_frenzy(fps)
		buffs2.call("tick", 10.0)
		check(player.stats.hp == 2.0 and buffs2.call("has", "frenzy"), "还可支付的低血量保留狂暴 [%d]" % fps)
		buffs2.call("tick", 10.0)
		check(player.stats.hp == 1.0 and not buffs2.call("has", "frenzy"), "维护耗尽自动关闭并保留1HP [%d]" % fps)
		check(not player.get("_frenzy_normal").call("enabled"), "自动关闭后恢复普通攻击 [%d]" % fps)
		player.stats.hp = player.stats.hp_max
		for key: String in preload("res://main/player/GhostKnight_male/BerserkerSkills.gd").FRENZY_REQUIRED:
			check(not player.is_skill_hotbar_enabled(key), "回血后依赖技能仍灰显 " + key)
			player.try_cast_skill_key(key)
			check(not control.get("active") and player.current_state == player.State.Stay, "未重新开启前不可施放 " + key)
		start_frenzy(fps)
		reset()
		player.stats.hp_max = original_hp_max
		player.stats.hp = original_hp_max
		buffs2.call("apply", "frenzy", 0.0, 1.0, 0.0, frenzy_key, true)
		player.set_growtype(1)
		check(not buffs2.call("has", "frenzy"), "换转职清除永久狂暴 [%d]" % fps)
		player.set_growtype(3)
		buffs2.call("apply", "frenzy", 0.0, 1.0, 0.0, frenzy_key, true)
		player.call("_change_state", player.State.Dead)
		check(not buffs2.call("has", "frenzy"), "死亡清除永久狂暴 [%d]" % fps)
		reset()

		# 2l) 嗜魂封魔斩：需要血之狂暴；把前方目标吸到近身
		reset()
		cast("bloodyrave")
		check(not bool(control.get("active")), "没有血之狂暴时拒绝嗜魂封魔斩 [%d]" % fps)

		var dummy := Node2D.new()
		dummy.position = player.position + Vector2(120, 0)
		dummy.add_to_group("enemy")
		holder.add_child(dummy)
		var far_y := Node2D.new()
		far_y.position = player.position + Vector2(100, 1000)
		far_y.add_to_group("enemy")
		holder.add_child(far_y)
		var sandbag := Node2D.new()
		sandbag.position = player.position + Vector2(100, 0)
		sandbag.add_to_group("enemy")
		sandbag.add_to_group("training_targets")
		holder.add_child(sandbag)
		var far_y_start: Vector2 = far_y.position
		var sandbag_start: Vector2 = sandbag.position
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
		check(far_y.position.is_equal_approx(far_y_start), "嗜魂封魔斩不跨纵向范围吸附 [%d]" % fps)
		check(sandbag.position.is_equal_approx(sandbag_start), "嗜魂封魔斩不移动训练沙包 [%d]" % fps)
		dummy.free()
		far_y.free()
		sandbag.free()

		# 2m) 浴血之怒：10% HP 门槛 / 消耗
		reset()
		var boom_hp: float = player.stats.hp
		var boom_target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(boom_target)
		boom_target.position = player.position + Vector2(120, 0)
		boom_target.set_process(false)
		boom_target.set_physics_process(false)
		boom_target.ai_state_machine.set_process(false)
		boom_target.stats.hp = 100000.0
		var boom_hits: Array = []
		boom_target.damage_taken.connect(func(amount: float, _source) -> void: boom_hits.append(amount))
		await physics_frame
		cast("swordman_bloodboom")
		check(phase_name() == "BOOM_CAST" and animation() == "bloodboom", "浴血之怒起手 [%d]" % fps)
		check(not bool(control.get("_boom_spawned")), "浴血之怒起手不提前生成爆炸 [%d]" % fps)
		var spawn_guard := 0
		while bool(control.get("active")) and not bool(control.get("_boom_spawned")) and spawn_guard < 500:
			player.call("_process", 1.0 / float(fps))
			spawn_guard += 1
		check(bool(control.get("_boom_spawned")), "浴血之怒身体 flag1 生成原生爆炸 [%d]" % fps)
		var floor_obj: Node2D = null
		var boom_object: Node2D = null
		for child in player.get_children():
			var script: Script = child.get_script()
			if script != null and str(script.resource_path).ends_with("SkillObject.gd"):
				floor_obj = child
			if script != null and str(script.resource_path).ends_with("MaleNativeAttackObject.gd"):
				boom_object = child
		check(floor_obj != null and (floor_obj.get("tracks") as Array).size() > 0, "浴血之怒生成世界地面对象 [%d]" % fps)
		check(boom_object != null, "浴血之怒生成 24370 原生攻击盒对象 [%d]" % fps)
		if boom_object != null:
			boom_object.set_process(false)
			for i in fps:
				if bool(boom_object.get("finished")):
					break
				boom_object.call("advance", 1.0 / float(fps))
				clear_player_hitstop()
		check(boom_hits.size() == 1, "浴血之怒原生对象命中一次（实际 %d）[%d]" % [boom_hits.size(), fps])
		boom_target.free()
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

	# 玩家离树（如原地换角色）必须恢复吸附目标，不能只释放 SkillGrab 的目标。
	var exit_target: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(exit_target)
	exit_target.position = player.position + Vector2(100, 0)
	var exit_physics: bool = exit_target.is_physics_processing()
	var exit_ai: bool = exit_target.ai_state_machine.is_processing()
	var exit_buffs: RefCounted = player.get("_buffs")
	exit_buffs.call("apply", "frenzy", 0.0, 1.0, 0.0, PREFIX + "frenzy.skl", true)
	cast("bloodyrave")
	check(not exit_target.is_physics_processing(), "离树测试已吸附目标")
	holder.remove_child(player)
	check(exit_target.is_physics_processing() == exit_physics and exit_target.ai_state_machine.is_processing() == exit_ai, "玩家离树恢复吸附目标 physics/AI")
	check(not exit_buffs.call("has", "frenzy"), "玩家离树（换角色）清除永久狂暴")
	holder.add_child(player)
	reset()
	exit_target.free()

	print("BERSERKER CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
