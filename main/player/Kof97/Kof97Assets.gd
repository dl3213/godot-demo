extends RefCounted
## 只消费本机归档。角色使用素材集合号，动作使用图集槽号，不与职业 ID 混用。

const ROOT := "res://assets/kof97/"
const NAMES := {
	0: "草薙京（变体）", 9: "莉安娜", 12: "麻宫雅典娜", 16: "不知火舞",
	22: "夏尔米", 27: "八神庵", 28: "暴走八神庵", 29: "暴走莉安娜", 30: "大蛇",
}

var catalog: Dictionary = ConfigStore.read_dict_optional(ROOT + "_shared/effects/objects.json")
var sounds: Dictionary = ConfigStore.read_dict_optional(ROOT + "_shared/audio/audio_index.json").get("by_id", {})
var set_id: int = -1
var directory: String = ""
var acts: Dictionary = {}
var groups: Dictionary = {}
var ids: Array[int] = []
var error: String = ""


## 暴走版复用招式按键和动作编号。图集独立读取，招式入口的声音只用本形态的记录。
static func read_profile(path: String) -> Dictionary:
	var data := ConfigStore.read_dict(path)
	if not data.has("base_profile"):
		return data
	var base := ConfigStore.read_dict(path.get_base_dir().path_join(str(data.base_profile) + ".json")).duplicate(true)
	var expected := {28: 27, 29: 9}
	if int(base.get("set_id", -1)) != expected.get(int(data.set_id), -2):
		push_warning("暴走版招式来源不匹配 " + path)
		return {}
	base.merge(data, true)
	for entry: Dictionary in base.skills:
		entry.sounds = data.sound_overrides.get(str(int(entry.act)), {})
	return base


func select_set(id: int) -> bool:
	var path: String = catalog.get("sets", {}).get(str(id), "")
	if path.is_empty() or not NAMES.has(id):
		return _fail("缺少角色索引  %02d   ·   assets/kof97/_shared/effects/objects.json" % id)
	var folder := ROOT + path.get_base_dir() + "/"
	var data := ConfigStore.read_dict_optional(ROOT + path)
	var index := ConfigStore.read_dict_optional(folder + "act_index.json")
	var rows: Dictionary = data.get("acts", {})
	var next_groups: Dictionary = {}
	var next_ids: Array[int] = []
	for item: Dictionary in index.get("acts", []):
		var number := int(item.act)
		if not rows.has(str(number)) or next_groups.has(number):
			return _fail("动作索引不匹配  %02d / %03d" % [id, number])
		next_groups[number] = str(item.group)
		next_ids.append(number)
	if int(data.get("index", -1)) != id or rows.is_empty() or rows.size() != next_ids.size():
		return _fail("缺少或损坏的角色清单  " + folder)
	next_ids.sort()
	set_id = id
	directory = folder
	acts = rows
	groups = next_groups
	ids = next_ids
	error = ""
	return true


func _fail(message: String) -> bool:
	error = message
	push_warning(message)
	return false


func sheet(number: int) -> Texture2D:
	var act: Dictionary = acts.get(str(number), {})
	var path := directory + str(act.get("sheet", ""))
	if act.is_empty() or not ResourceLoader.exists(path, "Texture2D"):
		_fail("缺少动作图集  " + path)
		return null
	# 由当前精灵持有纹理，切换时释放上一张，不常驻整套图集。
	var texture := load(path) as Texture2D
	var frames: Array = act.get("frame_list", [])
	if texture == null or frames.is_empty() or frames.size() != int(act.get("frames", -1)):
		_fail("无效的动作数据  " + path)
		return null
	var bounds := Rect2(Vector2.ZERO, texture.get_size())
	for frame: Dictionary in frames:
		var rect := frame_rect(frame)
		if not rect.has_area() or not bounds.encloses(rect) or frame.get("offset", []).size() != 2 or float(frame.get("duration_ms", 0)) <= 0.0:
			_fail("无效的帧数据  " + path)
			return null
	error = ""
	return texture


static func frame_rect(frame: Dictionary) -> Rect2:
	var r: Array = frame.get("rect", [])
	if r.size() != 4:
		return Rect2()
	return Rect2(r[0], r[1], r[2], r[3])


## 从帧指令保留原始时序和重复事件。act_sounds 是去重列表，不参与调度。
func frame_sounds(frame: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for command: Dictionary in frame.get("commands", []):
		if int(command.get("code", -1)) != 3:
			continue
		var raw: Array = command.get("bytes", [])
		if raw.size() < 4:
			continue
		var sid := (int(raw[2]) << 8) | int(raw[3])
		var entry: Dictionary = sounds.get(str(sid), {})
		var file := str(entry.get("file", ""))
		# 暴走莉安娜 206 / 214 的 497 对应空命令，不借用其他语音。
		result.append({"id": sid, "command": entry.get("command", "—"),
			"path": ROOT + "_shared/audio/" + file if not file.is_empty() else ""})
	return result


func describe_object(id: int) -> String:
	var spec: Dictionary = catalog.get("objects", {}).get(str(id), {})
	match str(spec.get("kind", "")):
		"shake": return "震屏"
		"register_write": return "状态写入"
		"sound": return "条件音效"
		"animation":
			var choices: PackedStringArray = []
			for branch: Dictionary in spec.branches:
				var targets: PackedStringArray = []
				for target: Dictionary in branch.targets:
					var label := "公共" if int(target.set_id) == 32 else "%02d" % int(target.set_id)
					targets.append("%s/%03d" % [label, int(target.act)])
				var choice := " + ".join(targets) if not targets.is_empty() else "无"
				if not choices.has(choice):
					choices.append(choice)
			return " 或 ".join(choices)
	return "未映射"
