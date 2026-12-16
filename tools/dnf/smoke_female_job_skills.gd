extends SceneTree
## 女鬼五转职真实施放回放。启动示例见 tools/AGENTS.md。原机命中次数另行实测。
const JobSkills := preload("res://main/player/GhostKnight_female/FemaleJobSkills.gd")
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const BUFFS := ["congest", "fivecircle", "dualweapon", "trace", "overdrive", "changesword", "atfrenzy", "autoguard"]
const CUTIN_MS := {"doomsday": 1000, "punishment": 1020, "fatalflower": 1000, "moonlightslash": 890, "timeslash": 1000, "gigablade": 1000, "showdown": 1000,
	"laevateinn": 1376, "ragnarok": 2700, "daybreak": 1400}
var actor: BasePlayerCharacter
var dummy: BaseEnemy
var control: JobSkills
var fails := 0
var hits := 0
var audio_sources: Dictionary
var voice := 0
var voice_streams: Array[AudioStream] = []
var sound_streams: Array[AudioStream] = []
var voice_stages: Array[String] = []
var sfx := 0
var played := 0
var flashes := false
var mirror := false
var miss := false
var fps := 60
var bar: Node
var branch := ""
var direction := ""

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func visible_effect(renderer: Node) -> bool:
	if not is_instance_valid(renderer):
		return false
	for track: Dictionary in renderer.get("tracks"):
		var sprite := track.get("sprite") as Sprite2D
		if is_instance_valid(sprite) and sprite.is_visible_in_tree() and sprite.texture != null:
			return true
	return false

func collect_visible_layers(renderer: Node, seen: Dictionary) -> void:
	if not is_instance_valid(renderer):
		return
	for track: Dictionary in renderer.get("tracks"):
		var sprite := track.get("sprite") as Sprite2D
		if is_instance_valid(sprite) and sprite.is_visible_in_tree() and sprite.texture != null:
			seen[str(track.definition.ani).get_file()] = true

func run() -> void:
	var args := OS.get_cmdline_user_args()
	for option: String in args:
		if option.is_valid_int():
			fps = int(option)
	mirror = args.has("--left")
	miss = args.has("--miss")
	var holder := Node2D.new()
	root.add_child(holder)
	actor = load("res://main/player/GhostKnight_female/GhostKnight_female.tscn").instantiate()
	holder.add_child(actor)
	dummy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	for i in 10:
		await process_frame
	control = actor.get("_job_skills")
	audio_sources = ConfigStore.read_dict("res://main/player/GhostKnight_female/native_job_skills.manifest.json").get("skills", {})
	actor._get_audio_map()
	var hud := root.get_node("GameHUD")
	hud.call("ensure_bound", actor)
	bar = hud.get_node("SkillBar")
	actor.stats.mp = 100000
	var original_attack: float = actor.stats.attack
	var original_speed := actor.get_speed_bonus_percent("move speed")
	dummy.hurt_box.damage_received.connect(func(damage: float, _kb: Vector2) -> void:
		if damage > 0.0:
			hits += 1)
	root.get_node("EventBus").voice_play_stream.connect(func(stream: AudioStream, _v: float, _p: float) -> void:
		if stream != null:
			voice += 1
			voice_streams.append(stream)
			voice_stages.append(str(actor.animated_sprite.animation)))
	root.get_node("EventBus").sfx_play_stream.connect(func(stream: AudioStream, _v: float, _p: float) -> void:
		if stream != null:
			sfx += 1
			sound_streams.append(stream))
	var counts := {1:0, 2:0, 3:0, 4:0, 5:0}
	var keys: Array = []
	for id: String in actor.get_native_skill_catalog().skills:
		var owners: Array = actor.get_native_skill_catalog().skills[id].professions
		if owners.size() != 1 or actor._get_skills_json().get(id, {}).get("type") != "[active]":
			continue
		var job := int(owners[0])
		if not counts.has(job):
			continue
		counts[job] += 1
		check(actor.is_skill_implemented(id) and control.supports(id), "缺少转职实现 " + id)
		keys.append(id)
	check(counts == {1:19, 2:20, 3:16, 4:19, 5:20}, "职业树主动数量 " + str(counts))
	if args.has("--warmup"):
		# 在旧职业仍有解码任务时切走，随后检查旧结果没有写回。
		actor.set_growtype(5)
		for i in 8:
			await process_frame
	for job: int in [1, 2, 3, 4, 5]:
		actor.set_growtype(job)
		if args.has("--warmup"):
			await verify_warmup(job)
		var cold_before: int = actor._native_effect_player.get("cold_frames")
		for id: String in keys:
			var slug := id.get_file().get_basename()
			var owner := int(actor.get_native_skill_catalog().skills[id].professions[0])
			check(actor.is_skill_available(id) == (owner == job), "职业隔离 " + id)
			if owner != job or (args.has("--only") and not args.has(slug)):
				continue
			await cast(id, slug)
		if args.has("--warmup"):
			var cold: int = int(actor._native_effect_player.get("cold_frames")) - cold_before
			check(cold == 0, "转职 %d 首放仍同步加载 %d 帧" % [job, cold])
	check(played > 0, "没有命中任何待验技能")
	if args.has("--demons"):
		await demon_targets(holder)
	if args.has("--landing"):
		actor.set_growtype(5)
		for mode: String in ["forward", "down", "cut"]:
			branch = mode
			await cast(JobSkills.HANGOVER, "hangover")
		branch = ""
	if args.has("--branches"):
		await branches()
	if args.has("--magic"):
		await magic_variants(keys)
	if args.has("--charge"):
		actor.set_growtype(1)
		for mode: String in ["short", "medium", "full", "extra"]:
			branch = mode
			await cast(JobSkills.Devil.ID, "devilslash")
		branch = ""
	if args.has("--swordmaster"):
		await guard_cases()
		await swordmaster_ranges()
		await thunder_targets(holder, false)
		await thunder_targets(holder, true)
	if args.has("--field"):
		await field_targets(holder, false)
		await field_targets(holder, true)
	if args.has("--interrupt"):
		await interrupt_blade()
		await interrupt_summon(false)
		await interrupt_summon(true)
	actor.set_growtype(0)
	check(control.objects.is_empty() and control.buffs.active_entries().is_empty(), "换职清理")
	check(is_equal_approx(original_attack, actor.stats.attack), "换职后攻击力恢复")
	check(is_equal_approx(original_speed, actor.get_speed_bonus_percent("move speed")), "换职后移速加成清理")
	hud.call("clear_player")
	holder.queue_free()
	await process_frame
	print("FEMALE JOB SKILLS DONE fail=%d tested=%d fps=%d" % [fails, played, fps])
	quit(int(fails != 0))

