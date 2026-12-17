extends SceneTree
## 女枪四转职真实快捷栏出招。按物理帧接收靶子伤害，并等到独立对象与立绘全部退出。
var actor: Gunner_female
var dummy: BaseEnemy
var bar: Node
var fails := 0
var hits := 0
var voice := 0
var sfx := 0
var fps := 60
var miss := false
var left := false

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, label: String) -> void:
	if not value:
		print("FAIL ",label)
		fails += 1

func run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg: String in args:
		if arg.is_valid_int():
			fps = int(arg)
	miss = args.has("--miss")
	left = args.has("--left")
	var holder := Node2D.new()
	root.add_child(holder)
	actor = load("res://main/player/Gunner_female/Gunner_female.tscn").instantiate()
	holder.add_child(actor)
	dummy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	for tick in 10:
		await process_frame
	var hud := root.get_node("GameHUD")
	hud.call("ensure_bound", actor)
	bar = hud.get_node("SkillBar")
	dummy.hurt_box.damage_received.connect(func(damage: float, _kb: Vector2) -> void:
		if damage > 0.0: hits += 1)
	root.get_node("EventBus").voice_play_stream.connect(func(stream: AudioStream, _v: float, _p: float) -> void:
		if stream != null: voice += 1)
	root.get_node("EventBus").sfx_play_stream.connect(func(stream: AudioStream, _v: float, _p: float) -> void:
		if stream != null: sfx += 1)
	var count := 0
	if not args.has("--only") or args.has("atdustshoot"):
		for job in [0,1,2,3,4]:
			actor.set_growtype(job)
			await cast("skill/atgunner/atdustshoot.skl","atdustshoot")
			count += 1
	for job in [1,2,3,4]:
		actor.set_growtype(job)
		var warm := actor._skill_warmup
		if args.has("--warmup"):
			var deadline := Time.get_ticks_msec() + 60000
			while warm.is_processing() and Time.get_ticks_msec() < deadline:
				await process_frame
			check(not warm.is_processing() and not warm._at_capacity, "预热 " + str(job))
			print("WARM ",job," frames=",warm._renderer._cache.size()," bytes=",warm._renderer.texture_bytes)
		var expected := 0
		for key: String in actor.get_native_skill_catalog().skills:
			var owners: Array = actor.get_native_skill_catalog().skills[key].professions
			if owners.size() != 1 or actor._get_skills_json().get(key, {}).get("type") != "[active]" or int(owners[0]) == 0:
				continue
			check(actor.is_skill_available(key) == (int(owners[0]) == job),"转职隔离 "+key)
			if int(owners[0]) != job:
				continue
			expected += 1
			var slug := key.get_file().get_basename()
			if args.has("--only") and not args.has(slug):
				continue
			await cast(key,slug)
			count += 1
		check(expected == [0,18,16,19,20][job],"职业主动数 "+str(job))
	if not args.has("--only"):
		await check_machine_control()
	check(count > 0,"回放非空")
	holder.queue_free()
	await process_frame
	print("GUNNER JOB SKILLS DONE fail=",fails," tested=",count," fps=",fps)
	quit(0 if fails == 0 else 2)

