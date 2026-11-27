extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")
const TownAreaConfigs := preload("res://common/TownAreaConfigs.gd")

const PACKAGES := {"Slough":4,"GuildAgit":4,"TimeGate":1,"TimeGateRequiem":1}
var fails := 0
var manager: Node
var global: Node


func _initialize() -> void: call_deferred("run")


func check(value: bool,label: String) -> void:
	if not value:
		fails += 1
		print("FAIL "+label)


func settle() -> void:
	await create_timer(0.23).timeout
	for i in 4: await physics_frame
	await process_frame


func enter(package: String,aid: int) -> Node2D:
	global.set("player_spawn_override",Vector2(-1,-1))
	var path := "res://main/scene/%s/%s%s.tscn" % [package,package,"" if aid == 0 else "_area%d" % aid]
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto",scene,package.to_lower()+"_area%d" % aid)
	await settle()
	return scene


func step_into(scene: Node2D,row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var player: Node2D = scene.get("_player_instance")
	player.position = scene.call("_clamp_to_walk",Vector2(float(r[0])+float(r[2])*0.5,float(r[1])+float(r[3])*0.5))
	scene.call("_reset_walk_position")
	await settle()


func click_npc(scene: Node2D,ident: int) -> PopupMenu:
	var control: Control
	for npc in scene.get_node("NpcContainer").get_children():
		if int(float(npc.get_meta("npc_id",-1))) == ident:
			control = npc.get_node("TravelInteraction") as Control
	if control == null:
		check(false,"NPC travel hit region %d" % ident)
		return null
	var camera := scene.get_node("Camera2D") as Camera2D
	camera.position_smoothing_enabled = false
	camera.force_update_scroll()
	var point := scene.get_canvas_transform()*(control.global_position+control.size*0.5)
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
	var menu := scene.find_child("RegionalTravelMenu",true,false) as PopupMenu
	check(menu != null and menu.visible,"actual GUI opens Belen menu %d" % ident)
	return menu


func run() -> void:
	root.size = Vector2i(1119,600)
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	global.set("current_character_id","swordman")
	var audio := root.get_node("AudioManager")
	var floor_counts := {"Slough":[7,9,5,0],"GuildAgit":[10,14,10,6],"TimeGate":[5],"TimeGateRequiem":[5]}
	var npc_counts := {"Slough":[2,3,0,5],"GuildAgit":[7,5,6,2],"TimeGate":[0],"TimeGateRequiem":[1]}
	var links := 0
	for package in PACKAGES:
		var cfg := TownAreaConfigs.for_package(String(package))
		for aid in int(PACKAGES[package]):
			var scene := await enter(package,aid)
			check(current_scene == scene,"safe spawn %s%d" % [package,aid])
			check(scene.has_meta("baked"),"baked %s%d" % [package,aid])
			check(root.get_node("GameHUD").get("_player") == scene.get("_player_instance"),"HUD "+package)
			check(scene.get_node("NpcContainer").get_child_count() == npc_counts[package][aid],"native NPC set %s%d" % [package,aid])
			if package == "GuildAgit" and aid == 0:
				var visible_tiers := 0
				for ident in [41056,41057,41058,41059,41060]:
					if scene.get_node("NpcContainer/NPC_%d" % ident).visible: visible_tiers += 1
				check(visible_tiers == 1,"one configured guardian tier, all native nodes preserved")
			var actual := scene.get_node("tile")
			check(actual.get_child_count() == floor_counts[package][aid],"native main/extended tile count %s%d" % [package,aid])
			var builder := (load(scene.scene_file_path) as PackedScene).instantiate()
			for child in builder.get_node("tile").get_children(): child.free()
			builder.call("_load_data")
			builder.call("_build_tiles")
			check(actual.get_child_count() == builder.get_node("tile").get_child_count(),"baked/builder count "+package)
			for child in builder.get_node("tile").get_children():
				var other := actual.get_node(NodePath(String(child.name))) as Sprite2D
				check(child.position == other.position and child.texture.region == other.texture.region,"native floor geometry "+package)
			builder.free()
			var bgm := ""
			var ambient := ""
			for sound in cfg["areas"][aid]["sound"]:
				if str(sound).begins_with("M_"): bgm = str(cfg["sound_assets"][sound])
				elif cfg["sound_assets"].has(sound): ambient = str(cfg["sound_assets"][sound])
			if package == "Slough" and aid == 3: bgm = "res://main/scene/SeriasRoom/assets/shared/bgm/gate_new.ogg"
			check(audio.get("_bgm_current_path") == bgm,"actual BGM "+package)
			check(audio.get("_ambient_current_path") == ambient,"source ambient or explicit missing "+package)
			var camera := scene.get_node("Camera2D") as Camera2D
			camera.position_smoothing_enabled = false
			camera.force_update_scroll()
			check(is_equal_approx(scene.get_canvas_transform().origin.y,120.0 if package == "Slough" and aid == 3 else -float(cfg["areas"][aid]["view_y"][0])),"actual camera "+package)
			print("AREA %s%d PASS" % [package,aid])
		for area in cfg["areas"]:
			for row in area["movable"]:
				if int(row["to"]["town"]) != int(cfg["scene_town"]): continue
				var scene := await enter(package,int(area["id"]))
				await step_into(scene,row)
				check(current_scene != scene and int(current_scene.get("area_id")) == int(row["to"]["area"]),"actual native connection %s %d→%d" % [package,area["id"],row["to"]["area"]])
				await settle()
				check(int(current_scene.get("area_id")) == int(row["to"]["area"]),"no arrival bounce "+package)
				links += 1
	check(links == 12,"Slough/Guild twelve native directed links")
	print("INTERNAL PASS links=%d" % links)
	for cid in ["swordman","f_swordman","f_gunner"]:
		global.set("current_character_id",cid)
		for sample in [["Slough",0,600,342],["Slough",1,1700,346],["Slough",2,500,342],["GuildAgit",0,400,435],["GuildAgit",1,1200,346],["GuildAgit",2,500,425],["GuildAgit",3,450,327],["TimeGate",0,400,354],["TimeGateRequiem",0,600,354]]:
			var scene := await enter(sample[0],sample[1])
			var player: Node2D = scene.get("_player_instance")
			player.position = Vector2(float(sample[2]),float(sample[3])-15.0)
			scene.call("_reset_walk_position")
			Input.action_press("down")
			await create_timer(0.4).timeout
			Input.action_release("down")
			await process_frame
			check(current_scene == scene and is_equal_approx(player.position.y,float(sample[3])),"real down clamp %s %s%d" % [cid,sample[0],sample[1]])
			var before := player.position
			scene.call("_on_character_selected","f_swordman" if cid == "swordman" else "swordman")
			await settle()
			check(scene.get("_player_instance").position == before,"swap preserves legal position")
			check(root.get_node("GameHUD").get("_player") == scene.get("_player_instance"),"swap HUD")
			global.set("current_character_id",cid)
		var port := await enter("LuftHafen",1)
		var menu := await click_npc(port,65)
		if menu != null:
			menu.hide()
			menu.id_pressed.emit(0)
		await settle()
		check(current_scene.scene_file_path.ends_with("Slough/Slough.tscn"),"Belen65→136 enters industry "+cid)
		var industrial := current_scene as Node2D
		menu = await click_npc(industrial,136)
		if menu != null:
			menu.hide()
			menu.id_pressed.emit(0)
		await settle()
		check(current_scene.scene_file_path.ends_with("LuftHafen_area1.tscn"),"Belen136→65 returns to station "+cid)
		for target in [12,13]:
			var main := await enter("Shonan",0)
			for row in main.get("_area")["movable"]:
				if int(row["to"]["town"]) != target: continue
				await step_into(main,row)
				break
			var expected := "TimeGate" if target == 12 else "TimeGateRequiem"
			check(current_scene.scene_file_path.ends_with("%s/%s.tscn" % [expected,expected]),"actual Shonan gate→"+expected+" "+cid)
			var gate := current_scene as Node2D
			for row in gate.get("_area")["movable"]:
				if int(row["to"]["town"]) != 11: continue
				await step_into(gate,row)
				break
			check(current_scene.scene_file_path.ends_with("Shonan/Shonan.tscn"),"actual time gate return "+cid)
		print("TRAVEL/BOUNDARY/SWAP PASS "+cid)
	global.set("current_character_id","swordman")
	for sample in [["Slough",2,0],["GuildAgit",1,2],["GuildAgit",2,1],["GuildAgit",3,1],["TimeGate",0,0],["TimeGateRequiem",0,0]]:
		var scene := await enter(sample[0],sample[1])
		var before: String = audio.get("_bgm_current_path")
		await step_into(scene,scene.get("_area")["movable"][sample[2]])
		check(current_scene == scene and audio.get("_bgm_current_path") == before,"unbuilt combat/guild war placeholder "+sample[0])
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit",0 if fails == 0 else 1)
