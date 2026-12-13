extends SceneTree
## 鬼泣控制器门禁：幽魂降临·布雷德（方向偏移 + 腾空 + 斩击 + 落地）。
## 判据：SOULBENDER CONTROL DONE fail=0。

const PREFIX: String = "skill/swordman/"
const NativeAttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")

class AudioProbe extends BasePlayerCharacter:
	var captured: Array[String] = []
	func _emit_skill_audio_id(id: String, _source_root: String = "") -> void:
		captured.append(id)
	func _process(_delta: float) -> void:
		pass

var fails: int = 0
var player: BasePlayerCharacter
var control: RefCounted
var _fps: int = 60
var _targets: Array[Node2D] = []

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
	control.call("_end_kalla")
	control.call("clear_flames")
	for target: Node2D in _targets:
		if is_instance_valid(target):
			target.free()
	_targets.clear()
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	player.jump_z = 0.0
	player.is_jumping = false
	player.animated_sprite.position.y = 0.0
	if is_instance_valid(player.visual_root):
		player.visual_root.position.y = 0.0
	player.position = Vector2(300, 350)
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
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
		tick(1.0 / float(_fps))
		guard += 1

func poll_done(limit: int = 600) -> void:
	var guard := 0
	while (bool(control.get("active")) or player.is_jumping) and guard < limit:
		tick(1.0 / float(_fps))
		guard += 1

func press(action: String) -> void:
	await process_frame
	advance(1.0 / float(_fps), _fps)  # 只隔离同帧触发，不用固定80ms吞掉高攻速接段。
	Input.action_press(action)
	tick(1.0 / float(_fps))
	Input.action_release(action)
	await process_frame

func advance(seconds: float, fps: int) -> void:
	var remaining: float = seconds
	while remaining > 0.0000001:
		var step: float = minf(remaining, 1.0 / float(fps))
		tick(step)
		remaining -= step

func tick(delta: float) -> void:
	player.call("_process", delta)
	# 独立对象不再依赖控制器active：手动时钟门禁必须同时推进它们。
	for child: Node in player.get_children():
		var script: Script = child.get_script()
		if script != null and str(script.resource_path).ends_with("MaleNativeAttackObject.gd"):
			child.set_process(false)
			child.call("advance", delta)

func target_at(point: Vector2) -> HurtBox:
	var actor := Node2D.new()
	root.add_child(actor)
	actor.position = point
	actor.add_to_group("enemy")
	_targets.append(actor)
	var hurt := HurtBox.new()
	hurt.owner_stats = BaseStats.new()
	hurt.owner_stats.hp = 1000000.0
	hurt.owner_stats.hp_max = 1000000.0
	hurt.invincible_time = 0.0
	hurt.collision_layer = CombatLayers.ENEMY_HURT
	hurt.collision_mask = CombatLayers.PLAYER_ATTACK
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(30.0, 30.0)
	shape.shape = rectangle
	hurt.add_child(shape)
	actor.add_child(hurt)
	hurt.damage_received.connect(func(damage: float, _knockback: Vector2) -> void: hurt.owner_stats.hp -= damage)
	return hurt

func native_objects() -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in player.get_children():
		var script: Script = child.get_script()
		if script != null and str(script.resource_path).ends_with("MaleNativeAttackObject.gd") and not child.is_queued_for_deletion():
			result.append(child)
	return result

func check_dark_slash(fps: int) -> void:
	for facing: float in [1.0, -1.0]:
		reset()
		player.playable.facing_right = facing > 0
		player.animated_sprite.flip_h = facing < 0
		var actor := load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate() as BaseEnemy
		root.add_child(actor)
		_targets.append(actor)
		actor.position = player.position + Vector2(180 * facing, 47)
		var hits: Array[float] = []
		actor.hurt_box.damage_received.connect(func(n: float, _kb: Vector2) -> void: hits.append(n))
		await physics_frame
		cast("mingyanjian")
		check(phase_name() == "DARK_READY", "冥炎剑独立起手")
		poll_done()
		check(not player.skill_playing and hits.size() == 4, "冥炎剑近身四击 %d 帧 朝向 %d 实收 %s" % [fps, facing, hits])
		for damage: float in hits:
			check(is_equal_approx(damage, player.stats.attack * 18.63), "冥炎剑四段共用地下城等级一倍率")
	var buffs: RefCounted = player.get("_buffs")
	var fields: Dictionary = control.get("fields")
	cast("ghost/hero")
	poll_done()
	check(buffs.has("hero_khazan") and control.hero_attack() == 110.0, "空阵诏令默认卡赞")
	cast("saya")
	poll_done()
	cast("epidemicrasa")
	poll_done()
	cast("ghost/hero")
	poll_done()
	check(buffs.has("hero_saya") and not fields[PREFIX + "saya.skl"].active and fields[PREFIX + "epidemicrasa.skl"].active,
		"诏令只吸收优先级更高的萨亚")
	check(float(player.get_attrs().get("water attack", 0)) == 55.0, "萨亚降灵冰属性强化")
	cast("ghost/hero")
	poll_done()
	check(buffs.has("hero_epidemicrasa") and not fields[PREFIX + "epidemicrasa.skl"].active, "下次诏令吸收罗刹")
	buffs.tick(120.01)
	check(not buffs.has("hero_khazan") and not buffs.has("hero_saya") and not buffs.has("hero_epidemicrasa"), "降灵 120 秒到期")
	reset()