func verify_warmup(job: int) -> void:
	var warmup := (actor as GhostKnight_female)._skill_warmup
	var deadline := Time.get_ticks_msec() + 60000
	while warmup.is_processing() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not warmup.is_processing() and warmup._jobs.is_empty(), "预热未结束 %d" % job)
	var renderer := warmup._renderer
	var bytes := 0
	var stale := 0
	for entry: Dictionary in renderer._cache.values():
		bytes += int(entry.bytes)
		if entry.group != -1 and entry.group != job:
			stale += 1
	check(stale == 0, "残留其他职业帧 %d" % stale)
	check(not warmup._at_capacity and renderer._cache.size() <= renderer.texture_limit, "未能放入全部技能帧")
	check(bytes == renderer.texture_bytes and bytes <= renderer.byte_limit, "缓存字节数异常")
	print("WARM job=", job, " frames=", renderer._cache.size(), " bytes=", bytes)

func demon_targets(holder: Node2D) -> void:
	actor.set_growtype(3)
	control.clear()
	if not miss:
		branch = "overlap"
		await cast("skill/atswordman/whipswordbal.skl", "whipswordbal")
		branch = ""
	actor.position = Vector2(530, 300)
	var base := actor.position + Vector2.DOWN * 47
	var group_id := "skill/atswordman/groupdance.skl"
	var extra: Array[BaseEnemy] = []
	dummy.position = base + Vector2.RIGHT * 600
	root.get_node("SkillManager").get("_cooldowns").clear()
	actor.try_cast_skill_key(group_id)
	check(actor.skill_playing and control.objects.is_empty(), "群魔乱舞半径边界外不生成分身")
	actor._change_state(actor.State.Stay)
	var targets: Array[BaseEnemy] = [dummy]
	for i in 5:
		var mob: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(mob)
		targets.append(mob)
		extra.append(mob)
	for count in [2,3,6]:
		for i in targets.size():
			targets[i].position = base + Vector2(-220 + i * 85, 0 if i < count else 710)
			targets[i].animated_sprite.flip_h = i % 2 == 0
		await process_frame
		root.get_node("SkillManager").get("_cooldowns").clear()
		actor.try_cast_skill_key(group_id)
		var seen: Dictionary = {}
		for obj: AttackObject in control.objects:
			var idx := int(obj.definition.clone)
			var target := targets[idx if idx < count else 2 % count]
			var face := 1.0 if target.animated_sprite.flip_h else -1.0
			var offset := float(obj.definition.get("offset_x", 0)) - 100.0
			check(obj.facing == face and obj.origin == target.position + Vector2(offset * face, -47), "分身朝向和落点")
			seen[idx] = true
		check(seen.size() == 5, "群魔乱舞五种分身，目标数 " + str(count))
		actor._change_state(actor.State.Stay)
		control.clear()
	for mob in extra:
		mob.queue_free()
	await process_frame

func guard_cases() -> void:
	actor.set_growtype(1)
	dummy.position = Vector2(1200, 1200)
	for mode: String in ["behind", "expire", "command", "release", "swap"]:
		control.clear()
		root.get_node("SkillManager").get("_cooldowns").clear()
		actor._change_state(actor.State.Stay)
		actor.position = Vector2(420, 330)
		actor.animated_sprite.flip_h = mirror
		actor.playable.facing_right = not mirror
		Input.action_press("attack")
		actor.try_cast_skill_key(JobSkills.GUARD)
		for tick in fps:
			await process_frame
		check(control.guarding(), "手搓终结键保持持防 " + mode)
		var hp := actor.stats.hp
		var facing := actor._facing_sign()
		var side := -facing if mode == "behind" else 0.0
		actor._on_damage_received(20.0, Vector2.ZERO, {"victim_stop_ms":0, "backstrike_side":side,"visual":{"attack_type":"[magic]"}})
		Input.action_release("attack")
		if mode == "behind":
			check(actor.current_state == actor.State.Damage1 and is_equal_approx(hp - actor.stats.hp, 20.0), "背后受击打断且不减伤")
			check(not actor.is_skill_hotbar_enabled(JobSkills.COUNTER), "背后受击不解锁反击")
		else:
			check(is_equal_approx(hp - actor.stats.hp, 17.0), "招架一级吸收 15% 魔法伤害")
			check(actor.is_skill_hotbar_enabled(JobSkills.COUNTER), "招架后开放反击 " + mode)
			if mode == "swap":
				actor.set_growtype(3)
				check(not actor.skill_playing and control.counter_ms == 0.0, "换职清除招架与反击")
			elif mode == "release":
				Input.action_press("down")
				Input.action_press("skill_z")
				await process_frame
				Input.action_release("skill_z")
				Input.action_release("down")
				check(actor.current_skill_data != null and actor.current_skill_data.skill_id == JobSkills.COUNTER, "松键尾帧手搓反击")
			elif mode == "command":
				for tick in int(fps / 3.0):
					await process_frame
				check((actor.position.x - 420) * facing < 0, "格挡后向身后移动")
				Input.action_press("down")
				check(actor._try_cast_by_command("Z") and control.counter_ms == 0.0, "按住下加 Z 消耗反击窗口")
				Input.action_release("down")
				check(actor.current_skill_data != null and actor.current_skill_data.skill_id == JobSkills.COUNTER, "手搓反击成功")
		for tick in fps:
			await process_frame
		check(not actor.skill_playing and not actor.is_skill_hotbar_enabled(JobSkills.COUNTER), "收招与超时 " + mode)
	actor.set_growtype(1)

func swordmaster_ranges() -> void:
	actor.set_growtype(1)
	# 仅替换判定用装备记录，不调用会持久化玩家装扮的换装入口。
	var old_weapon: Dictionary = actor._equipment_config.weapon
	var old_level: int = int(actor.config.passive_levels.blademastery)
	actor._equipment_config.weapon = actor._get_equip_db().weapon["pvp_kat2223001"]
	check(actor._get_weapon_type() == "katana", "太刀分支")
	await cast("skill/atswordman/weaponcombo.skl", "weaponcombo")
	await magic_variants(["skill/atswordman/weaponcombo.skl"])
	for level: int in [0, 27]:
		actor.config.passive_levels.blademastery = level
		for mode: String in ["near", "far"]:
			branch = mode
			await cast("skill/atswordman/atflash.skl", "atflash")
	actor.config.passive_levels.blademastery = old_level
	actor._equipment_config.weapon = old_weapon
	branch = "brake"
	await cast(JobSkills.Devil.ID, "devilslash")
	branch = ""

