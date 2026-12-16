extends "res://tools/dnf/Kof97Smoke.gd"
## 选角、实际出房、洛兰、换角及 HUD。所有存档使用本次运行的 .tmp 路径。
const Player := preload("res://main/player/Kof97/Kof97Player.gd")
const CID := PlayerFactory.KYO
const SELECT := "res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn"
const LORIEN := "res://main/scene/Lorien/Lorien.tscn"

var hud: Node
var saves: Node
var manager: Node
var temp: String
var impact_files: Array[String] = []
var voices: Array[AudioStream] = []


func _record_sfx(stream: AudioStream, _vol: float, _pan: float) -> void:
	var file := stream.resource_path.get_file()
	if file.begins_with("hit_slash_") or file in ["1a11.wav", "1a14.wav", "1a15.wav"]:
		impact_files.append(file)


func _record_voice(stream: AudioStream, _vol: float, _pan: float) -> void:
	voices.append(stream)


func _check(ok: bool, title: String) -> void:
	if not ok:
		fail += 1
		push_error("KOF97 WORLD " + title)


func _check_debug(actor: Player) -> void:
	var label := actor.debug_node
	var cid := actor.character_id
	_check(label != null and label.visible and "POS  g(" in label.text and "STATE  Stay" in label.text and "ANIM   ACT 000  f" in label.text, "待机调试文字 " + cid)
	_check(actor.get_node("NameTag").text == str(actor.config.get("name", "草薙京")), "角色名 " + cid)
	_check(actor._anim_bar_name.text == "ACT 000" and actor._anim_bar_fill.visible and actor._anim_bar_fill.size.x > 0.0 and actor._anim_bar_fill.size.x < actor._anim_bar_bg.size.x, "头顶动画进度 " + cid)
	_check(actor.combat.visible and actor.special.visible, "身体和离体判定框默认显示 " + cid)
	_check(actor.combat.z_index < actor.body.z_index and actor.special.z_index < actor.body.z_index, "身体和离体判定框在人物背后 " + cid)


