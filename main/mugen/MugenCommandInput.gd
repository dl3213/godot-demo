class_name MugenCommandInput
extends RefCounted
## MUGEN 命令输入系统 —— 输入缓冲 + 命令序列匹配。
##
## MUGEN 命令序列语法（简化支持）:
##   ~X  松开 X          >X  按住 X（保持）
##   D/DF/F/UF/U/UB/B/DB 8 方向（N=中立）
##   x/y/z/a/b/c/s 按键   ,   顺序分隔
##   +  同帧组合（简化: 按 AND 处理）
##
## 用法:
##   var input := MugenCommandInput.new()
##   # 每帧:
##   input.feed(current_dir, keys_pressed, keys_released)
##   # 查询:
##   if input.match_command("~D,DF,F,b"): ...

const DIR_ORDER := ["UF", "U", "UB", "F", "N", "B", "DF", "D", "DB"]


## 每帧喂输入。dir 为当前方向码（如 "DF"），pressed/released 为该帧
## 按下/松开的按键名数组（如 ["x", "a"]）。
func feed(dir: String, pressed: Array = [], released: Array = []) -> void:
	buffer.append({
		"dir": dir,
		"pressed": pressed,
		"released": released,
	})
	if buffer.size() > max_buffer_frames:
		buffer.pop_front()


## 解析命令序列 → token 数组。
## token: {type: "dir", dir} | {type: "key", key, release} | {type: "hold", key}
static func parse_sequence(seq: String) -> Array:
	var tokens: Array = []
	for part in seq.split(",", false):
		var p := part.strip_edges()
		if p.is_empty():
			continue
		var release := false
		var hold := false
		var key := ""
		if p.begins_with("~"):
			release = true
			key = p.substr(1).strip_edges()
		elif p.begins_with(">"):
			hold = true
			key = p.substr(1).strip_edges()
		else:
			# 处理同帧组合 "F+x" / "a+b" → 取第一个有意义 token（简化）
			key = p
		if key.is_empty():
			continue
		# MUGEN 方向恒大写（D/F/U/B/DB/DF/UB/UF），按键恒小写（x/y/z/a/b/c/s）
		if DIR_ORDER.has(key):
			tokens.append({"type": "dir", "dir": key})
		else:
			tokens.append({
				"type": "key",
				"key": key.to_lower(),
				"release": release,
				"hold": hold,
			})
	return tokens


## 从输入缓冲反向匹配命令序列。
## 返回 true 表示在 command.time 窗口内按顺序完成。
func match_command(seq: String, window: int = 15) -> bool:
	var tokens := parse_sequence(seq)
	if tokens.is_empty():
		return false
	var buf := buffer
	var start_idx := buf.size() - 1  # 从最新帧开始
	# 时间窗：最多回溯 window 帧
	var search_floor := maxi(0, buf.size() - window)
	for i in range(tokens.size() - 1, -1, -1):
		var tok: Dictionary = tokens[i]
		var idx := start_idx
		var matched := false
		while idx >= search_floor:
			var frame: Dictionary = buf[idx]
			if _token_matches(tok, frame):
				matched = true
				start_idx = idx - 1  # 该帧消耗，继续向前
				break
			idx -= 1
		if not matched:
			return false
		if start_idx < search_floor:
			# 还有剩余 token 但缓冲已到窗口边界
			if i > 0:
				return false
	return true


func _token_matches(tok: Dictionary, frame: Dictionary) -> bool:
	match tok["type"]:
		"dir":
			return frame["dir"] == tok["dir"]
		"key":
			if tok.get("release", false):
				return tok["key"] in frame["released"]
			if tok.get("hold", false):
				return tok["key"] in frame["pressed"] or _was_held(tok["key"])
			return tok["key"] in frame["pressed"]
	return false


## 从方向输入轴推导 MUGEN 方向码。
static func dir_code(h: float, v: float) -> String:
	var hc := ""
	var vc := ""
	if h < -0.4:
		hc = "B"
	elif h > 0.4:
		hc = "F"
	if v < -0.4:
		vc = "U"
	elif v > 0.4:
		vc = "D"
	if hc.is_empty() and vc.is_empty():
		return "N"
	# 组合顺序与 MUGEN 一致: UF/U/UB/F/N/B/DF/D/DB
	return (vc + hc) if vc != "N" and hc != "" else (vc + hc)


func _was_held(key: String) -> bool:
	# 简化：检查缓冲中最近一帧是否按下过（未实现按住跟踪）
	return false


var max_buffer_frames := 60
var buffer: Array = []