func thunder_targets(holder: Node2D, interrupt: bool) -> void:
	actor.set_growtype(1)
	control.clear()
	actor._change_state(actor.State.Stay)
	actor.position = Vector2(550, 310)
	actor.animated_sprite.flip_h = mirror
	actor.playable.facing_right = not mirror
	dummy.position = actor.position + Vector2(0, 550)
	var mob: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(mob)
	mob.stats.hp_max = 100000
	mob.stats.hp = 100000
	mob.ai_state_machine.set_process(false)
	mob.set_physics_process(false)
	var count := [0]
	mob.hurt_box.damage_received.connect(func(_amount: float, _kb: Vector2) -> void: count[0] += 1)
	await physics_frame
	await process_frame
	mob.position = actor.position + Vector2(95 * actor._facing_sign(), 47)
	var old_visual := actor.visual_root.position
	root.get_node("SkillManager").get("_cooldowns").clear()
	check(actor.assign_hotbar_skill("skill_e", JobSkills.Thunder.ID), "穿云绑定")
	bar.call("trigger_slot", "skill_e")
	var raised := false
	for i in 4 * fps:
		if not actor.skill_playing:
			break
		if mob.airborne_height >= 100.0:
			raised = true
			if interrupt:
				actor.set_growtype(3)
				break
		actor._hitstop_until_ms = 0
		if actor._hitstop_timer != null:
			actor._hitstop_timer.stop()
		actor._refresh_anim_speed()
		await process_frame
	bar.call("release_slot", "skill_e")
	print("THUNDER airborne=", raised, " interrupted=", interrupt, " hits=", count)
	check(raised and not actor.skill_playing and not control.thunder.held, "穿云浮空和释放")
	check(count[0] == 1 if interrupt else count[0] == 6, "穿云追击次数")
	check(actor.visual_root.position.is_equal_approx(old_visual) and is_zero_approx(mob.airborne_height), "穿云还原高度")
	check(not mob.is_physics_processing() and not mob.ai_state_machine.is_processing(), "穿云不唤醒原本暂停的目标")
	control.clear()
	mob.queue_free()
	await process_frame

func interrupt_blade() -> void:
	actor.set_growtype(5)
	for id: String in [JobSkills.Blade.NAIL, JobSkills.Blade.SLICE]:
		control.clear()
		actor._change_state(actor.State.Stay)
		actor.position = Vector2(300, 330)
		actor.animated_sprite.flip_h = false
		actor.playable.facing_right = true
		var visual := actor.visual_root.position
		root.get_node("SkillManager").get("_cooldowns").clear()
		dummy.position = actor.position + Vector2(-200, 47)
		check(not actor.is_skill_hotbar_enabled(JobSkills.Blade.NAIL), "鬼缚钉不锁身后目标")
		dummy.position = actor.position + Vector2(480, 47)
		check(control.blade.find_target(false) == null and control.blade.find_target(true) == dummy, "追踪术扩展鬼缚钉距离")
		dummy.position = actor.position + Vector2(320, 47)
		actor.try_cast_skill_key(id)
		var interrupted := false
		for tick in range(fps * 2):
			await process_frame
			if id == JobSkills.Blade.NAIL:
				if not is_instance_valid(control.blade.wire) or not visible_effect(control.blade.wire):
					continue
				check(actor.visual_root.position.y < visual.y - 100, "鬼缚钉离地挂丝")
			elif actor.position.x <= 340:
				continue
			actor._on_damage_received(1.0, Vector2.ZERO, {"victim_stop_ms":0})
			interrupted = true
			break
		check(interrupted and control.blade.active.is_empty() and not actor.skill_playing, "受击终止位移 " + id)
		check(actor.visual_root.position == visual and control.blade.wire == null and control.blade.anchor == null, "中断还原高度和鬼缚丝")
		if id == JobSkills.Blade.SLICE:
			check(actor.position.x < 700 and control.objects.is_empty(), "打断冲击斩不补走、不生成冲击波")
		actor._change_state(actor.State.Stay)
		await process_frame

func interrupt_summon(after_first: bool) -> void:
	actor.set_growtype(3)
	actor._change_state(actor.State.Stay)
	control.clear()
	actor._hitstop_until_ms = 0
	if actor._hitstop_timer != null:
		actor._hitstop_timer.stop()
	actor._refresh_anim_speed()
	actor.position = Vector2(500, 320)
	dummy.position = actor.position + Vector2(95, 47)
	actor.stats.hp = actor.stats.hp_max
	root.get_node("SkillManager").get("_cooldowns").clear()
	var key := "skill/atswordman/ragnarok.skl"
	check(actor.assign_hotbar_skill("skill_e", key), "诸神献祭绑定")
	await physics_frame
	await process_frame
	hits = 0
	bar.call("trigger_slot", "skill_e")
	var original_layers := control.hidden_layers.duplicate()
	check(control.objects.size() == 3 and not original_layers.is_empty(), "变身起手已排定三段")
	if after_first:
		for i in range(2 * fps):
			if hits > 0:
				break
			await process_frame
		check(hits > 0, "第一段攻击已出现")
	actor._on_damage_received(1.0, Vector2.ZERO, {"victim_stop_ms":0})
	bar.call("release_slot", "skill_e")
	check(not actor.skill_playing and actor.current_skill_data == null, "受击打断诸神献祭")
	check(control.cutin.portrait == null, "受击清除二觉立绘")
	check(control.hidden_layers.is_empty(), "打断后恢复变身图层")
	for layer: Sprite2D in original_layers:
		check(layer.self_modulate == original_layers[layer], "变身前后透明度一致")
	for i in range(5 * fps):
		if control.objects.is_empty():
			break
		await process_frame
	print("INTERRUPT after_first=", after_first, " hits=", hits)
	check(control.objects.is_empty() and hits == (7 if after_first else 0), "只保留已出生的攻击对象")

