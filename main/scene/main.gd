extends Node

##

func _ready() -> void:
	log.info("game = {}", self)
	log.info("OS Name = {}", OS.get_name())
	log.info("Screen Resolution: {} x {}", r.windowSize())

	GameWindow.size(1119, 600)
	var screen_size := DisplayServer.screen_get_size()
	var win_pos := (screen_size - Vector2i(1920, 1080)) / 2
	DisplayServer.window_set_position(win_pos)
	get_window().maximize_disabled = true
	DisplayServer.window_move_to_foreground()
	log.info("config = {}", Global.config)
	# 仅首次运行（config.json 缺失/为空）时初始化一次——避免每次启动覆写污染 git。
	# debug 为运行时开关不入库；start_time 记录首次初始化时间（原 statime 拼写错误一并修正）。
	if Global.config.is_empty():
		Global.configSave({"start_time": r.now()})
		log.info("config.json 首次初始化")

	# 创建持久 GameHUD（挂 tree.root，跨场景存活）
	if not GameHUD.instance:
		var hud = preload("res://main/ui/GameHUD/GameHUD.tscn").instantiate()
		get_tree().root.add_child(hud)

	call_deferred("_start_intro")

func _start_intro() -> void:
	SceneManager.goto(preload("res://main/scene/IntroScene.gd").new(), "intro")
