extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")
## 全城双向门纯几何校验 + 三角色实际进门落点/朝向/防回弹。
const Arrival := preload("res://common/TownArrival.gd")
var fails := 0
var configs: Dictionary = {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ",message)

func settle(seconds: float = 0.3) -> void:
	await create_timer(seconds).timeout
	await physics_frame
	await process_frame

func run() -> void:
	root.size = Vector2i(1119,600)
	for file: String in DirAccess.get_files_at("res://config"):
		if file.ends_with("_areas.json"):
			var cfg := ConfigStore.read_dict("res://config/"+file)
			configs[int(cfg["scene_town"])] = cfg
	for cid: String in ["swordman","f_swordman","f_gunner"]:
		root.get_node("Global").set("current_character_id",cid)
		var source: PackedScene = load("res://main/scene/WestCoast/WestCoast.tscn")
		root.get_node("SceneManager").call("goto",source.instantiate(),"arrival_test")
		await settle()
		var body := Arrival._body_envelope(current_scene.get("_player_instance"))
		geometry(body,cid)
		if OS.get_cmdline_user_args().has("--geometry-only"):
			continue
		for route: Array in [
			["WestCoast/WestCoast_area3.tscn",0,3],
			["WestCoast/WestCoast_area7.tscn",0,3],
			["WestCoast/WestCoast_area1.tscn",0,1],
			["WestCoast/WestCoast_area5.tscn",0,4],
			["WestCoast/WestCoast.tscn",2,0],
			["SeriasRoom/SharedSeriasRoom.tscn",0,2,3,2],
			["StormPass/StormPass_area2.tscn",0,1],
			["StormPass/StormPass_area3.tscn",0,2],
			["HendonMyre/HendonMyre.tscn",7,0]]:
			await real_route(route,cid)
		print("TOWN ARRIVAL PASS ",cid)
	print("TOWN ARRIVAL DONE fail=",fails)
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	quit(0 if fails == 0 else 1)

func find_area(town: int, aid: int) -> Dictionary:
	for item: Dictionary in configs.get(town,{}).get("areas",[]):
		if int(item["id"]) == aid:
			return item
	return {}

func geometry(body: Rect2, cid: String) -> void:
	var demo := {"walk_rects":[[0,0,300,300]]}
	var door := Rect2(120,120,60,20)
	var sample_obstacles: Array[Rect2] = [door]
	for side: String in ["front","back","left","right"]:
		var result := Arrival.solve(demo,door,body,sample_obstacles,0.5,side)
		var expected: Vector2 = {"front":Vector2.DOWN,"back":Vector2.UP,"left":Vector2.LEFT,"right":Vector2.RIGHT}[side]
		check(not result.is_empty() and result.direction == expected,"门口显式朝向 "+side+cid)
	var total := 0
	for town: int in configs:
		for area: Dictionary in configs[town]["areas"]:
			for row: Dictionary in area.get("movable",[]):
				var dest := find_area(int(row.to.town),int(row.to.area))
				if dest.is_empty():
					continue
				var obstacles: Array[Rect2] = []
				var candidates: Array[Rect2] = []
				for back: Dictionary in dest.get("movable",[]):
					var rect := Arrival._rect(back.rect)
					obstacles.append(rect)
					if int(back.to.town) == town and int(back.to.area) == int(area.id) and not candidates.has(rect):
						candidates.append(rect)
				if candidates.size() != 1:
					continue # 原生公会重复回城/旧索引由实际来源上下文处理。
				for lateral: float in [0.0,0.5,1.0]:
					var result := Arrival.solve(dest,candidates[0],body,obstacles,lateral)
					var name := "%s %s/%s→%s/%s" % [cid,town,area.id,row.to.town,row.to.area]
					check(not result.is_empty(),"对应门可安全落地 "+name)
					if result.is_empty():
						continue
					var placed := Rect2(result.position+body.position,body.size)
					var inside := false
					for walk: Array in dest.walk_rects:
						if Arrival._rect(walk,true).has_point(result.position):
							inside = true
					check(inside,"落点在原生走带 "+name)
					for obstacle: Rect2 in obstacles:
						check(not placed.intersects(obstacle.grow(8.0)),"动画身体包络避开所有门 "+name)
					total += 1
	check(total > 100,"覆盖全部已登记双向门 "+cid)
	print("GEOMETRY ",cid," cases=",total," body=",body)

func real_route(route: Array, cid: String) -> void:
	var source := TownScenes.instantiate("res://main/scene/"+str(route[0]),int(route[3]) if route.size() > 3 else -1,int(route[4]) if route.size() > 4 else -1)
	root.get_node("SceneManager").call("goto",source,"arrival_source")
	await settle()
	var old := current_scene
	var desc := Arrival.describe(old)
	var row: Dictionary = desc.data.movable[int(route[1])]
	var player: Node2D = old.get("_player_instance")
	var before_facing: bool = cid == "f_swordman"
	player.get("playable").facing_right = before_facing
	player.set("facing_right",before_facing)
	(player.get("animated_sprite") as AnimatedSprite2D).flip_h = not before_facing
	player.call("_on_animated_frame_changed")
	var rect := Arrival._portal_rect(old,int(route[1]),row)
	if str(route[0]).ends_with("WestCoast_area3.tscn"):
		old.call("_on_exit_body_entered",player,row) # 模拟出生调整后的过期物理回调。
		await settle()
		check(current_scene == old and not old.get("_transitioning"),"忽略已离开门口的旧body_entered "+cid)
	player.position = old.call("_clamp_to_walk",rect.get_center())
	if old.has_method("_reset_walk_position"):
		old.call("_reset_walk_position")
	await settle(0.4)
	check(is_instance_valid(old) == false or current_scene != old,"实际过门 "+str(route[0])+cid)
	if current_scene == old:
		return
	check(current_scene.has_meta("town_arrival"),"实际入口上下文未回落固定spawn "+str(route[0])+cid)
	if not current_scene.has_meta("town_arrival"):
		return
	var arrival: Dictionary = current_scene.get_meta("town_arrival")
	check(int(arrival.portal) == int(route[2]),"目标对应回程门正确 "+str(route[0])+cid)
	player = current_scene.get("_player_instance")
	var landed := current_scene
	if landed.has_method("_clear_spawn_from_exits"):
		var room_data := Arrival.describe(landed)
		var return_rect := Arrival._portal_rect(landed,0,room_data.data.movable[0])
		check(arrival.direction == Vector2.UP and player.position.y < return_rect.position.y,"入房落在回城门上侧 "+cid)
		var entered_y := player.position.y
		Input.action_press("up")
		await settle(0.4)
		Input.action_release("up")
		check(current_scene == landed and player.position.y < entered_y,"入房继续向上走远离出口不回弹 "+cid)
	if arrival.direction.x != 0:
		check(bool(player.get("facing_right")) == (arrival.direction.x > 0),"面向目标场景内侧 "+cid)
	else:
		check(bool(player.get("facing_right")) == before_facing,"前后门保留进入时的水平朝向 "+cid)
	if str(route[0]).ends_with("WestCoast_area3.tscn"):
		check(player.position.x > 2600,"从右边进入仍在右边，不能落到左边48 "+cid)
		var camera := current_scene.get_node("Camera2D") as Camera2D
		check(camera.get_screen_center_position().x > 2000,"相机直接定位右侧入口 "+cid)
	if str(route[0]).ends_with("WestCoast_area7.tscn"):
		check(player.position.x < 150,"从左边进入落到左门内侧 "+cid)
	await settle(0.5)
	check(current_scene == landed,"落地后不回弹 "+str(route[0])+cid)
	print("ROUTE ",cid," ",route[0]," → ",landed.scene_file_path.get_file()," at ",arrival.position," dir=",arrival.direction)
