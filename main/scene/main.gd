extends Node

##

func _ready() -> void:
	log.info("game = {}", self)
	log.info("OS Name = {}", OS.get_name())
	log.info("Screen Resolution: {} x {}", r.windowSize())

	GameWindow.size(1066, 644)
	var screen_size := DisplayServer.screen_get_size()
	var win_pos := (screen_size - Vector2i(1920, 1080)) / 2
	DisplayServer.window_set_position(win_pos)
	get_window().maximize_disabled = true
	DisplayServer.window_move_to_foreground()
	log.info("config = {}", Global.config)
	Global.configSave({"debug": true, "statime": r.now()})

	# 创建持久化 HUD（挂到 tree.root，场景切换时不销毁）
	var hud := preload("res://main/ui/GameHUD.tscn").instantiate()
	get_tree().root.add_child(hud)

	call_deferred("_start_intro")

func _start_intro() -> void:
	SceneManager.goto(preload("res://main/scene/IntroScene.gd").new(), "intro")
