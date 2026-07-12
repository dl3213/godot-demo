extends Node

var _player: AudioStreamPlayer
var _current_path: String = ""
var _playlist: Array[String] = []
var _playlist_index: int = -1
var _playlist_fade_in: float = 2.0


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_player.finished.connect(_on_playlist_finished)
	EventBus.bgm_play.connect(_on_bgm_play)
	EventBus.bgm_stop.connect(_on_bgm_stop)
	log.info("BgmManager 初始化完成")


func stop(fade_out: float = 1.0) -> Tween:
	if not _player.playing:
		return null
	_current_path = ""
	var tween := _player.create_tween()
	tween.tween_property(_player, "volume_db", -80.0, fade_out).set_ease(Tween.EASE_IN)
	return tween


func _on_bgm_play(path: String, fade_in: float = 2.0) -> void:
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


func get_playlist_index() -> int:
	"""返回当前播放列表中的索引"""
	return _playlist_index


func start_playlist(list: Array[String], fade_in: float = 2.0, start_idx: int = 0) -> void:
	"""启动 BGM 播放列表轮播"""
	if list.is_empty():
		return
	_playlist = list
	_playlist_index = start_idx
	_playlist_fade_in = fade_in
	_play_current()


func _play_current() -> void:
	"""播放当前索引的曲目"""
	if _playlist.is_empty() or _playlist_index < 0 or _playlist_index >= _playlist.size():
		return
	_on_bgm_play(_playlist[_playlist_index], _playlist_fade_in)


func _on_playlist_finished() -> void:
	"""当前曲目结束后自动播放下一个"""
	if _playlist.is_empty():
		return
	_playlist_index = (_playlist_index + 1) % _playlist.size()
	_play_current()


func stop_playlist(fade_out: float = 1.0) -> void:
	"""停止播放列表"""
	stop(fade_out)
	_playlist = []
	_playlist_index = -1


func _load_mp3(path: String) -> AudioStreamMP3:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("BgmManager: 无法打开 BGM 文件 ", path)
		return null
	var audio := AudioStreamMP3.new()
	audio.data = file.get_buffer(file.get_length())
	return audio
