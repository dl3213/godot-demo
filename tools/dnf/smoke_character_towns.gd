extends SceneTree

const TownScenes := preload("res://common/TownScenes.gd")

## 独立.tmp存档，验证跨实例读取、角色隔离、初始房间换角和真实回城。
const TEST_PATH := "res://.tmp/character_towns_smoke.json"
const CASES := [["swordman",2,"HendonMyre",5,0], ["f_swordman",6,"Ghent",4,1], ["f_gunner",3,"WestCoast",2,0]]
var fails := 0
var saves: Node
var global: Node
var manager: Node


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		push_error("CHARACTER TOWNS FAIL " + message)


func settle() -> void:
	await create_timer(0.3).timeout
	for i in 4:
		await physics_frame


func run() -> void:
	root.size = Vector2i(1119,600)
	saves = root.get_node("SaveManager")
	global = root.get_node("Global")
	manager = root.get_node("SceneManager")
	ConfigStore.write_json(TEST_PATH, {"version":1,"characters":{}})
	saves.call("load_character_towns",TEST_PATH)
	check(saves.call("get_character_town","never_entered") == 1,"new role defaults to Elvengard")
	for item: Array in CASES:
		var path := "res://main/scene/%s/%s_area%d.tscn" % [item[2],item[2],item[3]]
		var room := TownScenes.instantiate(path)
		saves.call("remember_character_scene",room,item[0])
		room.free()
	# 新SaveManager实例从磁盘读取，不能靠原对象内存伪装持久化。
	var reloaded := (load("res://main/manager/SaveManager.gd") as GDScript).new() as Node
	reloaded.call("load_character_towns",TEST_PATH)
	for item: Array in CASES:
		check(reloaded.call("get_character_town",item[0]) == item[1],"reload independent "+item[0])
	reloaded.free()
	check(saves.get("_town_rooms").size() == 9,"discover nine native room towns from config")
	for path: String in ["res://main/scene/GuildAgit/GuildAgit_area1.tscn", "res://main/scene/TimeGate/TimeGate.tscn", "res://main/scene/Lorien/Lorien.tscn"]:
		var transient := TownScenes.instantiate(path)
		saves.call("remember_character_scene",transient,"swordman")
		transient.free()
	check(saves.call("get_character_town","swordman") == 2,"guild and dungeon do not replace home town")
	# 在主城原地换角：新角色记录当前城，不影响未参与角色。
	global.set("current_character_id","swordman")
	var town := (load("res://main/scene/HendonMyre/HendonMyre.tscn") as PackedScene).instantiate()
	manager.call("goto",town,"town_memory_test")
	await settle()
	town.call("_on_character_selected","f_swordman")
	await settle()
	check(saves.call("get_character_town","f_swordman") == 2,"in-town character swap is recorded")
	check(saves.call("get_character_town","f_gunner") == 3,"in-town swap does not alter third role")
	# 恢复女鬼根特测试记录，再从同一个初始房间换角，真实踩门检验出口绑定。
	var ghent := TownScenes.instantiate(TownScenes.ROOM_PATH,6,4)
	saves.call("remember_character_scene",ghent,"f_swordman")
	ghent.free()
	global.set("current_character_id","swordman")
	var room := TownScenes.instantiate(TownScenes.ROOM_PATH,1,1,true)
	global.set("player_spawn_override",Vector2(-1,-1))
	manager.call("goto",room,"serias_room")
	await settle()
	check(room.get("town_id") == 2,"initial room restores male home")
	room.call("_on_character_selected","f_swordman")
	await settle()
	check(room.get("town_id") == 6,"initial room switches to female home")
	check(saves.call("get_character_town","swordman") == 2,"initial room does not overwrite previous role")
	await leave_room(room,"res://main/scene/Ghent/Ghent_area1.tscn")
	# 三角色分别重新进入初始房间，读取同一持久化文件的独立记录并出门。
	for item: Array in CASES:
		global.set("current_character_id",item[0])
		global.set("player_spawn_override",Vector2(-1,-1))
		room = TownScenes.instantiate(TownScenes.ROOM_PATH,1,1,true)
		manager.call("goto",room,"serias_room")
		await settle()
		check(room.get("town_id") == item[1],"restore room context "+item[0])
		var suffix := "" if item[4] == 0 else "_area%d" % item[4]
		await leave_room(room,"res://main/scene/%s/%s%s.tscn" % [item[2],item[2],suffix])
	# 没有记录的新角色通过完整入口链仍回艾尔文，不沿用刚测试的西海岸。
	saves.get("_character_towns").erase("swordman")
	global.set("current_character_id","swordman")
	global.set("player_spawn_override",Vector2(-1,-1))
	room = TownScenes.instantiate(TownScenes.ROOM_PATH,1,1,true)
	manager.call("goto",room,"serias_room")
	await settle()
	check(room.get("town_id") == 1,"new role initial room is Elvengard")
	await leave_room(room,"res://main/scene/Elvengard/Elvengard.tscn")
	print("CHARACTER TOWNS DONE fail=%d" % fails)
	quit(0 if fails == 0 else 1)


func leave_room(room: Node, expected: String) -> void:
	var row: Dictionary = room.get("_area")["movable"][0]
	var actual: Rect2 = preload("res://common/TownArrival.gd")._portal_rect(room,0,row)
	var player := room.get("_player_instance") as Node2D
	player.position = room.call("_clamp_to_walk",actual.get_center())
	room.call("_reset_walk_position")
	await settle()
	check(current_scene.scene_file_path == expected,"real exit "+expected)
	check(current_scene.has_meta("town_arrival"),"exit retains paired door arrival")