func _run() -> void:
	hud = root.get_node("GameHUD")
	saves = root.get_node("SaveManager")
	manager = root.get_node("SceneManager")
	DirAccess.make_dir_recursive_absolute("res://.tmp")
	temp = "res://.tmp/kof97_%d_" % Time.get_ticks_usec()
	saves.load_current_character(temp + "selected.json")
	saves.load_character_towns(temp + "towns.json")
	var previous := PlayerFactory.current_cid()
	var select := (load(SELECT) as PackedScene).instantiate()
	manager.call("goto", select, "character_select")
	await _ticks(3)
	for cid: String in PlayerFactory.KOF_IDS:
		var button := select.get("_icon_buttons")[cid] as TextureButton
		_check(button.visible and button.get_viewport_rect().encloses(button.get_global_rect()), "入口在视口内 " + cid)
		button.pressed.emit()
		_check(select.get_node("KofCard/Portrait").texture != null and not select.get_node("BottomBar/StartBtn").disabled, "立绘和开始按钮 " + cid)
	select.get("_icon_buttons")[PlayerFactory.IORI].pressed.emit()
	_check(select.get_node("KofCard").visible and "八神庵" in select.get_node("KofCard/Title").text and PlayerFactory.current_cid() == previous, "八神庵选角不提前改档")
	select.get("_icon_buttons")[CID].pressed.emit()
	_check(select.get_node("KofCard").visible and PlayerFactory.current_cid() == previous, "浏览不改档")
	select.get_node("BottomBar/StartBtn").pressed.emit()
	await _ticks(8)
	var room := current_scene
	var actor := room.get("_player_instance") as Player
	_check(actor != null and room.get("initial_room") == true, "正式选角进入共享房间")
	if actor == null:
		quit(1)
		return
	# 测试离开时不写初始房间播放列表的轮播位置。
	room.set("initial_room", false)
	_check(ConfigStore.read_dict(temp + "selected.json").character_id == CID, "确认后持久化")
	_check(hud.visible and hud.get("_player") == actor and actor.get_hp() == 1000 and actor.get_mp() == 100, "正式角色属性及 HUD")
	_check_debug(actor)
	await _tap_key(KEY_F3)
	_check(not actor.debug_node.visible and not actor.combat.visible and not actor.special.visible, "F3 同步隐藏面板和两组判定框")
	_check(not actor.combat.shape_of("damage").disabled and actor._anim_bar_fill.visible, "隐藏判定框不关闭碰撞，名字和进度条保留")
	await _tap_key(KEY_F3)
	_check_debug(actor)
	_check(hud.get_node("NpcDialogue/Panel/Background").texture != null, "共享房间 NPC 对话底图")
	await _hotbar(actor)
	var exit := room.get_node("ExitArea_0").get_child(0) as CollisionShape2D
	print("KOF97 room=", actor.position, " exit=", exit.position, " town=", room.get("town_id"))
	actor.position.x = exit.position.x
	Input.action_press("down")
	for i in range(fps * 3):
		await _ticks(1)
		if current_scene != room:
			break
	Input.action_release("down")
	await _ticks(5)
	_check(current_scene != room and current_scene.get("_player_instance") is Player, "从房间步行过门到城镇")
	if current_scene != room:
		var town: Node = current_scene
		print("KOF97 town=", town.name)
		_check(ConfigStore.read_dict(temp + "towns.json").characters.has(CID), "主城写入正式角色分档")
		saves.load_character_towns(temp + "towns.json")
		_check(saves.get_character_room(CID).town == 1, "恢复艾尔文主城")
	manager.call("goto", (load(LORIEN) as PackedScene).instantiate(), "dungeon_lorien")
	await _ticks(5)
	actor = current_scene.get("_player") as Player
	_check(actor != null and actor.is_in_group("player") and hud.get("_player") == actor, "洛兰玩家、AI 索敌组和 HUD")
	await _combat(actor)
	await _swap()
	await _health(current_scene.get("_player") as Player)
	root.get_node("Global").current_character_id = ""
	saves.load_current_character(temp + "selected.json")
	_check(PlayerFactory.current_cid() == CID, "重载当前角色")
	saves.set("_character_persistence_enabled", false)
	saves.set("_town_persistence_enabled", false)
	root.get_node("AudioManager").stop_playlist()
	await _finish("WORLD")


