extends Node

## 统一音频管理：固定四通道，事件驱动（EventBus 信号），可独立调音量/左右声道。
##
##   bgm   —— AudioStreamPlayer 单路（BGM 串行：播放列表/淡入淡出/循环）
##   sfx   —— 最多 12 个复用声部（一次性短音效 + 单路循环槽）
##   voice —— 最多 12 个复用声部（人物喊声）
##   ambient —— 独立环境音单路
##
## 事件接口（EventBus）：
##   bgm_play / bgm_stop                    —— BGM 播放/停止（含淡入淡出）
##   sfx_play(path, vol_db, pan)            —— 一次性音效
##   voice_play(path, vol_db, pan)          —— 人物喊声
##   sfx_play_stream(stream, vol_db, pan)   —— 一次性音效（内存流：运行时直读 SoundPacks NPK）
##   voice_play_stream(stream, vol_db, pan) —— 人物喊声（同上）
##   sfx_loop_start(path, vol_db, pan)      —— 循环音效（新循环替换旧循环）
##   sfx_loop_stop()                        —— 停止循环音效
##   audio_bus_volume(bus, vol_db)          —— 通道音量（"bgm"/"sfx"/"voice"）
##   audio_bus_pan(bus, pan)                —— 通道左右声道（-1~1）

const MAX_POLYPHONY := 12

const BUS_BGM := "bgm"
const BUS_SFX := "sfx"
const BUS_VOICE := "voice"

var bgm_player: AudioStreamPlayer2D  # BGM 单路（2D player 提供左右声道；attenuation=0 纯 pan）
var sfx_player: AudioStreamPlayer
var voice_player: AudioStreamPlayer
var ambient_player: AudioStreamPlayer  # T3-2 环境音单路（与 BGM 并存混音）
## Polyphonic 流式混音不支持逐声部 pan/bus；使用有界播放器池和独立平移总线。
var _poly_pan_slots: Dictionary = {}
var _voice_serial := 0
var _npc_voice_id: int = -1
## 失焦只关闭最终输出，播放进度和各通道音量保持原状。
var _focus_muted := false
var _master_muted_before_focus_loss := false

# 各通道音量（dB）/ 声道（-1 左 ~ 1 右），默认 0dB / 居中。
# sfx/voice 的声道 = 通道偏移 + 声部播放时的事件 pan（AudioStreamPlayer 无 pan 属性）
var bgm_volume: float = 0.0
var sfx_volume: float = 0.0
var voice_volume: float = 0.0
var bgm_pan: float = 0.0
var sfx_pan: float = 0.0
var voice_pan: float = 0.0

# 循环音效槽（移动脚步等；同一时刻只有一个）
var _loop_sfx_id: int = -1

# BGM 播放列表
var _bgm_current_path: String = ""
var _ambient_current_path: String = ""  # T3-2
var _ambient_tween: Tween
var _bgm_playlist: Array[String] = []
var _bgm_playlist_index: int = -1
var _bgm_playlist_fade_in: float = 2.0


