extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0
var manager: Node
var global: Node
var cfg: Dictionary


func _initialize() -> void: call_deferred("run")


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL "+label)


func settle() -> void:
	await create_timer(0.23).timeout
	for i in 4: await physics_frame
	await process_frame


func enter(aid: int) -> Node2D:
	global.set("player_spawn_override",Vector2(-1,-1))
	var path := "res://main/scene/Shonan/Shonan%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto",scene,"shonan" if aid == 0 else "shonan_area%d" % aid)
	await settle()
	return scene


func step_into(scene: Node2D,row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var point := Vector2(float(r[0])+float(r[2])*0.5,float(r[1])+float(r[3])*0.5)
	var player: Node2D = scene.get("_player_instance")
	player.position = scene.call("_clamp_to_walk",point)
	scene.call("_reset_walk_position")
	await settle()


func click_control(control: Control,scene: Node2D) -> void:
	if control == null:
		check(false,"Noyu interaction exists")
		return
	var point := scene.get_canvas_transform() * (control.global_position+control.size*0.5)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion)
	var press := InputEventMouseButton.new()
	press.position = point
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	root.push_input(press)
	await process_frame
	var release := InputEventMouseButton.new()
	release.position = point
	release.button_index = MOUSE_BUTTON_LEFT
	root.push_input(release)
	await process_frame