func _hotbar(actor: Player) -> void:
	_check(not actor._skill_loadout.persistence_enabled, "工具模式未读写用户技能档")
	actor._skill_loadout.setup(CID, temp + "skills.json")
	var original := actor.get_hotbar()
	var key := str(original.skill_q)
	_check(original.size() == 12 and hud.get_node("SkillBar/Slots/SlotQ/Icon").texture != null, "十二槽默认图标")
	_check(actor.is_skill_hotbar_enabled(original.skill_a) and not actor.try_cast_skill_key(original.skill_w), "起手可用、派生拒绝裸放")
	await _tap("ui_skillshop")
	_check(actor._skillshop_ui.visible and actor._skillshop_ui.get("_skill_buttons").size() == 23, "K 键技能目录含后跳")
	var backstep := actor._backstep_skill_key()
	actor._skillshop_ui.call("_describe_skill", backstep)
	_check(actor.skill_icon_texture(backstep) != null and "↓ + C" in actor._skillshop_ui.get_node("Details").text, "后跳公共图标和操作指令")
	var unique_icons: Dictionary = {}
	for entry: Dictionary in actor.skills.entries:
		var texture := actor.skill_icon_texture("%s/%d" % [CID, int(entry.act)])
		if texture != null and texture.get_size() == Vector2(32, 32):
			unique_icons[texture.resource_path] = true
	_check(unique_icons.size() == 22, "整套招式独立图标")
	_check(not actor.get_node("Meter").visible, "技能树打开时收起能量栏")
	for id: int in [184,202]:
		var super_key := "%s/%d" % [CID,id]
		var super_icon := actor.skill_icon_texture(super_key)
		_check(super_icon != null and super_icon.get_size() == Vector2(32,32), "超必杀图标 " + super_key)
	_check(actor._skillshop_ui.get_node("SkillTreeScroll/SkillGrid/ConnectionLines").get_child_count() == 10, "技能树两条连招与两路反击")
	for id: int in [175,179,180]:
		var name_key := "%s/%d" % [CID,id]
		var icon := actor.skill_icon_texture(name_key)
		_check(icon != null and icon.get_size() == Vector2(32,32), "反击图标 " + name_key)
		if id != 175:
			actor._skillshop_ui.call("_describe_skill", name_key)
			_check("自动派生" in actor._skillshop_ui.get_node("Details").text, "反击详情标明自动派生")
			_check(not actor.try_cast_skill_key(name_key) and not actor.assign_hotbar_skill("skill_q", name_key), "自动分支不可手动施放或换槽")
	actor._skillshop_ui.call("_describe_skill", key)
	var detail := actor._skillshop_ui.get_node("DetailIcon") as TextureRect
	_check(detail.texture != null and detail.texture == actor.skill_icon_texture(key), "技能详情与快捷栏共用图标")
	var paths: Array[String] = []
	for slot: String in original:
		var icon := actor.skill_icon_texture(original[slot])
		_check(icon != null and not icon is AtlasTexture and icon.get_size() == Vector2(32, 32), "独立技能图标 " + slot)
		if icon != null:
			_check(not paths.has(icon.resource_path), "各招式使用不同图标")
			paths.append(icon.resource_path)
			var cell := hud.get_node("SkillBar/Slots/" + SkillBar.KEY_SLOTS[slot])
			_check(cell.get_node("Icon").texture == icon, "HUD 图标 " + slot)
	await _tap("ui_skillshop")
	_check(actor.get_node("Meter").visible and actor.energy == 50, "正式角色起始能量")
	await _tap("skill_space")
	_check(actor.is_guarding(), "正式角色空格接招")
	_check(not actor.try_cast_skill_key(backstep), "后跳不能打断技能")
	await _ticks(fps)
	var slots := hud.get_node("SkillBar")
	var origin := actor.position
	# 从键盘事件穿过 InputMap 和正式 HUD，不依赖快捷栏已装备后跳。
	for pressed: bool in [true, false]:
		for code: Key in [KEY_DOWN, KEY_C]:
			var event := InputEventKey.new()
			event.physical_keycode = code
			event.keycode = code
			event.pressed = pressed
			Input.parse_input_event(event)
		await _ticks(2)
	_check(actor.current_state == actor.State.Backstep and actor.is_backstepping, "默认快捷栏下按 ↓ + C 触发后跳")
	await _ticks(fps)
	var landing := actor.position
	actor.position = origin
	_check(actor.assign_hotbar_skill("skill_q", backstep), "后跳换入快捷栏")
	slots.trigger_slot("skill_q")
	await _ticks(2)
	_check(actor.current_state == actor.State.Backstep and actor.is_jumping and not actor.skill_playing, "快捷栏触发后跳")
	_check(not actor.try_cast_skill_key(backstep) and not actor.try_cast_skill_key(original.skill_a), "后跳中不连跳、不出招")
	await _ticks(fps)
	_check(actor.position.x < origin.x and actor.position.y == origin.y and actor.energy == 50 and actor.get_mp() == 100, "后跳背向移动且无消耗")
	_check(actor.position.is_equal_approx(landing), "快捷栏与 ↓ + C 落点一致")
	actor.position = origin
	_check(actor.assign_hotbar_skill("skill_q", CID + "/175"), "鵺摘可换入快捷栏")
	_check(actor.assign_hotbar_skill("skill_q", CID + "/222"), "奈落落换入快捷栏")
	_check(not actor.try_cast_skill_key(CID + "/222"), "地面不可出奈落落")
	await _tap("jump")
	_check(not actor.try_cast_skill_key(backstep), "普通跳跃中不能后跳")
	slots.trigger_slot("skill_q")
	await _ticks(2)
	_check(actor.act_id == 222 and actor.is_jumping, "空中快捷栏施放奈落落")
	await _ticks(fps)
	_check(actor.assign_hotbar_skill("skill_q", CID + "/184"), "大蛇薙换入快捷栏")
	slots.trigger_slot("skill_q")
	await _ticks(ceili(fps * 0.65))
	_check(actor.is_charging() and actor.energy == 50 and actor.get_mp() == 100, "换槽蓄力不消耗能量或 MP")
	slots.release_slot("skill_q")
	await _ticks(ceili(fps * 0.1))
	_check(actor.act_id == 188, "松开 HUD 键释放大蛇薙")
	_check("大蛇薙" in actor.debug_node.text and "ACT 188" in actor.debug_node.text and actor._anim_bar_name.text == "ACT 188", "蓄力结束后显示招式名和实际切片")
	await _ticks(fps * 2)
	_check(actor.state == "idle" and actor.energy == 50, "大蛇薙收招不耗能")
	actor.energy = 0
	_check(actor.is_skill_hotbar_enabled(CID + "/184") and actor.try_cast_skill_key(CID + "/202"), "零能量两招可用")
	await _ticks(2)
	_check(actor.skill_id == 202 and actor.energy == 0, "正式角色零能量施放无式")
	await _ticks(fps * 3)
	_check(actor.state == "idle" and actor.energy == 0, "无式收招不耗能")
	_check(actor.assign_hotbar_skill("skill_q", CID + "/175"), "恢复鵺摘换槽")
	slots.trigger_slot("skill_q")
	await _ticks(2)
	_check(actor.is_guarding(), "鵺摘快捷栏施放")
	await _ticks(fps)
	_check(actor.assign_hotbar_skill("skill_q", key), "恢复荒咬槽位")
	slots.trigger_slot("skill_g")
	await _ticks(ceili(fps * 0.32))
	_check(actor.is_skill_hotbar_enabled(original.skill_g), "七十五式改追加开放")
	slots.trigger_slot("skill_g")
	await _ticks(ceili(fps * 0.42))
	_check(actor.act_id == 147 and not actor.is_skill_hotbar_enabled(original.skill_g), "HUD 追加第二脚")
	await _ticks(fps)
	actor.clear_hotbar_skill("skill_g")
	_check(actor.assign_hotbar_skill("skill_g", key, "skill_q"), "换槽")
	_check(hud.get_node("SkillBar/Slots/SlotG/Icon").texture == actor.skill_icon_texture(key) and not hud.get_node("SkillBar/Slots/SlotQ/Icon").visible, "图标随换槽移动")
	actor._skill_loadout.setup(CID, temp + "skills.json")
	_check(actor.get_hotbar().get("skill_g") == key and not actor.get_hotbar().has("skill_q"), "重载独立技能栏")
	await _tap("skill_q")
	_check(actor.state == "idle", "移出快捷栏后旧键不施放")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_G
	event.keycode = KEY_G
	event.pressed = true
	root.push_input(event)
	await _ticks(2)
	event.pressed = false
	root.push_input(event)
	_check(actor.act_id == 156, "HUD 新槽施放")
	await _ticks(fps)
	_check(actor.state == "idle", "正式技能收招")
	var dummy := (load("res://main/enemy/TrainingDummy/TrainingDummy.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(dummy)
	dummy.global_position = actor.global_position + Vector2(86, 0)
	await _ticks(3)
	var used: Array[String] = []
	actor.skill_used.connect(func(id: String) -> void: used.append(id))
	slots.trigger_slot("skill_a")
	await _ticks(ceili(0.31 * fps))
	_check(actor.skill_connected and actor.is_skill_hotbar_enabled(original.skill_s) and not actor.is_skill_hotbar_enabled(original.skill_w), "毒咬命中只开放罪咏")
	slots.trigger_slot("skill_s")
	await _ticks(ceili(0.49 * fps))
	slots.trigger_slot("skill_d")
	await _ticks(fps)
	_check(used == [original.skill_a,original.skill_s,original.skill_d] and actor.state == "idle", "HUD 三段派生各触发一次")
	dummy.queue_free()


func _combat(actor: Player) -> void:
	# 延长测试后，地图原生怪会在背投前追到玩家。隔离场内闲怪，以下各组使用独立的真实哥布林。
	for enemy: Node in get_nodes_in_group("enemy"):
		if enemy is BaseEnemy and current_scene.is_ancestor_of(enemy):
			enemy.process_mode = Node.PROCESS_MODE_DISABLED
	var goblin := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(goblin)
	goblin.global_position = actor.global_position + Vector2(46, 0)
	await _ticks(2)
	var before := goblin.stats.hp
	var bus := root.get_node("EventBus")
	bus.sfx_play_stream.connect(_record_sfx)
	bus.voice_play_stream.connect(_record_voice)
	await _tap("attack")
	await _ticks(ceili(fps * 0.19))
	bus.sfx_play_stream.disconnect(_record_sfx)
	bus.voice_play_stream.disconnect(_record_voice)
	_check(goblin.stats.hp < before, "普攻命中洛兰哥布林")
	_check(impact_files == ["1a11.wav"], "洛兰普攻只播 KOF 轻击声 " + str(impact_files))
	var hurt_voices: Array = goblin.get("_audio").get("R_GOBLIN_DMG", [])
	_check(hurt_voices.any(func(event: Dictionary) -> bool: return event.stream in voices), "保留哥布林受击语音")
	voices.clear()
	print("KOF97 goblin hp=", before, " -> ", goblin.stats.hp)
	goblin.queue_free()
	await _ticks(ceili(fps * 0.6))
	await _grab(actor, true)
	await _grab(actor, false)
	await _counter(actor)
	await _throw(actor, false)
	await _throw(actor, true)
	await _throw(actor, true, true)


func _throw(actor: Player, backward: bool, interrupt: bool = false) -> void:
	var enemies: Array[BaseEnemy] = []
	for gap: int in [60, 40]:
		var enemy := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
		actor.get_parent().add_child(enemy)
		enemy.global_position = actor.global_position + Vector2(gap, 0)
		enemy.stats.hp_max = 400
		enemy.stats.hp = 400
		enemies.append(enemy)
	var victim := enemies[1]
	enemies[0].ai_state_machine.set_process(false)
	var ground := victim.global_position.y
	await _tap("kof_seoi" if backward else "kof_throw")
	_check(actor.grab.moved == victim and not victim.is_physics_processing(), "优先抓最近目标并暂停物理")
	if interrupt:
		actor.combat.hurt.damage_received.emit(1.0, Vector2.ZERO)
	for tick in range(fps * 2):
		if not actor.grab.active:
			break
		await _ticks(1)
	var dx := victim.global_position.x - actor.global_position.x
	print("KOF97 throw backward=",backward," dx=",dx," hp=",victim.stats.hp)
	if interrupt:
		_check(victim.stats.hp == 400 and actor.combat.hit.held == null, "受击中断背投不补伤害")
	else:
		_check(dx < 0 if backward else dx > 0, "前投与背投方向")
		_check(victim.stats.hp == (265 if backward else 280) and enemies[0].stats.hp == 400, "投技只打被抓目标")
	_check(not actor.grab.active and is_equal_approx(victim.global_position.y, ground), "投技恢复地面")
	_check(victim.is_physics_processing() and victim.ai_state_machine.is_processing(), "投技恢复物理和 AI")
	for enemy: BaseEnemy in enemies:
		enemy.queue_free()
	await _ticks(fps * 2)


func _counter(actor: Player) -> void:
	var goblin := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(goblin)
	goblin.global_position = actor.global_position + Vector2(42, 0)
	goblin.stats.hp_max = 400
	goblin.stats.hp = 400
	var before := actor.get_hp()
	for i in range(fps * 4):
		await _ticks(1)
		var sprite := goblin.animated_sprite
		if sprite.animation == &"attack" and sprite.frame == 2 and sprite.frame_progress >= 0.5:
			break
	await _tap("skill_space")
	await _ticks(ceili(0.32 * fps))
	print("KOF97 counter act=", actor.act_id, " goblin=", goblin.stats.hp, " hp=", before, " -> ", actor.get_hp())
	_check(actor.act_id == 179 and actor.get_hp() == before and goblin.stats.hp == 245, "洛兰哥布林近战触发虎伏")
	goblin.queue_free()
	await _ticks(fps)


func _grab(actor: Player, interrupt: bool) -> void:
	var goblin := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(goblin)
	goblin.global_position = actor.global_position + Vector2(62, 0)
	goblin.stats.hp_max = 400
	goblin.stats.hp = 400
	var ground := goblin.global_position.y
	var key := InputEventKey.new()
	key.keycode = KEY_SHIFT
	key.physical_keycode = KEY_SHIFT
	key.location = KEY_LOCATION_LEFT
	key.pressed = true
	root.push_input(key)
	await _ticks(2)
	key.pressed = false
	root.push_input(key)
	for tick in range(fps):
		if actor.grab.is_holding():
			break
		await _ticks(1)
	print("KOF97 grab act=", actor.act_id, " hp=", goblin.stats.hp, " y=", ground, " -> ", goblin.global_position.y)
	_check(actor.grab.moved == goblin and goblin.global_position.y < ground, "左 Shift 抓起哥布林")
	_check(not goblin.is_physics_processing() and not goblin.ai_state_machine.is_processing(), "抓取暂停物理与 AI")
	if interrupt:
		actor.combat.hurt.damage_received.emit(1.0, Vector2.ZERO)
		await _ticks(1)
	else:
		for tick in range(fps * 2):
			if not actor.grab.active:
				break
			await _ticks(1)
	_check(not actor.grab.active and actor.combat.hit.held == null and is_equal_approx(goblin.global_position.y, ground), "解除抓取、恢复地面")
	_check(goblin.is_physics_processing() and goblin.ai_state_machine.is_processing(), "恢复物理与 AI")
	_check(goblin.stats.hp == (388 if interrupt else 228), "哥布林中断或三段引爆伤害 " + str(goblin.stats.hp))
	goblin.queue_free()
	await _ticks(ceili(fps * 1.4))


func _swap() -> void:
	var dungeon := current_scene
	dungeon.call("_open_swap_window")
	await process_frame
	var window: Node = dungeon.get("_swap_window")
	_check(window != null and window.get("_icons").has(CID), "换角窗口包含正式草薙京")
	_check(window.get("_icons").has(PlayerFactory.IORI), "换角窗口包含八神庵")
	for cid: String in PlayerFactory.KOF_IDS:
		if cid in [CID, PlayerFactory.IORI]:
			continue
		var button := window.get("_icons")[cid] as TextureButton
		_check(button.get_viewport_rect().encloses(button.get_global_rect()), "换角入口在视口内 " + cid)
		button.pressed.emit()
		await _ticks(4)
		var actor := dungeon.get("_player") as Player
		_check(actor != null and actor.character_id == cid and actor.assets.set_id == PlayerFactory.KOF_IDS[cid], "换角集合 " + cid)
		_check_debug(actor)
		_check(hud.get("_player") == actor and PlayerFactory.current_cid() == cid, "换角重绑 " + cid)
		_check(actor._skill_loadout.path == "user://skills_%s.json" % cid, "技能栏分档 " + cid)
		if cid == "kof97_mai":
			await _mai_fans(actor)
		await _tap("ui_skillshop")
		_check(actor._skillshop_ui.get("_skill_buttons").size() == actor.skills.entries.size() + 1 and actor.skill_icon_texture(actor._backstep_skill_key()) != null, "目录含后跳 " + cid)
		await _tap("ui_skillshop")
		dungeon.call("_open_swap_window")
		await process_frame
	window.call("_on_icon_pressed", PlayerFactory.IORI)
	await _ticks(4)
	await _iori(dungeon.get("_player") as Player)
	# 故意在逆逆剥起手抓取中换人，检查旧角色退出时释放目标。
	var held := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	var iori := dungeon.get("_player") as Player
	iori.get_parent().add_child(held)
	held.global_position = iori.global_position + Vector2(-46, 0)
	var ground := held.global_position.y
	await _tap("kof_seoi")
	_check(iori.grab.moved == held and not held.is_physics_processing(), "逆逆剥起手锁定")
	dungeon.call("_open_swap_window")
	window.call("_on_icon_pressed", "swordman")
	await _ticks(4)
	_check(held.is_physics_processing() and held.ai_state_machine.is_processing() and is_equal_approx(ground, held.global_position.y), "投技中换角释放目标")
	held.queue_free()
	_check(PlayerFactory.current_cid() == "swordman" and not dungeon.get("_player") is Player, "切回男鬼剑")
	var swordman := dungeon.get("_player") as BasePlayerCharacter
	_check(swordman.debug_node.visible and swordman._anim_bar_name.text == str(swordman.animated_sprite.animation), "换回 DNF 后使用精灵动画名")
	await _tap_key(KEY_F3)
	_check(not swordman.debug_node.visible and not swordman.box_painter.visible, "DNF F3 隐藏面板和判定框")
	await _tap_key(KEY_F3)
	_check(swordman.debug_node.visible and swordman.box_painter.visible, "DNF F3 恢复显示")
	dungeon.call("_open_swap_window")
	window.call("_on_icon_pressed", CID)
	await _ticks(4)
	_check(dungeon.get("_player") is Player and hud.get("_player") == dungeon.get("_player") and PlayerFactory.current_cid() == CID, "换回角色并重绑 HUD")
	var icon := window.get("_icons")[CID] as TextureButton
	_check(icon.texture_pressed == icon.texture_normal, "选中后保留头像")
	_check(dungeon.get("_player").get_hotbar().skill_q == CID + "/156", "八神庵换槽不改草薙京默认栏")


## 训练沙包比洛兰怪物高。用实战受击盒核对飞扇高度、远距离命中和每扇去重。
func _mai_fans(actor: Player) -> void:
	var bus := root.get_node("EventBus")
	bus.sfx_play_stream.connect(_record_sfx)
	var victim := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(victim)
	victim.ai_state_machine.set_process(false)
	victim.stats.hp_max = 1000
	var hits: Array[int] = []
	victim.hurt_box.damage_received.connect(func(amount: float, _push: Vector2) -> void: hits.append(int(amount)))
	var previous_facing: bool = actor.playable.facing_right
	for test: Array in [
		["skill_q", 156, 0, [90]], ["kof_pillar", -156, 0, [115, 115, 115]],
		["skill_q", 156, -32, []], ["skill_t", 46, 0, [35, 35]],
	]:
		var action := str(test[0])
		actor.playable.facing_right = int(test[1]) > 0
		victim.global_position = actor.global_position + Vector2(test[1], test[2])
		victim.stats.hp = 1000
		hits.clear()
		impact_files.clear()
		await _ticks(2)
		if action == "kof_pillar":
			await _tap(action)
		else:
			hud.get_node("SkillBar").trigger_slot(action)
			await _ticks(2)
		_check(actor.state == "skill", "不知火舞起手 " + action)
		await _ticks(fps * 3)
		print("KOF97 mai ", action, " gap=", victim.global_position - actor.global_position, " hits=", hits, " hp=", victim.stats.hp)
		var expected_hp := 1000
		for damage: int in test[3]:
			expected_hp -= damage
		_check(hits == test[3] and victim.stats.hp == expected_hp, "不知火舞扇技结算 " + str(test))
		var expected_sound := "1a15.wav" if action == "kof_pillar" else "1a14.wav"
		_check(impact_files.size() == hits.size() and impact_files.count(expected_sound) == hits.size(), "扇技命中音与实际伤害段一致 " + str(impact_files))
		_check(actor.state == "idle" and actor.special.shape_of("attack").disabled, "扇技收招关盒 " + action)
	bus.sfx_play_stream.disconnect(_record_sfx)
	actor.playable.facing_right = previous_facing
	victim.queue_free()
	await _ticks(2)


func _iori(actor: Player) -> void:
	var cid := PlayerFactory.IORI
	_check_debug(actor)
	_check(PlayerFactory.current_cid() == cid and actor.character_id == cid and actor.assets.set_id == 27, "正式普通版八神庵")
	_check(actor._skill_loadout.path == "user://skills_kof97_iori.json" and not actor._skill_loadout.persistence_enabled, "快捷栏独立档名")
	actor._skill_loadout.setup(cid, temp + "iori.json")
	_check(hud.get("_player") == actor and actor.get_hotbar().size() == 12, "换角重绑十二槽")
	await _tap("ui_skillshop")
	_check(actor._skillshop_ui.get("_skill_buttons").size() == 13 and actor._skillshop_ui.visible, "八神庵技能目录含后跳")
	var paths: Dictionary = {}
	for key: String in actor.get_hotbar().values():
		var texture := actor.skill_icon_texture(key)
		if key.begins_with(cid + "/") and texture != null and texture.get_size() == Vector2(32,32):
			paths[texture.resource_path] = true
	_check(paths.size() == 12, "八神庵独立图标")
	await _tap("ui_skillshop")
	_check(actor.assign_hotbar_skill("skill_q", cid + "/141", "skill_w"), "葵花换槽")
	var bar := hud.get_node("SkillBar")
	bar.trigger_slot("skill_q")
	await _ticks(2)
	_check(actor.act_id == 141, "正式葵花起手")
	bar.trigger_slot("skill_q")
	await _ticks(ceili(fps * 0.26))
	_check(actor.act_id == 145, "正式葵花第二段")
	bar.trigger_slot("skill_q")
	await _ticks(ceili(fps * 0.32))
	_check(actor.act_id == 150, "正式葵花第三段")
	await _ticks(fps)
	for id: int in [157,160]:
		var victim := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
		actor.get_parent().add_child(victim)
		victim.stats.hp_max = 800
		victim.stats.hp = 800
		var side := 1.0 if actor.playable.facing_right else -1.0
		var ground := actor.global_position.y
		victim.global_position = actor.global_position + Vector2(46.0 * side, 0)
		victim.ai_state_machine.set_process(false)
		actor.energy = 0
		_check(actor.try_cast_skill_key("%s/%d" % [cid,id]), "施放 " + str(id))
		await _ticks(ceili(fps * 0.69))
		_check(actor.grab.moved == victim and not victim.is_physics_processing(), "实际锁定哥布林 " + str(id))
		await _ticks(fps * 4)
		print("KOF97 iori ",id," hp=",victim.stats.hp," offset=",victim.global_position - actor.global_position)
		_check(actor.state == "idle" and not actor.grab.active and victim.is_physics_processing() and is_equal_approx(ground, victim.global_position.y), "解除抓取 " + str(id))
		if id == 157:
			_check(victim.stats.hp == 800 and victim.global_position.x < actor.global_position.x and not actor.playable.facing_right, "屑风零伤害换位并转身")
		else:
			_check(victim.stats.hp == 410 and actor.energy == 0, "八稚女七次结算且零消耗")
		victim.queue_free()
		await _ticks(2)
	var goblin := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(goblin)
	goblin.global_position = actor.global_position + Vector2(-110, 0)
	goblin.stats.hp_max = 800
	goblin.stats.hp = 800
	goblin.ai_state_machine.set_process(false)
	await _tap("kof_pillar")
	await _ticks(ceili(fps * 1.3))
	_check(goblin.stats.hp == 465 and goblin.in_forced_hit_stun(), "八酒杯火柱命中后定身")
	await _ticks(fps * 2)
	_check(not goblin.in_forced_hit_stun() and actor.energy == 0, "八酒杯定身按时解除")
	goblin.queue_free()
	await _ticks(2)


func _health(actor: Player) -> void:
	var goblin := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
	actor.get_parent().add_child(goblin)
	goblin.global_position = actor.global_position + Vector2(42, 0)
	var before := actor.get_hp()
	for i in range(fps * 4):
		await _ticks(1)
		if actor.get_hp() < before:
			break
	print("KOF97 player hp=", before, " -> ", actor.get_hp())
	_check(actor.get_hp() < before and actor.received_damage == before - actor.get_hp(), "哥布林攻击实际扣血")
	_check(hud.get_node("HPGroup/Socket/Value").text == "%d/%d" % [actor.get_hp(), before], "受击同步 HUD")
	goblin.queue_free()
	await _ticks(fps)
	actor.combat.hurt.damage_received.emit(actor.get_hp(), Vector2.ZERO)
	_check(actor.get_hp() == 0 and not actor.try_cast_skill_key(actor.get_hotbar().skill_q), "致死后禁止施放")
	await _ticks(ceili(actor.DEATH_WAIT_TIME * fps) + 8)
	_check(current_scene.scene_file_path.ends_with("/Elvengard.tscn") and current_scene.get("_player_instance") is Player, "死亡后保留角色回城")