func check_fields(fps: int) -> void:
	reset()
	var actor := load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate() as BaseEnemy
	root.add_child(actor)
	_targets.append(actor)
	actor.position = player.position + Vector2(180, 47)
	var hits: Array[float] = []
	actor.hurt_box.damage_received.connect(func(n: float, _kb: Vector2) -> void: hits.append(n))
	await physics_frame
	var fields: Dictionary = control.get("fields")
	var saya: RefCounted = fields[PREFIX + "saya.skl"]
	var saved: Dictionary = player.config.get("passive_levels", {})
	player.config.passive_levels = {"sayaexp": 5}
	cast("saya")
	check(phase_name() == "SUMMON_CAST" and hits.is_empty(), "萨亚读条期间不伤害")
	poll_phase("SUMMON_RELEASE")
	check(hits.size() == 1 and is_equal_approx(saya.duration_ms, 15000), "萨亚出阵第一击，TP 只延长持续时间")
	var origin: Vector2 = saya.origin
	player.position.x -= 240.0
	player.playable.facing_right = false
	player.animated_sprite.flip_h = true
	actor.position.y += 100.0
	advance(1.05, fps)
	check(saya.origin == origin and hits.size() == 1, "转身不带走阵地，Y 越界不命中")
	actor.position.y -= 100.0
	saya.tick(14.0)
	check(hits.size() == 14 and not saya.active, "萨亚回阵继续每秒一次，末端不多打一跳")
	player.config.passive_levels = saved
	player.position.x += 240.0
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	hits.clear()
	var ice: RefCounted = fields[PREFIX + "sayaex.skl"]
	var original: Dictionary = ice.data
	ice.data = original.merged({"chance": 1000}, true)
	cast("sayaex")
	poll_phase("SUMMON_RELEASE")
	check(hits.size() == 1 and actor.ailments.active.has("freeze") and actor._hitstop_scale() == 0.0, "冰晶之萨亚冻结受击目标")
	advance(10.15, fps)
	check(hits.size() == 20 and not ice.active, "冰晶之萨亚 10 次阵伤和 10 枚冰晶 %d FPS 实收 %d" % [fps, hits.size()])
	actor.ailments.advance_ms(1600)
	check(not actor.ailments.active.has("freeze"), "冰冻独立解冻")
	ice.data = original
	cast("epidemicrasa")
	poll_phase("SUMMON_RELEASE")
	advance(0.95, fps)
	var rasa: RefCounted = fields[PREFIX + "epidemicrasa.skl"]
	check(rasa._children.is_empty(), "罗刹先铺阵")
	advance(5.0, fps)
	check(rasa._children.size() == 3 and actor.ailments.active.has("rasa_slow_pct"), "罗刹原生接触盒命中后附身，上限三只")
	check(actor.ailments.active.has("bleeding") and actor.ailments.active.has("poison") and actor.ailments.active.has("blind"), "罗刹三类异常")
	cast("bremen")
	poll_done()
	check(actor.ailments.active.has("bremen_resistance"), "普戾蒙阵内降低异常抗性")
	var resistance := float(player.get_attrs().get("dark resistance", 0.0))
	cast("darktoleranceup")
	poll_done()
	check(float(player.get_attrs().get("dark resistance", 0.0)) == resistance + 3.0 and actor.ailments.active.has("darktoleranceup"), "暗月降临敌我分别生效")
	cast("keiga")
	poll_done()
	var wards: RefCounted = control.get("wards")
	check(wards.remaining_hits == 30, "凯贾受击次数")
	for i in 30:
		wards.on_damaged()
	check(not player.get("_buffs").has("keiga"), "次数用尽解除凯贾")
	player.set_growtype(1)
	check(not rasa.active and rasa._children.is_empty() and not player.get("_buffs").has("darktoleranceup"), "换职清阵与增益")
	player.set_growtype(2)
	reset()

func check_hell(fps: int) -> void:
	reset()
	var home := player.position
	# 用道场真实受击形状，脚底的点状替身无法同时验证近身刀和地裂。
	var actor := load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate() as BaseEnemy
	root.add_child(actor)
	actor.position = home + Vector2(180, 47)
	_targets.append(actor)
	var dummy := actor.hurt_box
	var goblin := load("res://main/enemy/Goblin/Goblin.tscn").instantiate() as BaseEnemy
	goblin.set_script(preload("res://main/scene/TrainingRoom/TrainingGoblin.gd"))
	goblin.position = home + Vector2(495, 47)
	root.add_child(goblin)
	_targets.append(goblin)
	var victim := goblin.hurt_box
	var outside := target_at(home + Vector2(495, 115))
	var hits: Array[float] = []
	var delayed: Array[float] = []
	dummy.damage_received.connect(func(n: float, _kb: Vector2) -> void: hits.append(n))
	victim.damage_received.connect(func(n: float, _kb: Vector2) -> void: delayed.append(n))
	await physics_frame
	cast("swordman_slashofhell")
	check(phase_name() == "HELL_CAST" and native_objects().is_empty(), "炼狱起手等待 flag1")
	advance(0.4, fps)
	var waves := native_objects()
	check(waves.size() == 1 and waves[0].global_position == home + Vector2(370, 47), "炼狱出生于前方370")
	check(is_equal_approx(player.call("skill_camera_offset_x"), 300.0), "炼狱镜头推进")
	advance(1.2, fps)
	check(not player.skill_playing and native_objects().is_empty(), "炼狱收招不等延迟攻击")
	check(hits.size() == 4, "炼狱近身沙包4 Hit [%d] %s" % [fps, hits])
	check(hits.count(player.stats.attack * 24.14) == 1, "炼狱近身刀只命中一次")
	var count := delayed.size()
	check(goblin.in_forced_hit_stun(), "炼狱普通哥布林进入强制僵直")
	check(count > 0 and outside.owner_stats.hp == 1000000, "炼狱地裂沿X扫过，Y轴外不命中")
	advance(1.8, fps)
	check(delayed.size() == count + 1 and is_equal_approx(delayed.back(), player.stats.attack * 62.78),
		"炼狱普通目标一次延迟追击 [%d] %s" % [fps, delayed])
	check(hits.size() == 4, "沙包不追加抓取结算")