func field_targets(holder: Node2D, interrupt: bool) -> void:
	actor.set_growtype(1)
	actor._change_state(actor.State.Stay)
	control.clear()
	actor.position = Vector2(800 if mirror else 260, 330)
	actor.animated_sprite.flip_h = mirror
	actor.playable.facing_right = not mirror
	var start := actor.position
	var visual_origin := actor.visual_root.position
	var sign_x := actor._facing_sign()
	var center := start + Vector2(350 * sign_x, 17)
	dummy.position = center + Vector2(0, 550)
	var mobs: Array[BaseEnemy] = []
	var counts := [0, 0, 0, 0]
	for i in 4:
		var mob: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
		holder.add_child(mob)
		mob.stats.hp_max = 100000
		mob.stats.hp = 100000
		mob.ai_state_machine.set_process(false)
		mob.set_physics_process(false)
		mob.hurt_box.damage_received.connect(func(_amount: float, _kb: Vector2) -> void: counts[i] += 1)
		mobs.append(mob)
	await physics_frame
	await process_frame
	mobs[0].position = center + Vector2(-65, 0)
	mobs[1].position = center + Vector2(65, 0)
	mobs[2].position = center + Vector2(0, 300)
	mobs[3].position = center + Vector2(0, -15)
	mobs[0].set_physics_process(true)
	mobs[0].ai_state_machine.set_process(true)
	root.get_node("SkillManager").get("_cooldowns").clear()
	var key := JobSkills.ArraySkill.ID
	check(actor.assign_hotbar_skill("skill_e", key), "幻剑阵绑定")
	bar.call("trigger_slot", "skill_e")
	check(control.sword_field.targets.size() == 3, "阵心选中三个可抓目标")
	# 模拟控场中途目标离场，剩余两只仍需完成追击与还原。
	var removed: BaseEnemy = mobs.pop_back()
	removed.queue_free()
	check(not mobs[0].is_physics_processing() and not mobs[0].ai_state_machine.is_processing(), "控场暂停")
	var elevated := false
	var interrupted := false
	for frame in range(7 * fps):
		if not actor.skill_playing:
			break
		elevated = elevated or mobs[0].airborne_height >= 119.0
		if interrupt and control.stage_name == "jackcatch_fire":
			actor.set_growtype(3)
			interrupted = true
			break
		actor._hitstop_until_ms = 0
		if actor._hitstop_timer != null:
			actor._hitstop_timer.stop()
		actor._refresh_anim_speed()
		await process_frame
	print("FIELD RESULT interrupted=", interrupted, " hits=", counts, " end=", actor.position)
	check(not actor.skill_playing and not control.sword_field.active and control.sword_field.targets.is_empty(), "阵形和持有名单已清空")
	check(interrupted == interrupt and elevated, "浮空与中断时机")
	check(not is_instance_valid(removed), "阵中离场目标已释放")
	check(counts.slice(0, 3) == ([2, 2, 0] if interrupt else [5, 5, 0]), "阵内追击和阵外免伤 " + str(counts))
	check(mobs[0].is_physics_processing() and mobs[0].ai_state_machine.is_processing(), "目标物理和 AI 恢复")
	check(not mobs[1].is_physics_processing() and not mobs[1].ai_state_machine.is_processing(), "不唤醒原本暂停的目标")
	check(actor.visual_root.position.is_equal_approx(visual_origin), "角色落回原显示高度")
	for mob: BaseEnemy in mobs:
		check(is_zero_approx(mob.airborne_height), "释放目标显示高度")
		mob.queue_free()
	await process_frame

func magic_variants(keys: Array) -> void:
	actor.set_growtype(1)
	branch = "magic"
	await cast("skill/atswordman/changesword.skl", "changesword")
	for id: String in keys:
		if int(actor.get_native_skill_catalog().skills[id].professions[0]) != 1:
			continue
		if id.ends_with("/magicswordshoot.skl"):
			continue
		await cast(id, id.get_file().get_basename())
	branch = ""

func branches() -> void:
	actor.set_growtype(1)
	for action: String in ["left", "up", "down", "right"]:
		direction = action
		branch = JobSkills.Magic.DIRECTIONS[action]
		await cast("skill/atswordman/changesword.skl", "changesword")
		check(control.element == branch, "方向选属性 " + branch)
		direction = ""
		await cast("skill/atswordman/magicswordshoot.skl", "magicswordshoot")
		await cast("skill/atswordman/weaponcombo.skl", "weaponcombo")
		await cast(JobSkills.Devil.ID, "devilslash")
	# 已附魔时重开选择，不给方向时可继续等待，松开再按空格才解除。
	root.get_node("SkillManager").get("_cooldowns").clear()
	check(actor.assign_hotbar_skill("skill_e", JobSkills.Magic.CHANGE), "魔剑解除绑定")
	Input.action_press("skill_space")
	bar.call("trigger_slot", "skill_e")
	for tick in range(Engine.physics_ticks_per_second):
		await process_frame
	check(control.magic.waiting and control.magic.prompt.visible and control.buffs.has("changesword"), "等待方向时保持已有附魔")
	Input.action_release("skill_space")
	await process_frame
	Input.action_press("skill_space")
	await process_frame
	Input.action_release("skill_space")
	await process_frame
	check(not control.magic.waiting and not control.magic.prompt.visible and not control.buffs.has("changesword"), "再按空格解除附魔")
	check(not actor.is_skill_hotbar_enabled(JobSkills.Magic.SHOOT) and actor.current_state == actor.State.Stay, "解除后回到站立并禁用飓风魔剑")
	actor.set_growtype(3)
	branch = "hold"
	await cast("skill/atswordman/blooddance.skl", "blooddance")
	branch = "cancel"
	await cast("skill/atswordman/blooddance.skl", "blooddance")
	branch = ""

# 核对文件和通道，不能让普通挥击声或不同技能的台词代替目标事件。
## 命中声、脚步声等也走同一总线。只认本招源事件中同包同文件的音频流。
func has_skill_stream(slug: String, channel: String, received: Array[AudioStream], required_id: String = "") -> bool:
	for event_id: String in audio_sources.get(slug, {}).get("audio", []):
		if not required_id.is_empty() and event_id != required_id:
			continue
		for event: Dictionary in actor._animation_audio_events.get(event_id, []):
			if event.get("silent", false) or event.get("channel", "sfx") != channel:
				continue
			var pack := str(event.get("npk", ""))
			var file := str(event.file).get_file()
			var dir := str(event.get("source_root", actor._char_name))
			var expected: AudioStream
			if pack.is_empty():
				expected = DnfRuntimeAssets.sound_stream_any(actor._sound_char_code(), file, dir)
			else:
				expected = DnfRuntimeAssets.packed_sound_stream(pack, file, dir)
			if expected != null and received.has(expected):
				return true
	return false

