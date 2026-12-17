extends SceneTree
## 三职业全部转职、亮灰目录、快捷栏预设与拖放、存档隔离与实际技能输入。
const Loadout := preload("res://main/player/DnfSkillLoadout.gd")
var fails: int = 0
var last_mouse := Vector2.ZERO

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func check_default_slots(player: Node, hud: Node, role: String, job: int) -> void:
	var expected := {
		1: "magicswordshoot excalibur devilslash dragonupex jackcatch thunderslash laevateinn upperslash weaponcombo atflash halfmoon breaksworddance atspeedslash timeslash",
		2: "fistofexplosion blastsword cometblade rapidstep zweivoltageex soarcut moonlightslash overblowslash nearblow dualweapon coalban flowerbladedance bigjang fatalflower",
		3: "blooddance groupdance darkstrike phnom blooddemonsword clawblade ragnarok whipswordbal snakedance pikesword wildwhip gigaslash ultimateblade gigablade",
		4: "buckshot shadowpuppet blackmirror madness deadlycape destroyer punishment shadowlancer shadowharvest shadowbinding scaffold souldrain starfall doomsday",
		5: "wildflower deepdusk shakerblast nightfall lastorder blackout daybreak blendingpain dangeroushook hangover shatteredglass overpace catharsis showdown",
	}
	if role == "Gunner_female":
		expected = {
			1: "headshot revolvercriticaldamageup multiheadshot turningshoot atgunner_suppressingfire randomshoot chainsnatch multiheadshotex atgunner_chaindevider doublegunhawk fastknee atgunner_killpoint twingunblade atgunner_bloodnchain",
			2: "subweaponstuckdown laserrifle blizzardthrowerboost stinger fm31 uraniumbomb steyrheavyrifle extruder atgunner_plasmaboost atgunner_pt_15 atgunner_fsc_7 stingerex ancienttrigger atgunner_operationraze",
			3: "atgunner_hs12 g3 atgunner_gspfalcon robotez8ex robotsexplosion robottempester g2 mechadrop sparrowfactory atgunner_magneticfield robotics g0 atgunner_mecabolt g1",
			4: "atgunner_openfire flamebullet armorbullet freezebullet flashmineex atovercharge atgunner_g96thermobaricgranade atgunner_gravitygrenade napalmbomb nielsniping atgunner_pistolcarbine c4remoteex empstorm atgunner_dday",
		}
	var grid := hud.get_node("SkillBar/Slots") as GridContainer
	var extended := role in ["GhostKnight_female","Gunner_female"] and expected.has(job)
	check(grid.columns == (7 if extended else 6), role + " 快捷栏列数 " + str(job))
	check(grid.get_node("SlotCtrl").visible == extended and grid.get_node("SlotAlt").visible == extended, "第七列随转职显隐")
	if not extended:
		return
	var layout: Dictionary = player.get_hotbar()
	var slugs: PackedStringArray = expected[job].split(" ")
	check(layout.size() == 14, role + " 实机十四槽 " + str(job))
	for i in slugs.size():
		var cell := grid.get_child(i) as Control
		var key := ("skill/atgunner/" if role == "Gunner_female" else "skill/atswordman/") + slugs[i] + ".skl"
		var action: String = ["skill_q","skill_w","skill_e","skill_r","skill_t","skill_y","skill_ctrl",
			"skill_a","skill_s","skill_d","skill_f","skill_g","skill_h","skill_alt"][i]
		check(layout.get(action) == key and cell.get("skill_key") == key, role + " 快捷栏 " + action + " " + key)
		check(cell.get_node("Icon").texture != null, role + " 快捷栏图标 " + action)

const SP_COUNTS := {"GhostKnight_male":[18,48,48,43,40,43],"GhostKnight_female":[10,39,37,31,35,36],"Gunner_female":[17,44,40,40,46,42]}
const TP_COUNTS := {"GhostKnight_male":[13,22,22,21,22,23],"GhostKnight_female":[10,22,22,21,23,20],"Gunner_female":[12,20,20,21,24,21]}