func check_blache(fps: int) -> void:
	reset()
	cast("blache")
	check(phase_name() == "BLACHE_CAST" and animation() == "blachecast", "怖拉修起手")
	control.call("finish")
	advance(0.7, fps)
	check(native_objects().is_empty(), "怖拉修读条打断不会预生攻击对象")
	for direction: float in [-1.0, 1.0]:
		reset()
		player.playable.facing_right = direction > 0.0
		player.animated_sprite.flip_h = direction < 0.0
		var point := player.position + Vector2(100 * direction, 47)
		var victim := target_at(point)
		var outside := target_at(point + Vector2(425, 0))
		var hits: Array[float] = []
		victim.damage_received.connect(func(amount: float, _kb: Vector2) -> void: hits.append(amount))
		await physics_frame
		cast("blache")
		poll_phase("BLACHE_SMASH")
		var objects := native_objects()
		check(animation() == "blachesmash" and objects.size() == 1, "怖拉修砸地生成唯一本体 [%d]" % fps)
		if objects.size() != 1:
			continue
		var monster := objects[0] as NativeAttackObject
		advance(1.4, fps)
		check(not player.skill_playing and hits.is_empty(), "怖拉修收招后地面无伤 [%d]" % fps)
		player.position.x += 125
		player.animated_sprite.flip_h = direction > 0.0
		advance(0.55, fps)
		check(monster.global_position.is_equal_approx(point) and monster.facing == direction, "怖拉修固定出生朝向")
		check(hits.size() == 1 and is_equal_approx(hits[0], player.stats.attack * 27.79), "破水三帧只判定一次 [%d]" % fps)
		check(monster.renderer.tracks.size() == 5 and monster.renderer.tracks[0].sprite.material is ShaderMaterial,
			"四层本体带水线，烟雾独立")
		monster.renderer.update_at(500.0)
		check(monster.renderer.tracks[0].sprite.position.y > 0, "破水初期上颚中心仍在水下")
		check(is_equal_approx(monster.renderer.tracks[0].sprite.rotation, -direction * lerpf(0.750492, 0.872665, 50.0 / 140.0)),
			"怖拉修破水转角插值与镜像")
		advance(1.2, fps)
		check(hits.size() == 2 and is_equal_approx(hits[1], player.stats.attack * 102.96), "合颚切换第二个攻击 [%d]" % fps)
		advance(1.7, fps)
		check(hits.size() == 2 and outside.owner_stats.hp == 1000000.0 and native_objects().is_empty(), "怖拉修边界和退场")

func check_zig(fps: int) -> void:
	reset()
	var zig: RefCounted = control.get("zig")
	var home := player.position
	var spawn := home + Vector2(270, 47)
	var victim := target_at(spawn - Vector2(90, 0))
	victim.get_parent().add_to_group("training_targets")
	var hits: Array[float] = []
	victim.damage_received.connect(func(damage: float, _kb: Vector2) -> void: hits.append(damage))
	await physics_frame
	cast("swordman_zigadvent")
	check(animation() == "zigadvent_new" and native_objects().is_empty(), "吉格只播159起手 [%d]" % fps)
	advance(1.6, fps)
	check(not player.skill_playing and zig.get("action") == "summon" and zig.get("point").is_equal_approx(spawn),
		"吉格出场独立于角色收招 [%d]" % fps)
	player.position.x -= 95.0
	advance(2.15, fps)
	check(not hits.is_empty() and is_equal_approx(hits[0], player.stats.attack * 36.48), "吉格出场攻击 [%d]" % fps)
	check(zig.get("action") in ["12", "13", "14", "15"] and zig.get("facing") < 0.0,
		"吉格寻敌转身自动出招 [%d]" % fps)
	for id: String in zig.get("data").links:
		player.skill_used.emit(id)
		check(int(zig.get("action")) == int(zig.get("data").links[id]), "吉格响应 " + id)
	player.skill_used.emit(PREFIX + "tombstonerain.skl")
	advance(1.21, fps)
	check(zig.get("_stones") == 17, "吉格墓碑按原事件间距生成 [%d]" % fps)
	player.position = home
	player.skill_used.emit(PREFIX + "ghostsidewind.skl")
	advance(0.2, fps)
	# 固定测试吉格位移中的二次召唤，避免随机招式掩盖取错起点。
	zig.call("_switch", "15")
	advance(0.12, fps)
	var recall: Vector2 = zig.call("current_point")
	check(recall.x > home.x + 90.0, "吉格突进时终结原点已移动 [%d]" % fps)
	player.position.x -= 320.0
	cast("swordman_zigadvent")
	check(zig.get("action") == "start" and not player.skill_playing and zig.get("point").is_equal_approx(recall),
		"吉格再次施放从召唤物位置终结 [%d] %s -> %s %s" % [fps, recall, zig.get("point"), zig.get("action")])
	var before := hits.size()
	advance(7.0, fps)
	check(zig.get("action") == "" and native_objects().is_empty() and hits.size() > before + 8,
		"吉格风暴与终结独立命中后清理 [%d] %d" % [fps,hits.size()-before])
	check(victim.get_parent().position.is_equal_approx(spawn - Vector2(90,0)), "吉格不拉动训练沙包")
	reset()
	player.config.zig_direct_finish = true
	cast("swordman_zigadvent")
	advance(1.4, fps)
	check(zig.get("action") in ["start", "ready"], "吉格直接终结分支 [%d]" % fps)
	player.config.erase("zig_direct_finish")
	reset()
	cast("swordman_zigadvent")
	advance(3.8, fps)
	check(zig.get("action") == "stay", "无目标回到主人位置 [%d]" % fps)
	player._change_state(player.State.Dead)
	check(zig.get("action") == "start", "主人死亡触发吉格终结 [%d]" % fps)
	reset()