func verify_katana_voice(id: String, phases: Dictionary, magic: bool) -> void:
	var path := str(actor._get_skill_effect_cfg(id).native_timeline)
	var events: Dictionary = actor._native_skill_timeline(path).skills[id].frame_audio
	# 原生随机池允许静音。每段必须配置一次，实际出声时还要逐段核对文件。
	for stage in range(1, 4):
		var anim := "weaponcombokatana%d_body" % stage + ("_magic" if magic else "")
		var event_id := "R_SW_%dATK" % stage
		var calls: Array = events.get(anim, [])
		check(phases.has(anim) and calls.size() == 1 and int(calls[0].frame) == 0 and calls[0].id == event_id, "太刀帝国剑术起手喊声 " + anim)
		check(voice_stages.count(anim) <= 1, "太刀帝国剑术重复喊声 " + anim)
		var index := voice_stages.find(anim)
		if index >= 0:
			check(has_skill_stream("weaponcombo", "voice", voice_streams.slice(index, index + 1), event_id), "太刀帝国剑术分段语音 " + anim)

func verify_voice(slug: String) -> void:
	var expected: Array = {
		"atfrenzy": ["daimus_frenzy"],
		"phnom": ["phnom_call"],
		"ragnarok": ["sw_ragnarok_01", "sw_ragnarok_02", "sw_ragnarok_03", "sw_ragnarok_04",
			"daimus_ragnarok_01", "daimus_ragnarok_02", "daimus_ragnarok_03"],
	}.get(slug, [])
	for name: String in expected:
		var stream: AudioStream
		if name.begins_with("sw_"):
			stream = DnfRuntimeAssets.sound_stream("swordman_f", "char", name + ".ogg", actor._char_name)
		else:
			stream = DnfRuntimeAssets.packed_sound_stream("sounds_char_swordman_f_effect.npk", name + ".ogg", actor._char_name)
		check(stream != null and voice_streams.count(stream) == 1 and not sound_streams.has(stream), "台词文件与通道 " + name)
	if slug == "atfrenzy" or slug == "phnom":
		check(voice_stages == ["frenzy" if slug == "atfrenzy" else "phnomcast"], "原始施放阶段 " + slug)

