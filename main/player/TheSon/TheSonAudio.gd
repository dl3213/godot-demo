extends RefCounted
## 只读本机 Steam 安装中的 AGAR 音效。角色创建时读一次，战斗中不访问文件。

const LEVELS_DB := {
	"sndDrawKnife": -7.0, "sndPickUpWeapon": -6.0, "sndReloadClip": -6.0,
	"sndSwing1": -2.0, "sndSwing2": -5.0, "sndMP5": -12.0,
	"sndCut1": -8.0, "sndCut2": -9.0, "sndPunch": -11.0, "sndHit": -14.0,
}

var _streams: Dictionary[String, AudioStreamWAV] = {}
var _bus: Node


func _init(bus: Node, path: String) -> void:
	_bus = bus
	var wad := FileAccess.open(path, FileAccess.READ)
	if wad == null or wad.get_buffer(4).get_string_from_ascii() != "AGAR":
		push_warning("太子音效包不可用，跳过音效 " + path)
		return
	var entries := _sound_entries(wad)
	for id: String in LEVELS_DB:
		if not entries.has(id):
			push_warning("太子音效索引缺失 " + id)
			continue
		var entry: Dictionary = entries[id]
		wad.seek(entry.offset)
		var sound := AudioStreamWAV.load_from_buffer(wad.get_buffer(entry.size))
		if sound == null:
			push_warning("太子音效解码失败 " + id)
			continue
		sound.resource_name = id
		sound.loop_mode = AudioStreamWAV.LOOP_DISABLED
		_streams[id] = sound


static func _sound_entries(wad: FileAccess) -> Dictionary:
	# AGAR 文件表之后还有目录表。条目偏移相对数据区，按最后一条数据的末端反推起点。
	wad.seek(16)
	var count := wad.get_32()
	var length := wad.get_length()
	if count <= 0 or count > 100000:
		return {}
	var entries := {}
	var extent := 0
	for i in count:
		var n := wad.get_32()
		if n <= 0 or n > 4096 or wad.get_position() + n + 16 > length:
			return {}
		var name := wad.get_buffer(n).get_string_from_utf8()
		var size := wad.get_64()
		var offset := wad.get_64()
		if offset < 0 or size < 0 or size > length - offset:
			return {}
		extent = maxi(extent, offset + size)
		if name.begins_with("Sounds/") and name.ends_with(".wav"):
			var id := name.get_file().get_basename()
			if LEVELS_DB.has(id) and size > 0 and size <= 4 * 1024 * 1024:
				entries[id] = {"offset": offset, "size": size}
	var start := length - extent
	if start < wad.get_position():
		return {}
	for entry: Dictionary in entries.values():
		entry.offset += start
	return entries


func can_play(id: String) -> bool:
	return _streams.has(id) and is_instance_valid(_bus)


func play(id: String, gain_db: float = 0.0) -> void:
	if can_play(id):
		_bus.emit_signal("sfx_play_stream", _streams[id], LEVELS_DB[id] + gain_db, 0.0)
