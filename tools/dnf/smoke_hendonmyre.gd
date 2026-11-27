extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")
const TownAreaConfigs := preload("res://common/TownAreaConfigs.gd")

var fails := 0
var cfg: Dictionary
var manager: Node
var global: Node
var audio: Node


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL " + label)


func settle() -> void:
	await create_timer(0.23).timeout
	for i in 4:
		await physics_frame
	await process_frame


func enter(aid: int) -> Node2D:
	global.set("player_spawn_override", Vector2(-1, -1))
	var path := "res://main/scene/HendonMyre/HendonMyre%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto", scene, "hendonmyre" if aid == 0 else "hendonmyre_area%d" % aid)
	await settle()
	return scene


func step_into(scene: Node2D, row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var player: Node2D = scene.get("_player_instance")
	var point := Vector2(r[0]+r[2]*0.5, r[1]+r[3]*0.5)
	if scene.has_method("_clamp_to_walk"):
		player.position = scene.call("_clamp_to_walk", point)
	else:
		var bounds: Rect2 = scene.get("_walk_rect")
		player.position = point.clamp(bounds.position, bounds.end)
	# 测试刻意搬到出口，不把这次搬位当作玩家跨悬崖的连续行走。
	if scene.has_method("_reset_walk_position"):
		scene.call("_reset_walk_position")
	await settle()


func run() -> void:
	root.size = Vector2i(1119,600)
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	audio = root.get_node("AudioManager")
	global.set_meta("hendonmyre_title_seen", true)
	cfg = ConfigStore.read_dict("res://main/scene/HendonMyre/hendonmyre_areas.json")
	for aid in 11:
		var scene := await enter(aid)
		check(current_scene == scene, "safe spawn area%d" % aid)
		if current_scene != scene:
			continue
		var area: Dictionary = cfg["areas"][aid]
		var rects: Array = scene.get("_walk_rects")
		check(rects.size() == area["walk_rects"].size()+(1 if aid in [0,5] else 0), "native rectangles plus edited gate approach area%d" % aid)
		var camera := scene.get_node("Camera2D") as Camera2D
		check(camera.limit_left == int(area["camera_x"][0]) and camera.limit_right == int(area["camera_x"][1]), "camera uses drawing bounds area%d" % aid)
		if aid == 0:
			check(scene.get_node("tile/tile_00").position.y == -40.0 and scene.get_node("tile/xtile_00").position.y == 440.0, "main floor matches original client grid alignment")
			check(scene.get_node("far/far00_00").position.y == -120.0 and scene.get_node("middle/mid00_00").position.y == -90.0, "main backgrounds preserve native IMAGE POS")
			var player: Node2D = scene.get("_player_instance")
			var spawn := player.position
			camera.position_smoothing_enabled = false
			for sample in [[280,120],[304,96],[350,50],[430,0]]:
				player.position = Vector2(2000, sample[0])
				scene.call("_process", 0.0)
				camera.force_update_scroll()
				check(is_equal_approx(scene.get_canvas_transform().origin.y, float(sample[1])), "plaza camera follows ground depth and clamps at drawing edges y%d (actual %.1f viewport %.1f)" % [sample[0],scene.get_canvas_transform().origin.y,scene.get_viewport_rect().size.y])
			player.position = spawn
			scene.call("_process", 0.0)
		else:
			var player: Node2D = scene.get("_player_instance")
			var spawn := player.position
			var camera_y := camera.position.y
			for delta in [-15,15]:
				player.position = scene.call("_clamp_to_walk", spawn + Vector2(0, delta))
				scene.call("_process", 0.0)
				check(is_equal_approx(camera.position.y, camera_y), "non-plaza area%d keeps fixed vertical view" % aid)
			player.position = spawn
		if aid == 1:
			check(camera.limit_top == -120 and camera.limit_bottom == 480, "city original client vertical framing")
			check(scene.get_node("tile").find_children("gfill_*", "", false, false).is_empty(), "city full floor needs no generic extension")
		if aid in [3,4,6,7,9,10]:
			check(camera.limit_top == -120 and camera.limit_bottom == 480, "fixed 600px art framing area%d" % aid)
			var tile_y := -70.0 if aid in [3,9] else -120.0
			check(scene.get_node("tile/tile_00").position.y == tile_y and scene.get_node("tile/tile_00").texture.get_height() == 600, "native 600px floor and TIL image offset area%d" % aid)
			check(scene.get_node("tile").find_children("gfill_*", "", false, false).is_empty(), "no outdoor stone fill inside native full floor area%d" % aid)
			if aid == 4:
				check(scene.get_node("far/barfar00_00").position.y == -70 and scene.get_node("middle/barmid00_00").position.y == -85, "pub backgrounds use separate native baseline")
				check(scene.get_node("NpcContainer/npc_5").position == Vector2(976,110), "pub camera corrects Suusia without moving native NPC")
			elif aid in [6,7]:
				check(scene.get_node("far/far00_00").position.y == -120 and scene.get_node("middle/mid00_00").position.y == -90, "entrance backgrounds preserve native image positions area%d" % aid)
		if aid in [2,8]:
			check(camera.limit_top == -120 and camera.limit_bottom == 480 and scene.get_node("tile/tile_00").position.y == -40.0, "fixed 520px floor fills view area%d" % aid)
			check(scene.get_node("tile").find_children("gfill_*", "", false, false).is_empty(), "native 520px floor needs no stone fill area%d" % aid)
		if aid == 2:
			var aura := scene.get_node("closeback/onipart_00") as CanvasItem
			check(aura.material is CanvasItemMaterial and (aura.material as CanvasItemMaterial).blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "GSD aura uses native additive blend")
			check(is_equal_approx(aura.self_modulate.a,120.0/255.0) and is_equal_approx((scene.get_node("closeback/shade_00") as CanvasItem).self_modulate.a,120.0/255.0), "GSD aura and shade retain native RGBA opacity")
			var gate_light := scene.get_node("normal/hmlight01_00") as CanvasItem
			var initial_alpha := gate_light.self_modulate.a
			await create_timer(0.4).timeout
			check(gate_light.self_modulate.a >= 80.0/255.0-0.001 and gate_light.self_modulate.a <= 220.0/255.0+0.001 and absf(gate_light.self_modulate.a-initial_alpha)>0.01, "portal light follows native animated RGBA interpolation instead of full-bright opacity")
		if aid == 10:
			var player: Node2D = scene.get("_player_instance")
			var spawn := player.position
			player.position = Vector2(800,260)
			Input.action_press("down")
			await create_timer(1.1).timeout
			Input.action_release("down")
			await settle()
			check(current_scene == scene and is_equal_approx(player.position.y,349.0), "city hall real downward movement reaches native bottom away from exit")
			var screen_point := scene.get_canvas_transform() * player.position
			check(is_equal_approx(screen_point.y,469.0), "city hall bottom appears at corrected lower viewport depth")
			print("CITY HALL BOTTOM world=",player.position," screen=",screen_point)
			player.position = spawn
		for i in (area["movable"] as Array).size():
			var row: Dictionary = area["movable"][i]
			if int(row["to"]["town"]) == -1:
				continue
			var exit := scene.get_node(NodePath("ExitArea_%d" % i)) as Area2D
			var col := exit.get_child(0) as CollisionShape2D
			var r: Array = row["rect"]
			check((col.shape as RectangleShape2D).size == Vector2(r[2], r[3]) and col.position == (Vector2(510,437) if aid == 5 and i == 0 else Vector2(r[0]+r[2]*0.5, r[1]+r[3]*0.5)), "native exit shape area%d row%d" % [aid,i])
		check(audio.get("bgm_player").playing, "BGM area%d" % aid)
		if aid == 1:
			check(scene.call("_clamp_to_walk", Vector2(100,0)) == Vector2(100,223), "city avoids phantom walk area above main strip")
		if aid == 5:
			check(scene.call("_clamp_to_walk", Vector2(50,0)) == Vector2(50,275), "room avoids phantom walk area in northwest corner")
			check(not scene.get_node("tile").has_node("RoomFloorFill"), "shared room uses full background without repeated floor")
			check(scene.get_node("NpcContainer/NPC_22/NameTag").text == "仓库", "shared storage field name")
		print("AREA%d PASS" % aid)
	# Follow real collision signals for every directed internal connection.
	var links := 0
	for area in cfg["areas"]:
		for row in area["movable"]:
			if int(row["to"]["town"]) != 2:
				continue
			var scene := await enter(int(area["id"]))
			await step_into(scene, row)
			check((current_scene.scene_file_path.contains("HendonMyre") or (current_scene.scene_file_path == TownScenes.ROOM_PATH and current_scene.get("town_id") == 2)) and int(current_scene.get("area_id")) == int(row["to"]["area"]), "real internal link %d to %d" % [area["id"],row["to"]["area"]])
			links += 1
	print("INTERNAL PASS links=%d" % links)
	for neighbor in [[0,3,"WestCoast","westcoast"],[8,5,"StormPass","stormpass"]]:
		var scene := await enter(int(neighbor[0]))
		for row in cfg["areas"][int(neighbor[0])]["movable"]:
			if int(row["to"]["town"]) == int(neighbor[1]):
				await step_into(scene,row)
				break
		check(current_scene.scene_file_path.contains(str(neighbor[2])), "cross-town entry " + str(neighbor[2]))
		var arrived := current_scene as Node2D
		var neighbor_cfg := TownAreaConfigs.for_package(str(neighbor[3]))
		for row in neighbor_cfg["areas"][0]["movable"]:
			if int(row["to"]["town"]) == 2:
				await step_into(arrived,row)
				break
		check((current_scene.scene_file_path.contains("HendonMyre") or (current_scene.scene_file_path == TownScenes.ROOM_PATH and current_scene.get("town_id") == 2)) and int(current_scene.get("area_id")) == int(neighbor[0]), "cross-town return " + str(neighbor[2]))
	print("NEIGHBORS PASS")
	# Source sound declarations must mute outdoor ambience on entering indoors.
	for aid in [4,5,10]:
		await enter(0)
		await enter(aid)
		await create_timer(0.65).timeout
		check(str(audio.get("_ambient_current_path")).is_empty() and audio.get("ambient_player").volume_db <= -79.0, "indoor ambient stopped area%d" % aid)
	# A rapid exit/return cancels the old stop callback instead of stopping the new ambience.
	var bus := root.get_node("EventBus")
	var ambient_path := "res://main/scene/HendonMyre/assets/bgm/amb_town_03.ogg"
	bus.emit_signal("ambient_play", ambient_path, 1.5)
	await create_timer(0.05).timeout
	bus.emit_signal("ambient_stop", 0.4)
	await create_timer(0.05).timeout
	bus.emit_signal("ambient_play", ambient_path, 0.1)
	await create_timer(0.5).timeout
	check(audio.get("ambient_player").playing and audio.get("ambient_player").volume_db >= -14.5, "rapid ambient restart survives old stop tween")
	# Preserve playback object across same-song transitions.
	await enter(0)
	var playback: AudioStreamPlayback = audio.get("bgm_player").get_stream_playback()
	await enter(1)
	check(audio.get("bgm_player").get_stream_playback() == playback, "same BGM does not restart")
	var main := await enter(0)
	var previous := str(global.get("current_character_id"))
	for cid in ["f_swordman","f_gunner","swordman"]:
		var position: Vector2 = (main.get("_player_instance") as Node2D).position
		main.call("_on_character_selected", cid)
		await settle()
		check(current_scene == main and (main.get("_player_instance") as Node2D).position == position, "swap keeps town and position " + cid)
		check(root.get_node("GameHUD").get("_player") == main.get("_player_instance"), "HUD rebind " + cid)
	global.set("current_character_id", previous)
	print("AUDIO/SWAP PASS")
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit", 0 if fails == 0 else 1)