func cast(id: String, slug: String, attempt: int = 0) -> void:
	if attempt == 0:
		played += 1
	if branch != "magic" and (branch.is_empty() or slug not in ["weaponcombo", "magicswordshoot", "devilslash"] or branch in ["short", "medium", "full", "extra"]):
		control.clear()
	if is_instance_valid(actor._native_effect_player):
		actor._native_effect_player.stop()
	root.get_node("SkillManager").get("_cooldowns").clear()
	actor._change_state(actor.State.Stay)
	if id == JobSkills.Magic.SHOOT and not control.buffs.has("changesword"):
		check(not actor.is_skill_hotbar_enabled(id), "未附魔时飓风魔剑禁用")
		await cast(JobSkills.Magic.CHANGE, "changesword")
		check(actor.is_skill_hotbar_enabled(id), "附魔后飓风魔剑解锁")
	actor.position = Vector2(800 if mirror else 260, 330)
	actor.animated_sprite.flip_h = mirror
	actor.playable.facing_right = not mirror
	var distance := float({"sliceimpact":180, "rustynail":320, "jackcatch":350, "whipswordbal":180}.get(slug, 95))
	if slug == "whipswordbal" and branch == "overlap":
		distance = 210
	if slug == "atflash" and branch == "far":
		distance = 340
	# 飞花逐月终爆的源盒纵深为 800，再按 BoxGeometry 投影，单独取超出覆盖区的空挥点。
	var far_y := 1200 if slug == "moonlightslash" else (720 if slug == "groupdance" else 550)
	dummy.position = actor.position + Vector2(distance * actor._facing_sign(), far_y if miss else 47)
	await physics_frame
	await process_frame
	if id in [JobSkills.Dark.BUCK, JobSkills.Dark.MADNESS]:
		check(not actor.is_skill_hotbar_enabled(id),"无魂时禁用 "+slug)
		actor.try_cast_skill_key(id)
		check(not actor.skill_playing and control.objects.is_empty(), "无魂时不出招 "+slug)
		for soul in 20:
			control.dark.gain(true)
		check(control.dark.souls == int(control.definitions[JobSkills.Dark.BUCK].evolve[0]) and actor.is_skill_hotbar_enabled(id), "汲魂上限与开启 "+slug)
		if not miss:
			control.dark.souls = 6 if id == JobSkills.Dark.BUCK else control.dark.souls
	if id == JobSkills.Blade.NAIL and miss:
		var mp_before: float = actor.stats.mp
		check(not actor.is_skill_hotbar_enabled(id), "无前方目标时禁用鬼缚钉")
		actor.try_cast_skill_key(id)
		check(not actor.skill_playing and actor.stats.mp == mp_before, "鬼缚钉无目标不扣蓝")
		return
	if id == JobSkills.COUNTER:
		check(not actor.is_skill_hotbar_enabled(id), "招架前反击禁用")
		check(actor.assign_hotbar_skill("skill_s", JobSkills.GUARD), "快捷栏绑定招架")
		Input.action_press("skill_s")
		bar.call("trigger_slot", "skill_s")
		check(not control.guarding(), "招架起手阶段还未持防")
		for tick in fps:
			await process_frame
		check(control.guarding(), "持续按键保留招架姿态")
		var hp := actor.stats.hp
		actor._on_damage_received(10.0, Vector2.ZERO, {"victim_stop_ms":0, "backstrike_side":0.0})
		check(is_equal_approx(hp - actor.stats.hp, 6.0), "招架一级吸收 40% 物理伤害")
		check(control.counter_ms == 600.0, "正面招架反击窗口 600ms")
		actor.try_cast_skill_key(id)
		check(control.guarding(), "未松开招架键时保持招架")
		Input.action_release("skill_s")
		bar.call("release_slot", "skill_s")
		check(actor.is_skill_hotbar_enabled(id), "成功招架激活反击")
	hits = 0
	voice = 0
	voice_streams.clear()
	sound_streams.clear()
	voice_stages.clear()
	sfx = 0
	flashes = false
	var phases: Dictionary = {}
	var magic_active := control.buffs.has("changesword")
	var before_attack: float = actor.stats.attack
	var before_move := actor.get_speed_bonus_percent("move speed")
	var before_crit := float(actor.get_attrs().get("physical critical hit", 0.0))
	check(actor.assign_hotbar_skill("skill_e", id), "快捷栏绑定 " + slug)
	if not direction.is_empty():
		Input.action_press(direction)
	var charging := slug == "devilslash" and branch in ["short", "medium", "full", "extra"]
	if charging:
		Input.action_press("skill_e")
	bar.call("trigger_slot", "skill_e")
	if not direction.is_empty():
		Input.action_release(direction)
	if id == JobSkills.Dark.BUCK:
		check(not actor.skill_playing and visible_effect(actor._native_effect_player), "释魂飞弹即时施放")
		bar.call("release_slot", "skill_e")
		for tick in range(fps * 3):
			await process_frame
			if control.objects.is_empty():
				break
		check(hits == (0 if miss else 6) and control.objects.is_empty(), "飞弹追踪和回收 " + str(hits))
		check(miss or has_skill_stream(slug, "sfx", sound_streams), "飞弹爆炸声")
		check(voice == 0, "飞弹没有独立施放人声事件")
		check(miss or control.dark.souls == 0, "释魂飞弹逐枚耗魂")
		print("CAST buckshot hits=", hits)
		return
	if id == JobSkills.Vegabond.DUAL:
		check(not actor.skill_playing and hits == 0 and control.buffs.has("dualweapon"), "两仪功只切副手")
		bar.call("release_slot", "skill_e")
		for i in 5:
			var expected: String = JobSkills.Vegabond.FORMS[i]
			if i > 0:
				root.get_node("SkillManager").get("_cooldowns").clear()
				actor.try_cast_skill_key(id)
			check(control.vegabond.form == i, "两仪功副手 %s %s %d" % [expected, actor.State.keys()[actor.current_state], control.vegabond.form])
			actor._change_state(actor.State.Attack1)
			check(actor.animated_sprite.animation == StringName("dualweapon_" + expected + "01_body"), "两仪功普攻 " + expected)
			for tick in range(3 * fps):
				# 固定帧烟测快于墙钟，沿用逐招回放的真实时间顿帧清理。
				actor._hitstop_until_ms = 0
				if actor._hitstop_timer != null:
					actor._hitstop_timer.stop()
				actor._refresh_anim_speed()
				await process_frame
				if actor.current_state == actor.State.Stay:
					break
		check(hits == 0 if miss else hits > 0, "两仪功普攻判定")
		print("CAST dualweapon forms=5 hits=", hits)
		return
	check(actor.current_skill_data != null and actor.current_skill_data.skill_id == id, "出招 " + slug)
	var initial_portrait := control.cutin.portrait
	var saw_portrait := false
	if CUTIN_MS.has(slug):
		check(is_instance_valid(initial_portrait) and initial_portrait.life_ms == CUTIN_MS[slug], "觉醒立绘时长 " + slug)
	if id == JobSkills.Magic.CHANGE and direction.is_empty():
		check(control.magic.waiting and control.magic.prompt.visible, "魔剑等待选属性")
		for tick in 4:
			await process_frame
		Input.action_press("left")
		await process_frame
		Input.action_release("left")
		check(not control.magic.waiting and not control.magic.prompt.visible, "选择后收起魔剑提示")
	var looping := false
	var element_flash := false
	var finish_frame := -1
	var multi_objects: Dictionary = {}
	var rain_points: Dictionary = {}
	var repaired_layers: Dictionary = {}
	var spikes: Dictionary = {}
	var clones: Dictionary = {}
	var origin := actor.position
	var visual := actor.visual_root.position
	var peak := 0.0
	var held := ""
	var cut := false
	for frame in range(15 * fps):
		if CUTIN_MS.has(slug) and is_instance_valid(control.cutin.portrait):
			var portrait := control.cutin.portrait
			check(is_same(portrait, initial_portrait), "换段不能重播立绘 " + slug)
			if not saw_portrait and portrait.elapsed_ms >= 350.0 and visible_effect(portrait.renderer):
				saw_portrait = true
				var layer: Dictionary = portrait.renderer.tracks[0]
				check(layer.sprite.flip_h == mirror, "立绘锁定施放朝向 " + slug)
				check(layer.index == 0 if CUTIN_MS[slug] == 1000 else layer.index > 0, "立绘帧推进 " + slug)
		if id == JobSkills.HANGOVER and control.hanging:
			peak = maxf(peak, visual.y - actor.visual_root.position.y)
			if control.stage_name == "hangoverhang_body" and peak >= 45.0 and held.is_empty():
				if branch == "forward" or branch == "down":
					held = "down" if branch == "down" else ("left" if mirror else "right")
					Input.action_press(held)
				elif branch == "cut":
					actor._on_damage_received(1.0, Vector2.ZERO, {"victim_stop_ms":0})
					cut = true
			if control.stage_name == "hangoverfall_body" and not held.is_empty():
				Input.action_release(held)
				held = ""
		if branch == "brake":
			if control.devil.stage == "devilslashcharge1":
				held = "right" if mirror else "left"
				Input.action_press(held)
			elif control.devil.dash_stopped and not held.is_empty():
				Input.action_release(held)
				held = ""
		if charging:
			if (branch == "short" and control.devil.charge_ms >= 200) or (branch == "medium" and control.devil.charge_ms >= 350):
				Input.action_release("skill_e")
				bar.call("release_slot", "skill_e")
				charging = false
			elif branch == "extra" and control.devil.stage == "devilslashdash":
				Input.action_press("attack")
		if control.dance_loops > 0:
			looping = looping or control.loop_serial >= 0
			if branch == "hold":
				Input.action_press("attack")
			elif branch == "cancel":
				Input.action_press("jump")
		if actor.current_skill_data != null:
			if slug == "jackcatch" and not phases.has(str(actor.animated_sprite.animation)):
				print("FIELD ", actor.animated_sprite.animation, " actor=", actor.position, " dummy=", dummy.position)
			phases[str(actor.animated_sprite.animation)] = true
		flashes = flashes or visible_effect(actor._native_effect_player)
		if slug == "darkstrike":
			collect_visible_layers(actor._native_effect_player, repaired_layers)
		for object: AttackObject in control.objects:
			if is_instance_valid(object):
				flashes = flashes or visible_effect(object.renderer)
				if slug == "ragnarok" and str(object.definition.get("source_ani", "")).ends_with("/ratkc_00.ani"):
					collect_visible_layers(object.renderer, repaired_layers)
					if object.age_ms - object.delay_ms >= 96.0:
						check(object.frame_index == -1, "诸神献祭保留特效但不延长攻击盒")
				if slug == "groupdance":
					clones[int(object.definition.clone)] = true
				if slug == "whipswordbal":
					spikes[roundi(absf(object.origin.x - origin.x))] = true
				if slug == "excalibur":
					var clock := int(object.delay_ms)
					rain_points[clock] = object.origin
					if clock >= 1120 and magic_active:
						for layer: Dictionary in object.definition.tracks:
							element_flash = element_flash or str(layer.ani).ends_with("_saberboom_" + control.element + ".ani")
				if slug == "devilslash":
					if not object.frames.is_empty() and int(object.definition.trigger_frame) == 0:
						multi_objects[object.get_instance_id()] = true
					if not object.frames.is_empty() and int(object.definition.trigger_frame) == 10 and finish_frame == -1:
						finish_frame = actor.animated_sprite.frame
					if magic_active and is_instance_valid(object.renderer) and visible_effect(object.renderer):
						for t: Dictionary in object.definition.tracks:
							element_flash = element_flash or str(t.ani).contains("/" + control.element + "/")
		if not actor.skill_playing and control.objects.is_empty() and control.dark._drains.is_empty():
			break
		# 固定帧率跑得比墙钟快，逐帧清除命中顿帧。
		actor._hitstop_until_ms = 0
		if actor._hitstop_timer != null:
			actor._hitstop_timer.stop()
		actor._refresh_anim_speed()
		await process_frame
	bar.call("release_slot", "skill_e")
	if charging:
		Input.action_release("skill_e")
	if branch in ["hold", "extra"]:
		Input.action_release("attack")
	if branch == "cancel":
		Input.action_release("jump")
	if id == JobSkills.HANGOVER:
		if not held.is_empty():
			Input.action_release(held)
		var expected := float({"forward":100.0, "down":0.0, "cut":0.0}.get(branch, 1.0))
		var moved := (actor.position.x - origin.x) * (-1 if mirror else 1)
		print("LAND ", branch, " peak=", peak, " moved=", moved, " hits=", hits)
		check(is_equal_approx(moved, expected) and is_equal_approx(origin.y, actor.position.y), "白牙落点与纵深 " + branch)
		check(not control.hanging and actor.visual_root.position.is_equal_approx(visual), "白牙落斩恢复显示高度")
		if branch == "cut":
			check(cut and not actor.skill_playing and hits == 0 and control.objects.is_empty(), "悬挂被打断时不出斩击")
			return
		check(peak >= 130.0 and peak <= 180.0, "白牙升空高度")
		check(phases.keys() == ["hangoverstart_body", "hangoverhang_body", "hangoverfall_body", "hangoverattack_body", "hangover_end_body"], "白牙五段动作顺序")
	if slug == "blooddance":
		check(looping and control.loop_serial < 0, "循环声音启停")
		check(phases.has("blooddancefinish") == (branch != "cancel"), "血饮狂舞终结条件")
		if not miss and branch != "cancel":
			check(hits == (15 if branch == "hold" else 11), "血饮狂舞段数 " + str(hits))
	if not branch.is_empty() and slug == "magicswordshoot":
		check(phases.size() == 3 and phases.has("magicswordshot_" + branch + "_shoot_magic"), "魔剑发射 " + branch)
	if magic_active and slug != "magicswordshoot":
		for anim: String in phases:
			check(anim.ends_with("_magic"), "魔剑变体 " + slug + " " + anim)
	if id == JobSkills.COUNTER:
		check(hits == (0 if miss else 2), "招架反击两次快速斩击 " + str(hits))
		check(not actor.is_skill_hotbar_enabled(id), "反击消耗窗口")
	if slug == "wildwhip":
		check(looping and control.loop_serial < 0, "蛇腹剑·灭循环声启停")
	if slug == "thunderslash":
		check(phases.size() == (1 if miss else 3) and hits == (0 if miss else 5), "穿云空挥收招与固定目标四次追击")
	if slug == "atflash" and not miss:
		var expected := 3 if branch == "far" else 4
		if actor._get_weapon_type() == "katana" and int(actor.config.passive_levels.blademastery) > 0:
			expected += 1
		check(hits == expected, "瞬影三绝斩距离与太刀精通 " + str(hits))
	if slug == "whipswordbal":
		check(phases.size() == 1 and spikes.has_all([180,240,300]), "蛇腹剑破同一抬手生成三处地刺")
		if not miss:
			check(hits == (3 if branch == "overlap" else 2), "蛇腹剑破本体和相邻地刺按站位分别命中")
	if slug == "groupdance":
		check(clones.size() == (0 if miss else 5), "按目标范围生成分身")
		check(miss or hits >= 20, "群魔乱舞分身多段判定")
	if slug == "excalibur":
		check(rain_points.size() == 16, "雷鸣千军破八次落剑和八次爆炸")
		for i in 8:
			var point: Vector2 = rain_points.get(i * 100, Vector2.INF)
			var lane := (i + 1) % 3
			var x := (point.x - origin.x) * (-1.0 if mirror else 1.0)
			check(x >= [110, 190, 310][lane] and x <= [190, 310, 390][lane] and absf(point.y - origin.y) <= 80, "落剑区域 " + str(i))
			check(rain_points.get(1120 + i * 100) == point, "剑在自身位置爆炸 " + str(i))
		check(not magic_active or element_flash, "附魔爆炸特效")
		check(sfx < 80, "雷鸣千军破音效不重复派发 " + str(sfx))
	if slug == "dragonupex":
		check(phases.size() == 3 and hits == (0 if miss else 6), "裂刃天冲常规三段和剑阵")
	if slug == "devilslash":
		if not held.is_empty():
			Input.action_release(held)
		check(voice == 1, "恶即斩终结喊声不得重复")
		var cuts := int({"medium":10, "full":12, "extra":14}.get(branch, 8))
		check(finish_frame == 10 and control.devil.count == cuts, "恶即斩出刀和终结帧 " + branch)
		check(multi_objects.size() == 1, "恶即斩只发出一个连斩对象")
		check(is_equal_approx(absf(actor.position.x - origin.x), 0.0 if branch == "brake" else 156.96), "恶即斩冲刺 " + str(actor.position))
		check(miss or hits == 7, "恶即斩六次连斩和终结 " + branch)
		check(not magic_active or element_flash, "恶即斩属性刀光 " + control.element)
	if slug == "rustynail":
		check(hits == 2 and is_equal_approx(absf(actor.position.x - dummy.position.x), 100), "鬼缚钉落点与两段斩击")
		check(control.blade.active.is_empty() and actor.visual_root.position == visual, "鬼缚钉收招还原高度")
	if slug == "sliceimpact":
		check(is_equal_approx((actor.position.x - origin.x) * (-1 if mirror else 1), 400) and actor.animated_sprite.flip_h != mirror, "冲击斩转身和四百像素突进")
		check(hits == (0 if miss else 1), "冲击斩移动路径命中")
	if slug == "catharsis":
		check(phases.size() == (1 if miss else 5) and hits == (0 if miss else 16), "悬丝风暴首击确认与旋风计时")
	if slug == "wildflower":
		check(not phases.has("wildflowerstart2_body") and phases.has("wildflowerendb_body"), "黑夜之花地面分支")
	if not miss and id == JobSkills.Dark.DRAIN:
		check(control.dark.souls == 5, "灵魂摄取吸魂上限")
	if not miss and id == JobSkills.Dark.MADNESS:
		check(control.dark.souls == 0, "释魂狂怒命中耗魂")
	var expected_hits := {"moonlightslash":24, "revolvingsword":6, "blendingpain":7, "wildflower":7, "shakerblast":6, "overpace":5, "nightfall":3, "upperslash":6, "wildwhip":10, "clawblade":5, "doubleshot":2, "splitdemonsword":2, "daybreak":5}
	if not miss and expected_hits.has(slug):
		check(hits == int(expected_hits[slug]), "多段攻击 " + slug)
	if not miss and slug == "timeslash":
		check(phases.size() == 4 and hits == 4, "时空斩三击和终结")
	print("CAST ", slug, " ", branch, " hits=", hits, " fx=", flashes, " voice=", voice, " sfx=", sfx, " stages=", phases.size())
	if CUTIN_MS.has(slug):
		check(saw_portrait, "觉醒立绘未显示 " + slug)
		for tick in range(3 * fps):
			if control.cutin.portrait == null:
				break
			await process_frame
		check(control.cutin.portrait == null and not control.cutin.is_processing(), "立绘到时回收 " + slug)
	if slug == "weaponcombo" and actor._get_weapon_type() == "katana":
		verify_katana_voice(id, phases, magic_active)
	check(not actor.skill_playing and control.objects.is_empty(), "收招和对象回收 " + slug)
	check(flashes, "未显示特效 " + slug)
	if slug == "ragnarok":
		for suffix: String in ["01", "03", "05", "17", "18", "19", "23", "39"]:
			check(repaired_layers.has("ratkc_" + suffix + ".ani"), "诸神献祭延时挂接 " + suffix)
	if slug == "darkstrike":
		check(repaired_layers.has("slash_floor_dust.ani"), "塔莫斯落地尘土纹理")
	if slug in ["blooddance", "groupdance"] and not miss and branch != "cancel":
		var landed := false
		for file: String in ["whipsword_hit_01.ogg", "whipsword_hit_02.ogg"]:
			var stream := DnfRuntimeAssets.packed_sound_stream("sounds_char_swordman_f_effect.npk", file, actor._char_name)
			check(stream != null, "蛇腹剑音频可解码 " + file)
			landed = landed or sound_streams.has(stream)
		check(landed, "原生蛇腹剑命中声 " + slug)
	# 群魔乱舞本体只有语音，全部技能声均由命中范围内生成的分身发出。
	if slug == "groupdance" and miss:
		check(not has_skill_stream(slug, "sfx", sound_streams), "无目标不能播放分身攻击音")
	else:
		check(has_skill_stream(slug, "sfx", sound_streams), "未匹配到本招音效文件 " + slug)
	# 原生 RANDOM 中保留静音权重。重复真实施放，至少一次收到可解码的人声流。
	if voice == 0 and slug in ["weaponcombo", "changesword", "sliceimpact", "darkstrike", "dangeroushook", "rustynail"] and attempt < 15:
		await cast(id, slug, attempt + 1)
		return
	check(has_skill_stream(slug, "voice", voice_streams), "未匹配到本招喊声文件 " + slug)
	verify_voice(slug)
	if not miss and slug in ["ragnarok", "phnom"]:
		check(hits == (17 if slug == "ragnarok" else 14), "召唤技能段数 " + slug + " " + str(hits))
	if slug in BUFFS:
		check(control.buffs.has(slug), "增益未生效 " + slug)
	if slug in ["trace", "atfrenzy"]:
		var mult := 1.12 if slug == "trace" else 1.20
		check(is_equal_approx(actor.stats.attack, before_attack * mult), "增益攻强 " + slug)
		check(actor.get_speed_bonus_percent("move speed") > before_move, "增益移速 " + slug)
	if slug == "rapidstep":
		check(is_equal_approx(absf(actor.position.x - origin.x), 500.0), "一花渡江地下城位移")
	if slug == "hermittriplestep":
		check(actor.position.is_equal_approx(origin) and hits == (0 if miss else 1), "樱花劫收刀归位")
	if slug == "fivecircle":
		check(actor.get_speed_bonus_percent("move speed") > before_move, "五气朝元速度")
	if slug == "overdrive":
		check(is_equal_approx(float(actor.get_attrs().get("physical critical hit", 0.0)), before_crit + 2.0), "人剑合一暴击率")
	if slug == "shadowhiding":
		check(not control.dark.hidden and is_equal_approx(actor.visual_root.modulate.a, 1.0), "遁行结束")
	if slug == "souldrain":
		check(hits == (0 if miss else 11), "灵魂摄取持续段")
	if slug == "congest":
		check(is_equal_approx(actor.stats.attack, before_attack * 1.15), "暗影蓄能增幅")
	check((hits == 0) if miss or slug in BUFFS or slug == "shadowhiding" else (hits > 0), "命中 " + slug)
