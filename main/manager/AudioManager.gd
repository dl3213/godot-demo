class_name AudioManager

static var instance: AudioManager = null

var main: Node = null

# --- AudioBus ---
const BUS_MASTER := "Master"
const BUS_SFX := "SFX"
const BUS_BGM := "BGM"
const BUS_VOICE := "Voice"

# --- SFX Pool ---
const SFX_POOL_SIZE := 16

# --- SFX 姹?---
var _sfx_players: Array[AudioStreamPlayer] = []

# --- BGM Player ---
var _bgm_player: AudioStreamPlayer = null
var _bgm_tween: Tween = null

# --- Audio Map Cache ---
var _audio_map: Dictionary = {}

# --- SFX Base Path ---
const SFX_BASE_PATH: String = "res://assets/static/dnf/swordman/sound/"


static func _initialize(root: Node) -> void:
	log.info("AudioManager 初始化完成")
	instance = AudioManager.new()
	instance.main = root
	instance._setup_buses()
	instance._create_sfx_pool()
	instance._create_bgm_player()
	instance._load_audio_map()


## Setup AudioBus
func _setup_buses() -> void:
	for bus_name in [BUS_MASTER, BUS_SFX, BUS_BGM, BUS_VOICE]:
		var idx = AudioServer.get_bus_index(bus_name)
		if idx == -1:
			AudioServer.add_bus()
			var new_idx = AudioServer.get_bus_count() - 1
			AudioServer.set_bus_name(new_idx, bus_name)
			AudioServer.set_bus_volume_db(new_idx, 0.0)


## Create SFX pool
func _create_sfx_pool() -> void:
	for i in range(SFX_POOL_SIZE):
		var player = AudioStreamPlayer.new()
		player.name = "SFX_%02d" % i
		player.bus = BUS_SFX
		main.add_child(player)
		_sfx_players.append(player)


## Create BGM player
func _create_bgm_player() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "BGM_Player"
	_bgm_player.bus = BUS_BGM
	main.add_child(_bgm_player)


## Load audio_map.json
func _load_audio_map() -> void:
	var file := FileAccess.open("res://config/audio_map.json", FileAccess.READ)
	if not file:
		push_error("AudioManager: cannot read audio_map.json")
		return
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	if err == OK:
		_audio_map = json.data
	else:
		push_error("AudioManager: parse audio_map.json failed: ", json.get_error_message())


## 根据动作名播放随机音效
func play_sfx_for_action(action_name: String, character: String = "swordman") -> void:
	var char_map: Dictionary = _audio_map.get(character, {})
	var actions: Dictionary = char_map.get("actions", {})
	var paths: Array = actions.get(action_name, [])
	if paths.is_empty():
		return
	var path: String = paths[randi() % paths.size()]
	var stream: AudioStream = load(SFX_BASE_PATH + path) as AudioStream
	if stream:
		play_sfx(stream)


## Play SFX
func play_sfx(stream: AudioStream, volume_db: float = 0.0) -> void:
	if not stream:
		push_error("AudioManager.play_sfx: stream is null")
		return

	# 找空闲的 SFX 播放器
	for player in _sfx_players:
		if not player.playing:
			player.stream = stream
			player.volume_db = volume_db
			player.play()
			return

	# 池满时覆盖第一个（最旧的播放）
	var player = _sfx_players[0]
	player.stop()
	player.stream = stream
	player.volume_db = volume_db
	player.play()


## Play BGM with optional fade-in
func play_bgm(stream: AudioStream, fade_in: float = 0.0) -> void:
	if not stream:
		push_error("AudioManager.play_bgm: stream is null")
		return

	_bgm_player.stream = stream

	if fade_in > 0.0:
		_bgm_player.volume_db = -80.0
		_bgm_player.play()
		_start_bgm_fade(0.0, fade_in)
	else:
		_bgm_player.volume_db = 0.0
		_bgm_player.play()


## Stop BGM with optional fade-out
func stop_bgm(fade_out: float = 0.0) -> void:
	if not _bgm_player.playing:
		return

	if fade_out > 0.0:
		_start_bgm_fade(-80.0, fade_out, true)
	else:
		_bgm_player.stop()


## BGM volume fade
func _start_bgm_fade(target_db: float, duration: float, stop_on_complete: bool = false) -> void:
	if _bgm_tween and _bgm_tween.is_valid():
		_bgm_tween.kill()

	_bgm_tween = main.create_tween()
	_bgm_tween.tween_property(_bgm_player, "volume_db", target_db, duration)
	if stop_on_complete:
		_bgm_tween.finished.connect(_bgm_player.stop)


## 设置指定 AudioBus 的音量（dB）
func set_volume(bus_name: String, volume_db: float) -> void:
	var idx = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		push_error("AudioManager.set_volume: AudioBus '" + bus_name + "' 不存在")
		return
	AudioServer.set_bus_volume_db(idx, volume_db)
	AudioServer.set_bus_mute(idx, false)
