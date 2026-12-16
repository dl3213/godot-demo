extends SceneTree
## 正式选角、存档、过门、道场、洛兰。所有测试状态均留在 .tmp。
const Player := preload("res://main/player/Yasuo/Yasuo.gd")
const Art := preload("res://main/player/Yasuo/YasuoArt.gd")
const CID := PlayerFactory.YASUO
var fail: int = 0
var hud: Node
var manager: Node
var shots := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if ok:
		print("OK ",label)
	else:
		fail += 1
		push_error("FAIL "+label)


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _key(code: Key) -> void:
	for pressed in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await _ticks(2)


func _gestures(player: Player) -> void:
	var heard: Array[String] = []
	var record := Callable(heard.append)
	player.cues.cue_played.connect(record)
	for pair: Array in [[KEY_1,"joke"],[KEY_2,"taunt"],[KEY_4,"laugh"]]:
		await _key(pair[0])
		_check(player.animated_sprite.animation == StringName(pair[1]),"数字键动作 "+pair[1])
		_check(heard.has(pair[1]) and heard[-1].begins_with("vo_"+pair[1]) and player.cues._bubble.visible,"表情音效与语音 "+pair[1])
	await _ticks(248)
	_check(player.animated_sprite.animation == &"laugh" and player.cues._bubble.visible,"四秒动作后仍保留较长的中文笑声和气泡")
	await _ticks(ceili(player.cues._voice_left * Engine.physics_ticks_per_second) + 4)
	_check(player.animated_sprite.animation == &"idle" and not player.cues._bubble.visible,"笑声完整结束后恢复待机")
	await _key(KEY_4)
	await _key(KEY_3)
	_check(not player.cues._bubble.visible,"主动切换吹笛立即打断笑声")
	_check(player.animated_sprite.animation == &"flute_in","取笛起手")
	await _ticks(247)
	_check(player.animated_sprite.animation == &"flute" and player.cues._gesture >= 0 and heard.count("flute") == 1 and not player.cues._bubble.visible,"接入录音并循环吹笛")
	await _shot("flute")
	await _key(KEY_3)
	_check(player.animated_sprite.animation == &"idle" and player.cues._gesture == -1,"再次按下收笛停音")
	player.cues.cue_played.disconnect(record)
	await _key(KEY_KP_3)
	Input.action_press("attack")
	await _ticks(2)
	Input.action_release("attack")
	_check(player.motion == "cut" and player.animated_sprite.animation == &"cut","取笛可立即普攻")
	await _ticks(20)
	_check(player.animated_sprite.animation == &"ready","普攻转入持刀待机")
	await _shot("ready")


func _shot(id: String) -> void:
	if shots:
		for overlay in current_scene.find_children("HitboxDebug","Node2D",true,false):
			if overlay is EnemyHitboxDebug:
				overlay.hide()
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		_check(img.save_png("res://.tmp/yasuo_"+id+".png") == OK,"截图 "+id)


func _goto(path: String, id: String) -> void:
	manager.call("goto",(load(path) as PackedScene).instantiate(),id)
	await _ticks(8)


func _assets() -> void:
	var frames := Art.frames()
	var data := ConfigStore.read_dict(Art.ROOT+"atlas.json")
	var count := 0
	var good: bool = frames != null and data.actions.size() == 53
	for id: String in Art.REQUIRED:
		var clip: Dictionary = data.clips[id]
		var n := frames.get_frame_count(id)
		good = good and n == int(clip.count) and data.actions.has(clip.source)
		var first := frames.get_frame_texture(id,0) as AtlasTexture
		var sheet := first.atlas.get_image()
		var changed := false
		var reference := sheet.get_region(first.region).get_data()
		for i in n:
			var tile := frames.get_frame_texture(id,i) as AtlasTexture
			var image := sheet.get_region(tile.region)
			var used := image.get_used_rect()
			if not used.has_area() or used.position.x == 0 or used.position.y == 0 or used.end.x >= image.get_width() or used.end.y >= image.get_height():
				_check(false,"空帧或裁切 %s / %d" % [id,i])
			if not changed and image.get_data() != reference:
				changed = true
			count += 1
		_check(changed,"实际动作帧 "+id)
	_check(good and count == 1160 and data.clips.size() == Art.REQUIRED.size(),"31 组可用图集 1160 帧，源动作与清单一致")