func _ready() -> void:
	bgm_player = AudioStreamPlayer2D.new()
	bgm_player.name = "BGM"
	bgm_player.attenuation = 0.0        # 无距离衰减
	bgm_player.max_distance = 100000.0
	bgm_player.panning_strength = 1.0   # 全 pan
	sfx_player = AudioStreamPlayer.new()
	sfx_player.name = "SFX"
	voice_player = AudioStreamPlayer.new()
	voice_player.name = "Voice"
	add_child(bgm_player)
	add_child(sfx_player)
	add_child(voice_player)
	ambient_player = AudioStreamPlayer.new()
	ambient_player.name = "Ambient"
	ambient_player.volume_db = -80.0
	add_child(ambient_player)
	bgm_player.finished.connect(_on_bgm_finished)
	_apply_bus_settings()

	EventBus.bgm_play.connect(_on_bgm_play)
	EventBus.bgm_stop.connect(_on_bgm_stop)
	EventBus.sfx_play.connect(_on_sfx_play)
	EventBus.voice_play.connect(_on_voice_play)
	EventBus.sfx_play_stream.connect(_on_sfx_play_stream)
	EventBus.voice_play_stream.connect(_on_voice_play_stream)
	EventBus.npc_voice_play_stream.connect(_on_npc_voice_play_stream)
	EventBus.npc_voice_stop.connect(_on_npc_voice_stop)
	EventBus.sfx_loop_start.connect(_on_sfx_loop_start)
	EventBus.sfx_loop_start_stream.connect(_on_sfx_loop_start_stream)
	EventBus.sfx_loop_stop.connect(_on_sfx_loop_stop)
	EventBus.audio_bus_volume.connect(_on_bus_volume)
	EventBus.audio_bus_pan.connect(_on_bus_pan)
	EventBus.ambient_play.connect(_on_ambient_play)
	EventBus.ambient_stop.connect(_on_ambient_stop)
	# _ready 时原生窗口可能尚未完成激活，has_focus() 的临时 false 不能当作失焦。
	# 保留启动音频状态，由应用级焦点通知接管后续静音。
	log.info("AudioManager 初始化完成（bgm/sfx/voice/ambient 四通道）")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_set_focus_muted(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_set_focus_muted(false)


func _set_focus_muted(muted: bool) -> void:
	if muted == _focus_muted:
		return
	var master := AudioServer.get_bus_index("Master")
	if muted:
		_master_muted_before_focus_loss = AudioServer.is_bus_mute(master)
		AudioServer.set_bus_mute(master, true)
	else:
		AudioServer.set_bus_mute(master, _master_muted_before_focus_loss)
	_focus_muted = muted


# ============================================================================
# 事件处理
# ============================================================================

func _on_bgm_play(path: String, fade_in: float = 2.0) -> void:
	if path == _bgm_current_path and bgm_player.playing:
		return
	var audio := _load_audio(path)
	if not audio:
		return
	audio.loop = true
	_bgm_current_path = path
	bgm_player.stop()
	bgm_player.stream = audio
	bgm_player.volume_db = -80.0
	bgm_player.play()
	var tween := bgm_player.create_tween()
	tween.tween_property(bgm_player, "volume_db", bgm_volume, fade_in).set_ease(Tween.EASE_OUT)


func _on_bgm_stop(fade_out: float) -> void:
	if not bgm_player.playing:
		return
	_bgm_current_path = ""
	var tween := bgm_player.create_tween()
	tween.tween_property(bgm_player, "volume_db", -80.0, fade_out).set_ease(Tween.EASE_IN)


func _on_sfx_play(path: String, volume_db: float = 0.0, pan: float = 0.0) -> void:
	var stream := _load_audio(path)
	if stream:
		_play_voice(&"sfx", stream, volume_db, pan)


func _on_voice_play(path: String, volume_db: float = 0.0, pan: float = 0.0) -> void:
	var stream := _load_audio(path)
	if stream:
		_play_voice(&"voice", stream, volume_db, pan)


## 内存流音效（运行时直读 SoundPacks NPK 解出的 AudioStream，不经 res:// 文件）
func _on_sfx_play_stream(stream: AudioStream, volume_db: float = 0.0, pan: float = 0.0) -> void:
	if stream:
		_play_voice(&"sfx", stream, volume_db, pan)


## 可中途停止的音效使用播放序号，不占用移动循环声，也不误停复用同一声部的新声音。
func play_scoped_sfx(stream: AudioStream, volume_db: float = 0.0, pan: float = 0.0) -> int:
	return _play_voice(&"sfx", stream, volume_db, pan, true) if stream else -1


func stop_scoped_sfx(serial: int) -> void:
	_stop_scoped(&"sfx", serial)


## 角色喊声可以被自身的下一句中断，独立于 NPC 对话。
func play_scoped_voice(stream: AudioStream, volume_db: float = 0.0, pan: float = 0.0) -> int:
	return _play_voice(&"voice", stream, volume_db, pan, true) if stream else -1


func stop_scoped_voice(serial: int) -> void:
	_stop_scoped(&"voice", serial)


func _stop_scoped(channel: StringName, serial: int) -> void:
	if serial < 0:
		return
	for slot: Dictionary in _poly_pan_slots.get(channel, []):
		if slot.id == serial:
			slot.player.stop()
			return


func _on_voice_play_stream(stream: AudioStream, volume_db: float = 0.0, pan: float = 0.0) -> void:
	if stream:
		_play_voice(&"voice", stream, volume_db, pan)


func _on_sfx_loop_start(path: String, volume_db: float = 0.0, pan: float = 0.0) -> void:
	_stop_loop_sfx()
	var stream := _load_audio(path)
	if stream:
		var loop_stream := stream.duplicate() as AudioStream
		_enable_loop(loop_stream)
		_loop_sfx_id = _play_voice(&"sfx", loop_stream, volume_db, pan, true)


func _on_sfx_loop_stop() -> void:
	_stop_loop_sfx()


## 循环音效——内存流版（运行时直读 SoundPacks NPK）
func _on_sfx_loop_start_stream(stream: AudioStream, volume_db: float = 0.0, pan: float = 0.0) -> void:
	_stop_loop_sfx()
	if stream:
		var loop_stream := stream.duplicate() as AudioStream
		_enable_loop(loop_stream)
		_loop_sfx_id = _play_voice(&"sfx", loop_stream, volume_db, pan, true)


func _on_bus_volume(bus: String, volume_db: float) -> void:
	match bus:
		BUS_BGM:
			bgm_volume = volume_db
			bgm_player.volume_db = volume_db
		BUS_SFX:
			sfx_volume = volume_db
			sfx_player.volume_db = volume_db
		BUS_VOICE:
			voice_volume = volume_db
			voice_player.volume_db = volume_db


func _on_bus_pan(bus: String, pan: float) -> void:
	match bus:
		BUS_BGM:
			bgm_pan = pan
			bgm_player.position.x = pan * 1000.0  # AudioStreamPlayer2D 位置驱动左右声道
		BUS_SFX:
			sfx_pan = pan  # 偏移叠加到后续声部播放（AudioStreamPlayer 无 pan 属性）
		BUS_VOICE:
			voice_pan = pan


# ============================================================================
# 查询接口
# ============================================================================

func is_loop_sfx_playing() -> bool:
	if _loop_sfx_id < 0:
		return false
	for slot: Dictionary in _poly_pan_slots.get(&"sfx", []):
		if slot.id == _loop_sfx_id:
			return slot.player.playing
	return false


# ============================================================================
# BGM 播放列表（原 BgmManager 逻辑）
# ============================================================================

## 单曲播放一次（不循环、不进播放列表），播完触发 bgm_player.finished。
## 返回音频时长（秒）；加载失败返回 -1。
func play_bgm_once(path: String, fade_in: float = 0.0) -> float:
	_bgm_playlist = []
	_bgm_playlist_index = -1
	_bgm_current_path = ""
	var audio := _load_audio(path)
	if audio == null:
		return -1.0
	audio.loop = false
	bgm_player.stop()
	bgm_player.stream = audio
	if fade_in > 0.0:
		bgm_player.volume_db = -80.0
		bgm_player.play()
		var tween := bgm_player.create_tween()
		tween.tween_property(bgm_player, "volume_db", bgm_volume, fade_in).set_ease(Tween.EASE_OUT)
	else:
		bgm_player.volume_db = bgm_volume
		bgm_player.play()
	return audio.get_length()


func start_playlist(list: Array[String], fade_in: float = 2.0, start_idx: int = 0) -> void:
	if list.is_empty():
		return
	_bgm_playlist = list
	_bgm_playlist_index = start_idx
	_bgm_playlist_fade_in = fade_in
	_play_bgm_current()


func get_playlist_index() -> int:
	return _bgm_playlist_index


func stop_playlist(fade_out: float = 1.0) -> void:
	_on_bgm_stop(fade_out)
	_bgm_playlist = []
	_bgm_playlist_index = -1


func _play_bgm_current() -> void:
	if _bgm_playlist.is_empty() or _bgm_playlist_index < 0 or _bgm_playlist_index >= _bgm_playlist.size():
		return
	_on_bgm_play(_bgm_playlist[_bgm_playlist_index], _bgm_playlist_fade_in)


func _on_bgm_finished() -> void:
	if _bgm_playlist.is_empty():
		return
	_bgm_playlist_index = (_bgm_playlist_index + 1) % _bgm_playlist.size()
	_play_bgm_current()


# ============================================================================
# 内部
# ============================================================================

func _enable_loop(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	elif stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = true
	else:
		push_warning("不支持循环的音频类型：%s" % stream.get_class())

## 剑舞刀风长约 1246ms，连斩间隔约 74ms。满池时复用最早的一次性声部，
## 保留新一刀的起音。循环、蓄力和 NPC 对话由各自的播放序号控制，不能抢占。
func _play_voice(channel: StringName, stream: AudioStream, volume_db: float, pan: float, reserved: bool = false) -> int:
	var player := sfx_player if channel == &"sfx" else voice_player
	var slots: Array = _poly_pan_slots.get(channel, [])
	var slot: Dictionary = {}
	var oldest: Dictionary = {}
	for candidate: Dictionary in slots:
		if not candidate.player.playing:
			slot = candidate
			break
		if not candidate.reserved and (oldest.is_empty() or candidate.id < oldest.id):
			oldest = candidate
	if slot.is_empty() and slots.size() >= MAX_POLYPHONY:
		if oldest.is_empty():
			return -1
		slot = oldest
		slot.player.stop()
	if slot.is_empty():
		var bus_name := StringName("DNF_%s_%s_%s" % [get_instance_id(), player.name, slots.size()])
		AudioServer.add_bus()
		var bus_index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_index, bus_name)
		AudioServer.set_bus_send(bus_index, player.bus)
		var panner := AudioEffectPanner.new()
		AudioServer.add_bus_effect(bus_index, panner)
		var voice := AudioStreamPlayer.new()
		voice.bus = bus_name
		player.add_child(voice)
		slot = {"id": -1, "bus": bus_name, "panner": panner, "player": voice, "volume": volume_db}
		slots.append(slot)
		_poly_pan_slots[channel] = slots
	slot.reserved = reserved
	slot.event_pan = pan
	(slot.panner as AudioEffectPanner).pan = clampf(pan + (sfx_pan if channel == &"sfx" else voice_pan), -1.0, 1.0)
	AudioServer.set_bus_send(AudioServer.get_bus_index(slot.bus), player.bus)
	_voice_serial += 1
	slot.id = _voice_serial
	slot.volume = volume_db
	slot.player.stream = stream
	slot.player.volume_db = volume_db + (sfx_volume if channel == &"sfx" else voice_volume)
	slot.player.play(0.0)
	return _voice_serial


func _on_npc_voice_play_stream(stream: AudioStream, volume_db: float, pan: float) -> void:
	_on_npc_voice_stop()
	_npc_voice_id = _play_voice(&"voice", stream, volume_db, pan, true)


func _on_npc_voice_stop() -> void:
	for slot: Dictionary in _poly_pan_slots.get(&"voice", []):
		if int(slot.id) == _npc_voice_id:
			slot.player.stop()
			slot.player.stream = null
	_npc_voice_id = -1


func _exit_tree() -> void:
	_set_focus_muted(false)
	for slots: Array in _poly_pan_slots.values():
		for slot: Dictionary in slots:
			slot.player.stop()
			var index := AudioServer.get_bus_index(slot.bus)
			if index >= 0:
				AudioServer.remove_bus(index)
	_poly_pan_slots.clear()


func _stop_loop_sfx() -> void:
	stop_scoped_sfx(_loop_sfx_id)
	_loop_sfx_id = -1


func _apply_bus_settings() -> void:
	bgm_player.volume_db = bgm_volume
	sfx_player.volume_db = sfx_volume
	voice_player.volume_db = voice_volume
	bgm_player.position.x = bgm_pan * 1000.0
	for channel: StringName in _poly_pan_slots:
		for slot: Dictionary in _poly_pan_slots[channel]:
			slot.player.volume_db = slot.volume + (sfx_volume if channel == &"sfx" else voice_volume)
			(slot.panner as AudioEffectPanner).pan = clampf(slot.event_pan + (sfx_pan if channel == &"sfx" else voice_pan), -1.0, 1.0)


func _load_audio(path: String) -> AudioStream:
	if not FileAccess.file_exists(path):
		push_error("AudioManager: 音效文件不存在 ", path)
		return null
	# mp3 手写字节加载（绕过 ResourceLoader 缓存，原 BgmManager 逻辑）
	if path.get_extension().to_lower() == "mp3":
		return _load_mp3(path)
	return load(path) as AudioStream


func _load_mp3(path: String) -> AudioStreamMP3:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("AudioManager: 无法打开音频文件 ", path)
		return null
	var audio := AudioStreamMP3.new()
	audio.data = file.get_buffer(file.get_length())
	return audio


# ============================================================================
# T3-2 环境音（单路循环；与 BGM 并存混音，"-2" 见 learnings 素材定位）
# ============================================================================

func _on_ambient_play(path: String, fade_in: float = 1.5) -> void:
	if path == _ambient_current_path and ambient_player.playing:
		return
	var audio := _load_audio(path)
	if not audio:
		return
	if _ambient_tween != null and _ambient_tween.is_valid():
		_ambient_tween.kill()
	audio.loop = true
	_ambient_current_path = path
	ambient_player.stop()
	ambient_player.stream = audio
	ambient_player.volume_db = -80.0
	ambient_player.play()
	_ambient_tween = ambient_player.create_tween()
	_ambient_tween.tween_property(ambient_player, "volume_db", -14.0, fade_in).set_ease(Tween.EASE_OUT)


func _on_ambient_stop(fade_out: float = 1.0) -> void:
	_ambient_current_path = ""
	if _ambient_tween != null and _ambient_tween.is_valid():
		_ambient_tween.kill()
	if not ambient_player.playing:
		return
	_ambient_tween = ambient_player.create_tween()
	_ambient_tween.tween_property(ambient_player, "volume_db", -80.0, fade_out).set_ease(Tween.EASE_IN)
	_ambient_tween.tween_callback(ambient_player.stop)