func check_phantom(fps: int) -> void:
	for early: bool in [false, true]:
		reset()
		var sign_x := -1.0 if early else 1.0
		player.playable.facing_right = not early
		player.animated_sprite.flip_h = early
		var origin := player.position + Vector2(sign_x * 125.0, 47.0)
		var victim := target_at(origin)
		var outside := target_at(origin + Vector2(580.0, 0.0))
		var hits: Array[float] = []
		victim.damage_received.connect(func(damage: float, _kb: Vector2) -> void: hits.append(damage))
		await physics_frame
		cast("swordman_bladephantom")
		check(animation() == "grab" and not player._attack_hitbox_enabled("grab"), "布雷德伸手无抓取伤害 [%d]" % fps)
		advance(0.80, fps)
		var field: RefCounted = control.get("field")
		check(hits.is_empty() and field.get("origin").is_equal_approx(origin), "布雷德前方125px起阵 [%d]" % fps)
		player.position.x += 160.0
		advance(1.5, fps)
		check(not player.skill_playing and hits.size() > 5 and field.get("origin").is_equal_approx(origin), "收招后定点持续伤害 [%d]" % fps)
		var prior := hits.size()
		if early:
			cast("swordman_bladephantom")
			check(not player.skill_playing and animation() != "grab", "再按提前终结不重召 [%d]" % fps)
		advance(3.3 if early else 7.2, fps)
		var total := hits.size()
		print("PHANTOM ", fps, " early=", early, " prior=", prior, " total=", total)
		check(total == prior + 5 if early else total in [68, 69], "布雷德召唤命中次数 [%d] %d" % [fps, total])
		if total >= 5:
			for i in range(2, 6):
				check(is_equal_approx(hits[-i], player.stats.attack * 27.91), "布雷德斩击ATK [%d]" % fps)
			check(is_equal_approx(hits[-1], player.stats.attack * 159.48), "布雷德终结ATK [%d]" % fps)
		check(outside.owner_stats.hp == 1000000.0 and native_objects().is_empty(), "布雷德阵外不命中、终结清理 [%d]" % fps)
		reset()

func check_object_audio() -> void:
	var probe := AudioProbe.new()
	probe.stats = BaseStats.new()
	probe.animated_sprite = AnimatedSprite2D.new()
	probe.add_child(probe.animated_sprite)
	var equipment := Node2D.new()
	equipment.name = "Equipment"
	probe.add_child(equipment)
	root.add_child(probe)
	var frames: Array = [{"delay": 100, "attack_box": [], "sounds": ["ROOT"]},
		{"delay": 100, "attack_box": [], "sounds": []}]
	var root_track: Dictionary = {"ani": "root.ani", "start_ms": 0, "frames": frames.duplicate(true), "object_space": true}
	var child_track: Dictionary = {"ani": "child.ani", "start_ms": 50,
		"frames": [{"delay": 100, "sounds": ["ALS_CHILD"]}], "object_space": true}
	for mode: int in 3:
		probe.captured.clear()
		var definition: Dictionary = {"source_ani": "root.ani", "frames": frames,
			"tracks": [root_track, child_track] if mode == 0 else [child_track] if mode == 1 else []}
		var object: Node2D = NativeAttackObject.new()
		probe.add_child(object)
		object.call("setup", probe, definition, Vector2.ZERO, 1.0, 100.0)
		object.set_process(false)
		check(probe.captured.is_empty(), "延迟独立对象出生前不提前播音频 mode=%d" % mode)
		object.call("advance", 0.15)
		object.call("advance", 0.01)
		check(probe.captured.count("ROOT") == 1, "根ANI音频只派发一次，有/无renderer均保留 mode=%d" % mode)
		check(probe.captured.count("ALS_CHILD") == (0 if mode == 2 else 1), "ALS子层音频保持独立 mode=%d" % mode)
		object.free()
	probe.free()

