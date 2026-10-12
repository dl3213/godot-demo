extends SceneTree

var fails := 0
var hud: Node
var manager: Node


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL " + label)


func check_hidden(label: String) -> void:
	check(not hud.visible and hud.get("_player") == null, "hidden/unbound " + label)
	check(not hud.get_node("SkillBar").is_processing_unhandled_input(), "no skill input " + label)


func settle() -> void:
	await create_timer(0.25).timeout
	await process_frame
	await process_frame


func run() -> void:
	hud = root.get_node("GameHUD")
	manager = root.get_node("SceneManager")
	root.get_node("Global").set_meta("elvengard_title_seen", true)
	check_hidden("startup")
	for script_path in ["res://main/scene/IntroScene.gd", "res://main/scene/MainMenuScene.gd"]:
		manager.call("goto", (load(script_path) as Script).new(), "menu")
		check_hidden("immediate menu")
		await settle()
		check_hidden(script_path)
	var selection := (load("res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn") as PackedScene).instantiate()
	manager.call("goto", selection, "character_select")
	await settle()
	check_hidden("character select")
	for path in ["res://main/scene/Elvengard/Elvengard.tscn", "res://main/scene/Lorien/Lorien.tscn"]:
		manager.call("goto", (load(path) as PackedScene).instantiate(), "gameplay")
		await settle()
		check(hud.visible and is_instance_valid(hud.get("_player")), "visible bound " + path)
		check(hud.get_node("SkillBar").is_processing_unhandled_input(), "skills active " + path)
		var bound: Node = hud.get("_player")
		check(bound.tree_exiting.is_connected(hud.clear_player), "player exit subscription")
		manager.call("goto", (load("res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn") as PackedScene).instantiate(), "character_select")
		check_hidden("immediate return selection")
		check(not bound.tree_exiting.is_connected(hud.clear_player), "old player disconnected")
		await settle()
		check_hidden("settled return selection")
	# Switching between playable scenes must rebind to the incoming player.
	manager.call("goto", (load("res://main/scene/Elvengard/Elvengard.tscn") as PackedScene).instantiate(), "elvengard")
	await settle()
	var old: Node = hud.get("_player")
	manager.call("goto", (load("res://main/scene/Elvengard/Elvengard_area2.tscn") as PackedScene).instantiate(), "elvengard_area2")
	await settle()
	check(hud.visible and hud.get("_player") != old, "new scene binding survives old scene exit")
	# Player replacement must likewise not be cleared when the outgoing player is freed.
	var town := current_scene
	var global := root.get_node("Global")
	var previous := str(global.get("current_character_id"))
	town.call("_on_character_selected", "f_gunner" if previous != "f_gunner" else "swordman")
	await settle()
	check(hud.visible and hud.get("_player") == town.get("_player_instance"), "replacement stays bound")
	global.set("current_character_id", previous)
	# Pausing does not prevent tree_exiting from clearing the HUD.
	paused = true
	(hud.get("_player") as Node).queue_free()
	await process_frame
	check_hidden("player removed while paused")
	paused = false
	# F6 preview instance remains visible, while the actual autoload stays hidden.
	manager.call("goto", (load("res://main/ui/GameHUD/GameHUD.tscn") as PackedScene).instantiate(), "hud_preview")
	await settle()
	check(current_scene.visible, "standalone HUD preview")
	check_hidden("autoload during HUD preview")
	print("HUD LIFECYCLE DONE fail=%d" % fails)
	current_scene.queue_free()
	await process_frame
	await process_frame
	call_deferred("quit", 0 if fails == 0 else 1)
