class_name EventBus
extends RefCounted

## 全局事件总线
##
## 在 main.gd 初始化: EventBus._initialize()
## 然后任何地方: EventBus.instance.<signal>.emit(...)

static var instance: EventBus = null

## 场景切换完成时触发，参数为新场景 ID
signal scene_changed(scene_id: String)


static func _initialize() -> void:
	if instance == null:
		instance = EventBus.new()
		log.info("EventBus 初始化完成")
