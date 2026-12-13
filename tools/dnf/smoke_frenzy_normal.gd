extends SceneTree
## 狂暴四刀：真实状态/原盒/首盒音/第四刀账本/取消/关闭恢复；不写角色存档。
var fails: int = 0
var player: BasePlayerCharacter
var target: HurtBox
var contacts: int = 0
var sound_events: int = 0
var voice_events: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func reset(activate: bool = true) -> void:
	for action: String in ["attack", "left", "right", "up", "down", "jump", "skill_z"]:
		Input.action_release(action)
	player.get("_basic_skills").call("finish", false)
	player.get("_berserker").call("finish", false)
	player.current_skill_data = null
	player.skill_playing = false
	player.is_jumping = false
	player.is_backstepping = false
	player.jump_z = 0.0
	player._hitstop_until_ms = 0
	player.stats.hp = player.stats.hp_max
	player.stats.mp = 100000.0
	player.combo_step = 0
	player._attack_hit = 0
	player.combo_timer = 0.0
	player._change_state(player.State.Stay)
	player.position = Vector2(500.0, 350.0)
	target.position = Vector2(-4000.0, -4000.0)
	var buffs: RefCounted = player.get("_buffs")
	buffs.call("remove", "frenzy")
	if activate:
		buffs.call("apply", "frenzy", 0.0, 1.0, 0.0, "skill/swordman/frenzy.skl", true)
	root.get_node("SkillManager").get("_cooldowns").clear()
	contacts = 0
	sound_events = 0
	voice_events = 0

func start(hit: int = 1) -> void:
	player.combo_step = hit
	player._attack_hit = hit
	player._change_state(player._attack_states_of_hit(hit, player._get_max_combo())[0])

func advance(seconds: float, fps: int) -> void:
	var left: float = seconds
	while left > 0.0000001:
		var delta: float = minf(left, 1.0 / float(fps))
		player._hitstop_until_ms = 0
		player._refresh_anim_speed()
		player._process(delta)
		left -= delta

