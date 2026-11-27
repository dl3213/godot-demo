extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0
var manager: Node
var global: Node

func _initialize() -> void:call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails+=1
		print("FAIL ",label)

func settle() -> void:
	await create_timer(0.23).timeout
	for i in 4:await physics_frame
	await process_frame

func enter(aid: int) -> Node2D:
	global.set("player_spawn_override",Vector2(-1,-1))
	var path := "res://main/scene/StormPass/StormPass%s.tscn" % ("" if aid==0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	manager.call("goto",scene,"stormpass" if aid==0 else "stormpass_area%d" % aid)
	await settle()
	return scene

func step_into(scene: Node2D, row: Dictionary) -> void:
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(scene,(preload("res://common/TownArrival.gd").describe(scene).data.movable as Array).find(row),row)
	var r: Array = [actual.position.x,actual.position.y,actual.size.x,actual.size.y]
	var player: Node2D=scene.get("_player_instance")
	var target := Vector2(r[0]+r[2]*0.5,r[1]+r[3]*0.5)
	var col := player.get_node("BodyShape") as CollisionShape2D
	var center := col.position
	var best := Vector2.ZERO
	var distance := INF
	for wr: Rect2 in scene.get("_walk_rects"):
		var candidate := (target-center).clamp(wr.position,wr.end)
		var d := candidate.distance_squared_to(target-center)
		if d<distance:best=candidate;distance=d
	if scene.has_method("_clear_spawn_from_exits"):
		best = scene.call("_clamp_to_walk",target)
	player.position=best
	if scene.has_method("_reset_walk_position"):
		scene.call("_reset_walk_position")
	print("STEP ",scene.get("area_id")," to ",row["to"]," root=",best," body=",center)
	await settle()

func run() -> void:
	root.size=Vector2i(1119,600)
	manager=root.get_node("SceneManager");global=root.get_node("Global")
	var cfg := ConfigStore.read_dict("res://main/scene/StormPass/stormpass_areas.json")
	var manifest := ConfigStore.read_dict("res://main/scene/StormPass/assets/manifest.json")
	for aid in 4:
		var scene := await enter(aid)
		check(current_scene==scene,"safe spawn area%d" % aid)
		var player: Node2D=scene.get("_player_instance")
		var camera := scene.get_node("Camera2D") as Camera2D
		camera.position_smoothing_enabled=false
		if aid!=1:
			var texture: Texture2D=scene.get_node("tile/xtile_00_00").texture
			check(texture.get_size()==Vector2(224,160),"source tile size area%d" % aid)
			check(scene.get_node("tile/xtile_00_00").position.y==320 and scene.get_node("tile/xtile_01_00").position.y==440,"120px overlapping floor rows area%d" % aid)
			var build := (load(scene.scene_file_path) as PackedScene).instantiate()
			for child in build.get_node("tile").get_children():child.free()
			build.set("_areas_cfg",cfg)
			var raw := ConfigStore.read_text_optional(scene.get("AREA_RAW_MAP")[aid])
			var parsed: Dictionary=scene.call("_parse_raw_map",raw)
			build.call("_build_tiles",manifest,parsed)
			for node in build.get_node("tile").get_children():
				var saved: Sprite2D=scene.get_node("tile/"+String(node.name))
				check(node.position==saved.position and node.texture.resource_path==saved.texture.resource_path,"baked and builder floor match "+String(node.name))
			build.free()
		if aid==0:
			check(cfg["areas"][0]["walk_rects"].size()==7 and scene.call("_clamp_to_walk",Vector2(500,1443))==Vector2(500,915),"native lower walk limit replaces cliff extension")
			check(scene.call("_clamp_to_walk",Vector2(500,650))==Vector2(500,552),"no phantom gap between platforms")
			check(scene.call("_clamp_to_walk",Vector2(100,500))==Vector2(100,444),"upper platform edge stays solid")
			check(scene.get_node("tile/xtile_04_01").texture.resource_path.ends_with("native_tiles/sp06-2.png"),"native ordered cliff and snow IMAGE layers")
			check(scene.get_node("closeback/backedge3_28").position.y < -700,"native z hides misplaced sky cliff")
			for sample in [[550,400,-120],[1200,700,-400],[500,915,-555]]:
				player.position=Vector2(sample[0],sample[1]);scene.call("_reset_walk_position");scene.call("_process",0.0);camera.force_update_scroll()
				check(is_equal_approx(scene.get_canvas_transform().origin.y,float(sample[2])),"main camera depth y%d" % sample[1])
			player.position=Vector2(600,915)
			scene.call("_reset_walk_position")
			Input.action_press("down")
			await create_timer(0.3).timeout
			Input.action_release("down")
			check(player.position.y<=915.01,"actual down movement cannot enter lower cliff")
			for sample in [[Vector2(238,500),Vector2(234,500),Vector2(237,500)], [Vector2(1140,660),Vector2(1136,660),Vector2(1139,660)], [Vector2(1376,600),Vector2(1380,600),Vector2(1377,600)]]:
				check(scene.call("_move_inside_walk",sample[0],sample[1]).is_equal_approx(sample[2]),"cliff collision blocks without snapping "+str(sample[0]))
			check(scene.call("_move_inside_walk",Vector2(500,552),Vector2(500,800))==Vector2(500,552),"cannot tunnel between disconnected platforms")
			for route in [[Vector2(980,500),Vector2(1100,500)], [Vector2(1100,500),Vector2(1200,500)], [Vector2(1200,500),Vector2(1200,850)]]:
				check(scene.call("_move_inside_walk",route[0],route[1]).is_equal_approx(route[1]),"native connected corridor remains open")
			for sample in [[238,500,"left",237], [1140,660,"left",1139], [1376,600,"right",1377]]:
				player.position=Vector2(sample[0],sample[1]);scene.call("_reset_walk_position")
				Input.action_press(sample[2]);await create_timer(0.18).timeout;Input.action_release(sample[2])
				check(is_equal_approx(player.position.y,float(sample[1])) and is_equal_approx(player.position.x,float(sample[3])),"actual input has no cliff teleport "+str(sample))
		if aid in [2,3]:
			check(scene.call("_clamp_to_walk",Vector2(100,550))==Vector2(100,484),"no side walk extension into cliff area%d" % aid)
			for sample in [[353,-73],[583,-223]]:
				player.position=Vector2(520,sample[0]);scene.call("_reset_walk_position");scene.call("_process",0.0);camera.force_update_scroll()
				check(is_equal_approx(scene.get_canvas_transform().origin.y,float(sample[1])),"entrance vertical follow area%d y%d" % [aid,sample[0]])
			var corner: Texture2D=scene.get_node("tile/xtile_03_04").texture
			check(corner.resource_path.ends_with("native_tiles/sp11-1.png") and corner.get_image().get_pixel(223,150).a==1.0,"right edge keeps cliff beneath transparent snow area%d" % aid)
			check(scene.get_node("far/far01-%d_00" % (200 if aid==2 else 380)).position.y==(-240 if aid==2 else -420),"native background offset area%d" % aid)
		if aid!=1:
			var glow := scene.get_node("normal/stormbattlegateleftlightr_%02d" % (22 if aid==0 else 3)) as AnimatedSprite2D
			check(glow.material is CanvasItemMaterial and (glow.material as CanvasItemMaterial).blend_mode==CanvasItemMaterial.BLEND_MODE_ADD,"rune additive material area%d" % aid)
			var before := glow.modulate.a
			await create_timer(0.15).timeout
			check(absf(glow.modulate.a-before)>0.005,"native rune alpha interpolates area%d" % aid)
		print("AREA",aid," PASS")
	var links := 0
	for area: Dictionary in cfg["areas"]:
		for row: Dictionary in area["movable"]:
			if int(row["to"]["town"])!=5:continue
			var scene := await enter(int(area["id"]))
			await step_into(scene,row)
			check((current_scene.scene_file_path.contains("StormPass") or (current_scene.scene_file_path == TownScenes.ROOM_PATH and current_scene.get("town_id") == 5)) and int(current_scene.get("area_id"))==int(row["to"]["area"]),"real internal exit %d to %d" % [area["id"],row["to"]["area"]])
			links+=1
	print("INTERNAL links=",links)
	var scene := await enter(0)
	await step_into(scene,cfg["areas"][0]["movable"][0])
	check(current_scene.scene_file_path.contains("HendonMyre_area8"),"native cross-town return")
	var hc := ConfigStore.read_dict("res://main/scene/HendonMyre/hendonmyre_areas.json")
	for row: Dictionary in hc["areas"][8]["movable"]:
		if int(row["to"]["town"])==5:
			await step_into(current_scene,row)
			break
	check(current_scene.scene_file_path.ends_with("StormPass.tscn"),"native cross-town entry")
	# Each character has its own centered body reference; all three must share the PVF ground origin.
	for cid in ["swordman","f_swordman","f_gunner"]:
		global.set("current_character_id",cid)
		for aid in [0,2,3]:
			var target := await enter(aid)
			var player: Node2D=target.get("_player_instance")
			var camera := target.get_node("Camera2D") as Camera2D
			camera.position_smoothing_enabled=false
			player.position=Vector2(520,915 if aid==0 else 583);target.call("_reset_walk_position")
			target.call("_process",0.0);camera.force_update_scroll()
			var k: Vector2=player.get("_fx_dnf_k")
			var screen_ground := player.global_position.y-k.y+target.get_canvas_transform().origin.y
			check(is_equal_approx(screen_ground,440.0),"native bottom ground is screen440 "+cid+" area"+str(aid))
			print("GROUND ",cid," area",aid," shift=",target.get("_ground_shift")," screen_y=",screen_ground)
	current_scene.queue_free();await process_frame;await process_frame
	print("DONE fail=",fails);quit(0 if fails==0 else 1)