func _dojo() -> void:
	await _goto("res://main/scene/TrainingRoom/TrainingRoom.tscn","training_room")
	var scene := current_scene
	var player := scene.get("_player_instance") as Player
	_check(player != null and hud.get("_player") == player,"道场角色与 HUD")
	if player == null:
		return
	var dummy := get_first_node_in_group("training_targets") as BaseEnemy
	_check(dummy != null,"原场景沙袋")
	if dummy == null:
		return
	# 道场只留下一个技能测试目标，哥布林实战另在洛兰检查。
	for enemy in get_nodes_in_group("enemy"):
		if enemy != dummy and scene.is_ancestor_of(enemy):
			enemy.queue_free()
	await _ticks(2)
	scene.call("_place_player",dummy.position-Vector2(108,0))
	player.playable.facing_right = true
	await _ticks(5)
	var bar: Node = hud.get("_skill_bar")
	bar.trigger_slot("skill_q")
	await _ticks(10)
	_check(player.motion == "thrust" and player.wind == 1,"道场第一刺")
	await _shot("q")
	await _ticks(94)
	bar.trigger_slot("skill_q")
	await _ticks(10)
	_check(player.motion == "thrust_b" and player.wind == 2,"道场第二刺切换动作")
	await _ticks(94)
	bar.trigger_slot("skill_w")
	await _ticks(21)
	bar.trigger_slot("skill_q")
	await _ticks(19)
	_check(player.storm_left > 0 and dummy.airborne_height > 0,"道场第三刺旋风击飞")
	await _shot("storm")
	bar.trigger_slot("skill_r")
	await _ticks(27)
	_check(player.motion == "finish" and dummy.airborne_height > 95,"道场追击")
	await _shot("ult")
	await _ticks(39)
	_check(dummy.airborne_height == 0 and player.stats.mp == player.stats.mp_max,"道场落地与护盾资源")
	var event := InputEventAction.new()
	event.action = "ui_switch_character"
	event.pressed = true
	scene.call("_unhandled_input",event)
	await process_frame
	var window: Node = scene.get("_swap_window")
	_check(window.get("_icons").has(CID),"道场换人名单")
	window.get("_icons")["swordman"].pressed.emit()
	await _ticks(6)
	_check(not is_instance_valid(player) and hud.get("_player") == scene.get("_player_instance"),"换出亚索清理 HUD")
	scene.call("_unhandled_input",event)
	await process_frame
	window.get("_icons")[CID].pressed.emit()
	await _ticks(6)
	player = scene.get("_player_instance") as Player
	_check(player != null and hud.get("_player") == player and player.field.wall_time == 0,"重新换入不残留风墙")