func cast(key: String,slug: String) -> void:
	var control := actor._job_skills
	control.clear()
	actor._native_effect_player.stop()
	actor._change_state(actor.State.Stay)
	actor.stats.mp = 100000
	root.get_node("SkillManager").get("_cooldowns").clear()
	actor.position = Vector2(810 if left else 270,330)
	actor.animated_sprite.flip_h = left
	actor.playable.facing_right = not left
	var distance := -95.0 if slug == "turningshoot" else 95.0
	if slug == "atdustshoot":
		distance = 165.0 # 排除贴身起手推击，只计地面 131/1 的攻击。
	dummy.position = actor.position + Vector2(distance * actor._facing_sign(), 1600 if miss else 47)
	await physics_frame
	await process_frame
	hits = 0
	voice = 0
	sfx = 0
	var data: Dictionary = control.definitions[key]
	if key in control.MODS:
		actor.try_cast_skill_key(key)
		check(not actor.is_skill_hotbar_enabled(key) and not actor.skill_playing and not is_instance_valid(actor._cutin.portrait),"未启用 G 系列拒绝改装 "+slug)
		check(actor.try_cast_skill_key(control.CORONA), "启动 G-1")
		for tick in range(2*fps):
			await process_frame
			if not actor.skill_playing:
				break
		check(actor.is_skill_hotbar_enabled(key) and control.g_time_ms > 0.0, "启用 G 系列开放改装 "+slug)
		hits = 0
		voice = 0
		sfx = 0
	var initial_mp := actor.stats.mp
	check(actor.assign_hotbar_skill("skill_e",key),"绑定 "+slug)
	bar.call("trigger_slot","skill_e")
	bar.call("release_slot","skill_e")
	check(control.cast_key == key and actor.skill_playing,"施放 "+slug)
	var cost := int(SkillData.effective_mp_cost(float(actor._get_skills_json()[key].get("mp_cost",0))))
	check(is_equal_approx(actor.stats.mp, initial_mp - cost),"扣蓝 "+slug)
	check(is_instance_valid(actor._cutin.portrait) == actor._awakening.has(key),"实际施放立绘 "+slug)
	var cycling := slug in ["g1","g3"]
	var first_unit: WeakRef = weakref(control.g_units[0]) if cycling and not control.g_units.is_empty() else null
	var repeated := false
	var stages: Dictionary = {}
	var fx := false
	for tick in range(18*fps):
		if actor.skill_playing:
			stages[str(actor.animated_sprite.animation)] = true
		if not actor._native_effect_player.get("tracks").is_empty():
			fx = true
		for obj in control.objects:
			if is_instance_valid(obj) and is_instance_valid(obj.renderer) and obj.renderer.visible:
				fx = true
		# 帧率回放不等待真实墙钟顿帧，与女鬼剑技能回放相同。
		actor._hitstop_until_ms = 0
		if actor._hitstop_timer != null:
			actor._hitstop_timer.stop()
		actor._refresh_anim_speed()
		await process_frame
		if cycling and not repeated and first_unit != null and first_unit.get_ref() == null and not control.g_units.is_empty():
			repeated = true
			control.buffs.tick(control.g_time_ms / 1000.0 + 0.01)
		if not actor.skill_playing and control.objects.is_empty() and not is_instance_valid(actor._cutin.portrait):
			break
	check(not actor.skill_playing and control.objects.is_empty() and not is_instance_valid(actor._cutin.portrait),"收招与回收 "+slug)
	check(stages.size() == data.animations.size(),"动作段 "+slug+" "+str(stages.size()))
	var harmless := data.has("buff") or slug in ["bulletguard","robotsexplosion"]
	check(hits == 0 if miss or harmless else hits > 0,"命中 "+slug)
	if slug == "atdustshoot":
		check(hits == (0 if miss else 6), "烟尘弹地面六击 "+str(hits))
		check(fx and voice > 0 and sfx > 0 and stages.size() == 2, "烟尘弹身体、语音及枪声")
	if slug == "twingunblade":
		check(hits == (0 if miss else 20) and fx, "双枪极舞刃连击与演出")
	if cycling:
		check(repeated and control.g_time_ms == 0.0, "持续改装与到期回收 "+slug)
	if not data.get("missing_cast_voice",false):
		check(voice > 0, "已映射角色语音出流 "+slug)
	if actor._awakening.has(key):
		check(fx and sfx > 0, "觉醒特效与音频 "+slug)
	var expected := {"ancienttrigger":38, "g0":20, "atgunner_dday":31, "empstorm":7}
	if not miss and expected.has(slug):
		check(hits == int(expected[slug]), "觉醒工程段数 "+slug+" "+str(hits))
	if data.has("buff"):
		check(control.buffs.has(slug),"增益 "+slug)
		var icons: Control = root.get_node("GameHUD").get("_buff_bar")
		icons.call("_refresh")
		check(icons.get("_entries").has(slug),"增益栏 "+slug)
		if slug in control.AMMO:
			var rounds := control.rounds
			actor._spawn_bullet()
			check(rounds > 1 and control.rounds == rounds - 1,"实发普通弹消耗装填 "+slug)
			control.rounds = 1
			actor._spawn_bullet()
			check(control.rounds == 0 and control.ammo.is_empty() and not control.buffs.has(slug), "装填耗尽 "+slug)
			dummy.position.y += 2000.0
			for tick in range(fps):
				await process_frame
	print("CAST ",slug," hits=",hits," fx=",fx," voice=",voice," sfx=",sfx," stages=",stages.size())

func check_machine_control() -> void:
	actor.set_growtype(3)
	var control := actor._job_skills
	root.get_node("SkillManager").get("_cooldowns").clear()
	actor.stats.mp = 100000
	actor.try_cast_skill_key("skill/atgunner/robotexs.skl")
	for tick in range(2 * fps):
		await process_frame
		if not actor.skill_playing:
			break
	var explosion: Node
	for obj in control.machines:
		if obj.definition.get("detonation", false):
			explosion = obj
	check(is_instance_valid(explosion) and explosion.age_ms < explosion.delay_ms, "已部署机械且未自爆")
	actor.try_cast_skill_key("skill/atgunner/robotsexplosion.skl")
	for tick in range(2 * fps):
		await process_frame
		if control.machines.is_empty():
			break
	check(control.machines.is_empty() and is_instance_valid(explosion) and explosion.age_ms >= explosion.delay_ms, "机械引爆提前结算")
	for obj in control.objects:
		if is_instance_valid(obj) and not obj.finished and obj.definition.get("machine_shot",false):
			check(obj.age_ms >= obj.delay_ms, "引爆后不再出弹")
	actor.set_growtype(4)
	check(control.objects.is_empty() and control.g_units.is_empty() and control.buffs.active_entries().is_empty(), "换职回收机械和增益")
