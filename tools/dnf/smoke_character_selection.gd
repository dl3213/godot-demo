extends SceneTree
## 只使用.tmp存档；包含一次独立进程退出和重新加载。
const PATH := "res://.tmp/character_selection.json"
var fails := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)
func run() -> void:
	var saves := root.get_node("SaveManager")
	var global := root.get_node("Global")
	check(not saves.get("_character_persistence_enabled"), "script tools do not touch real selection save")
	if OS.get_cmdline_user_args().has("selection-child"):
		saves.load_current_character(PATH)
		global.current_character_id = "f_gunner"
		# 确保退出兜底也会写，而不只测试setter的即时保存。
		DirAccess.remove_absolute(PATH)
		quit()
		return
	DirAccess.make_dir_recursive_absolute("res://.tmp")
	if FileAccess.file_exists(PATH): DirAccess.remove_absolute(PATH)
	saves.load_current_character(PATH)
	check(global.current_character_id == "", "first run has no forced selection")
	for cid: String in ["swordman", "f_swordman", "f_gunner"]:
		global.current_character_id = cid
		check(ConfigStore.read_dict(PATH).get("character_id") == cid, "selection saved " + cid)
		global.current_character_id = ""
		saves.load_current_character(PATH)
		check(PlayerFactory.current_cid() == cid, "factory restores role even before current_scene exists")
		check(global.current_character_id == cid, "selection restored " + cid)
	global.current_character_id = "invalid-character"
	check(ConfigStore.read_dict(PATH).get("character_id") == "f_gunner", "unknown id cannot overwrite last valid selection")
	ConfigStore.write_json(PATH, {"character_id":42})
	global.current_character_id = ""
	saves.load_current_character(PATH)
	check(global.current_character_id == "", "invalid stored type falls back safely")
	var output: Array = []
	var exit_code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tools/dnf/smoke_character_selection.gd", "--", "selection-child"], output, true)
	check(exit_code == 0, "exit subprocess succeeded")
	check(ConfigStore.read_dict(PATH).get("character_id") == "f_gunner", "quit writes cached last character")
	global.current_character_id = ""
	saves.load_current_character(PATH)
	check(global.current_character_id == "f_gunner", "restart restores exited character")
	# 验证常规场景入口无需新建/选择角色即可取回记忆。
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	check(PlayerFactory.current_cid() == "f_gunner", "scene factory reads restored character")
	var selection := load("res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn").instantiate() as Control
	scene.add_child(selection)
	check(selection.get("_selected_id") == "f_gunner", "selection screen highlights remembered role")
	selection.queue_free()
	saves.set("_character_persistence_enabled", false)
	DirAccess.remove_absolute(PATH)
	print("CHARACTER SELECTION DONE fail=", fails)
	quit(fails)
