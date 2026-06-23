class_name UI

static var instance: UI = null


static func _initialize() -> void:
	log.info("UI 初始化完成")
	instance = UI.new()


func _on_quit_pressed():
	Global.instance.systemQuit()
