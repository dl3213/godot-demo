class_name EventBus

##

static var instance: EventBus = null

signal bgm_play(path: String, fade_in: float)

signal bgm_stop(fade_out: float)


static func _initialize() -> void:
	if instance == null:
		instance = new()
	log.info("EventBus 初始化完成")
