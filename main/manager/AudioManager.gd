class_name AudioManager

static var instance: AudioManager = null

var main: Node = null

# --- AudioBus 鍚嶇О甯搁噺 ---
const BUS_MASTER := "Master"
const BUS_SFX := "SFX"
const BUS_BGM := "BGM"
const BUS_VOICE := "Voice"

# --- SFX 姹犲ぇ灏?---
const SFX_POOL_SIZE := 16

# --- SFX 姹?---
var _sfx_players: Array[AudioStreamPlayer] = []

# --- BGM 鎾斁鍣?---
var _bgm_player: AudioStreamPlayer = null
var _bgm_tween: Tween = null

# --- 闊虫晥鏄犲皠缂撳瓨 ---
var _audio_map: Dictionary = {}

# --- 闊虫晥鏂囦欢鍩虹璺緞 ---
const SFX_BASE_PATH: String = "res://assets/static/dnf/swordman/sound/"


static func _initialize(root: Node) -> void:
	log.info("AudioManager 初始化完成")
	instance = AudioManager.new()
	instance.main = root
	instance._setup_buses()
	instance._create_sfx_pool()
	instance._create_bgm_player()
	instance._load_audio_map()


## 妫€鏌ュ苟鍒涘缓鎵€闇€鐨?AudioBus
func _setup_buses() -> void:
	for bus_name in [BUS_MASTER, BUS_SFX, BUS_BGM, BUS_VOICE]:
		var idx = AudioServer.get_bus_index(bus_name)
		if idx == -1:
			AudioServer.add_bus()
			var new_idx = AudioServer.get_bus_count() - 1
			AudioServer.set_bus_name(new_idx, bus_name)
			AudioServer.set_bus_volume_db(new_idx, 0.0)


## 鍒涘缓 SFX 鎾斁姹?func _create_sfx_pool() -> void:
	for i in range(SFX_POOL_SIZE):
		var player = AudioStreamPlayer.new()
		player.name = "SFX_%02d" % i
		player.bus = BUS_SFX
		main.add_child(player)
		_sfx_players.append(player)


## 鍒涘缓 BGM 鎾斁鍣?func _create_bgm_player() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "BGM_Player"
	_bgm_player.bus = BUS_BGM
	main.add_child(_bgm_player)


## 鍔犺浇 audio_map.json 骞剁紦瀛?func _load_audio_map() -> void:
	var file := FileAccess.open("res://config/audio_map.json", FileAccess.READ)
	if not file:
		push_error("AudioManager: 鏃犳硶璇诲彇 audio_map.json")
		return
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	if err == OK:
		_audio_map = json.data
	else:
		push_error("AudioManager: 瑙ｆ瀽 audio_map.json 澶辫触: ", json.get_error_message())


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


## 鎾斁闊虫晥锛岃嚜鍔ㄤ粠姹犱腑鎵剧┖闂叉挱鏀惧櫒
func play_sfx(stream: AudioStream, volume_db: float = 0.0) -> void:
	if not stream:
		push_error("AudioManager.play_sfx: stream 涓?null")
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


## 鎾斁鑳屾櫙闊充箰锛屽彲閫夋贰鍏ユ椂闀匡紙绉掞級
func play_bgm(stream: AudioStream, fade_in: float = 0.0) -> void:
	if not stream:
		push_error("AudioManager.play_bgm: stream 涓?null")
		return

	_bgm_player.stream = stream

	if fade_in > 0.0:
		_bgm_player.volume_db = -80.0
		_bgm_player.play()
		_start_bgm_fade(0.0, fade_in)
	else:
		_bgm_player.volume_db = 0.0
		_bgm_player.play()


## 鍋滄鑳屾櫙闊充箰锛屽彲閫夋贰鍑烘椂闀匡紙绉掞級
func stop_bgm(fade_out: float = 0.0) -> void:
	if not _bgm_player.playing:
		return

	if fade_out > 0.0:
		_start_bgm_fade(-80.0, fade_out, true)
	else:
		_bgm_player.stop()


## BGM 闊抽噺娓愬彉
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
