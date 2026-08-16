class_name DnfSkillInput
extends RefCounted
## DNF 指令输入系统 —— 方向序列缓冲 + 终结键匹配。
##
## DNF 指令格式：方向序列（→→、↓↑、←→→ 等）+ 终结键（Z/X/Space/C）。
## 每帧喂入方向边沿与按键，终结键按下时按缓冲的方向序列匹配技能指令。
##
## 用法:
##   var input := DnfSkillInput.new()
##   # 每帧:
##   input.feed(just_pressed_dir, z_pressed, x_pressed, space_pressed)
##   # 终结键按下时查询:
##   var skill_key := input.match_skill(command_table)  # 或按键分开查

const DIR_ORDER := ["R", "L", "U", "D"]

## 方向序列缓冲帧数（→→+Z 等指令要求序列在终结键前的窗口内）
var max_buffer_frames: int = 20

var _dir_buffer: Array = []  # 方向边沿序列（每项 "R"/"L"/"U"/"D"，按时间顺序）
var _frame_counter: int = 0  # 缓冲老化帧计数


## 每帧喂输入：just_pressed_dir = 本帧按下方向（Vector2 边沿，无则 ZERO），
## z/x/space/c = 本帧对应键是否按下（终结键判定）。
func feed(just_pressed_dir: Vector2, z: bool, x: bool, space: bool, c: bool) -> void:
	_frame_counter += 1
	if _frame_counter > 60000:
		_frame_counter = 0
	# 方向边沿入缓冲（调用方只在按下边沿喂入，按住不重复——无需去重，
	# →→ 双击会记录两次 "R","R"）
	if just_pressed_dir != Vector2.ZERO:
		var code := _dir_code(just_pressed_dir)
		if code != "":
			_dir_buffer.append(code)
			if _dir_buffer.size() > max_buffer_frames:
				_dir_buffer.pop_front()


## 终结键按下时匹配：返回命中的 command_seq（{dirs, key} 对应技能）或 null。
## 匹配规则：方向序列必须是缓冲的**后缀**（最近按过的方向），长度 0（纯键）恒匹配。
## 返回命中的技能 key 列表（同键多技能时按方向序列最长优先）。
func match_skill(seq: Array, key: String, table: Dictionary) -> String:
	if key.is_empty():
		return ""
	var prefix: String = _seq_key(seq, key)
	if table.has(prefix):
		return table[prefix]
	# 方向序列带前缀缺失时尝试纯键（兜底：任何 Z 都触发纯 Z 技能）
	if seq.is_empty():
		return ""
	# 尝试缩短方向序列（缓冲可能截断）：从最长匹配递减
	for cut in range(seq.size() - 1, 0, -1):
		var partial := _seq_key(seq.slice(seq.size() - cut), key)
		if table.has(partial):
			return table[partial]
	return ""


## 检查方向缓冲是否以 seq 结尾（用于终结键按下前的预判，暂未使用）
func buffer_ends_with(seq: Array) -> bool:
	if seq.is_empty():
		return true
	if seq.size() > _dir_buffer.size():
		return false
	for i in range(seq.size()):
		if _dir_buffer[_dir_buffer.size() - seq.size() + i] != seq[i]:
			return false
	return true


func clear() -> void:
	_dir_buffer.clear()


## 当前方向缓冲（最近按过的方向序列，供指令匹配）
func get_dir_buffer() -> Array:
	return _dir_buffer.duplicate()


## 方向向量 → 指令码（"R"/"L"/"U"/"D"）
func _dir_code(v: Vector2) -> String:
	if v.x > 0.0:
		return "R"
	if v.x < 0.0:
		return "L"
	if v.y < 0.0:
		return "U"
	if v.y > 0.0:
		return "D"
	return ""


## 指令签名：方向序列+键 → "R,R,Z" 之类
func _seq_key(seq: Array, key: String) -> String:
	if seq.is_empty():
		return key
	return ",".join(seq) + "," + key
