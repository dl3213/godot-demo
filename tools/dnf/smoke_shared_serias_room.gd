extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0
var manager: Node
var global: Node
const ENTRIES := [[1,"Elvengard",1],[2,"HendonMyre",5],[3,"WestCoast",2],[4,"Alfhlyra",1],[5,"StormPass",1],[6,"Ghent",4],[9,"LuftHafen",2],[11,"Shonan",3],[14,"Slough",3],[1,"SeriasRoom",-1]]


func _initialize() -> void: call_deferred("run")


func check(value: bool,label: String) -> void:
	if not value:
		fails += 1
		print("FAIL "+label)


func settle() -> void:
	await create_timer(0.23).timeout
	for i in 4: await physics_frame
	await process_frame


func run() -> void:
	root.size = Vector2i(1119,600)
	manager = root.get_node("SceneManager")
	global = root.get_node("Global")
	var audio := root.get_node("AudioManager")
	for entry in ENTRIES:
		var prefix: String = entry[1]
		var path := TownScenes.ROOM_PATH
		for cid in ["swordman","f_swordman","f_gunner"]:
			if prefix == "SeriasRoom":
				# 此处验证无记录的初始入口；角色持久化另由smoke_character_towns覆盖。
				root.get_node("SaveManager").get("_character_towns").erase(cid)
			global.set("current_character_id",cid)
			global.set("player_spawn_override",Vector2(-1,-1))
			var scene := TownScenes.instantiate(path,int(entry[0]),1 if entry[2] == -1 else int(entry[2]),prefix == "SeriasRoom") as Node2D
			manager.call("goto",scene,"room_test")
			await settle()
			check(current_scene == scene,"safe shared spawn %s %s" % [prefix,cid])
			check(scene.get_script().resource_path == "res://main/scene/SeriasRoom/SharedSeriasRoom.gd","one shared controller "+prefix)
			check(int(scene.get("town_id")) == entry[0],"context town "+prefix)
			check(scene.has_node("WorldMap") and scene.has_node("TownMenu"),"shared map/menu retained "+prefix)
			var container := scene.get_node("NpcContainer")
			check(container.get_child_count() == 5,"one room NPC set "+prefix)
			check(container.get_node("NPC_22/NameTag").text == "仓库","storage field name "+prefix)
			check(not scene.get_node("tile").has_node("RoomFloorFill"),"no repeated room floor strip "+prefix)
			check(scene.get_node("Camera2D").limit_top == -120 and scene.get_node("Camera2D").limit_bottom == 480,"complete 600px room view "+prefix)
			# 真实公会进出：进入来源跨内部公会切区仍保留，重复回城门只触发一次。
			var guild_row: Dictionary = scene.get("_area")["movable"][1]
			var guild_rect: Array = guild_row["rect"]
			var room_player: Node2D = scene.get("_player_instance")
			room_player.position = scene.call("_clamp_to_walk",Vector2(float(guild_rect[0])+float(guild_rect[2])*0.5,float(guild_rect[1])+float(guild_rect[3])*0.5))
			scene.call("_reset_walk_position")
			await settle()
			check(current_scene.scene_file_path.ends_with("GuildAgit_area1.tscn"),"actual guild entry "+prefix+" "+cid)
			var guild := current_scene as Node2D
			if guild.scene_file_path.ends_with("GuildAgit_area1.tscn"):
				var gp: Node2D = guild.get("_player_instance")
				gp.position = Vector2(879,345)
				guild.call("_reset_walk_position")
				await settle()
			check(current_scene.scene_file_path == path and int(current_scene.get("town_id")) == int(entry[0]),"guild returns to exact source room "+prefix+" "+cid)
			scene = current_scene as Node2D
			await settle()
			var path_playing: String = audio.get("_bgm_current_path")
			check(scene.get("INITIAL_BGM").has(path_playing) if prefix == "SeriasRoom" else path_playing == "res://main/scene/SeriasRoom/assets/shared/bgm/gate_new.ogg","room context BGM "+prefix)
			var area: Dictionary = scene.get("_area")
			var row: Dictionary = area["movable"][0]
			var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,0,row)
			var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
			check(actual.get_center() == Vector2(510,437),"all wrappers inherit edited shared exit "+prefix)
			check(scene.call("_clamp_to_walk",actual.get_center()) == actual.get_center(),"edited exit corridor is reachable "+prefix)
			var player: Node2D = scene.get("_player_instance")
			if prefix == "Elvengard":
				# 刚落地即在回城门内也不能自动回弹，必须先离开门口重新激活。
				scene.set("_room_exit_armed",false)
				player.position = Vector2(float(r[0])+float(r[2])*0.5,float(r[1])+float(r[3])*0.5)
				scene.call("_reset_walk_position")
				scene.call("_on_exit_entered",player,row)
				await settle()
				check(current_scene == scene and not scene.get("_transitioning"),"arrival inside exit cannot bounce back "+cid)
				player.position = Vector2(499,250)
				scene.call("_reset_walk_position")
				await settle()
				check(scene.get("_room_exit_armed"),"exit arms after leaving doorway "+cid)
				player.position = Vector2(float(r[0])+35,float(r[1])+float(r[3])*0.5)
				scene.call("_reset_walk_position")
				await settle()
				check(current_scene == scene,"door side overlap does not return "+cid)
				player.position = Vector2(actual.get_center().x,actual.position.y-30)
				scene.call("_reset_walk_position")
				await settle()
				check(current_scene == scene,"body edge overlap does not return "+cid)
				Input.action_press("down")
				await create_timer(0.7).timeout
				Input.action_release("down")
			else:
				player.position = scene.call("_clamp_to_walk",Vector2(float(r[0])+float(r[2])*0.5,float(r[1])+float(r[3])*0.5))
			await settle()
			var target_prefix := "Elvengard" if prefix == "SeriasRoom" else prefix
			var aid := int(row["to"]["area"])
			var expected := "%s%s.tscn" % [target_prefix,"" if aid == 0 else "_area%d" % aid]
			check(current_scene != scene and current_scene.scene_file_path.ends_with(expected),"real contextual return %s %s→%s" % [prefix,cid,expected])
			if current_scene == scene:
				var body := player.get_node("BodyShape") as CollisionShape2D
				print("SHARED DEBUG ",prefix," ",cid," root=",player.position," body=",body.global_transform * body.shape.get_rect()," exit overlaps=",scene.get_node("ExitArea_0").get_overlapping_bodies())
			check(root.get_node("GameHUD").get("_player") == current_scene.get("_player_instance"),"HUD return "+prefix)
			check(audio.get("bgm_player").playing and audio.get("bgm_player").stream.resource_path != "res://main/scene/SeriasRoom/assets/shared/bgm/gate_new.ogg","room exit preserves town BGM "+prefix)
		print("SHARED %s 3 roles PASS" % prefix)
	global.set("current_character_id","swordman")
	print("DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit",0 if fails == 0 else 1)
