extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

## 同客户端原生四区、真实物理出口、根特往返及三角色边界。
var fails := 0
var manager: Node
var global: Node
var cfg: Dictionary


func _initialize() -> void: call_deferred("run")


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL " + label)


func settle() -> void:
	await create_timer(0.23).timeout
	for i in 4: await physics_frame
	await process_frame


func enter(aid: int) -> Node2D:
	global.set("player_spawn_override",Vector2(-1,-1))
	var path := "res://main/scene/LuftHafen/LuftHafen%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto",scene,"lufthafen" if aid == 0 else "lufthafen_area%d" % aid)
	await settle()
	return scene


func step_into(scene: Node2D, row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var point := Vector2(float(r[0])+float(r[2])*0.5,float(r[1])+float(r[3])*0.5)
	var player: Node2D = scene.get("_player_instance")
	player.position = scene.call("_clamp_to_walk",point)
	scene.call("_reset_walk_position")
	await settle()


func run() -> void:
	root.size = Vector2i(1119,600)
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	global.set("current_character_id","swordman")
	global.remove_meta("lufthafen_title_seen")
	cfg = ConfigStore.read_dict("res://main/scene/LuftHafen/lufthafen_areas.json")
	var audio := root.get_node("AudioManager")
	check(cfg["dungeon_gates"]["15"] == "海上列车","native worldmap region 15")
	for aid in 4:
		var scene := await enter(aid)
		check(current_scene == scene,"safe spawn area%d" % aid)
		check(scene.has_meta("baked"),"baked area%d" % aid)
		if aid == 0:
			check(scene.has_node("EnteringTitle") and global.has_meta("lufthafen_title_seen"),"first native illustration/title")
		var area: Dictionary = cfg["areas"][aid]
		var player: Node2D = scene.get("_player_instance")
		check(player.position == Vector2(float(area["spawn"][0]),float(area["spawn"][1])),"legal configured spawn area%d" % aid)
		check(root.get_node("GameHUD").get("_player") == player,"HUD area%d" % aid)
		check(scene.get_node("NpcContainer").get_child_count() == [0,1,5,1][aid],"native NPC set area%d" % aid)
		check(audio.get("_bgm_current_path") == ("res://main/scene/SeriasRoom/assets/shared/bgm/gate_new.ogg" if aid == 2 else cfg["sound_assets"]["M_LUFTHAFEN"]),"actual BGM ownership area%d" % aid)
		var ambient := "" if aid == 2 else str(cfg["sound_assets"]["AMB_TRAINSTATION_01" if aid == 1 else "AMB_TOWN_03"])
		check(audio.get("_ambient_current_path") == ambient,"native town/station ambient area%d" % aid)
		var camera := scene.get_node("Camera2D") as Camera2D
		camera.position_smoothing_enabled = false
		camera.force_update_scroll()
		check(is_equal_approx(scene.get_canvas_transform().origin.y,120.0),"actual native framing area%d" % aid)
		var builder := (load(scene.scene_file_path) as PackedScene).instantiate()
		for node in builder.get_node("tile").get_children(): node.free()
		builder.call("_load_data")
		builder.call("_build_tiles")
		var actual := scene.get_node("tile")
		check(actual.get_child_count() == [7,5,0,5][aid],"native floor count area%d" % aid)
		check(builder.get_node("tile").get_child_count() == actual.get_child_count(),"baked/builder count area%d" % aid)
		for node in builder.get_node("tile").get_children():
			var other := actual.get_node(NodePath(String(node.name))) as Sprite2D
			check(node.position == other.position and node.texture.region == other.texture.region,"baked/builder geometry area%d %s" % [aid,node.name])
		builder.free()
		if aid == 2:
			check(scene.get_script().resource_path.ends_with("SharedSeriasRoom.gd"),"shared room controller")
		else:
			var tile := actual.get_node("Tile_00") as Sprite2D
			check(tile.position.y == (-120.0 if aid == 1 else -40.0),"TIL img pos independent of background area%d" % aid)
			check(tile.position.y+tile.texture.get_height() == 480.0,"own native floor covers viewport bottom area%d" % aid)
		print("AREA%d PASS" % aid)
	var links := 0
	for area in cfg["areas"]:
		for row in area["movable"]:
			if int(row["to"]["town"]) != 9: continue
			var scene := await enter(int(area["id"]))
			await step_into(scene,row)
			check(current_scene != scene and int(current_scene.get("area_id")) == int(row["to"]["area"]),"real native link %d→%d" % [area["id"],row["to"]["area"]])
			await settle()
			check(int(current_scene.get("area_id")) == int(row["to"]["area"]),"no arrival bounce %d→%d" % [area["id"],row["to"]["area"]])
			links += 1
	check(links == 6,"six native directed connections")
	print("INTERNAL PASS links=%d" % links)
	for cid in ["swordman","f_swordman","f_gunner"]:
		global.set("current_character_id",cid)
		for aid in [0,1,3]:
			var scene := await enter(aid)
			var area: Dictionary = cfg["areas"][aid]
			var bottom := float(area["walk_rect"][3])
			var player: Node2D = scene.get("_player_instance")
			var start := Vector2(float(area["spawn"][0]),bottom-15.0)
			player.position = start
			scene.call("_reset_walk_position")
			Input.action_press("down")
			await create_timer(0.45).timeout
			Input.action_release("down")
			await process_frame
			check(current_scene == scene and is_equal_approx(player.position.y,bottom),"real input bottom clamp %s area%d" % [cid,aid])
			check(is_equal_approx(scene.get_node("PlayerContainer").position.y,{"swordman":33.0,"f_swordman":30.0,"f_gunner":25.5}[cid]),"native ground role %s area%d" % [cid,aid])
			var before := player.position
			var next_cid := "f_swordman" if cid == "swordman" else "swordman"
			scene.call("_on_character_selected",next_cid)
			await settle()
			check(scene.get("_player_instance").position == before,"in-place swap area%d" % aid)
			check(root.get_node("GameHUD").get("_player") == scene.get("_player_instance"),"swap HUD area%d" % aid)
			global.set("current_character_id",cid)
		var market := await enter(0)
		await step_into(market,cfg["areas"][0]["movable"][2])
		check(current_scene.scene_file_path.ends_with("Ghent_area1.tscn"),"real market→Ghent workshop "+cid)
		var ghent := current_scene as Node2D
		check(audio.get("_bgm_current_path") == "res://main/scene/Ghent/assets/bgm/gent.ogg","Ghent incoming BGM "+cid)
		check(int(ghent.get("area_id")) == 1,"return target is workshop")
		if ghent.has_method("_reset_walk_position"):
			var row: Dictionary = ghent.get("_area")["movable"][0]
			await step_into(ghent,row)
		check(current_scene.scene_file_path.ends_with("LuftHafen/LuftHafen.tscn"),"real Ghent workshop→market "+cid)
		check(not current_scene.has_node("EnteringTitle"),"title stays single-use")
		check(audio.get("_bgm_current_path") == cfg["sound_assets"]["M_LUFTHAFEN"],"incoming market BGM "+cid)
		print("NEIGHBORS/SWAP/BOUNDARY PASS "+cid)
	global.set("current_character_id","swordman")
	for aid in [1]:
		var scene := await enter(aid)
		var row: Dictionary = cfg["areas"][aid]["movable"][1]
		var before: String = audio.get("_bgm_current_path")
		await step_into(scene,row)
		check(current_scene == scene and audio.get("_bgm_current_path") == before,"dungeon/guild placeholder preserves scene/BGM area%d" % aid)
		check(is_instance_valid(scene.get("_toast_layer")),"placeholder label area%d" % aid)
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit",0 if fails == 0 else 1)