func check_source_tree(player: Node, catalog: Dictionary, skills: Dictionary, role: String) -> void:
	var fifth: String = {"GhostKnight_male":"剑影","GhostKnight_female":"刃影","Gunner_female":"协战师"}[role]
	check(catalog.native_professions.size() == 6 and catalog.native_professions[5] == fifth, role + " 第五转职")
	var seen: Dictionary = {}
	for page: String in ["sp", "tp"]:
		var jobs: Dictionary = catalog.pages[page].jobs
		var counts: Array = SP_COUNTS[role] if page == "sp" else TP_COUNTS[role]
		check(jobs.size() == 6 and jobs["5"].native_job == "extype" and jobs["0"].native_job == "none", role + " 六组独立")
		for index in 6:
			var nodes: Array = jobs[str(index)].nodes
			check(nodes.size() == counts[index], role + " " + page + " 节点数 " + str(index))
			for node: Dictionary in nodes:
				var key: String = node.skill_key
				if not seen.has(key):
					seen[key] = []
				if index not in seen[key]:
					seen[key].append(index)
	for key: String in seen:
		var owners: Array = catalog.skills[key].professions
		check(owners.size() == seen[key].size(), "职业数 " + key)
		for owner: float in owners:
			check(int(owner) in seen[key], "节点归属 " + key)
		var entry: Dictionary = skills[key]
		check(entry.catalog_source.pvf_path == key and entry.catalog_source.pvf_sha256 == catalog.source.pvf_sha256, "目录来源 " + key)
		if role != "GhostKnight_female" and seen[key] == [5]:
			check(not player.is_skill_available(key) and not player.assign_hotbar_skill("skill_h",key) and not player.try_cast_skill_key(key), "未开放职业不能施放 " + key)
	if role == "GhostKnight_male":
		check(not catalog.skills.has("skill/swordman/stateofinvisiblesword.skl"), "旧树无形剑意已退役")
	elif role == "Gunner_female":
		check(not catalog.skills.has("skill/atgunner/magicalchangeex.skl"), "旧树魔攻转换已退役")
		check(player.is_skill_implemented("skill/atgunner/atdustshoot.skl"), "烟尘弹接入公共技能")
	else:
		check(not catalog.skills.has("skill/atswordman/armormasteryleathervb.skl"), "旧布甲节点已退役")

func check_native_page(window: Control, catalog: Dictionary, page: String, job: int, role: String) -> void:
	var expected: Dictionary = {}
	var edges: int = 0
	for record: Dictionary in catalog.pages[page].jobs[str(job)].nodes:
		expected[str(record.skill_key)] = record
		edges += record.next.size()
	var actual: int = 0
	var positions: Dictionary = {}
	for button: Button in window.get("_skill_buttons"):
		var key: String = str(button.get_meta("skill_key"))
		if not button.has_meta("native_index"):
			check(page == "sp" and button.get_parent().name == "CommonSkills", "only generic SP skills occupy header")
			continue
		actual += 1
		check(expected.has(key), "tree has no appended grid skill " + key)
		if not expected.has(key):
			continue
		var record: Dictionary = expected[key]
		check(int(button.get_meta("native_index")) == int(record.index), "native skill index " + key)
		var at: Array = record.position
		if role == "Gunner_female" and page == "sp" and job == 1 and int(record.index) == 23:
			check(at[0] == 0 and at[1] == 201, "保留女漫游源重叠坐标")
			at = [94, 201]
		check(button.position == Vector2(40+at[0],at[1]), "native skill coordinate " + key)
		check(not positions.has(button.position), "技能图标不重叠 " + key)
		positions[button.position] = key
	check(actual == expected.size(), "complete active and passive native tree")
	# 刷新后的旧连线已排队释放，不能计入当前树。
	var actual_edges: int = 0
	for line: Node in window.get_node("SkillTreeScroll/SkillGrid/ConnectionLines").get_children():
		if not line.is_queued_for_deletion():
			actual_edges += 1
	check(actual_edges == edges, "all native next links are retained")
	var awakening_jobs: Dictionary = {
		"hundredsword":1,"tombstonerainex":2,"hellbenter":3,"waveeye":4,"swordman_lightninggod":4}
	var stem_path: String = "skill/swordman/"
	if role == "GhostKnight_female":
		awakening_jobs = {"license":5,"daybreak":5,"timeslash":1,"fatalflower":2,"gigablade":3,"doomsday":4}
		stem_path = "skill/atswordman/"
	elif role == "Gunner_female":
		awakening_jobs = {"multiheadshotex":1,"nielsniping":4}
		stem_path = "skill/atgunner/"
	if page == "sp":
		for stem: String in awakening_jobs:
			var key: String = stem_path + stem + ".skl"
			check(expected.has(key) == (job == awakening_jobs[stem]), "awakening belongs only to native profession " + stem)

