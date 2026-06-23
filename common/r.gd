@tool
class_name r

const title = "godot test"
const yyyy_MM_dd_HH_mm_ss = "%04d-%02d-%02d %02d:%02d:%02d"
const yyyy_MM_dd = "%04d-%02d-%02d"
const HH_mm_ss = "%02d:%02d:%02d"

static func windowSize() -> Vector2:
	return DisplayServer.window_get_size();

static func divide(a: float, b: float) -> float:
	if(a == null || b == null ):
		return 0
	if(a == 0 || b == 0 ):
		return 0
	return a / b

static func now() -> String:
	return r.format_datetime(Time.get_datetime_dict_from_system())

static func format_datetime(dt_dict: Dictionary) -> String:
	return r.yyyy_MM_dd_HH_mm_ss % [
		dt_dict.year,
		dt_dict.month,
		dt_dict.day,
		dt_dict.hour,
		dt_dict.minute,
		dt_dict.second,

	]

static func playAudio(node: Node ,resource: Resource) -> void:
	if(resource is AudioStream):
		var audio_player = AudioStreamPlayer.new()
		audio_player.stream = resource
		# 确保设置循环模式
		audio_player.stream.loop = true
		node.add_child(audio_player)
		audio_player.play()
	pass
