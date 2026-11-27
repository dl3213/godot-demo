extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0
var cfg: Dictionary
var manifest: Dictionary
var manager: Node
var global: Node


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL " + label)


func settle() -> void:
	await create_timer(0.25).timeout
	for i in 4:
		await physics_frame
	await process_frame


func enter(aid: int) -> Node2D:
	global.set("player_spawn_override", Vector2(-1, -1))
	var path := "res://main/scene/Elvengard/Elvengard%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto", scene, "elvengard" if aid == 0 else "elvengard_area%d" % aid)
	await settle()
	return scene


func step_into(scene: Node2D, row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var player: Node2D = scene.get("_player_instance")
	player.position = scene.call("_clamp_to_walk", Vector2(r[0] + r[2] * 0.5, r[1] + r[3] * 0.5))
	await settle()


func run() -> void:
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	global.set_meta("elvengard_title_seen", true)
	global.set_meta("alfhlyra_title_seen", true)
	cfg = ConfigStore.read_dict("res://main/scene/Elvengard/elvengard_areas.json")
	manifest = ConfigStore.read_dict("res://main/scene/Elvengard/assets/pvf/manifest.json")
	var audio := root.get_node("AudioManager")
	for aid in 3:
		var scene := await enter(aid)
		check(current_scene == scene, "safe spawn area%d" % aid)
		check(scene.has_meta("baked"), "baked area%d" % aid)
		check(scene.get_script().can_instantiate(), "script area%d" % aid)
		check(not scene.has_node("BGM"), "one audio route area%d" % aid)
		var content: Dictionary = manifest["areas"][str(aid)]
		var area: Dictionary = cfg["areas"][aid]
		var exit_count := 0
		for child in scene.get_children():
			if child is Area2D:
				exit_count += 1
		check(exit_count == area["movable"].size(), "bake has no duplicate exits area%d" % aid)
		var npcs := scene.get_node("NpcContainer")
		check(npcs.get_child_count() == content["npc"].size(), "native NPC count area%d" % aid)
		for npc in npcs.get_children():
			check(not npc.get_node("NameTag").text.is_empty(), "NPC name area%d" % aid)
			if int(npc.get_meta("npc_id")) == 22:
				check(npc.get_node("NameTag").text == "仓库", "storage name override")
		var tile_count := 0
		for tile in scene.get_node("tile").get_children():
			if String(tile.name).begins_with("Tile_"):
				tile_count += 1
				check(tile.texture.get_size() == Vector2(224, 520), "uncropped tile area%d" % aid)
				check(tile.rotation == 0.0 and tile.scale == Vector2.ONE, "no flipped/scaled ground area%d" % aid)
		check(tile_count == (0 if aid == 1 else content["tile"].size()), "original tile occurrences area%d" % aid)
		var camera := scene.get_node("Camera2D") as Camera2D
		check(camera.limit_top == (-120 if aid == 1 else int(area["view_y"][0])) and camera.limit_bottom == (480 if aid == 1 else int(area["view_y"][1])), "camera framing area%d" % aid)
		for i in (area["movable"] as Array).size():
			var row: Dictionary = area["movable"][i]
			var source: Array = content["town_movable"][i]
			check(row["rect"] == source.slice(0, 4), "source exit rectangle area%d row%d" % [aid, i])
			check(int(row["to"]["town"]) == int(source[4]) and int(row["to"]["area"]) == int(source[5]), "source target area%d row%d" % [aid, i])
			var name: String = scene.call("_exit_name", row, i) if scene.has_method("_exit_name") else "ExitArea_%d" % i
			var exit := scene.get_node(NodePath(name)) as Area2D
			var col := exit.get_child(0) as CollisionShape2D
			var r: Array = row["rect"]
			check((col.shape as RectangleShape2D).size == Vector2(r[2], r[3]), "baked exit dimensions area%d row%d" % [aid, i])
			check(col.position == (Vector2(510,437) if aid == 1 and i == 0 else Vector2(r[0]+r[2]*0.5, r[1]+r[3]*0.5)), "baked exit position area%d row%d" % [aid, i])
		check(audio.get("bgm_player").playing, "BGM area%d" % aid)
		if aid != 1:
			check(audio.get("ambient_player").playing, "ambient area%d" % aid)
		print("AREA%d PASS" % aid)
	# Exercise every native bidirectional link using real collision signals.
	for area in cfg["areas"]:
		for row in area["movable"]:
			if int(row["to"]["town"]) != 1:
				continue
			var scene := await enter(int(area["id"]))
			await step_into(scene, row)
			check((current_scene.scene_file_path.contains("Elvengard") or (current_scene.scene_file_path == TownScenes.ROOM_PATH and current_scene.get("town_id") == 1)) and int(current_scene.get("area_id")) == int(row["to"]["area"]), "native internal connection")
			var arrived: Node2D = current_scene.get("_player_instance")
			check(current_scene.has_meta("town_arrival") and int(current_scene.get_meta("town_arrival").from_area) == int(area["id"]), "internal landing follows reciprocal portal")
	print("INTERNAL PASS links=4")
	var main := await enter(0)
	await step_into(main, cfg["areas"][0]["movable"][0])
	check(current_scene.scene_file_path.ends_with("HendonMyre_area1.tscn"), "native Hendon city destination")
	var hendon := current_scene as Node2D
	var hendon_cfg := ConfigStore.read_dict("res://main/scene/HendonMyre/hendonmyre_areas.json")
	await step_into(hendon, hendon_cfg["areas"][1]["movable"][1])
	check(current_scene.scene_file_path.ends_with("Elvengard.tscn"), "Hendon real return")
	check(current_scene.has_meta("town_arrival") and int(current_scene.get_meta("town_arrival").portal) == 0, "Hendon return at matching left portal")
	main = await enter(0)
	await step_into(main, cfg["areas"][0]["movable"][3])
	check(current_scene.scene_file_path.ends_with("Alfhlyra_area5.tscn"), "Alfhlyra native entry")
	var corridor := current_scene as Node2D
	(corridor.get("_player_instance") as Node2D).position = Vector2(192, 165)
	await settle()
	check(current_scene.scene_file_path.ends_with("Elvengard.tscn"), "Alfhlyra real return")
	check(current_scene.has_meta("town_arrival") and int(current_scene.get_meta("town_arrival").portal) == 3, "Alfhlyra return at matching front portal")
	print("NEIGHBORS PASS")
	var room := await enter(1)
	await step_into(room, cfg["areas"][1]["movable"][1])
	check(current_scene.scene_file_path.ends_with("GuildAgit_area1.tscn"), "shared room enters implemented guild courtyard")
	if current_scene.scene_file_path.ends_with("GuildAgit_area1.tscn"):
		var gp: Node2D = current_scene.get("_player_instance")
		gp.position = Vector2(879,345)
		current_scene.call("_reset_walk_position")
		await settle()
		check(current_scene.scene_file_path == TownScenes.ROOM_PATH and current_scene.get("town_id") == 1, "guild returns to originating shared room")
	var dungeon_gate := await enter(2)
	await step_into(dungeon_gate, cfg["areas"][2]["movable"][1])
	var window: CanvasLayer = dungeon_gate.get("_dungeon_select_window")
	check(is_instance_valid(window) and window.visible and paused, "native dungeon gate opens selection")
	window.call("_select_dungeon", {"id": 2, "name": "洛兰深处"})
	await settle()
	check(current_scene == dungeon_gate and not paused and dungeon_gate.get("_toast_layer") != null, "unbuilt dungeon placeholder keeps town")
	window.call("open_with", ConfigStore.read_dict("res://main/scene/Elvengard/dungeons.json")["worldmaps"][0])
	window.call("_select_dungeon", ConfigStore.read_dict("res://main/scene/Elvengard/dungeons.json")["worldmaps"][0]["dungeons"][0])
	await create_timer(1.3).timeout
	await settle()
	check(current_scene.scene_file_path.ends_with("Lorien.tscn"), "Lorien actual selection and loading")
	current_scene.call("_return_town")
	await settle()
	check(current_scene.scene_file_path.ends_with("Elvengard_area2.tscn"), "Lorien returns native entrance area")
	check((current_scene.get("_player_instance") as Node2D).position == Vector2(1000, 250), "Lorien return outside selection gate")
	check(not paused and audio.get("bgm_player").playing and audio.get("ambient_player").playing, "return audio and input active")
	print("LORIEN PASS")
	# Existing character-select room can still return to the corrected house entrance.
	var legacy := TownScenes.instantiate(TownScenes.ROOM_PATH,1,1,true)
	manager.call("goto", legacy, "serias_room")
	await settle()
	var legacy_player: Node2D = legacy.get("_player_instance")
	legacy_player.position = preload("res://common/TownArrival.gd")._portal_rect(legacy,0,legacy.get("_area")["movable"][0]).get_center()
	await create_timer(0.8).timeout
	await settle()
	check(current_scene.scene_file_path.ends_with("Elvengard.tscn"), "legacy room returns main town")
	check(current_scene.has_meta("town_arrival") and int(current_scene.get_meta("town_arrival").portal) == 1, "initial room return follows actual tree-house entrance")
	check(audio.get("bgm_player").playing and audio.get("bgm_player").stream.resource_path == cfg["sound_assets"]["M_FOREST_TOWN"], "legacy room does not stop successor BGM")
	main = await enter(0)
	var original_cid := str(global.get("current_character_id"))
	for cid in ["f_swordman", "f_gunner", "swordman"]:
		var before: Vector2 = (main.get("_player_instance") as Node2D).position
		main.call("_on_character_selected", cid)
		await settle()
		check(current_scene == main and (main.get("_player_instance") as Node2D).position == before, "swap keeps position " + cid)
	global.set("current_character_id", original_cid)
	print("SWAP PASS chars=3")
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit", 0 if fails == 0 else 1)
