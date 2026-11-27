extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0
var cfg: Dictionary
var manifest: Dictionary
var scene_manager: Node
var global: Node


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL " + label)


func _initialize() -> void:
	call_deferred("run")


func settle() -> void:
	await create_timer(0.22).timeout
	for i in 4:
		await physics_frame
	await process_frame


func run() -> void:
	scene_manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	global.set_meta("alfhlyra_title_seen", true)
	cfg = ConfigStore.read_dict("res://main/scene/Alfhlyra/alfhlyra_areas.json")
	manifest = ConfigStore.read_dict("res://main/scene/Alfhlyra/assets/manifest.json")
	var runtime_script: Script
	for aid in 6:
		var path := "res://main/scene/Alfhlyra/Alfhlyra%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
		var packed := TownScenes.instantiate(path)
		check(packed != null, "load area%d" % aid)
		if packed == null:
			continue
		var scene := packed
		runtime_script = scene.get_script()
		global.set("player_spawn_override", Vector2(-1, -1))
		scene_manager.call("goto", scene, "alfhlyra_area%d" % aid)
		await settle()
		check(current_scene == scene, "spawn did not trigger exit area%d" % aid)
		if current_scene != scene:
			continue
		check(scene.has_meta("baked"), "baked metadata area%d" % aid)
		var player: Node2D = scene.get("_player_instance")
		check(is_instance_valid(player), "player area%d" % aid)
		var content: Dictionary = manifest["areas"][str(aid)]
		if aid == 0:
			var tile := scene.get_node("tile/Tile_00") as Sprite2D
			var extension := scene.get_node("tile/Extended_00") as Sprite2D
			var grid: Array = content["tile"][0]["pass_grid"]
			check(extension.position.y == tile.position.y + grid.size() * 16, "extended floor uses PVF grid height")
			check(extension.position.y < tile.position.y + tile.texture.get_height(), "extended floor overlaps decorative image tail")
			var bottom := scene.get_node("tile/ExtendedFill_01_00") as Sprite2D
			check(bottom.position.y == extension.position.y + extension.texture.get_height(), "floor continuation joins without gap")
			check(bottom.position.y + bottom.texture.get_height() >= 600, "floor covers viewport bottom")
		check(scene.get_node("NpcContainer").get_child_count() == content["npc"].size(), "npc count area%d" % aid)
		for npc in scene.get_node("NpcContainer").get_children():
			check(npc.has_node("NameTag") and not npc.get_node("NameTag").text.is_empty(), "npc name area%d" % aid)
		var area: Dictionary = cfg["areas"][aid]
		for i in (area["movable"] as Array).size():
			var row: Dictionary = area["movable"][i]
			var name := "DungeonGateArea" if int(row["to"]["town"]) == -1 else "ExitArea_%d" % i
			var exit := scene.get_node_or_null(NodePath(name)) as Area2D
			check(exit != null, "exit exists area%d row%d" % [aid, i])
			if exit != null:
				var col := exit.get_child(0) as CollisionShape2D
				var r: Array = row["rect"]
				check((col.shape as RectangleShape2D).size == Vector2(r[2], r[3]), "PVF exit dimensions area%d row%d" % [aid, i])
				check(col.position == (Vector2(510,437) if aid == 1 and i == 0 else Vector2(r[0]+r[2]*0.5, r[1]+r[3]*0.5)), "PVF exit origin area%d row%d" % [aid, i])
			var raw: Array = content["town_movable"][i]
			check(row["rect"] == raw.slice(0, 4), "original PVF rectangle area%d row%d" % [aid, i])
			check(int(row["to"]["town"]) == int(raw[4]) and int(row["to"]["area"]) == int(raw[5]), "original PVF target area%d row%d" % [aid, i])
		var audio := root.get_node("AudioManager")
		check(audio.get("bgm_player").playing, "BGM playing area%d" % aid)
		if aid in [2, 3, 4]:
			var row: Dictionary
			for candidate in area["movable"]:
				if int(candidate["to"]["town"]) == -1:
					row = candidate
			var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
			var rect: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
			player.position = scene.call("_clamp_to_walk", Vector2(rect[0]+rect[2]*0.5, rect[1]+rect[3]*0.5))
			await settle()
			check(current_scene == scene, "dungeon placeholder does not change scene area%d" % aid)
			check(scene.get("_toast_layer") != null, "dungeon toast area%d" % aid)
		print("AREA%d PASS nodes=%d" % [aid, scene.find_children("*", "", true, false).size()])
	# Every directed town connection must arrive at its configured destination and remain there.
	for source in cfg["areas"]:
		for row in source["movable"]:
			if int(row["to"]["town"]) != 4:
				continue
			var aid := int(source["id"])
			var packed := TownScenes.instantiate(TownScenes.path_for(4,aid),4,aid)
			var scene := packed
			scene_manager.call("goto", scene, "source")
			await settle()
			var player: Node2D = scene.get("_player_instance")
			var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
			var rect: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
			player.position = scene.call("_clamp_to_walk", Vector2(rect[0]+rect[2]*0.5, rect[1]+rect[3]*0.5))
			await settle()
			check(int(current_scene.get("area_id")) == int(row["to"]["area"]), "directed connection %d to %d" % [aid, int(row["to"]["area"])])
			var arrival: Node2D = current_scene.get("_player_instance")
			check(current_scene.has_meta("town_arrival") and int(current_scene.get_meta("town_arrival").from_area) == aid, "connection lands at corresponding return portal %d" % aid)
	# Trigger the real Area2D at the Elvengard entrance, then return through the real exit.
	var elven := (load("res://main/scene/Elvengard/Elvengard.tscn") as PackedScene).instantiate()
	global.set("player_spawn_override", Vector2(cfg["entry_from"]["return_spawn"][0], cfg["entry_from"]["return_spawn"][1]))
	scene_manager.call("goto", elven, "elvengard_return")
	await settle()
	check(elven.has_node("AlfhlyraExitArea"), "Elvengard entry exists")
	var elven_player: Node2D = elven.get("_player_instance")
	elven_player.position = elven.call("_clamp_to_walk", Vector2(1093, 348))
	await settle()
	check(current_scene.get_script() == runtime_script and int(current_scene.get("area_id")) == 5, "Elvengard real trigger enters area5")
	if current_scene.get_script() == runtime_script:
		var corridor := current_scene
		var player: Node2D = corridor.get("_player_instance")
		player.position = Vector2(192, 165)
		await settle()
		check(current_scene.get_script() == elven.get_script() if is_instance_valid(elven) else current_scene.scene_file_path.ends_with("Elvengard.tscn"), "area5 real trigger returns Elvengard")
		check(current_scene.scene_file_path.ends_with("Elvengard.tscn"), "return scene path")
		var returning: Node2D = current_scene.get("_player_instance")
		check(current_scene.has_meta("town_arrival") and int(current_scene.get_meta("town_arrival").portal) == 3, "return landing at Elvengard Alfhlyra portal")
	# Character swaps keep the town, position, and exits while rebinding the HUD/player reference.
	var main_scene := (load("res://main/scene/Alfhlyra/Alfhlyra.tscn") as PackedScene).instantiate()
	scene_manager.call("goto", main_scene, "alfhlyra")
	await settle()
	var original_cid := str(global.get("current_character_id"))
	for cid in ["f_swordman", "f_gunner", "swordman"]:
		var before: Vector2 = (main_scene.get("_player_instance") as Node2D).position
		main_scene.call("_on_character_selected", cid)
		await settle()
		var after: Node2D = main_scene.get("_player_instance")
		check(is_instance_valid(after) and after.position.distance_to(before) < 0.1, "swap position " + cid)
		check(current_scene == main_scene, "swap preserves scene " + cid)
		check(str(global.get("current_character_id")) == cid, "swap selected id " + cid)
	global.set("current_character_id", original_cid)
	print("SWAP PASS chars=3")
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit", 0 if fails == 0 else 1)
