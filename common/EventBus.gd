class_name EventBus

## 全局事件总线
##
## 解耦模块间通信，场景发射事件，管理器订阅处理。
## 手动单例，在 main.gd._ready() 中初始化。

static var instance: EventBus = null

## BGM 播放请求
## path: res:// 路径，fade_in: 淡入时长（秒）
signal bgm_play(path: String, fade_in: float)

## BGM 停止请求
## fade_out: 淡出时长（秒）
signal bgm_stop(fade_out: float)


static func _initialize() -> void:
	if instance == null:
		instance = new()
	log.info("EventBus 初始化完成")