func _run() -> void:
	shots = "--shots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
	if shots:
		debug_collisions_hint = false
	DirAccess.make_dir_recursive_absolute("res://.tmp")
	var path := "res://.tmp/yasuo_%d_" % Time.get_ticks_usec()
	var saves := root.get_node("SaveManager")
	saves.load_current_character(path+"selected.json")
	saves.load_character_towns(path+"town.json")
	manager = root.get_node("SceneManager")
	hud = root.get_node("GameHUD")
	_assets()
	var previous := PlayerFactory.current_cid()
	await _goto("res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn","character_select")
	var select := current_scene
	var button := select.get("_icon_buttons")[CID] as TextureButton
	button.pressed.emit()
	await _ticks(4)
	_check(button.is_visible_in_tree() and not button.disabled and button.texture_normal != null,"选角头像")
	_check(select.get_node("KofCard/Title").text == "亚索" and select.get_node("KofCard/Portrait").texture != null,"选角立绘")
	_check(select.get_node("KofCard/YasuoVoice/Bubble").visible,"手动选角同步试听与字幕")
	_check(PlayerFactory.current_cid() == previous,"浏览未改角色")
	await _shot("select")
	select.get_node("BottomBar/StartBtn").pressed.emit()
	await _ticks(9)
	var room := current_scene
	var player := room.get("_player_instance") as Player
	_check(player != null and room.get("initial_room") == true,"共享赛利亚房间")
	if player == null:
		quit(1)
		return
	room.set("initial_room",false)
	_check(ConfigStore.read_dict(path+"selected.json").get("character_id") == CID,"独立角色存档")
	_check(hud.get("_player") == player and hud.get_node("SkillBar/Slots/SlotQ/Icon").texture != null,"房间绑定技能栏")
	await _shot("room")
	await _gestures(player)
	Input.action_press("ui_skillshop")
	await _ticks(2)
	Input.action_release("ui_skillshop")
	await _ticks(3)
	_check(player._skillshop_ui.visible and player._skillshop_ui.get("_skill_buttons").size() == 5,"K 打开技能目录")
	player._skillshop_ui.call("_describe_skill","crown")
	var info := preload("res://main/ui/dnf/ExplanationData.gd").skill(player,"crown")
	_check("24秒" in info.body,"技能说明与实际冷却一致")
	await _shot("skills")
	player._skillshop_ui.call("_switch_type",1)
	player._skillshop_ui.call("_describe_skill","way")
	_check(player._skillshop_ui.get("_skill_buttons").size() == 1 and not player.try_cast_skill_key("way") and not player.assign_hotbar_skill("skill_q","way"),"浪客之道只在被动页展示")
	await _shot("passive")
	player._skillshop_ui.hide()
	var exit := room.get_node("ExitArea_0").get_child(0) as CollisionShape2D
	player.position.x = exit.position.x
	Input.action_press("down")
	for i in 180:
		await physics_frame
		if current_scene != room:
			break
	Input.action_release("down")
	await _ticks(5)
	_check(current_scene != room and current_scene.get("_player_instance") is Player,"步行过门进城")
	await _shot("town")
	await _dojo()
	await _goto("res://main/scene/Lorien/Lorien.tscn","dungeon_lorien")
	player = current_scene.get("_player") as Player
	_check(player != null and player.is_in_group("player") and hud.get("_player") == player,"洛兰角色与索敌组")
	if player != null:
		var goblin := (load("res://main/enemy/Goblin/Goblin.tscn") as PackedScene).instantiate() as BaseEnemy
		player.get_parent().add_child(goblin)
		goblin.global_position = player.global_position + Vector2(74,0)
		player.playable.facing_right = true
		await _ticks(3)
		var hp := goblin.stats.hp
		Input.action_press("attack")
		await _ticks(2)
		Input.action_release("attack")
		await _ticks(7)
		_check(goblin.stats.hp < hp,"洛兰 X 实际扣血")
		await _shot("lorien")
	root.get_node("Global").current_character_id = ""
	saves.load_current_character(path+"selected.json")
	_check(PlayerFactory.current_cid() == CID,"重读角色存档")
	saves.set("_character_persistence_enabled",false)
	saves.set("_town_persistence_enabled",false)
	# 固定帧回放结束时立刻停止音乐与音效，避免声卡仍持有最后一次命中的流。
	var audio := root.get_node("AudioManager")
	audio.stop_playlist(0.0)
	audio.bgm_player.stop()
	audio.bgm_player.stream = null
	current_scene.queue_free()
	await _ticks(2)
	for voice in audio.find_children("*","AudioStreamPlayer",true,false):
		voice.stop()
		voice.stream = null
	# Dummy 音频驱动按墙钟混音，固定帧时五个物理步可能不足一个混音缓冲。
	var until := Time.get_ticks_msec()+180
	while Time.get_ticks_msec() < until:
		OS.delay_msec(5)
		await process_frame
	await _ticks(5)
	print("YASUO WORLD DONE fail=",fail)
	quit(fail)