func run() -> void:
	CombatLog.enabled = false
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	target = HurtBox.new()
	target.owner_stats = BaseStats.new()
	target.owner_stats.hp = 100000.0
	target.invincible_time = 0.0
	target.collision_layer = CombatLayers.ENEMY_HURT
	target.collision_mask = CombatLayers.PLAYER_ATTACK
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(900.0, 600.0)
	target.add_child(shape)
	holder.add_child(target)
	target.position = Vector2(-4000.0, -4000.0)
	target.damage_received.connect(func(_damage: float, _knockback: Vector2) -> void: contacts += 1)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 100:
		await process_frame
	player.set_process(false)
	player.set_physics_process(false)
	player.set_growtype(3)
	var bus: Node = root.get_node("EventBus")
	bus.sfx_play_stream.connect(func(_stream: AudioStream, _volume: float, _pan: float) -> void: sound_events += 1)
	bus.voice_play_stream.connect(func(_stream: AudioStream, _volume: float, _pan: float) -> void: voice_events += 1)
	var component: RefCounted = player.get("_frenzy_normal")
	var source: Dictionary = component.get("data")
	check(source.stages.size() == 4 and source.missing_sources.is_empty(), "四段数据与36原武器模型来源完整")
	check(source.stages[0].body_frames.map(func(v): return int(v)) == [188,189,190,191,192,193], "第一刀指纹188..193")
	check(source.stages[3].body_frames.map(func(v): return int(v)) == [204,205,206,207,208,209], "第四刀指纹204..209")
	reset()
	start()
	advance(0.15, 60)
	var old_frame: int = player.animated_sprite.frame
	var old_sounds: int = sound_events
	var current_weapon: String = str(player._equipment_config.weapon.id)
	player.switch_equip_part("weapon", current_weapon)
	check(player.animated_sprite.frame == old_frame and str(player.animated_sprite.animation) == "frenzy1", "狂暴攻击中换装保留当前动作与帧")
	var resumed: Node2D = component.get("renderer")
	check((resumed.get("tracks") as Array).size() == 4 and (resumed.get("tracks") as Array).all(func(track: Dictionary) -> bool: return is_instance_valid(track.sprite)), "换装重建后后层无已释放节点引用")
	check(sound_events == old_sounds, "同帧重建不重复播放挥击声")
	var kinds: Dictionary = {}
	for id: String in player._get_equip_db().weapon:
		player.switch_equip_part("weapon", id)
		var kind: String = player._get_weapon_type()
		if kinds.has(kind):
			continue
		kinds[kind] = true
		for fps: int in [30, 60, 144]:
			reset()
			check(player._get_max_combo() == 4, "狂暴启用四连段 %s/%d" % [kind,fps])
			# 每刀一个原挥击组事件；不泄漏旧普通三刀喊声。
			for hit in range(1, 5):
				reset()
				start(hit)
				check(str(player.animated_sprite.animation) == "frenzy%d" % hit, "Attack状态映射原狂暴动作 %d %s/%d" % [hit,kind,fps])
				check(sound_events == 0, "起手不提前复制普通挥击声 %d %s/%d" % [hit,kind,fps])
				check(player.current_state == player._state_for_step(hit), "普攻状态保留，取消权限不改")
				check(player._attack_box_node().segment_ledger, "含第四刀均使用统一段账本")
				var renderer: Node2D = component.get("renderer")
				check(renderer != null and (renderer.get("tracks") as Array).size() == 4, "每刀仅四个源双刀层，无ball/blast混入")
				var sword_renderers: int = 0
				for child: Node in player.get_children():
					var script: Script = child.get_script()
					if script == null or not str(script.resource_path).ends_with("NativeSkillEffects.gd"):
						continue
					for track: Dictionary in child.get("tracks"):
						if str(track.get("definition", {}).get("ani", "")).begins_with("character/swordman/effect/animation/frenzy/sword"):
							sword_renderers += 1
							break
				check(sword_renderers == 1, "普攻仅独立renderer，不重复触发技能timeline四刀层")
				advance(1.1, fps)
				check(sound_events == 1 and voice_events == 0, "每刀首原盒帧只播一次源武器声 %d %s/%d，实测%d" % [hit,kind,fps,sound_events])
			# 一直重叠仍是每段一次；尤其Attack4不得丢账本或套旧第三刀B音。
			reset()
			target.position = player.position
			await physics_frame
			start()
			var seen: Dictionary = {}
			for tick in fps * 4:
				if player.current_state not in player._get_attack_states():
					break
				seen[str(player.animated_sprite.animation)] = true
				if player._attack_hit < 4:
					player._queue_attack_combo()
				advance(1.0 / float(fps), fps)
			check(seen.size() == 4 and seen.has("frenzy4"), "预输入衔接完整四刀 %s/%d" % [kind,fps])
			check(contacts == 4, "四段各命中一次，含第四刀账本 %s/%d 实测%d" % [kind,fps,contacts])
			reset()
			start(4)
			var snapshot: Dictionary = player._capture_hit_feedback()
			check(str(snapshot.get("source_atk", "")).ends_with("/frenzy4.atk"), "第四刀使用自己的原ATK")
			check(str(snapshot.get("hit_audio", "")) == str(source.weapon_wav[kind][3]), "第四刀继承源武器B命中组")
			# 六项原有普攻取消，早晚阶段/第四刀均沿用原入口。
			for slug: String in ["upperslash", "backstep", "guard", "hardattack", "tripleslash", "vaneslash"]:
				reset()
				start(4)
				var skill_key: String = "skill/swordman/%s.skl" % slug
				player.try_cast_skill_key(skill_key)
				check(player.current_state not in player._get_attack_states(), "狂暴第四刀仍可被%s取消 %s/%d" % [slug,kind,fps])
				if is_instance_valid(component.get("renderer")):
					check((component.get("renderer").get("tracks") as Array).is_empty(), "取消清理旧双刀特效")
			reset(false)
			check(player._get_max_combo() == 3, "关闭恢复原三刀")
			start()
			check(str(player.animated_sprite.animation) == "Attack1", "关闭不再读狂暴动作")
	check(kinds.size() == 5, "覆盖五武器")
	reset()
	player.set_growtype(1)
	check(player._get_max_combo() == 3 and not bool(component.call("enabled")), "换职清狂暴，不污染剑魂普攻")
	print("FRENZY NORMAL DONE fail=", fails)
	quit(0 if fails == 0 else 1)
