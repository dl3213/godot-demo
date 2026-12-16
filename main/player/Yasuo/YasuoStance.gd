extends RefCounted
## 持刀、收刀、表情只改变显示动作。角色始终可以从站立或移动直接出招。
const Art := preload("res://main/player/Yasuo/YasuoArt.gd")
const GESTURES := ["joke","taunt","flute_in","laugh"]
const DRAWN := {"idle":"ready","walk":"walk_drawn","run":"run"}
const SHEATHE := {"idle":"sheathe","walk":"walk_sheathe","run":"run_sheathe"}
const REST := {"idle":"idle","walk":"walk","run":"run_sheathed"}
var _gesture := ""
var _gesture_time := 0.0
var _gesture_span := 0.0
var _rest_time := 0.0
var _drawn_left := 0.0
var _returning := false
var _return_phase := 0.0
var phase := 0.0


func begin(motion: String) -> void:
	_gesture = ""
	_rest_time = 0
	if motion in ["cut","rise","cleave","chop","air","thrust","thrust_b","storm","wall","dash","spin","finish"]:
		_drawn_left = Art.seconds("ready")
		_returning = false


func gesture(index: int) -> void:
	var id: String = GESTURES[index]
	var cancel := _gesture == id or (id == "flute_in" and _gesture == "flute")
	_gesture = "" if cancel else id
	_gesture_time = 0
	_gesture_span = Art.seconds(id)
	_rest_time = 0
	_drawn_left = 0
	_returning = false


func fit_voice(remaining: float) -> void:
	# 中文笑声可能比模型动作长，放慢这一次表情，移动和攻击仍可立即取消。
	if _gesture in ["joke","taunt","laugh"]:
		_gesture_span = maxf(_gesture_span,_gesture_time+remaining)


func advance(motion: String, delta: float) -> void:
	if not REST.has(motion):
		return
	if not _gesture.is_empty():
		_gesture_time += delta
		if _gesture_time >= _gesture_span:
			_gesture_time -= _gesture_span
			_gesture = "flute" if _gesture in ["flute_in","flute"] else ""
			if _gesture == "flute":
				_gesture_span = Art.seconds("flute")
	elif _drawn_left > 0:
		_drawn_left = maxf(0,_drawn_left-delta)
		if _drawn_left == 0:
			_returning = true
			_return_phase = 0
	elif _returning:
		# 行走或跑动时按步频收刀。变速时保持收刀进度，不重播起手。
		var seconds := Art.seconds("sheathe")
		if motion == "walk":
			seconds = 0.55*53/27
		elif motion == "run":
			seconds = 0.35*58/35
		_return_phase += delta/seconds
		_returning = _return_phase < 1
	elif motion == "idle":
		_rest_time = fmod(_rest_time+delta,Art.seconds("idle")+Art.seconds("idle_b"))


func sample(motion: String, progress: float) -> String:
	phase = progress
	if not REST.has(motion):
		return motion
	if not _gesture.is_empty():
		phase = _gesture_time/_gesture_span
		return _gesture
	if _drawn_left > 0:
		if motion == "idle":
			phase = 1.0-_drawn_left/Art.seconds("ready")
		return DRAWN[motion]
	if _returning:
		phase = _return_phase
		return SHEATHE[motion]
	if motion == "idle":
		var seconds := Art.seconds("idle")
		if _rest_time >= seconds:
			phase = (_rest_time-seconds)/Art.seconds("idle_b")
			return "idle_b"
		phase = _rest_time/seconds
	return REST[motion]
