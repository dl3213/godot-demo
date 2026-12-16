extends Node2D
## 音效和中文配音分轨，字幕和声音共用同一个清单键。
signal cue_played(id: String)
const ROOT := preload("res://main/player/Yasuo/YasuoArt.gd").ROOT + "audio/"
const SWINGS := {"cut":1,"rise":2,"cleave":3,"chop":4,"air":3}
const GESTURES := ["flute","joke","taunt","laugh"]
enum Priority { TRAVEL, GRUNT, LINE, Q, WALL, STORM, FINISH, GESTURE, DEATH }
const SFX_DB := -2.0
static var _clips: Dictionary = {}
static var _groups: Dictionary = {}
static var _captions: Dictionary = {}
@onready var _bubble: Node2D = $Bubble
@onready var _panel: PanelContainer = $Bubble/Box
@onready var _label: Label = $Bubble/Box/Text
@onready var _tip: Polygon2D = $Bubble/Tip
var _moving := 0.0
var _travel_cd := 0.0
var _line_cd := 0.0
var _rng := RandomNumberGenerator.new()
@onready var _manager: Node = get_tree().root.get_node("AudioManager")
@onready var _bus: Node = get_tree().root.get_node("EventBus")
var _indices: Dictionary = {}
var _voice := -1
var _voice_priority := 0
var _voice_left := 0.0
var _gesture := -1
var _wind := -1
var _wall := -1
var _sheathed := false
var _grunt := true


func _ready() -> void:
	set_process(false)


func prepare() -> void:
	if not _clips.is_empty():
		return
	var manifest := ConfigStore.read_dict_optional(ROOT+"audio.json")
	var entries: Dictionary = manifest.get("clips",{})
	_groups = manifest.get("voices",{})
	if entries.is_empty() or _groups.is_empty():
		push_warning("亚索音效清单缺失，请运行 import-yasuo-audio --write")
	for id: String in entries:
		var meta: Dictionary = entries[id]
		if id.begins_with("vo_"):
			# 不把旧清单的英文配音与国服台词混播。
			if meta.get("language","") != "zh_CN" or str(meta.get("text","")).is_empty():
				continue
			if meta.group in ["riven","yi","ninja"]:
				continue
			_captions[id] = meta.text
		var path := ROOT+id+".wav"
		var wav := AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else null
		var frames := int(entries[id].frames)
		if not wav or wav.mix_rate != int(manifest.rate) or frames <= 0 or absf(wav.get_length()*wav.mix_rate-frames) > 1:
			push_warning("亚索音效文件与清单不符 "+path)
			continue
		if id == "flute":
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_end = frames
		_clips[id] = wav
	_clips["shield"] = _shield()


func play(id: String, scoped: bool = false) -> int:
	var wav: AudioStreamWAV = _clips.get(id)
	if not wav:
		return -1
	var serial := -1
	if scoped:
		serial = _manager.play_scoped_sfx(wav,SFX_DB)
		if serial < 0:
			return -1
	else:
		_bus.sfx_play_stream.emit(wav,-6.0 if id == "shield" else SFX_DB,0.0)
	cue_played.emit(id)
	return serial


func _silence() -> void:
	_manager.stop_scoped_voice(_voice)
	_voice = -1
	_voice_left = 0.0
	_bubble.hide()
	set_process(false)


func _caption(text: String) -> void:
	# 长句优先在标点处分行，避免文字越过屏幕两侧。
	if text.length() > 14:
		var split := -1
		for i in range(4,text.length()-3):
			if text[i] in "，？！。；" and (split < 0 or absf(i-text.length()*0.5) < absf(split-text.length()*0.5)):
				split = i+1
		if split > 0:
			text = text.left(split)+"\n"+text.substr(split)
	_label.text = text
	_panel.reset_size()
	_bubble.show()
	set_process(true)
	_place()


func _place() -> void:
	var xf := get_global_transform_with_canvas()
	var bounds := get_viewport_rect()
	var scale_x := maxf(0.01,xf.x.length())
	var scale_y := maxf(0.01,xf.y.length())
	var size := _panel.size
	var anchor := xf.origin
	var left := clampf(anchor.x-size.x*scale_x*0.5,6.,maxf(6.,bounds.end.x-size.x*scale_x-6.))
	var top := maxf(6.,anchor.y-(size.y+10.)*scale_y)
	_panel.position = ((Vector2(left,top)-anchor)/Vector2(scale_x,scale_y)).round()
	_tip.position = Vector2(clampf(0.,_panel.position.x+13.,_panel.position.x+size.x-13.),_panel.position.y+size.y+9.)
	_tip.visible = top > 6.


func _process(_delta: float) -> void:
	_place()


