class_name BgmManager
extends Node

## BGM 播放管理器
##
## 通过 EventBus 接收播放/停止请求，管理 AudioStreamPlayer 生命周期。
## 自动判断路径：同一首歌不重启，不同歌交叉淡入。
##
## 用法（发射事件）：
##   EventBus.instance.bgm_play.emit("res://...mp3", 2.0)
##   EventBus.instance.bgm_stop.emit(0.4)
##
## 直接调用（需要返回值时）：
##   var t := BgmManager.instance.stop(0.3)
##   if t: await t.finished

static var instance: BgmManager = null

var _player: AudioStreamPlayer
var _current_path: String = ""


static func _initialize(root: Node) -> void:
	if instance == null:
		instance = BgmManager.new()
		instance._player = AudioStreamPlayer.new()
		# 挂在 root 下，场景切换不影响
		root.get_tree().root.call_deferred("add_child", instance._player)
		# 订阅事件
		EventBus.instance.bgm_play.connect(instance._on_bgm_play)
		EventBus.instance.bgm_stop.connect(instance._on_bgm_stop)
		log.info("BgmManager 初始化完成")


## 直接停止 BGM（返回 Tween 可 await，用于退出场景等）
func stop(fade_out: float = 1.0) -> Tween:
	if not _player.playing:
		return null
	_current_path = ""
	var tween := _player.create_tween()
	tween.tween_property(_player, "volume_db", -80.0, fade_out).set_ease(Tween.EASE_IN)
	return tween


func _on_bgm_play(path: String, fade_in: float = 2.0) -> void:
	# 同一首歌正在播放 → 跳过
	if path == _current_path and _player.playing:
		return

	var audio := _load_mp3(path)
	if not audio:
		return
	audio.loop = true

	_current_path = path
	_player.stop()
	_player.stream = audio
	_player.volume_db = -80.0
	_player.play()

	var tween := _player.create_tween()
	tween.tween_property(_player, "volume_db", 0.0, fade_in).set_ease(Tween.EASE_OUT)


func _on_bgm_stop(fade_out: float) -> void:
	stop(fade_out)


func _load_mp3(path: String) -> AudioStreamMP3:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("BgmManager: 无法打开 BGM 文件 ", path)
		return null
	var audio := AudioStreamMP3.new()
	audio.data = file.get_buffer(file.get_length())
	return audio
