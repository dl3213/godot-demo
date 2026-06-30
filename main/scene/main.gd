extends Node

## 游戏入口
##
## main.tscn 的唯一挂载脚本。职责：
## 1. 初始化所有单例
## 2. 启动第一个场景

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

	# 延迟启动过场（_ready 中不能直接切换场景）
	call_deferred("_start_intro")

func _start_intro() -> void:
	SceneManager.instance.goto(preload("res://main/scene/IntroScene.gd").new(), "intro")
