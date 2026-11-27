extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

var fails := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, label: String) -> void:
	if not condition:
		fails+=1
		print("FAIL ",label)


func enter(aid: int) -> Node2D:
	root.get_node("Global").set("player_spawn_override",Vector2(-1,-1))
	var path := "res://main/scene/WestCoast/WestCoast%s.tscn" % ("" if aid==0 else "_area%d" % aid)
	var scene := TownScenes.instantiate(path) as Node2D
	root.get_node("SceneManager").call("goto",scene,"westcoast")
	await create_timer(0.22).timeout
	return scene


func run() -> void:
	root.size=Vector2i(1119,600)
	var config := ConfigStore.read_dict("res://main/scene/WestCoast/westcoast_areas.json")
	var data := ConfigStore.read_dict("res://main/scene/WestCoast/assets/scene_data.json")
	for aid in 11:
		var scene := await enter(aid)
		check(current_scene==scene,"safe spawn area%d" % aid)
		var content: Dictionary = data["areas"][str(aid)]
		if aid==0:
			var main := scene.get_node("tile/tile_00") as Sprite2D
			check(main.position.y==-42,"main floor top preserved")
			var ext := scene.get_node("tile/xtile_00") as Sprite2D
			check(ext.position.y-main.position.y==480,"native grid joins at 480 instead of texture height 520")
			check(scene.get_node("tile").find_children("xtile_*","",false,false).size()==13,"all 13 native extension columns preserved")
			var player: Node2D = scene.get("_player_instance")
			var spawn := player.position
			check(scene.call("_clamp_to_walk",Vector2(1124,171)) == Vector2(1124,226),"shop front cannot use upper portal band")
			check(scene.call("_clamp_to_walk",Vector2(1124,486)) == Vector2(1124,453),"shop front cannot use lower portal band")
			check(scene.call("_clamp_to_walk",Vector2(340,171)) == Vector2(340,171),"native upper door remains reachable")
			check(scene.call("_clamp_to_walk",Vector2(2547,486)) == Vector2(2547,486),"native lower door remains reachable")
			var corner: Vector2 = scene.call("_move_inside_walk",Vector2(398,200),Vector2(403,200))
			check(corner.is_equal_approx(Vector2(399,200)),"upper door corner stops sideways instead of snapping down")
			check(scene.get_node("far").scroll_scale.y == 0.0 and scene.get_node("middle").scroll_scale.y == 0.0,"sky and distant city stay joined during vertical camera motion")
			var camera := scene.get_node("Camera2D") as Camera2D
			camera.position_smoothing_enabled=false
			for sample in [[280,120],[339,61],[430,0]]:
				player.position=Vector2(1200,sample[0])
				scene.call("_reset_walk_position")
				scene.call("_process",0.0)
				camera.force_update_scroll()
				check(is_equal_approx(scene.get_canvas_transform().origin.y,float(sample[1])),"main vertical camera follows ground depth and clamps at edges y%d" % sample[0])
			player.position=spawn
			scene.call("_reset_walk_position")
			scene.call("_process",0.0)
		if aid in [3,5]:
			check(scene.get_node("tile").find_children("xtile_*","",false,false).is_empty(),"no fabricated stone extension area%d" % aid)
			var camera := scene.get_node("Camera2D") as Camera2D
			check(camera.limit_left==0 and camera.limit_right==1120 and camera.limit_top==-120 and camera.limit_bottom==480,"camera bounded by 5 native art columns area%d" % aid)
			check(scene.get_node("tile/tile_00").position.y==-120 and scene.get_node("tile/tile_00").texture.get_height()==600,"full native floor covers corrected viewport area%d" % aid)
			camera.position_smoothing_enabled=false
			camera.position.x=10000
			camera.force_update_scroll()
			check(camera.get_screen_center_position().x+get_root().get_visible_rect().size.x*0.5<=1120.01,"right camera edge stays inside native drawing area%d" % aid)
			var player: Node2D = scene.get("_player_instance")
			var spawn := player.position
			var fixed_y := camera.position.y
			player.position=scene.call("_clamp_to_walk",spawn+Vector2(0,20))
			scene.call("_process",0.0)
			check(camera.position.y==fixed_y,"entrance stays fixed vertically area%d" % aid)
			player.position=spawn
		if aid in [1,4,6,7,8,9,10]:
			check(scene.get_node("tile").find_children("xtile_*","",false,false).is_empty(),"reference area has no fabricated stone fill area%d" % aid)
			var expected_y := -20.0 if aid in [4,6] else -70.0 if aid in [8,9,10] else -40.0
			check(scene.get_node("tile/tile_00").position.y==expected_y,"reference-specific floor top area%d" % aid)
			var camera := scene.get_node("Camera2D") as Camera2D
			check(camera.limit_top==-120 and camera.limit_bottom==480 and camera.limit_left==0,"fixed reference view area%d" % aid)
			check(camera.limit_right==int(config["areas"][aid]["camera_x"][1]),"camera art bounds area%d" % aid)
			var player: Node2D = scene.get("_player_instance")
			var spawn := player.position
			player.position=scene.call("_clamp_to_walk",spawn+Vector2(0,15))
			scene.call("_process",0.0)
			check(camera.position.y==180.0,"non-main area stays fixed vertically area%d" % aid)
			player.position=spawn
			if aid in [4,6]:
				check(scene.get_node("tile/floor_tail_04").position==Vector2(896,-20) and scene.get_node("tile/floor_tail_04").texture.get_height()==500,"dock native floor covers right and bottom without gray area%d" % aid)
			if aid in [1,8]:
				var light := scene.get_node("normal/hmlight01_00") as Sprite2D
				check(light.material is CanvasItemMaterial and (light.material as CanvasItemMaterial).blend_mode==CanvasItemMaterial.BLEND_MODE_ADD,"portal uses native additive material area%d" % aid)
				var alpha := light.self_modulate.a
				await create_timer(0.4).timeout
				check(light.self_modulate.a<0.99 and absf(light.self_modulate.a-alpha)>0.01,"portal native opacity changes over time area%d" % aid)
			if aid==10:
				check(scene.get_node("closeback/hmbshouse14_00").offset==Vector2(0,-31),"right entrance applies IMG negative canvas offset without moving building root")
		# Builder and baked content must agree without rebuilding the edited scene.
		var builder := (load(scene.scene_file_path) as PackedScene).instantiate()
		builder.set("_area",config["areas"][aid])
		builder.set("_content",content)
		for child in builder.get_node("tile").get_children():child.free()
		builder.call("_build_tiles")
		for child in builder.get_node("tile").get_children():
			var baked := scene.get_node(NodePath("tile/"+String(child.name))) as Node2D
			check(baked.position==child.position,"builder/baked floor agreement area%d %s" % [aid,child.name])
		builder.free()
		print("AREA",aid," PASS")
	# 三职业真实按键持续上下移动，确认普通商店前的上下界不再沿用门口高度。
	var walking := await enter(0)
	walking.set("_transitioning",true)
	for cid: String in ["swordman","f_swordman","f_gunner"]:
		var old: Node = walking.get("_player_instance")
		var actor := PlayerFactory.swap_player(old,cid,false) as Node2D
		walking.set("_player_instance",actor)
		root.get_node("Global").set("current_character_id",cid)
		actor.position = Vector2(1124,300)
		walking.call("_reset_walk_position")
		Input.action_press("up")
		await create_timer(1.0).timeout
		Input.action_release("up")
		await process_frame
		await process_frame
		print("WEST WALK UP ",cid," ",actor.position)
		check(is_equal_approx(actor.position.y,226.0),"held up stops at shop boundary "+cid)
		Input.action_press("down")
		await create_timer(1.8).timeout
		Input.action_release("down")
		await process_frame
		await process_frame
		print("WEST WALK DOWN ",cid," ",actor.position)
		check(is_equal_approx(actor.position.y,453.0),"held down stops at shop boundary "+cid)
	root.get_node("Global").set("current_character_id","swordman")
	# Exercise the actual main-to-entrance collisions for both corrected zones.
	for aid in [3,5]:
		var main := await enter(0)
		for row in config["areas"][0]["movable"]:
			if int(row["to"]["town"])!=3 or int(row["to"]["area"])!=aid:continue
			var rect: Array = row["rect"]
			var player: Node2D = main.get("_player_instance")
			player.position=main.call("_clamp_to_walk",Vector2(rect[0]+rect[2]/2.0,rect[1]+rect[3]/2.0))
			main.call("_reset_walk_position")
			await create_timer(0.25).timeout
			check(int(current_scene.get("area_id"))==aid,"real entrance main to area%d" % aid)
			break
	print("DONE fail=",fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	quit(0 if fails==0 else 1)
