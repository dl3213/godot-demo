extends Node

## 事件总线：音频事件（bgm/sfx/voice 三通道，AudioManager 订阅）

static var instance: EventBus = null

signal bgm_play(path: String, fade_in: float)
signal bgm_stop(fade_out: float)

## 一次性音效（枪声/上膛/转轮/弹壳/命中/paning/跳跃/落地）
signal sfx_play(path: String, volume_db: float, pan: float)
## 人物喊声（一次性，独立通道）
signal voice_play(path: String, volume_db: float, pan: float)
## 一次性音效/喊声——内存流版：运行时直读 SoundPacks NPK 解出的 AudioStream（不落 res:// 文件）
signal sfx_play_stream(stream: AudioStream, volume_db: float, pan: float)
signal voice_play_stream(stream: AudioStream, volume_db: float, pan: float)
## 循环音效（移动脚步/冲刺；AudioManager 维护单路循环槽，新循环替换旧循环）
signal sfx_loop_start(path: String, volume_db: float, pan: float)
## 循环音效——内存流版（运行时直读 SoundPacks NPK 解出的 AudioStream）
signal sfx_loop_start_stream(stream: AudioStream, volume_db: float, pan: float)
signal sfx_loop_stop()

## 三通道音量（dB）与左右声道（-1 左 ~ 1 右）调整
signal audio_bus_volume(bus: String, volume_db: float)
signal audio_bus_pan(bus: String, pan: float)


static func _initialize() -> void:
	if instance == null:
		instance = new()
	log.info("EventBus 初始化完成")
