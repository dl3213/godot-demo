extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0
var manager: Node
var global: Node
var cfg: Dictionary


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL " + label)


func settle() -> void:
	await create_timer(0.22).timeout
	for i in 4: await physics_frame
	await process_frame


func enter(aid: int) -> Node2D:
	global.set("player_spawn_override", Vector2(-1,-1))
	var path := "res://main/scene/Ghent/Ghent%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto", scene, "ghent" if aid == 0 else "ghent_area%d" % aid)
	await settle()
	return scene


func step_into(scene: Node2D, row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var rect: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var point := Vector2(float(rect[0])+float(rect[2])*0.5,float(rect[1])+float(rect[3])*0.5)
	var player: Node2D = scene.get("_player_instance")
	player.position = scene.call("_clamp_to_walk", point)
	scene.call("_reset_walk_position")
	await settle()


func click_control(control: Control, scene: Node2D) -> void:
	if control == null:
		check(false,"travel GUI exists")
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
	global.remove_meta("ghent_title_seen")
	cfg = ConfigStore.read_dict("res://main/scene/Ghent/ghent_areas.json")
	var audio := root.get_node("AudioManager")
	for aid in 6:
		var scene := await enter(aid)
		check(current_scene == scene,"safe spawn area%d" % aid)
		check(scene.has_meta("baked"),"baked area%d" % aid)
		if aid == 0:
			check(scene.has_node("EnteringTitle") and global.has_meta("ghent_title_seen"),"native entering illustration/title on first visit")
		var player: Node2D = scene.get("_player_instance")
		var area: Dictionary = cfg["areas"][aid]
		check(player.position == Vector2(float(area["spawn"][0]),float(area["spawn"][1])),"native safe spawn retained area%d" % aid)
		check(root.get_node("GameHUD").get("_player") == player,"HUD area%d" % aid)
		check(scene.get_node("NpcContainer").get_child_count() == [2,2,0,0,5,1][aid],"all ten NPC instances area%d" % aid)
		check(audio.get("bgm_player").playing,"BGM area%d" % aid)
		check(not str(scene.get("_own_ambient")).is_empty() if aid != 4 else str(scene.get("_own_ambient")).is_empty(),"native ambient declaration area%d" % aid)
		var camera := scene.get_node("Camera2D") as Camera2D
		camera.position_smoothing_enabled = false
		camera.force_update_scroll()
		check(is_equal_approx(scene.get_canvas_transform().origin.y,120.0),"actual fixed art framing area%d" % aid)
		var builder := (load(scene.scene_file_path) as PackedScene).instantiate()
		for child in builder.get_node("tile").get_children(): child.free()
		builder.call("_load_data")
		builder.call("_build_tiles")
		var actual := scene.get_node("tile")
		check(builder.get_node("tile").get_child_count() == actual.get_child_count(),"baked/builder floor count area%d" % aid)
		for node in builder.get_node("tile").get_children():
			var other := actual.get_node(NodePath(String(node.name))) as Sprite2D
			check(node.position == other.position and node.texture.region == other.texture.region,"baked/builder native floor area%d %s" % [aid,node.name])
		builder.free()
		print("AREA%d PASS" % aid)
	var links := 0
	for area in cfg["areas"]:
		for row in area["movable"]:
			if int(row["to"]["town"]) != 6: continue
			var scene := await enter(int(area["id"]))
			await step_into(scene,row)
			check(current_scene != scene and int(current_scene.get("area_id")) == int(row["to"]["area"]),"real native link %d→%d" % [area["id"],row["to"]["area"]])
			links += 1
	print("INTERNAL PASS links=%d" % links)
	for aid in [1,2,3,4]:
		var scene := await enter(aid)
		for row in cfg["areas"][aid]["movable"]:
			if int(row["to"]["town"]) == -1:
				var previous: AudioStreamPlayback = audio.get("bgm_player").get_stream_playback()
				await step_into(scene,row)
				check(current_scene == scene and audio.get("bgm_player").get_stream_playback() == previous,"placeholder keeps scene/BGM area%d" % aid)
	var main := await enter(0)
	for cid in ["f_swordman","f_gunner","swordman"]:
		var before: Vector2 = main.get("_player_instance").position
		main.call("_on_character_selected",cid)
		await settle()
		var player: Node2D = main.get("_player_instance")
		check(current_scene == main and player.position == before,"swap keeps scene/position " + cid)
		check(root.get_node("GameHUD").get("_player") == player,"swap HUD " + cid)
		check(is_equal_approx(main.get_node("PlayerContainer").position.y,{"swordman":33.0,"f_swordman":30.0,"f_gunner":25.5}[cid]),"role ground origin " + cid)
	# Native continuous legal route across the narrow market/workshop stair connector.
	check(main.call("_move_inside_walk",Vector2(2003,280),Vector2(2003,175)) == Vector2(2003,175),"native connector remains continuous")
	# 实际点击NPC进入共享对话框，再通过同一原生区域传送回调切城。
	var wc_path := "res://main/scene/WestCoast/WestCoast_area6.tscn"
	var west := (load(wc_path) as PackedScene).instantiate() as Node2D
	global.set("player_spawn_override",Vector2(-1,-1))
	manager.call("goto",west,"westcoast_area6")
	await settle()
	west.get_node("Camera2D").position_smoothing_enabled = false
	west.get_node("Camera2D").force_update_scroll()
	var npc: Node2D
	for node in west.get_node("NpcContainer").get_children():
		if int(float(node.get_meta("npc_id", -1))) == 60:
			npc = node as Node2D
	await click_control(npc.get_node("TravelInteraction"),west)
	var dialogue: Node = root.get_node("GameHUD/NpcDialogue")
	check(dialogue.opened and dialogue.get_node("Menu/Options/Travel").visible,"real WestCoast Marlene GUI click opens regional travel")
	if dialogue.opened:
		dialogue.get_node("Menu/Options/Travel").pressed.emit()
	await settle()
	check(current_scene.scene_file_path.ends_with("Ghent/Ghent.tscn"),"Marlene60→56 enters Ghent")
	check(audio.get("_bgm_current_path") == cfg["sound_assets"]["M_SKYSTAIR"],"WestCoast exit preserves incoming Ghent music")
	check(not current_scene.has_node("EnteringTitle"),"return visit keeps entering title single-use")
	main = current_scene as Node2D
	main.get_node("Camera2D").position_smoothing_enabled = false
	main.get_node("Camera2D").force_update_scroll()
	await click_control(main.get_node("NpcContainer/NPC_56/TravelInteraction"),main)
	check(dialogue.opened and dialogue.get_node("Menu/Options/Travel").visible,"real Ghent Marlene GUI click opens return travel")
	if dialogue.opened:
		dialogue.get_node("Menu/Options/Travel").pressed.emit()
	await settle()
	check(current_scene.scene_file_path.ends_with("WestCoast_area6.tscn"),"Marlene56→60 returns to WestCoast")
	check(audio.get("_bgm_current_path") == "res://main/scene/WestCoast/assets/bgm/westcoast_new.ogg","Ghent return preserves incoming WestCoast music")
	print("TRAVEL/SWAP PASS")
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit",0 if fails == 0 else 1)
