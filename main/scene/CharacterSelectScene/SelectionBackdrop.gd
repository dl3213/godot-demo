extends TextureRect
## 仅用于左侧选角背景。只读项目内素材，帧缓存生命周期与选角场景一致。
const DECODER := "res://tools/dnf/dnf_tools.py"
const DIRECTORY := "Video/CreateCharacter/BackGround"

var asset_root := ""
var _loop := true
var _worker := Thread.new()
var _clips: Dictionary = {}
var _queue: Array[String] = []
var _pending := ""
var _active := ""
var _elapsed := 0.0
var _frame := -1


func queue_clip(filename: String) -> void:
	if filename != _pending and filename not in _clips and filename not in _queue:
		_queue.append(filename)


func select_clip(filename: String, loop: bool = true) -> void:
	if filename == _active:
		return
	# 首次转职解码期间保留同一基础职业的画面，避免点按钮后闪黑。
	var keep_base := not loop and _loop and not _active.is_empty() and filename.begins_with(_active.get_basename() + "_")
	_active = filename
	_loop = loop
	if not filename.is_empty():
		queue_clip(filename)
	_frame = -1
	_elapsed = 0.0
	if not keep_base:
		texture = null
	_request_clip()


func _request_clip() -> void:
	if _active.is_empty() or _worker.is_started() or _queue.is_empty():
		return
	# 当前选项优先，其次预热基础职业和已浏览职业的转职。切页时暂停预热。
	_pending = _active if _active in _queue else _queue.front()
	_queue.erase(_pending)
	var path := asset_root.path_join(DIRECTORY).path_join(_pending)
	if not FileAccess.file_exists(path):
		push_warning("项目缺少选角背景：" + path)
		_pending = ""
		return
	var script_path := ProjectSettings.globalize_path(DECODER)
	# Python 只接受文件系统路径，交给解码进程前再展开 res://。
	if _worker.start(_read_clip.bind(script_path, ProjectSettings.globalize_path(path))) != OK:
		push_warning("选角解码线程启动失败：" + path)
		_pending = ""


static func _read_clip(script_path: String, path: String) -> Dictionary:
	var args := PackedStringArray(["-B", "-X", "utf8", script_path, "selection-video", path])
	var process := OS.execute_with_pipe("python", args, true)
	if process.is_empty():
		return {}
	var pipe: FileAccess = process.stdio
	var scale := pipe.get_32()
	var rate := pipe.get_32()
	var count := pipe.get_32()
	if scale == 0 or rate == 0 or count < 1 or count > 500:
		return {}
	var frames: Array[PackedByteArray] = []
	for i in count:
		var length := pipe.get_32()
		if length < 4 or length > 2048000:
			return {}
		var packet := pipe.get_buffer(length)
		if packet.size() != length:
			return {}
		frames.append(packet)
	return {"fps": float(rate) / scale, "frames": frames}


func _process(delta: float) -> void:
	if _worker.is_started() and not _worker.is_alive():
		var result: Dictionary = _worker.wait_to_finish()
		_clips[_pending] = result
		if result.is_empty():
			push_warning("选角背景解码失败，请检查 Python 和 imageio-ffmpeg：" + _pending)
		_pending = ""
	_request_clip()
	var clip: Dictionary = _clips.get(_active, {})
	if clip.is_empty() or not is_visible_in_tree():
		if _active != _pending and _active not in _queue:
			texture = null
		return
	var frames: Array = clip.frames
	# 转职为单次入场动作，停在定格立绘。基础职业持续循环。
	if not _loop and _frame == frames.size() - 1:
		return
	var tick := int(_elapsed * float(clip.fps))
	var index := tick % frames.size() if _loop else mini(tick, frames.size() - 1)
	_elapsed += delta
	if index == _frame:
		return
	var image := Image.new()
	if image.load_jpg_from_buffer(frames[index]) != OK:
		push_warning("选角背景帧损坏：" + _active)
		_clips[_active] = {}
		texture = null
		return
	if texture == null:
		texture = ImageTexture.create_from_image(image)
	else:
		(texture as ImageTexture).update(image)
	_frame = index


func _exit_tree() -> void:
	if _worker.is_started():
		_worker.wait_to_finish()