func check_ghost_step(fps: int) -> void:
	reset()
	var step: RefCounted = player.get("_ghost_step")
	var buffs: RefCounted = player.get("_buffs")
	var q := PREFIX + "ghostsidewind.skl"
	var e := PREFIX + "ghoststepslash.skl"
	var d := PREFIX + "triplestab.skl"
	var attack: float = player.stats.attack
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	check(not player.is_skill_hotbar_enabled(q) and not player.is_skill_hotbar_enabled(e), "未开鬼影步限制鞭和闪")
	cast("ghostsidewind")
	cast("ghoststepslash")
	cast("triplestab")
	check(not player.is_skill_hotbar_enabled(d), "三击剑同样依赖鬼影步")
	check(player.current_state == player.State.Stay, "未激活鬼影步不得起手")
	cast("ghoststep")
	check(animation() == "basic_throw1", "鬼影步举手读条")
	advance(1.6, fps)
	check(buffs.has("ghoststep") and player.is_skill_hotbar_enabled(q) and player.is_skill_hotbar_enabled(d) and not player.is_skill_hotbar_enabled(e), "鬼影步待机开放鞭和三击剑 [%d]" % fps)
	check(player._get_max_combo() == 4, "四刀替换")
	player._rebuild_equip_nodes()
	check(not step.get("_spirit").tracks.is_empty(), "换装重建鬼影步背层")
	# 上一轮由 physics_frame 恢复，必须回到输入帧再模拟 just_pressed。
	await process_frame
	player._change_state(player.State.Dash)
	Input.action_press("attack")
	tick(1.0 / fps)
	Input.action_release("attack")
	check(animation() == "spiritdashattack" and player._get_max_combo() == 1, "鬼影步前冲攻击 [%d] %s" % [fps,animation()])
	# process_frame 和 physics_frame 的 just_pressed 独立，不能让同次 X 泄漏到后续手动推进。
	await physics_frame
	await physics_frame
	await process_frame
	reset()
	for i: int in 4:
		player._change_state(player._get_attack_states()[i])
		check(animation() == "spiritattack%d" % (i+1), "鬼影步普攻%d [%d]" % [i+1,fps])
		check(player.get("_frenzy_normal").renderer.tracks.size() == 2, "原生双层刀光")
	reset()
	control.call("_start_kalla")
	player._change_state(player.State.Attack1)
	var tracks: Array = player.get("_frenzy_normal").renderer.tracks
	check(str(tracks.back().definition.ani).ends_with("attack1dodgekalla.ani"), "鬼影步与卡洛联动刀光")
	check(is_equal_approx(player._native_normal_damage("spiritattack1", 100, 294), 384.0), "卡洛联动追加原表固定攻击力")
	reset()
	var close := target_at(player.position + Vector2(100, 0))
	var hits: Array[float] = []
	close.damage_received.connect(func(amount: float, _kb: Vector2) -> void: hits.append(amount))
	await physics_frame
	cast("ghostsidewind")
	advance(1.2, fps)
	check(hits.size() == 2 and hits[1] > hits[0], "鬼影鞭两击 [%d] %s" % [fps,hits])
	check(is_equal_approx(close.get_parent().position.x - player.position.x, 50.0), "鞭将可移动目标拉至身前")
	reset()
	for level: int in [0, 5]:
		var original_passives: Dictionary = player.config.get("passive_levels", {})
		player.config.passive_levels = original_passives.merged({"triplestabex":level}, true)
		var target := target_at(player.position + Vector2(100, 0))
		var stabs: Array[float] = []
		var push: Array[float] = []
		target.damage_received.connect(func(amount: float, kb: Vector2) -> void:
			stabs.append(amount)
			push.append(kb.x))
		await physics_frame
		player._change_state(player.State.Attack1)
		cast("triplestab")
		check(animation() == "triplestab", "三击剑中断普攻")
		# 本体攻击命中会有 10ms 真实时钟顿帧，手动连推游戏时间无法解除。
		for i in fps * 2:
			tick(1.0 / fps)
			# 墙钟已过期而 Timer 还未唤醒时，动画仍可能是零倍速。等真实回调恢复后再推进。
			if player._hitstop_until_ms != 0:
				await player._hitstop_timer.timeout
			if not player.skill_playing:
				break
		var base := player.stats.attack * (1.0 + level * 0.1)
		check(stabs.size() == 3 and is_equal_approx(stabs[0], base * 1.46) and is_equal_approx(stabs[1], stabs[0])
			and is_equal_approx(stabs[2], base * 6.78), "三击剑三次伤害与TP [%d] %s" % [fps,stabs])
		check(push == [15.0,15.0,200.0], "三击剑最后一击切换 ATK [%d] %s" % [fps,push])
		player.config.passive_levels = original_passives
		reset()
	for dir: float in [1.0, -1.0]:
		player.position.x = 550.0
		player.playable.facing_right = dir > 0
		player.animated_sprite.flip_h = dir < 0
		var original := player.position
		var victim := target_at(original + Vector2(125 * dir, 0))
		var outside := target_at(original + Vector2(490 * dir, 0))
		await physics_frame
		player._change_state(player.State.Dash)
		step.call("process", 0.4)
		cast("ghoststepslash")
		check(not player.is_skill_hotbar_enabled(e) and player.current_state == player.State.Dash, "前冲准备期不开闪")
		step.call("process", 0.15)
		check(player.is_skill_hotbar_enabled(e) and step.call("_guard", null), "鬼影闪亮键与冲刺无敌同步")
		cast("ghoststepslash")
		advance(1.3, fps)
		check(is_equal_approx(player.position.x - original.x, dir * 300), "鬼影闪300位移 [%d] %s" % [fps,player.position])
		check(step.get("_contacts").size() == 1 and victim.owner_stats.hp == 1000000, "穿过只登记不扣血 [%d]" % fps)
		advance(0.55, fps)
		var hp: float = victim.owner_stats.hp
		check(hp < 1000000 and outside.owner_stats.hp == 1000000, "仅延迟结算扫过目标 [%d]" % fps)
		advance(1.0, fps)
		check(victim.owner_stats.hp == hp and player.current_state == player.State.Stay, "闪结算一次并收招")
		reset()
	buffs.call("tick", 601.0)
	check(not buffs.has("ghoststep") and player._get_max_combo() == 3 and step.get("_form") == "fade", "鬼影步到期恢复三刀")
	step.call("_activate")
	player.set_growtype(1)
	check(not buffs.has("ghoststep") and not player._hurt_box_node().intercept_hit.is_valid() and is_equal_approx(player.stats.attack, attack), "换职撤销鬼影步")
	player.set_growtype(2)
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	reset()

