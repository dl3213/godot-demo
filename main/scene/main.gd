extends Node

##

func _ready() -> void:
	log.info("game = {}", self)
	log.info("OS Name = {}", OS.get_name())
	log.info("Screen Resolution: {} x {}", r.windowSize())

	Global._initialize(self)
	UI._initialize()
	GameWindow._initialize()
	EventBus._initialize()
	SceneManager._initialize(self)
	BgmManager._initialize(self)

	GameWindow.instance.size(1920, 1080)
	var screen_size := DisplayServer.screen_get_size()
	var win_pos := (screen_size - Vector2i(1920, 1080)) / 2
	DisplayServer.window_set_position(win_pos)
	get_window().maximize_disabled = true
	DisplayServer.window_move_to_foreground()
	log.info("config = {}", Global.instance.config)
	Global.instance.configSave({"debug": true, "statime": r.now()})

	call_deferred("_start_intro")

func _start_intro() -> void:
	SceneManager.instance.goto(preload("res://main/scene/IntroScene.gd").new(), "intro")
