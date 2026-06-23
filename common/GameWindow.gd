class_name GameWindow

static var instance: GameWindow = null

static func _initialize() -> void: 
	log.info("GameWindow 初始化完成") 
	instance = GameWindow.new()
	pass

func default():
	GameWindow.instance.size(1920, 1080)
	pass

func size(width, height):
	#get_window().borderless = true
	#get_window().unresizable = true
	# 设置窗口大小为
	#DisplayServer.window_set_size(Vector2i(1920, 1080)) 
	DisplayServer.window_set_size(Vector2i(width, height)) 
	pass