func move_mouse(point: Vector2, down: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - last_mouse
	last_mouse = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	Input.parse_input_event(event)
	await process_frame

func check_blademastery_pixels(window: Control) -> void:
	# 用户指出的太刀精通：原生亮34/灰35均28px，实际窗口不能放大到32px或再去色。
	var native: Image = DnfRuntimeAssets.img_frame_texture("Character/Swordman/Effect/SkillIcon.img",35,"GhostKnight_male").get_image()
	check(native.get_size() == Vector2i(28,28), "blade mastery native grey is 28x28")
	for button: Button in window.get("_skill_buttons"):
		if button.get_meta("skill_key") != "skill/swordman/blademastery.skl":
			continue
		var icon: TextureRect = button.get_node("Icon")
		check(icon.texture.get_image().get_data() == native.get_data(), "blade mastery uses source grey frame 35 without shader")
		var screen: Image = root.get_texture().get_image()
		var origin := Vector2i(icon.get_global_rect().get_center() - Vector2(14,14))
		var mismatch: int = 0
		var compared: int = 0
		for y in 28:
			for x in 28:
				var expected: Color = native.get_pixel(x,y)
				if expected.a < 0.999:
					continue
				compared += 1
				var actual: Color = screen.get_pixel(origin.x+x,origin.y+y)
				if absf(actual.r-expected.r)>0.01 or absf(actual.g-expected.g)>0.01 or absf(actual.b-expected.b)>0.01:
					mismatch += 1
		check(compared > 0 and mismatch == 0, "blade mastery actual screen pixels match native grey 1:1, diff=" + str(mismatch))
		return
	check(false,"blade mastery is visible in base native tree")

func mouse_left(point: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.pressed = down
	Input.parse_input_event(event)
	await process_frame

func check_job_idle(player: Node, role: String, title: String) -> void:
	var sprite: AnimatedSprite2D = player.animated_sprite
	player._play_animation(player.State.Stay)
	var stay_ms := {"GhostKnight_male": 720, "GhostKnight_female": 1500, "Gunner_female": 3450}
	var rest_count := {"GhostKnight_male": 4, "GhostKnight_female": 21, "Gunner_female": 18}
	check(sprite.sprite_frames.get_frame_count(&"Rest") == rest_count[role], title + " 休闲帧数")
	if role == "Gunner_female":
		check(sprite.sprite_frames.get_frame_count(&"Stay") == 14, "女枪站姿保留重复帧")
	player._advance_body_animation(stay_ms[role] * 0.001 + 0.01)
	if title == "剑皇":
		var effects: Node = player._job_effects
		var track: Dictionary = effects.tracks[0]
		var sequence: Array = player.anim_frame_seq.SwordEmperorIdle
		check(sequence.size() == 45 and track.definition.frames.size() == 34, "90us 剑皇身体和剑光帧数")
		check(PackedInt32Array(sequence.slice(22, 28)) == PackedInt32Array([5, 6, 7, 8, 8, 8]), "剑皇收手帧序")
		# 分别检查 PVF 标称时间和角色时钟的实际跨帧。后者按项目三速约定逐帧截断毫秒。
		var source_ms := 0
		var elapsed := 0.0
		var boundary := {}
		for i in sequence.size():
			source_ms += roundi(sprite.sprite_frames.get_frame_duration(sprite.animation, i) * 1000.0)
			elapsed += player._body_clock.frame_seconds(sprite, i)
			boundary[i + 1] = elapsed
			if i == 21:
				check(source_ms == 2940, "剑皇 PVF 收手起点")
		check(source_ms == 8220, "剑皇 PVF 完整周期")
		player._advance_body_animation(1.06)
		effects.update_at(5000.0)
		check(sprite.animation == &"SwordEmperorIdle" and int(sequence[sprite.frame]) == 123,
			"剑皇伸手帧")
		check(track.sprite.visible and track.definition.frames[track.index].index == 13 and player.current_state == player.State.Stay, "剑皇亮剑同步")
		player._advance_body_animation(boundary[22] - 2.57 - 0.01)
		check(sprite.frame == 21 and int(sequence[sprite.frame]) == 123, "收手前一帧手臂仍伸直")
		for layer: Sprite2D in player._equip_layer_sprites.get("weapon", {}).values():
			check(not layer.visible, "亮剑时隐藏普通武器")
		player._advance_body_animation(0.02)
		effects.update_at(5380.0)
		check(sprite.frame == 22 and track.sprite.visible and track.definition.frames[track.index].index == 18,
			"收手第一帧剑光保留余辉")
		var restored := false
		for layer: Sprite2D in player._equip_layer_sprites.get("weapon", {}).values():
			restored = restored or (layer.visible and layer.texture != null)
		check(restored, "收手第一帧就恢复原武器")
		player._advance_body_animation(boundary[26] - boundary[22])
		effects.update_at(5700.0)
		check(sprite.frame == 26 and not track.sprite.visible, "剑光消失，仍在收手")
		player._advance_body_animation(elapsed - boundary[26])
		check(sprite.animation == &"SwordEmperorIdle" and sprite.frame == 0, "循环不插入普通站姿")
		for state: int in [player.State.Move, player.State.Attack1]:
			player._play_animation(player.State.Stay)
			player._advance_body_animation(2.57)
			effects.update_at(8000.0)
			check(track.sprite.visible, "亮剑可重复进入")
			player._change_state(state)
			effects.update_at(8010.0)
			check(not track.sprite.visible and player.job_idle_animation() == &"", "移动和普攻可打断亮剑")
			player._change_state(player.State.Stay)
		player._advance_body_animation(2.57)
		player.set_awakening_stage(1)
		check(sprite.animation == &"Stay" and player.job_idle_animation() == &"", "切换觉醒立即取消亮剑")
		player.set_awakening_stage(2)
		return
	check(player.job_idle_animation() == &"Rest", title + " 进入共用休闲动作")
	player._change_state(player.State.Move)
	check(player.job_idle_animation() == &"" and sprite.animation == &"Move", title + " 移动打断")
	player._change_state(player.State.Stay)

func check_awakening(player: Node, role: String) -> void:
	var names := [[], ["剑魂", "剑圣", "剑神"], ["鬼泣", "弑魂", "黑暗君主"],
		["狂战士", "狱血魔神", "帝血弑天"], ["阿修罗", "大暗黑天", "天帝"]]
	var base_preset := "鬼剑士"
	var effects := [[0, 0, 2, 0, 0], [0, 0, 2, 0, 0], [0, 4, 3, 0, 0]]
	var layers := [[0, 1, 0, 2, 1], [0, 1, 0, 2, 1], [0, 2, 0, 4, 2]]
	if role == "GhostKnight_female":
		base_preset = "女鬼剑"
		names = [[], ["驭剑士", "剑宗", "剑皇"], ["流浪武士", "剑豪", "剑帝"],
			["契魔者", "剑魔", "弑神者"], ["暗殿骑士", "暗帝", "裁决女神"], ["刃影", "斩夜", "夜皇"]]
		effects = [[0, 1, 1, 2, 2, 0], [0, 1, 1, 2, 2, 0], [0, 1, 2, 3, 2, 0]]
		layers = [[0, 0, 0, 0, 0, 2], [0, 0, 0, 0, 0, 2], [0, 0, 0, 0, 0, 2]]
	elif role == "Gunner_female":
		base_preset = "枪手"
		names = [[], ["漫游枪手", "沾血蔷薇", "绯红玫瑰"], ["枪炮师", "重炮掌控者", "风暴骑兵"],
			["机械师", "机械之心", "机械之灵"], ["弹药专家", "战争女神", "芙蕾雅"]]
		effects = [[0, 0, 0, 4, 0], [0, 0, 0, 4, 0], [0, 0, 0, 4, 0]]
		layers = [[0, 2, 3, 0, 3], [0, 4, 3, 0, 3], [0, 4, 3, 0, 3]]
	var info: Control = player.get("_userinfo_ui")
	var button: Button = info.get_node("Tabs/Awakening")
	var weapon: Dictionary = player._equipment_config.get("weapon", {})
	var personal: Dictionary = player._equipment_config.duplicate(true)
	var presets: Dictionary = player.get_equipment_presets()
	for index in range(1, names.size()):
		player.set_growtype(index)
		check(button.visible and player.awakening_stage == 0, "转职初始阶段")
		var hotbar: Dictionary = player.get_hotbar().duplicate()
		for stage in 3:
			if stage > 0:
				button.pressed.emit()
			var title: String = names[index][stage]
			var preset: String = title if stage > 0 else base_preset
			check(player.get_equipment_preset_error(preset).is_empty(), title + " 预设图层齐全")
			for part: String in ["skin", "cap", "hair", "face", "neck", "coat", "pants", "belt", "shoes"]:
				var id := str(presets[preset].get(part, ""))
				check(str(player._equipment_config.get(part, {}).get("id", "")) == id, title + " 时装 " + part)
				if not id.is_empty():
					check(player._equip_layer_textures.has(part), title + " 已加载 " + part)
			check(player._equipment_for_save() == personal, title + " 自动套装不污染个人穿戴")
			check(player.get_node("NameTag").text == title and info.get_node("Character/Identity/Job").text == "[" + title + "]", title + " 名字同步")
			check(player.get_hotbar() == hotbar and player._equipment_config.get("weapon", {}) == weapon, title + " 不改快捷栏或武器")
			var tracks: int = player._job_effects.tracks.size() if is_instance_valid(player._job_effects) else 0
			check(tracks == effects[stage][index], title + " 独立动画轨")
			check(player._equip_layer_sprites.get("growtype", {}).size() == layers[stage][index], title + " 随身体层")
			check_job_idle(player, role, title)
			if role == "GhostKnight_female" and index == 5:
				for layer: String in ["keeper_c", "keeper_d"]:
					var frames: Dictionary = player._equip_layer_textures.get("growtype", {}).get(layer, {})
					check(not frames.is_empty(), title + " 刃影职业层 " + layer)
		player.set_growtype(0)
		check(player._equipment_config == personal, "恢复个人穿戴")
		check(not button.visible and player.awakening_stage == 0 and not player._equipment_config.has("growtype"), "未转职清理外观")
		player.set_growtype(index)
		check(player.awakening_stage == 2, "职业单独记忆觉醒")
		player.cycle_awakening()
		check(player.awakening_stage == 0, "二觉切回转职")
	player.set_growtype(0)

func run() -> void:
	DirAccess.make_dir_recursive_absolute("res://.tmp/skill_catalog")
	root.size = Vector2i(1119, 600)
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var menu: Node = load("res://main/ui/TownMenu.gd").new()
	holder.add_child(menu)
	var hud: Node = root.get_node("GameHUD")
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var path: String = "res://main/player/%s/%s_skills.json" % [role, role]
		var original: String = ConfigStore.read_text(path).sha256_text()
		var player: Node = load("res://main/player/%s/%s.tscn" % [role, role]).instantiate()
		holder.add_child(player)
		player.position = Vector2(560, 350)
		for frame in 40:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		hud.bind_player(player)
		hud.bind_player(player)
		# 男鬼剑的技能预热也订阅快捷栏，只统计属于 HUD 的连接。
		var hud_connections := 0
		for connection: Dictionary in player.hotbar_changed.get_connections():
			if connection.callable.get_object() == hud:
				hud_connections += 1
		check(hud_connections == 1, role + " HUD signal deduplicated")
		var window: Control = player.get("_skillshop_ui")
		var implemented: Array[String] = []
		var skills: Dictionary = player.call("_get_skills_json")
		var native: Dictionary = player.get_native_skill_catalog()
		check_source_tree(player, native, skills, role)
		check_awakening(player, role)
		if role == "GhostKnight_male":
			check(player._get_growtype_names() == ["鬼剑士","剑魂","鬼泣","狂战士","阿修罗"], "male exposes only base and four professions")
			player.set_growtype(5)
			check(player.growtype_index == 0, "removed saved SwordGhost profession returns to base")
		elif role == "GhostKnight_female":
			check(player._get_growtype_names() == ["鬼剑士","驭剑士","流浪武士","契魔者","暗殿骑士","刃影"], "female retains all five professions")
			player.set_growtype(5)
			check(player.growtype_index == 5 and player.get_node("NameTag").text == "刃影", "female fifth profession is reachable and named")
			var info: Control = player.get("_userinfo_ui")
			info.call("refresh")
			check(info.get_node("Character/Identity/Job").text == "[刃影]", "identity uses corrected profession instead of raw CHR placeholder")
			check(native.common.size() == 13, "female keeps thirteen source generic skills")
		else:
			check(player._get_growtype_names() == ["神枪手","漫游枪手","枪炮师","机械师","弹药专家"], "gunner retains base and four professions")
			player.set_growtype(5)
			check(player.growtype_index == 0, "协战师未开放时回到基础职业")
			check(native.common.size() == 11, "gunner has all eleven current generic skills")
		for key: String in skills:
			if player.is_skill_implemented(key):
				implemented.append(key)
		check(implemented.size() == {"GhostKnight_male":97,"GhostKnight_female":109,"Gunner_female":92}[role], role + " actual connected skill count " + str(implemented.size()))
		if role == "GhostKnight_male":
			check("skill/swordman/backstepcutter.skl" in implemented, "剑魂后跳斩进入可用技能目录")
			for slug: String in ["sacrifice", "swordman_sacrifice", "reckless", "diehard", "defaneblood"]:
				check("skill/swordman/" + slug + ".skl" in implemented, "狂战士增益已接入 " + slug)
		for job in player._get_growtype_names().size():
			player.set_growtype(job)
			check_default_slots(player, hud, role, job)
			window.open()
			await process_frame
			var buttons: Array = window.get("_skill_buttons")
			var expected: int = 0
			if not native.is_empty():
				if role == "Gunner_female":
					check(player.is_skill_available("skill/atgunner/atdustshoot.skl"), "烟尘弹在所有开放职业可用")
				elif role == "GhostKnight_male":
					for slug: String in ["overdrive","autoguard","flowmindpowerup"]:
						check(player.is_skill_available("skill/swordman/"+slug+".skl") == (job == 1), "剑魂专属增益 "+slug)
				expected = native.common.size() + int(SP_COUNTS[role][job])
				check_native_page(window,native,"sp",job,role)
				if role == "Gunner_female":
					var common_keys: Array[String] = []
					for button: Button in window.get_node("CommonScroll/CommonSkills").get_children():
						common_keys.append(str(button.get_meta("skill_key")))
					var expected_common: Array[String] = []
					for stem: String in ["basicattackup","backstep","quickstanding","jumppowerup","magicalattackup","superarmoroncast","throwmastery","physicalcriticalhitup","magicalcriticalhitup","physicalbackattackcritical","magicalbackattackcritical"]:
						expected_common.append("skill/atgunner/"+stem+".skl")
					check(common_keys == expected_common, "gunner active and passive generic skills appear together for job " + str(job))
				if role == "GhostKnight_male":
					check(player.is_skill_available("skill/swordman/gorecross.skl"), "全职业开放十字斩")
					check(player.is_skill_available("skill/swordman/moonlightslash.skl"), "全职业开放月光斩")
				if role == "GhostKnight_female":
					for stem: String in ["license","professional","trace","doubleshot","daybreak","rustynail"]:
						var key: String = "skill/atswordman/" + stem + ".skl"
						check(player.call("_skill_in_current_growtype",skills[key]) == (job == 5), "Spectre skill never leaks into base/original jobs " + stem)
			else:
				for key: String in skills:
					var belongs: bool = false
					for owner: float in skills[key].get("growtype", []):
						belongs = belongs or int(owner) == 0 or int(owner) == job
					if belongs and skills[key].get("type", "") == "[active]":
						expected += 1
			check(expected == buttons.size(), role + " job catalog matches native membership " + str(job))
			check(window.get_global_rect().end.y < hud.get_node("SkillBar").get_global_rect().position.y, "native window leaves shortcut bar accessible")
			for button: Button in buttons:
				var key: String = str(button.get_meta("skill_key"))
				var enabled: bool = key in implemented and player.is_skill_available(key)
				check(button.disabled != enabled, "disabled matches implementation " + key)
				var entry: Dictionary = skills[key]
				var has_native_grey: bool = not str(entry.get("icon_disabled_img", "")).is_empty() and int(entry.get("icon_disabled_index", -1)) >= 0
				check((button.get_node("Icon").material == null) == (enabled or has_native_grey), "native grey frame precedes shader " + key)
				check(button.get_node("Icon").stretch_mode == TextureRect.STRETCH_KEEP_CENTERED, "icon retains native pixel size " + key)
				check(button.get_node("Icon").texture != null, "native icon exists " + key)
				if not enabled:
					check(button.call("_get_drag_data", Vector2.ZERO) == null, "disabled has no drag data")
			for key: String in player.get_hotbar().values():
				check(player.is_skill_available(key), "defaults never expose another job")
			# 被动条目同样按职业显示，全部未接入时不能冒充已学被动。
			window.get_node("Type2").pressed.emit()
			if not native.is_empty():
				var tp_count: int = int(TP_COUNTS[role][job])
				check(window.get("_skill_buttons").size() == tp_count, "native TP count " + str(job))
				check_native_page(window,native,"tp",job,role)
			for button: Button in window.get("_skill_buttons"):
				var key: String = str(button.get_meta("skill_key"))
				check(skills[key].get("type", "") == "[passive]" and button.disabled, "passive page is filtered and disabled")
				check(button.get_node("Icon").texture != null, "TP 图标 " + key)
			window.get_node("Type1").pressed.emit()
			if DisplayServer.get_name() != "headless" and (not native.is_empty() or job in [0,1]):
				await RenderingServer.frame_post_draw
				if role == "GhostKnight_male" and job == 0:
					check_blademastery_pixels(window)
				root.get_texture().get_image().save_png("res://.tmp/skill_catalog/%s_%d.png" % [role,job])
		# 真实鼠标走Godot拖拽链，覆盖_get_drag_data/预览/命中/放下，而非只调映射函数。
		player.set_growtype(1)
		window.open()
		await process_frame
		if role == "GhostKnight_male":
			for button: Button in window.get("_skill_buttons"):
				if button.get_meta("skill_key") == "skill/swordman/upperslash.skl":
					check(button.position == Vector2(275,0), "upper slash uses native profession tree coordinate")
		var source_button: Button = null
		for candidate: Button in window.get("_skill_buttons"):
			if not candidate.disabled:
				source_button = candidate
				break
		check(source_button != null, "has an available icon for native mouse drag")
		var from: Vector2 = source_button.get_global_rect().get_center()
		var to: Vector2 = hud.get_node("SkillBar/Slots/SlotH").get_global_rect().get_center()
		var drag_key: String = str(source_button.get_meta("skill_key"))
		await move_mouse(from, false)
		await mouse_left(from, true)
		await move_mouse(from + Vector2(20, 10), true)
		await move_mouse(to, true)
		check(root.gui_is_dragging(), role + " actual mouse begins native drag")
		await mouse_left(to, false)
		check(player.get_hotbar().get("skill_h") == drag_key, role + " actual mouse drop reaches HUD")
		# 改绑正在按住的蓄力键，必须释放原技能，不能等待新槽位上的技能松手。
		if role == "GhostKnight_male":
			var charge_key: String = "skill/swordman/momentaryslash.skl"
			player.assign_hotbar_skill("skill_f", charge_key)
			player.call("_change_state", player.State.Stay)
			root.get_node("SkillManager").get("_cooldowns").clear()
			player.get("stats").mp = 100000
			hud.get_node("SkillBar").trigger_slot("skill_f")
			check(player.get("_charging_skill_key") == charge_key, "shortcut begins real charge")
			player.assign_hotbar_skill("skill_f", drag_key)
			check(player.get("_charging_skill_key") == "", "rebinding releases original held charge")
			player.call("_change_state", player.State.Stay)
		player.set_growtype(0)
		window.open()
		if role == "GhostKnight_female":
			check(not player.call("_skill_in_current_growtype", skills["skill/atswordman/shadowlancer.skl"]), "broad fitness does not leak dark templar skill into base job")
		var base_key: String = "skill/" + {"GhostKnight_male":"swordman", "GhostKnight_female":"atswordman", "Gunner_female":"atgunner"}[role] + "/backstep.skl"
		var second: String = ""
		for key: String in implemented:
			if key != base_key and player.is_skill_available(key):
				second = key
		for action: String in Loadout.ACTIONS:
			player.clear_hotbar_skill(action)
		var bar: Control = hud.get_node("SkillBar")
		for action: String in Loadout.ACTIONS:
			var slot: Control = bar.get_node("Slots/" + bar.KEY_SLOTS[action])
			var data: Dictionary = {"dnf_skill_player":player.get_instance_id(), "skill_key":base_key}
			check(slot.call("_can_drop_data", Vector2.ZERO, data), "all twelve slots accept valid skill")
			slot.call("_drop_data", Vector2.ZERO, data)
			check(player.get_hotbar().get(action) == base_key, "drop routes mapping")
			check(slot.get_node("Icon").visible and slot.get_node("Icon").texture != null, "all slots show native icon")
			check(hud.get("_hotbar") == player.get_hotbar(), "HUD updates immediately")
		check(player.get_hotbar().size() == 1, "catalog rebind deduplicates")
		player.assign_hotbar_skill("skill_q", base_key)
		player.assign_hotbar_skill("skill_w", second)
		var target: Control = bar.get_node("Slots/SlotW")
		var swap: Dictionary = {"dnf_skill_player":player.get_instance_id(),"skill_key":base_key,"source_action":"skill_q"}
		target.call("_drop_data", Vector2.ZERO, swap)
		check(player.get_hotbar().get("skill_w") == base_key and player.get_hotbar().get("skill_q") == second, "slot drag exchanges")
		swap.dnf_skill_player = 123
		check(not target.call("_can_drop_data", Vector2.ZERO, swap), "reject another character")
		swap.dnf_skill_player = player.get_instance_id()
		check(not target.call("_can_drop_data", Vector2.ZERO, swap), "reject stale source slot")
		player.set_growtype(1)
		var specialist: String = ""
		for key: String in implemented:
			if player.is_skill_available(key) and 0.0 not in skills[key].get("growtype", []):
				specialist = key
		check(not specialist.is_empty(), "has connected profession skill")
		var saved_entry: Dictionary = skills[specialist]
		skills[specialist] = saved_entry.duplicate(true)
		skills[specialist].required_level = 999
		skills[specialist].current_level = 0
		check(player.is_skill_available(specialist), "character and learning levels never gate connected skill")
		skills[specialist] = saved_entry
		player.assign_hotbar_skill("skill_h", specialist)
		player.set_growtype(0)
		check(player.get_hotbar().get("skill_q") == second, "base layout restored")
		check(not player.assign_hotbar_skill("skill_h", specialist), "unadvanced cannot assign profession skill")
		check(not player.try_cast_skill_key(specialist), "unadvanced cannot cast profession skill")
		check(not target.call("_can_drop_data", Vector2.ZERO, {"dnf_skill_player":player.get_instance_id(),"skill_key":specialist}), "job change invalidates old drag")
		player.set_growtype(1)
		check(player.get_hotbar().get("skill_h") == specialist, "profession layout restored")
		var saved := Loadout.new()
		var save_path: String = "res://.tmp/skill_catalog/%s.json" % role
		ConfigStore.write_json(save_path, {})
		saved.setup(role, save_path)
		saved.store(1, player.get_hotbar())
		saved.set_awakening_stage(2)
		saved.store(1, player.get_hotbar())
		var reloaded := Loadout.new()
		reloaded.setup(role, save_path)
		check(int(reloaded.awakening_stages.get("1", 0)) == 2, "重启保留二觉，不被快捷栏保存覆盖")
		check(reloaded.growtype == 1 and reloaded.get_profile(1, {}) == player.get_hotbar(), "restart loadout roundtrip")
		var other := Loadout.new()
		other.setup("another_role")
		check(other.profiles.is_empty() and other.growtype == 0, "tool and character isolation")
		# 右键移除、按键转发后跳，证明不只是更新图标。
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.pressed = true
		target.call("_gui_input", mouse)
		check(not player.get_hotbar().has("skill_w"), "right-click removes binding")
		player.assign_hotbar_skill("skill_q", base_key)
		player.call("_change_state", player.State.Stay)
		root.get_node("SkillManager").get("_cooldowns").clear()
		player.get("stats").mp = 100000
		bar.trigger_slot("skill_q")
		check(player.get("is_backstepping"), "hotbar actually starts backstep")
		window.open()
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		root.push_input(escape)
		await process_frame
		check(not window.visible and not menu.get("_is_open"), "Esc closes only skills")
		check(ConfigStore.read_text(path).sha256_text() == original, "never writes source skill config")
		if role == "GhostKnight_female":
			player.set_growtype(5)
			player.clear_hotbar()
			check(player.assign_hotbar_skill("skill_q",base_key), "Spectre can bind shared backstep")
			check(not player.is_skill_available("skill/atswordman/weaponcombo.skl"), "Spectre cannot borrow swordmaster body/skill")
			player.set_growtype(1)
			check(player.get_hotbar().get("skill_h") == specialist, "Spectre profile does not overwrite original profession")
			player.set_growtype(5)
			check(player.get_hotbar() == {"skill_q":base_key}, "Spectre has an independent shortcut layout")
			saved.store(5,player.get_hotbar())
			var fifth_saved := Loadout.new()
			fifth_saved.setup(role,save_path)
			check(fifth_saved.growtype == 5 and fifth_saved.get_profile(5,{}) == player.get_hotbar(), "fifth profession restart save roundtrip")
			check(fifth_saved.get_profile(1,{}) == reloaded.get_profile(1,{}), "fifth save retains first profession profile")
		hud.clear_player()
		check(target.get("player") == null and target.get_node("Icon").texture == null, "HUD unbind clears drop owner")
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("SKILL CATALOG DONE fail=", fails)
	quit(fails)