func check_boom(fps: int) -> void:
	for facing: float in [1.0, -1.0]:
		reset()
		player.position.x = 550.0
		player.playable.facing_right = facing > 0
		player.animated_sprite.flip_h = facing < 0
		var center := player.position + Vector2(facing * 170, 47)
		var victim := target_at(center)
		var outside := target_at(center + Vector2(facing * 175, 0))
		await physics_frame
		var impacts: Array[float] = []
		victim.damage_received.connect(func(amount: float, _kb: Vector2) -> void: impacts.append(amount))
		cast("swordman_slashofboom")
		check(phase_name() == "BOOM_READY" and native_objects().is_empty(), "狂怒起手不爆炸")
		poll_phase("BOOM_ATTACK")
		var objects := native_objects()
		check(animation() == "slashofboom_attack" and objects.size() == 1, "狂怒第二段创建一个独立对象")
		if not objects.is_empty():
			check(objects[0].global_position.is_equal_approx(center) and objects[0].definition.tracks.size() == 6, "狂怒前方170px六层原生爆炸")
		advance(1.4, fps)
		check(impacts.size() == 1 and is_equal_approx(impacts[0], player.stats.attack * 78.57),
			"狂怒单次爆炸伤害 [%d] %s" % [fps,impacts])
		check(outside.owner_stats.hp == 1000000 and native_objects().is_empty() and not player.skill_playing, "狂怒范围和收招")
	reset()