func run() -> void:
	root.size = Vector2i(1119,600)
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	global.set("current_character_id","swordman")
	cfg = ConfigStore.read_dict("res://main/scene/Shonan/shonan_areas.json")
	var audio := root.get_node("AudioManager")
	check(cfg["dungeon_gates"]["16"] == "武斗大会","region16 is native tournament worldmap")
	check(cfg["areas"][0]["walk_rects"].size() == 8,"quest IDs are not movable rectangles")
	check(cfg["areas"][0]["walk_quest_conditions"].size() == 2,"native conditional walks preserved")
	check(cfg["areas"][0]["movable"][3]["quest_condition"] == [4117.0] and cfg["areas"][0]["movable"][4]["quest_condition"] == [4540.0],"native TimeGate/Requiem conditions preserved")
	for aid in 4:
		var scene := await enter(aid)
		check(current_scene == scene,"safe spawn area%d" % aid)
		check(scene.has_meta("baked"),"baked area%d" % aid)
		var player: Node2D = scene.get("_player_instance")
		check(root.get_node("GameHUD").get("_player") == player,"HUD area%d" % aid)
		check(scene.get_node("NpcContainer").get_child_count() == [3,2,0,5][aid],"native NPC set area%d" % aid)
		check(audio.get("_bgm_current_path") == ("res://main/scene/SeriasRoom/assets/shared/bgm/gate_new.ogg" if aid == 3 else cfg["sound_assets"]["M_SHONAN"]),"actual BGM area%d" % aid)
		check(audio.get("_ambient_current_path") == ("" if aid == 3 else cfg["sound_assets"]["AMB_TOWN_03"]),"native ambient area%d" % aid)
		var camera := scene.get_node("Camera2D") as Camera2D
		camera.position_smoothing_enabled = false
		camera.force_update_scroll()
		check(is_equal_approx(scene.get_canvas_transform().origin.y,120.0),"actual view area%d" % aid)
		var builder := (load(scene.scene_file_path) as PackedScene).instantiate()
		for child in builder.get_node("tile").get_children(): child.free()
		builder.call("_load_data")
		builder.call("_build_tiles")
		var actual := scene.get_node("tile")
		check(actual.get_child_count() == [12,7,6,0][aid],"native tile count area%d" % aid)
		check(builder.get_node("tile").get_child_count() == actual.get_child_count(),"baked/builder count area%d" % aid)
		for child in builder.get_node("tile").get_children():
			var other := actual.get_node(NodePath(String(child.name))) as Sprite2D
			check(child.position == other.position and child.texture.region == other.texture.region,"baked/builder geometry area%d" % aid)
		builder.free()
		if aid == 3:
			check(scene.get_script().resource_path.ends_with("SharedSeriasRoom.gd"),"one shared room")
		else:
			var tile := actual.get_node("Tile_00") as Sprite2D
			check(tile.position.y == -120.0 and tile.position.y+tile.texture.get_height() == 480.0,"native 600px floor and 80px img pos area%d" % aid)
		print("AREA%d PASS" % aid)
	var links := 0
	for area in cfg["areas"]:
		for row in area["movable"]:
			if int(row["to"]["town"]) != 11: continue
			var scene := await enter(int(area["id"]))
			await step_into(scene,row)
			check(current_scene != scene and int(current_scene.get("area_id")) == int(row["to"]["area"]),"actual link %d→%d" % [area["id"],row["to"]["area"]])
			await settle()
			check(int(current_scene.get("area_id")) == int(row["to"]["area"]),"safe arrival no bounce")
			links += 1
	check(links == 6,"six native directed links")
	print("INTERNAL PASS links=%d" % links)
	for cid in ["swordman","f_swordman","f_gunner"]:
		global.set("current_character_id",cid)
		for aid in [0,1,2]:
			var scene := await enter(aid)
			var player: Node2D = scene.get("_player_instance")
			var bottom: float = [334.0,340.0,354.0][aid]
			# Main area's deeper strip at x767..862 is a real exit; use its broad platform.
			player.position = Vector2(1000.0 if aid == 0 else 750.0,bottom-15.0)
			scene.call("_reset_walk_position")
			Input.action_press("down")
			await create_timer(0.45).timeout
			Input.action_release("down")
			await process_frame
			check(current_scene == scene and is_equal_approx(player.position.y,bottom),"real down boundary %s area%d" % [cid,aid])
			check(is_equal_approx(scene.get_node("PlayerContainer").position.y,{"swordman":33.0,"f_swordman":30.0,"f_gunner":25.5}[cid]),"native ground "+cid)
			var before := player.position
			scene.call("_on_character_selected","f_swordman" if cid == "swordman" else "swordman")
			await settle()
			check(scene.get("_player_instance").position == before,"swap preserves position")
			check(root.get_node("GameHUD").get("_player") == scene.get("_player_instance"),"swap HUD")
			global.set("current_character_id",cid)
		# Actual GUI pointer opens Noyu's menu; normal menu signal performs transport.
		global.remove_meta("shonan_title_seen")
		global.set("player_spawn_override",Vector2(-1,-1))
		var hendon := (load("res://main/scene/HendonMyre/HendonMyre_area6.tscn") as PackedScene).instantiate() as Node2D
		manager.call("goto",hendon,"hendonmyre_area6")
		await settle()
		# 首次进入赫顿也播放既有进城插画；等待其结束后再点NPC。
		await create_timer(2.3).timeout
		hendon.get_node("Camera2D").position_smoothing_enabled = false
		hendon.get_node("Camera2D").force_update_scroll()
		var npc := hendon.get_node("NpcContainer/npc_123") as Node2D
		check(npc.position == Vector2(321,87),"preserve editor Noyu placement")
		await click_control(npc.get_node("TravelInteraction"),hendon)
		var dialogue: Node = root.get_node("GameHUD/NpcDialogue")
		check(dialogue.opened and dialogue.get_node("Menu/Options/Travel").visible,"Hendon Noyu123 real GUI "+cid)
		if dialogue.opened:
			dialogue.get_node("Menu/Options/Travel").pressed.emit()
		await settle()
		check(current_scene.scene_file_path.ends_with("Shonan_area1.tscn"),"Noyu123→122 lands in workshop "+cid)
		check(current_scene.has_node("EnteringTitle"),"first entering art/title works from workshop")
		check(audio.get("_bgm_current_path") == cfg["sound_assets"]["M_SHONAN"],"incoming Shonan BGM")
		var workshop := current_scene as Node2D
		workshop.get_node("Camera2D").position_smoothing_enabled = false
		workshop.get_node("Camera2D").force_update_scroll()
		await click_control(workshop.get_node("NpcContainer/NPC_122/TravelInteraction"),workshop)
		check(dialogue.opened and dialogue.get_node("Menu/Options/Travel").visible,"Shonan Noyu122 real GUI "+cid)
		if dialogue.opened:
			dialogue.get_node("Menu/Options/Travel").pressed.emit()
		await settle()
		check(current_scene.scene_file_path.ends_with("HendonMyre_area6.tscn"),"Noyu122→123 returns to same area "+cid)
		check(audio.get("_bgm_current_path") == "res://main/scene/HendonMyre/assets/bgm/hendonmyre_new.ogg","incoming Hendon BGM")
		print("TRAVEL/SWAP/BOUNDARY PASS "+cid)
	global.set("current_character_id","swordman")
	for entry in [[2,1]]:
		var scene := await enter(entry[0])
		var row: Dictionary = cfg["areas"][entry[0]]["movable"][entry[1]]
		var path: String = audio.get("_bgm_current_path")
		await step_into(scene,row)
		check(current_scene == scene and audio.get("_bgm_current_path") == path,"TimeGate/Requiem/tournament/guild placeholder")
		check(is_instance_valid(scene.get("_toast_layer")),"native placeholder message")
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit",0 if fails == 0 else 1)