func _say(key: String, priority: int) -> void:
	if _voice_left > 0 and priority <= _voice_priority:
		return
	var choices: Array = _groups.get(key,[])
	if choices.is_empty():
		return
	var last := int(_indices.get(key,-1))
	var index := (last+1)%choices.size()
	if key in ["move","line","joke","taunt","laugh","death","attack"] and choices.size() > 1:
		# 只用语音自己的随机序列，避免改变战斗暴击结果。
		index = _rng.randi_range(0,choices.size()-1 if last < 0 else choices.size()-2)
		if last >= 0 and index >= last:
			index += 1
	var id: String = choices[index]
	var wav: AudioStreamWAV = _clips.get(id)
	if not wav:
		return
	_silence()
	_voice = _manager.play_scoped_voice(wav,-2.0)
	if _voice >= 0:
		_indices[key] = index
		_voice_left = wav.get_length()
		_voice_priority = priority
		_caption(_captions[id])
		cue_played.emit(id)


func preview(selected: bool) -> void:
	if not selected:
		_silence()
	elif _voice_left <= 0:
		# 合集中没有独立选人原声，选角卡试听一条实际移动台词。
		prepare()
		_say("move",Priority.TRAVEL)


func travel(delta: float, moving: bool) -> void:
	_moving = _moving+delta if moving else 0.0
	if _moving >= 0.48 and _travel_cd <= 0 and _voice_left <= 0:
		_say("move",Priority.TRAVEL)
		_travel_cd = _rng.randf_range(11.,16.)


func _stop_gesture() -> void:
	_manager.stop_scoped_sfx(_gesture)
	_gesture = -1
	if _voice_priority == Priority.GESTURE:
		_silence()


func pose(clip: String, phase: float, changed: bool) -> float:
	var voice_span := 0.0
	if changed:
		_stop_gesture()
		if clip in GESTURES:
			_gesture = play(clip,true)
			if clip != "flute":
				_say(clip,Priority.GESTURE)
				if _voice_priority == Priority.GESTURE:
					voice_span = _voice_left
	if clip not in ["sheathe","walk_sheathe","run_sheathe"]:
		_sheathed = false
	elif not _sheathed and phase >= 0.65:
		_sheathed = true
		play("sheathe")
	return voice_span


func begin(id: String, charged: bool) -> void:
	_stop_gesture()
	if SWINGS.has(id):
		play("swing_"+str(SWINGS[id]))
		if id == "cut" and _line_cd <= 0:
			_say("line",Priority.LINE)
			_line_cd = _rng.randf_range(8.,12.)
		elif _grunt:
			_say("attack",Priority.GRUNT)
		_grunt = not _grunt
		return
	match id:
		"thrust","thrust_b":
			play(id)
			_say("q",Priority.Q)
		"storm","spin":
			play(id)
			if id == "storm" or charged:
				_say("storm",Priority.STORM)
			else:
				_say("q",Priority.Q)
		"wall":
			_manager.stop_scoped_sfx(_wall)
			_wall = play(id,true)
			_say("wall",Priority.WALL)
		"dash":
			play(id)
		"finish":
			play(id)
			_say("finish",Priority.FINISH)
		"down":
			clear_wind(false)
			_manager.stop_scoped_sfx(_wall)
			play("death")
			_say("death",Priority.DEATH)


# 穿行接 Q 的输入可能迟于首次命中，等穿行结束再决定是否喊出单独的 E。
func dash_end() -> void:
	_say("dash",Priority.GRUNT)


func impact(id: String, charged: bool) -> void:
	if SWINGS.has(id):
		play("hit_"+str(SWINGS[id]))
	match id:
		"thrust","thrust_b":
			play("thrust_hit")
		"dash":
			play("dash_hit")
		"spin":
			play("spin_storm_hit" if charged else "spin_hit")
		"storm":
			play("storm_hit")


func charge() -> void:
	# 此录音已含第二次命中的起音。
	clear_wind(false)
	_wind = play("charged",true)


func clear_wind(expired: bool) -> void:
	_manager.stop_scoped_sfx(_wind)
	_wind = -1
	if expired:
		play("wind_end")


func _physics_process(delta: float) -> void:
	_travel_cd = maxf(0.,_travel_cd-delta)
	_line_cd = maxf(0.,_line_cd-delta)
	if _voice_left > 0:
		_voice_left = maxf(0.,_voice_left-delta)
		if _voice_left == 0:
			_bubble.hide()
			set_process(false)


func _exit_tree() -> void:
	if is_instance_valid(_manager):
		_stop_gesture()
		_silence()
		clear_wind(false)
		_manager.stop_scoped_sfx(_wall)


# 护盾在英雄讲解片中与旁白混在同一声道，保留项目原有的短提示。
static func _shield() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var bytes := PackedByteArray()
	const COUNT := 3600
	bytes.resize(COUNT*2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1050
	var noise := 0.0
	for i in COUNT:
		var t := float(i)/COUNT
		noise = lerpf(noise,rng.randf_range(-1,1),0.32)
		var bell := sin(TAU*1050*i/wav.mix_rate*(1-0.32*t))
		var env := sin(pow(t,0.54)*PI)
		bytes.encode_s16(i*2,int(19000*env*(noise+bell*0.22)))
	wav.data = bytes
	return wav