func run() -> void:
	check_object_audio()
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
		_fps = fps
		if "zig" in OS.get_cmdline_user_args():
			await check_zig(fps)
			continue
		if OS.get_cmdline_user_args().is_empty() or "dark" in OS.get_cmdline_user_args():
			await check_dark_slash(fps)
			if "dark" in OS.get_cmdline_user_args():
				continue
		if OS.get_cmdline_user_args().is_empty() or "fields" in OS.get_cmdline_user_args():
			await check_fields(fps)
			if "fields" in OS.get_cmdline_user_args():
				continue
		await check_hell(fps)
		if "hell" in OS.get_cmdline_user_args():
			continue
		await check_blache(fps)
		if "blache" in OS.get_cmdline_user_args():
			continue
		await check_ghost_step(fps)
		await check_boom(fps)
		await check_phantom(fps)
		await check_zig(fps)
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
		check(is_equal_approx(player.call("skill_camera_offset_x"), 300.0), "幽魂降临镜头向前 [%d]" % fps)
		poll_phase("BP_FALL")
		check(is_zero_approx(player.call("skill_camera_offset_x")), "落地阶段镜头归位 [%d]" % fps)
		check(animation() == "Jump" and player.current_state == player.State.Jump, "斩击交回原生下降，不重播起手 [%d]" % fps)
		check(native_objects().size() == 1, "斩击flag1生成独立原判定对象 [%d]" % fps)
		poll_done()
		check(not bool(control.get("active")) and is_zero_approx(player.jump_z) and not player.is_jumping, "斩击后落地收招 [%d]" % fps)
		# 空中施放不重播地面起手或改变腾空高度，超出原始上限不触发。
		reset()
		player.is_jumping = true
		player._change_state(player.State.Jump)
		player.jump_z = 171.0
		var descent_key := PREFIX + "swordman_bladephantomex.skl"
		cast("swordman_bladephantomex")
		check(not player.is_skill_hotbar_enabled(descent_key) and not control.get("active"), "幽魂降临高度上限 [%d]" % fps)
		player.jump_z = 110.0
		check(player.is_skill_hotbar_enabled(descent_key), "幽魂降临空中快捷栏 [%d]" % fps)
		cast("swordman_bladephantomex")
		check(phase_name() == "BP_JUMP" and is_equal_approx(player.jump_z, 110.0), "空中直接附身 [%d]" % fps)
		poll_phase("BP_SLASH")
		check(is_zero_approx(player.call("skill_camera_offset_x")), "空中无起跳镜头向量 [%d]" % fps)
		poll_done()
		check(not player.is_jumping and not player.skill_playing, "空中施放后落地 [%d]" % fps)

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

		# 5) 卡洛：召唤结束自由行动并持续附身；再次按技能才开始终结。
		reset()
		cast("kalla")
		check(phase_name() == "K_CAST" and animation() == "basic_throw1", "卡洛读条 [%d]" % fps)
		poll_done()
		check(bool(control.call("_kalla_active")) and not player.skill_playing, "召唤后30秒增益且释放行动锁 [%d]" % fps)
		player.call("_change_state", player.State.Attack1)
		advance(0.6, fps)
		check(native_objects().size() > 0, "附身普攻发射原卡洛分身 [%d]" % fps)
		player.call("_change_state", player.State.Stay)
		var burning := target_at(player.position + Vector2(90, 0))
		await physics_frame
		var burn_hits: Array[float] = []
		burning.damage_received.connect(func(amount: float, _kb: Vector2) -> void: burn_hits.append(amount))
		var mp_before: float = player.stats.mp
		cast("kalla")
		check(phase_name() == "K_READY" and animation() == "kallafinishready", "再次施放进入终结准备 [%d]" % fps)
		check(is_equal_approx(player.stats.mp, mp_before), "终结不重复扣蓝且可在召唤冷却中启动 [%d]" % fps)
		poll_phase("K_HIT1")
		check(animation() == "kallafinish1", "准备结束第一斩 [%d]" % fps)
		poll_phase("K_HIT2")
		check(phase_name() == "K_HIT2" and animation() == "kallafinish2", "第二斩接上 [%d]" % fps)
		poll_phase("K_HIT3")
		check(phase_name() == "K_HIT3" and animation() == "kallafinish3", "第三斩接上 [%d]" % fps)
		poll_done()
		check(not bool(control.get("active")), "三段斩收招 [%d]" % fps)
		advance(6.0, fps)
		check(burn_hits.size() == 18 and burn_hits.count(31.0) == 15 and control.get("_fire").is_empty(),
			"自动三斩及每层五次冥炎 [%d] %s" % [fps,burn_hits])
		for i in 5:
			control.call("_ignite", burning)
		check(control.get("_fire").size() == 3, "每个目标最多保留三层冥炎")
		var vanished := burning.get_parent()
		_targets.erase(vanished)
		vanished.free()
		tick(0.01)
		check(control.get("_fire").is_empty(), "目标消失后冥炎不再结算")
		reset()
		var front := target_at(player.position + Vector2(195, 47))
		var behind := target_at(player.position + Vector2(350, 47))
		await physics_frame
		control.call("_start_kalla")
		player._change_state(player.State.Attack1)
		advance(1.0, fps)
		check(front.owner_stats.hp == 1000000.0 - 312.0 and behind.owner_stats.hp == 1000000.0,
			"卡洛地面分身命中首目标即停止 [%d] %s %s" % [fps,front.owner_stats.hp,behind.owner_stats.hp])
		check(control.get("_fire").size() == 1, "分身命中附着冥炎 [%d]" % fps)

		# 6) 原等级1持续30秒，非旧2秒强制终结窗口。
		reset()
		cast("kalla")
		poll_done()
		advance(2.2, fps)
		check(bool(control.call("_kalla_active")) and not bool(control.get("active")), "2秒后仍附身且可行动 [%d]" % fps)
		advance(29.0, fps)
		check(not bool(control.call("_kalla_active")), "30秒到期移除卡洛 [%d]" % fps)
		reset()
		cast("kalla")
		poll_done()
		var aura: Node2D = control.get("_kalla_aura")
		player.set_growtype(1)
		check(is_instance_valid(aura) and aura.is_queued_for_deletion() and control.get("_kalla_aura") == null,
			"换职时同步回收附身表现 [%d]" % fps)
		player.set_growtype(2)

		# 7) 冥祭之沼：墓碑轨道摘成世界对象，不跟随玩家
		reset()
		cast("swordman_tombstoneswamp")
		check(phase_name() == "TB_CAST" and animation() == "tombstoneswamp_body", "冥祭之沼起手 [%d]" % fps)
		check(native_objects().is_empty(), "冥祭起手不提前生成对象 [%d]" % fps)
		advance(0.3, fps)
		var tomb: Node2D = null
		for child in player.get_children():
			var script: Script = child.get_script()
			if script != null and str(script.resource_path).ends_with("SkillObject.gd") and not child.is_queued_for_deletion():
				tomb = child
				break
		check(tomb != null and (tomb.get("tracks") as Array).size() > 0, "墓碑轨道生成独立对象 [%d]" % fps)
		check(native_objects().size() == 1, "冥祭flag1生成带原终爆盒对象 [%d]" % fps)
		if tomb != null:
			var tomb_x: float = tomb.global_position.x
			player.position.x += 80.0
			player.call("_process", 1.0 / 60.0)
			check(absf(tomb.global_position.x - tomb_x) < 1.0, "对象不跟随玩家移动 [%d]" % fps)
		poll_done()
		check(not bool(control.get("active")), "冥祭之沼收招 [%d]" % fps)
		check(tomb != null and is_instance_valid(tomb), "收招后世界对象仍存活 [%d]" % fps)
		var objects: Array[Node] = native_objects()
		player.set_growtype(1)
		check(is_instance_valid(tomb) and tomb.is_queued_for_deletion() and not tomb.visible,
			"换职同步回收独立演出 [%d]" % fps)
		check(objects.size() == 1 and bool(objects[0].get("finished")) and objects[0].is_queued_for_deletion(),
			"换职取消仍等待结算的对象 [%d]" % fps)
		player.set_growtype(2)
		reset()

		# 8) 布雷德两次伤害按原flag1切换ATK；分离对象不因角色落地而销毁。
		reset()
		var victim: HurtBox = target_at(player.position + Vector2(150.0, 47.0))
		await physics_frame
		var hits: Array[float] = []
		victim.damage_received.connect(func(damage: float, _knockback: Vector2) -> void: hits.append(damage))
		cast("swordman_bladephantomex")
		advance(3.0, fps)
		check(hits.size() == 2, "布雷德原对象只命中拘束/终爆各一次，实测%d [%d]" % [hits.size(), fps])
		reset()

		# 9) 冥祭吸附期间无伤害，原state13终爆仅一次；范围外不命中。
		var swamp_victim: HurtBox = target_at(player.position + Vector2(180.0, 47.0))
		var outside: HurtBox = target_at(player.position + Vector2(1200.0, 47.0))
		await physics_frame
		var swamp_hits: Array[float] = []
		swamp_victim.damage_received.connect(func(damage: float, _knockback: Vector2) -> void: swamp_hits.append(damage))
		cast("swordman_tombstoneswamp")
		advance(5.0, fps)
		check(swamp_hits.is_empty(), "冥祭吸附阶段不提前结算爆炸 [%d]" % fps)
		check(swamp_victim.get_parent().position.x < player.position.x + 100.0, "冥祭按源范围吸附敌人 [%d]" % fps)
		advance(2.0, fps)
		check(swamp_hits.size() == 1, "冥祭终爆只命中一次，实测%d [%d]" % [swamp_hits.size(), fps])
		check(is_equal_approx(outside.owner_stats.hp, 1000000.0), "冥祭不命中范围外目标 [%d]" % fps)
		reset()

		# 死亡墓碑按时间生成独立碰撞对象，TP 数量与伤害提升分开核对。
		var saved_levels: Dictionary = player.config.get("passive_levels", {}).duplicate()
		for tp: int in [0, 1, 5]:
			reset()
			player.config.passive_levels = {"tombstonerainexp": tp}
			cast("tombstonerain")
			check(phase_name() == "RAIN_CAST" and animation() == "basic_summon1", "死亡墓碑独立读条 [%d]" % fps)
			advance(0.1, fps)
			check(native_objects().is_empty(), "死亡墓碑读条时没有攻击盒 [%d]" % fps)
			poll_phase("RAIN_CHANNEL")
			check(animation() == "basic_throw1", "死亡墓碑持续施放姿势 [%d]" % fps)
			advance(0.6, fps)
			check(native_objects().size() >= 5, "多块墓碑并存 [%d]" % fps)
			for obj: Node in native_objects():
				var offset: Vector2 = obj.get("origin") - player.position - Vector2(0.0, 47.0)
				check(Vector2(offset.x, offset.y / 0.4).length() <= 180.01 + tp * 20, "落点限制在施法区域 [%d]" % fps)
				check(is_equal_approx(float(obj.get("definition").damage_multipliers[0]), 1.0 + tp * 0.1), "强化墓碑倍率 [%d]" % fps)
			advance(2.6, fps)
			check(int(control.get("_rain_count")) == 3 * (8 + tp), "死亡墓碑 TP%d 颗数 [%d]" % [tp, fps])
			check(not bool(control.get("active")) and int(control.get("_rain_sound")) < 0, "收招停止循环音 [%d]" % fps)
			advance(1.8, fps)
			check(native_objects().is_empty(), "落碑全部消散 [%d]" % fps)
		player.config.passive_levels = saved_levels
		reset()
		cast("tombstonerain")
		advance(0.1, fps)
		player.call("_change_state", player.State.Stay)
		check(not player._buff_cast_indicator.casting and native_objects().is_empty(), "打断读条不落碑 [%d]" % fps)
		cast("tombstonerain")
		advance(1.1, fps)
		var dropped := int(control.get("_rain_count"))
		check(dropped > 0 and int(control.get("_rain_sound")) >= 0, "持续施放时有循环音 [%d]" % fps)
		player.call("_change_state", player.State.Stay)
		advance(1.8, fps)
		check(int(control.get("_rain_sound")) < 0 and int(control.get("_rain_count")) == dropped and native_objects().is_empty(),
			"中断停声、停止新落碑，已有碑自然结束 [%d]" % fps)
		# 三绝阵：只覆盖右前方一座碑，分别验证自然结束和手动收阵。
		for early: bool in [false, true]:
			reset()
			var point := player.position + Vector2(150.0, 97.0)
			var stone_target := target_at(point + Vector2(0.0, -44.0))
			await physics_frame
			var grave_hits: Array[float] = []
			stone_target.damage_received.connect(func(damage: float, _kb: Vector2) -> void: grave_hits.append(damage))
			cast("tombstonerainex")
			check(phase_name() == "TRIANGLE_CAST" and native_objects().is_empty(), "三绝阵起手不提前落碑 [%d]" % fps)
			advance(1.4, fps)
			check(native_objects().size() == 3 and not bool(control.get("active")), "三座碑驻留、角色已收招 [%d]" % fps)
			check(grave_hits.size() == 1, "落碑只命中一次，实测%d [%d]" % [grave_hits.size(), fps])
			player.position.x += 500.0
			if early:
				cast("tombstonerainex")
				check(not bool(control.get("active")), "再次按键不重复起手 [%d]" % fps)
			else:
				advance(9.1, fps)
			advance(0.4, fps)
			check(grave_hits.size() == 1, "驻留及消阵不重复命中 [%d]" % fps)
			advance(1.4, fps)
			check(grave_hits.size() == 2, "在原落点终爆一次，提前=%s 实测%d [%d]" % [early, grave_hits.size(), fps])
			advance(0.7, fps)
			check(native_objects().is_empty(), "三绝阵无残留 [%d]" % fps)
		reset()
		cast("tombstonerainex")
		advance(1.4, fps)
		player.set_growtype(1)
		advance(11.0, fps)
		check(native_objects().is_empty(), "换职取消三绝阵及其后续爆炸 [%d]" % fps)
		player.set_growtype(2)
		reset()

	holder.queue_free()
	# 手动快进时同一混音周期内可能排入几十次落碑，按真实时间等待最后一批声部回收。
	for slots: Array in root.get_node("AudioManager").get("_poly_pan_slots").values():
		for slot: Dictionary in slots:
			slot.player.stop()
			slot.player.stream = null
	var drain_until := Time.get_ticks_msec() + 200
	while Time.get_ticks_msec() < drain_until:
		OS.delay_msec(5)
		await process_frame
	print("SOULBENDER CONTROL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
