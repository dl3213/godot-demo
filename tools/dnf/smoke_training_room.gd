extends SceneTree
## 原生走格、三角色入口/回程、真实物理命中及训练控制；不记录战斗统计。
const Room := preload("res://main/scene/TrainingRoom/TrainingRoom.tscn")
const TOWN_PATH := "res://main/scene/HendonMyre/HendonMyre.tscn"
const Arrival := preload("res://common/TownArrival.gd")
var fails := 0
var hits := 0
var manager: Node
var global: Node

func _initialize() -> void: call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ",label)

func settle(seconds: float = 0.12) -> void:
	await create_timer(seconds).timeout
	for i in 3: await physics_frame
	await process_frame

func run() -> void:
	root.size = Vector2i(1119,600)
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	global.set_meta("hendonmyre_title_seen",true)
	if "--quit-menu" in OS.get_cmdline_user_args():
		var quit_room := Room.instantiate()
		manager.goto(quit_room,"training_room")
		await settle(0.5)
		quit_room.get_node("ExitMenu").open()
		check(paused and quit_room.get_node("ExitMenu").visible,"quit menu opens")
		print("TRAINING QUIT MENU fail=",fails)
		if fails > 0: quit(fails)
		else: quit_room.get_node("ExitMenu/Center/Buttons/Quit").pressed.emit()
		return
	await authored_dummy()
	for cid: String in ["swordman","f_swordman","f_gunner"]:
		await journey(cid)
	current_scene.queue_free()
	await process_frame
	await process_frame
	root.get_node("AudioManager").stop_playlist()
	for node: Node in root.get_node("AudioManager").find_children("*","",true,false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
			node.stop()
			node.stream = null
	await create_timer(0.15).timeout
	print("TRAINING ROOM DONE fail=",fails)
	quit(0 if fails == 0 else 1)

func escape_key() -> void:
	for pressed: bool in [true,false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame

func authored_dummy() -> void:
	# 模拟用户在场景内调整位置/形状，验证ready、动画和换角不会写回旧参数。
	var room := Room.instantiate()
	var target: Node2D = room.get_node("Actors/TrainingDummy")
	var shape: CollisionShape2D = target.get_node("HurtBox/CollisionShape2D")
	target.position = Vector2(920,400)
	shape.position = Vector2(7,-75)
	shape.shape.size = Vector2(70,90)
	var fresh := Room.instantiate()
	check(fresh.get_node("Actors/TrainingDummy/HurtBox/CollisionShape2D").shape != shape.shape,"edited shape is per scene instance")
	fresh.free()
	manager.goto(room,"training_room")
	await settle()
	var id := target.get_instance_id()
	check(target.position == Vector2(920,400),"authored dummy position survives ready")
	check(not target.get_node("EditorPreview").visible,"editor preview hidden at runtime")
	target.take_damage(100)
	await settle(0.9)
	room.call("_swap_character","f_swordman")
	await settle()
	check(target.get_instance_id() == id and target.position == Vector2(920,400),"swap keeps same authored target")
	check(shape.position == Vector2(7,-75) and shape.shape.size == Vector2(70,90),"damage animation and swap preserve edited hurt shape")
	check(not room.has_node("HUD"),"training settings removed")

func journey(cid: String) -> void:
	global.current_character_id = cid
	global.player_spawn_override = Vector2(-1,-1)
	var town: Node2D = load(TOWN_PATH).instantiate()
	manager.goto(town,"hendonmyre")
	await settle(0.4)
	var player: Node2D = town.get("_player_instance")
	check(player != null,cid+" town initialized")
	if player == null: return
	check(player.scene_file_path == PlayerFactory.get_class_paths(cid).scene,cid+" town character")
	# 旧缓存的body_entered不得在实际不重叠时进图。
	town.call("_on_dungeon_gate_body_entered",player)
	await settle()
	check(current_scene == town,cid+" stale gate event ignored")
	var gate: Area2D = town.get_node("DungeonGateArea")
	var cs: CollisionShape2D = gate.get_child(0)
	var rect := Rect2(gate.position+cs.position-cs.shape.size*0.5,cs.shape.size)
	player.position = rect.get_center()-Arrival._body_envelope(player).get_center()
	await settle(0.3)
	if current_scene == town:
		print("GATE DEBUG ",cid," pos=",player.position," gate=",rect," envelope=",Arrival._body_envelope(player)," container=",player.get_parent().position," walks=",town.get("_walk_rects")," overlaps=",gate.get_overlapping_bodies())
	check(current_scene != town and current_scene.scene_file_path == Room.resource_path,cid+" physical gate enters training")
	if current_scene == town: return
	var room: Node2D = current_scene
	# 哥布林的真实抓取另有专项；本门禁检查原沙包/走带/菜单时固定其他目标。
	for i in 3:
		var goblin: Goblin = room.get_node("Actors/Goblin%d" % (i+1))
		goblin.ai_state_machine.set_process(false)
		goblin.hit_box.get_node("CollisionShape2D").disabled = true
	player = room.get("_player_instance")
	check(player.scene_file_path == PlayerFactory.get_class_paths(cid).scene,cid+" training character")
	var cfg: Dictionary = ConfigStore.read_dict("res://main/scene/HendonMyre/training_room.json")
	var audio: Node = root.get_node("AudioManager")
	check(audio.bgm_player.stream != null and audio.bgm_player.stream.resource_path == cfg.bgm,cid+" native training BGM")
	check(not (audio.get("_bgm_playlist") as Array).is_empty(),cid+" old town exit keeps training BGM")
	check(not cfg.scope.statistics,cid+" statistics excluded")
	check(room.get_node("Ground").get_child_count() == 7,cid+" seven native tiles")
	for i in 7:
		var tile: Sprite2D = room.get_node("Ground/Tile_%d"%i)
		check(tile.texture != null and tile.texture.get_size() == Vector2(224,600),cid+" native widescreen tile dimensions")
		check(tile.position == Vector2(i*224,-80),cid+" tile placement")
		var client := DnfRuntimeAssets.npk_source() == "client"
		var source: Dictionary = DnfRuntimeAssets.config().client_training_floor if client else cfg.tiles[i]
		var pack: String = "!        修复地图黑边.npk" if client else cfg.tiles[i].npk
		check(source.img == cfg.tiles[i].img and tile.texture == DnfRuntimeAssets.packed_img_frame_texture(pack, source.img, i, "TrainingRoom"),cid+" explicit same-name widescreen source")
		check(tile.get_rect().end.y+tile.position.y == 520,cid+" floor reaches viewport bottom without fill/stretch")
	check(room.get_node("Back").position == Vector2(0,120) and room.get_node("Actors/Scenery").position == Vector2(0,120),cid+" screenshot scenery origin")
	check(room.get_node("Actors").position == Vector2.ZERO,cid+" presentation fix keeps actors and walk grid unchanged")
	var props: Array = room.find_children("Prop_*","Sprite2D",true,false)
	check(props.size() == 18,cid+" eighteen props")
	for prop: Sprite2D in props:
		check(prop.texture != null,cid+" native prop texture")
		var index := String(prop.name).trim_prefix("Prop_").to_int()
		var raw: Array = cfg.props[index].position
		check(prop.position == Vector2(raw[0],raw[1]),cid+" raw MAP placement preserved")
	# 原始TIL不变；脚底实际走带还须裁到截图对应的主地板，不开放高台。
	for y in 30:
		for x in 98:
			var point := Vector2(x*16+8,y*16+8)
			var expected: bool = int(cfg.grid.pass_rows[y][x]) == 0 and point.y >= 280 and point.y < 480
			check(room.call("_contains",point) == expected,cid+" native grid intersected with main floor")
	var start: Vector2 = room.get("_last_ground")
	var initial_target: Node2D = get_first_node_in_group("training_targets")
	check(start.is_equal_approx(Vector2(694,380)),cid+" player starts at centered pair left position")
	check(initial_target.position.is_equal_approx(Vector2(874,380)),cid+" target starts at centered pair right position")
	check(((start+initial_target.position)*0.5).is_equal_approx(Vector2(784,380)),cid+" pair centered on main floor")
	check((player.position+(room.get("_foot_offset") as Vector2)).is_equal_approx(start),cid+" center spawn uses actual character feet")
	var top: Vector2 = room.call("constrain_motion",start,Vector2(start.x,-1000))
	var bottom: Vector2 = room.call("constrain_motion",start,Vector2(start.x,2000))
	check(top.y >= 280 and top.y < 288,cid+" feet stop below stage at screenshot top line")
	check(bottom.y > 472 and bottom.y < 480,cid+" feet preserve original bottom edge")
	# 实际场景收敛也必须使用脚底，不能换角色后重新踩上高台。
	player.position = Vector2(start.x,-1000)
	room.call("_process",0.0)
	check((room.get("_last_ground") as Vector2).y >= 280,cid+" runtime clamps upward motion")
	room.call("_place_player",start)
	for delta: Vector2 in [Vector2(3000,0),Vector2(-3000,0),Vector2(0,-3000),Vector2(0,3000),Vector2(3000,-3000)]:
		var end: Vector2 = room.call("constrain_motion",start,start+delta)
		check(room.call("_contains",end),cid+" continuous boundary")
		check(end.distance_to(start) < delta.length(),cid+" cannot cross outside grid")
	check(root.get_node("GameHUD").get("_player") == player,cid+" HUD bound")
	check(get_nodes_in_group("training_targets").size() == 1,cid+" one statically placed target")
	var target: Node2D = get_first_node_in_group("training_targets")
	check(target.get_node("HurtBox").collision_layer == CombatLayers.ENEMY_HURT,cid+" shared collision layers")
	await outgoing_hit(player,target,cid)
	check(target.stats.hp == 1 and is_instance_valid(target),cid+" infinite HP")
	var target_id := target.get_instance_id()
	var target_position := target.position
	if cid == "swordman":
		var ground: Vector2 = room.get("_last_ground")
		room.call("_swap_character","f_swordman")
		await settle()
		player = room.get("_player_instance")
		check(player.scene_file_path == PlayerFactory.get_class_paths("f_swordman").scene,"training character swap")
		check((room.get("_last_ground") as Vector2).is_equal_approx(ground),"swap preserves ground position")
		check(root.get_node("GameHUD").get("_player") == player,"swap rebinds HUD")
		check(target.get_instance_id() == target_id and target.position == target_position,"swap does not respawn target")
	var menu: CanvasLayer = room.get_node("ExitMenu")
	check(not menu.visible and not paused,cid+" Esc menu initially closed")
	check(menu.get_node("Center/Buttons").get_child_count() == 2,cid+" exactly two menu options")
	check(menu.get_node("Center/Buttons/ReturnTown").text == "返回上一个城镇" and menu.get_node("Center/Buttons/Quit").text == "结束游戏",cid+" requested menu labels")
	await escape_key()
	check(menu.visible and paused,cid+" real Esc opens and pauses")
	await escape_key()
	check(not menu.visible and not paused,cid+" second Esc closes and resumes")
	await escape_key()
	var return_pos: Vector2 = room.return_position
	menu.get_node("Center/Buttons/ReturnTown").pressed.emit()
	await settle(0.5)
	check(not paused,cid+" return releases menu pause")
	check(current_scene.scene_file_path == TOWN_PATH,cid+" return same town")
	var returned: Node2D = current_scene.get("_player_instance")
	if return_pos != Vector2(-1,-1):
		check(returned.position.distance_to(return_pos)<0.1,cid+" return safe gate front")
	check(not Rect2(returned.position+Arrival._body_envelope(returned).position,Arrival._body_envelope(returned).size).intersects(rect),cid+" outside gate")
	await settle(0.5)
	check(current_scene.scene_file_path == TOWN_PATH,cid+" no immediate reentry")
	check(get_nodes_in_group("training_targets").is_empty(),cid+" scene exit clears targets")
	print("TRAINING PASS ",cid)

func outgoing_hit(player: Node2D,target: Node2D,cid: String) -> void:
	# 使用本角色的真实普攻激活盒，不造测试攻击器。
	player.set_process(false)
	hits = 0
	target.get_node("HurtBox").damage_received.connect(func(_d: float,_k: Vector2): hits += 1)
	if cid == "f_gunner":
		# 女枪起手不启用近战盒；使用真实射击状态产生的子弹，默认同走带目标不搬位。
		check(player.get("_normal_attack").config.defaults.revolver.string[3] == "G_WREVOLVERA","revolver uses original gun audio group")
		player._change_state(player.State.Attack1)
		player._advance_body_animation(0.4)
		await settle(0.35)
		check(hits > 0,cid+" real bullet hits default target on same ground line")
		await settle(0.9)
		check(target.animated_sprite.animation == &"idle",cid+" native damage returns idle")
		player._change_state(player.State.Stay)
		player.set_process(true)
		return
	player._change_state(player.State.Attack1)
	player.animated_sprite.pause()
	var active := Rect2()
	for frame in player.animated_sprite.sprite_frames.get_frame_count("Attack1"):
		player.animated_sprite.frame = frame
		player._on_animated_frame_changed()
		if player._has_attack_box_on("Attack1",frame):
			var boxes: Array = player.box_painter.attack_rects("Attack1",frame,1.0)
			boxes.append_array(player.box_painter.weapon_rects("Attack1",frame,1.0))
			if not boxes.is_empty():
				active = boxes[0]
				break
	check(active.has_area(),cid+" native attack active frame")
	if not active.has_area(): return
	var shape: CollisionShape2D = target.get_node("HurtBox/CollisionShape2D")
	target.global_position = player.to_global(active.get_center())-shape.position
	await settle(0.04)
	check(hits > 0,cid+" native player attack physically hits dummy")
	check(player.get("_hitstop_until_ms") > 0,cid+" attacker receives hit feedback")
	await settle(0.9)
	check(target.animated_sprite.animation == &"idle",cid+" native damage returns idle")
	player._change_state(player.State.Stay)
	player.set_process(true)
