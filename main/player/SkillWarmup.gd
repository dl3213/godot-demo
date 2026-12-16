extends Node
## 男女鬼剑按快捷栏、职业、通用技能预解特效。后台只读字节与帧数据，不访问节点、NPK 游标或渲染器。
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const MAX_WORKERS := 3
const FRAME_BUDGET_US := 1800
const MAX_FRAMES := 4096
const MAX_BYTES := 512 << 20
# 夜皇 20 招、通用帧及觉醒立绘合计约 851 MiB，其他职业沿用原上限。
const BLADE_BYTES := 896 << 20
const SOURCE_BYTES := 64 << 20

class DecodeJob:
	var task: int
	var generation: int
	var source: Dictionary
	var keys: Dictionary
	var output: Array[Dictionary] = []

	func run() -> void:
		var frames: Array = source.get("frames", [])
		var raw: PackedByteArray = source.get("bytes", PackedByteArray())
		var single := raw.size() >= 32 and raw.decode_u32(24) == 2
		if source.has("bytes") and not single:
			frames = DnfImgDecoder.decode(raw).get("frames", [])
			# 解码失败时让正式加载继续检查其他候选包。已确认的空帧只在首次播放时告警。
			if frames.is_empty():
				source = {}
				return
		for key: String in keys:
			var spec: Vector2i = keys[key]
			if single:
				var frame := DnfImgDecoder.decode_frame(raw, spec.x, spec.y == 2)
				if not frame.is_empty():
					output.append({"key": key, "data": Renderer.prepare_frame(frame, spec.y)})
			elif spec.x >= 0 and spec.x < frames.size():
				output.append({"key": key, "data": Renderer.prepare_frame(frames[spec.x], spec.y)})
			else:
				output.append({"key": key, "data": {"missing": true}})
		source = {}

var _player: BasePlayerCharacter
var _renderer: Renderer
var _skills: Dictionary
var _extras: Dictionary
var _generation := 0
var _pending: Array = []
var _images: Dictionary = {}
var _nodes: Array = []
var _retire: Array = []
var _jobs: Array[DecodeJob] = []
var _uploads: Array[Dictionary] = []
var _sounds: Dictionary = {}
var _audio_events: Array = []
var _seen: Dictionary = {}
var _audio_seen: Dictionary = {}
var _refresh := false
var _job := -1
var _at_capacity := false
var _sources: Dictionary = {}
var _source_bytes := 0
var priority_tracks: Dictionary = {}
var _target_bytes := MAX_BYTES

func setup(actor: BasePlayerCharacter, skills: Dictionary, extras: Dictionary) -> void:
	_player = actor
	_renderer = actor._native_effect_player
	_renderer.fetch_frame = _fetch_frame
	_renderer.texture_limit = MAX_FRAMES
	_renderer.byte_limit = MAX_BYTES
	_skills = skills
	_extras = extras
	actor.hotbar_changed.connect(refresh)
	actor.skill_used.connect(_prioritize)
	refresh()

func _prioritize(id: String) -> void:
	# 刚换职就按技能时先准备该招后续阶段，不等整个快捷栏扫完。
	if not is_processing() or not _skills.has(id):
		return
	if _refresh:
		_plan()
	for i in _pending.size():
		if is_same(_pending[i], _skills[id]):
			_nodes.append(_pending.pop_at(i))
			return

# 临时保留刚用过的压缩 IMG，连续出招和后台任务共用只读字节，不重复读整包。
func _source(img: String, index: int = -1, additive: bool = false) -> Dictionary:
	if _sources.has(img):
		return _sources[img]
	var result := DnfRuntimeAssets.skill_img_input(img, _player._char_name, index, additive)
	if result.has("bytes"):
		var size: int = result.bytes.size()
		if size <= SOURCE_BYTES:
			while _source_bytes + size > SOURCE_BYTES:
				var oldest: String = _sources.keys()[0]
				_source_bytes -= _sources[oldest].bytes.size()
				_sources.erase(oldest)
			_source_bytes += size
			_sources[img] = result
	return result

func _fetch_frame(img: String, index: int, blend: int) -> Dictionary:
	var source := _source(img, index, blend == 2)
	if source.has("frame"):
		return Renderer.prepare_frame(source.frame, blend)
	var frames: Array = source.get("frames", [])
	if index >= 0 and index < frames.size():
		return Renderer.prepare_frame(frames[index], blend)
	if not source.has("bytes"):
		return {}
	var frame := DnfImgDecoder.decode_frame(source.bytes, index, blend == 2)
	return Renderer.prepare_frame(frame, blend) if not frame.is_empty() else {}

func refresh() -> void:
	# 换职和出招可能在同一帧发生。先标记新帧归属，旧帧分批退完再缩容。
	_renderer.cache_group = _player.growtype_index
	_target_bytes = BLADE_BYTES if _player._char_name == "GhostKnight_female" and _player.growtype_index == 5 else MAX_BYTES
	_renderer.byte_limit = maxi(_renderer.byte_limit, _target_bytes)
	# 已预热整个职业后，调换槽位不需要再扫描所有动画。
	if not is_processing() and _job == _player.growtype_index and not _at_capacity:
		return
	_refresh = true
	set_process(true)

func _plan() -> void:
	_refresh = false
	_at_capacity = false
	_generation += 1
	_pending.clear()
	_images.clear()
	_nodes.clear()
	_uploads.clear()
	_seen.clear()
	_sounds.clear()
	_audio_events.clear()
	_audio_seen.clear()
	var job := _player.growtype_index
	var female := _player._char_name == "GhostKnight_female"
	if job != _job:
		_job = job
		_sources.clear()
		_source_bytes = 0
		# 大职业可有两千余帧。分帧释放，保留初始化时已准备的通用贴图。
		_retire = _renderer._cache.keys()
		if _retire.is_empty():
			_renderer.byte_limit = _target_bytes
	var order: Dictionary = {}
	for id: String in _player.get_hotbar().values():
		order[id] = true
	if job == 1 and _player._char_name == "GhostKnight_male":
		for cue: String in ["P_DRAWING_SWORD_LOOP", "SM_HOANYOUNG_START", "R_SM_HOANYOUNG"]:
			_request_sound(cue)
	for id: String in _skills:
		if _player.is_skill_available(id):
			order[id] = true
	var portraits: Dictionary = _player.get("_awakening")
	for id: String in order:
		if portraits.has(id):
			_pending.append(portraits[id])
		if _skills.has(id):
			_pending.append(_skills[id])
			if _extras.has(id):
				_pending.append(_extras[id])
	if _extras.has(job):
		_pending.append(_extras[job])
	# 大幅黑底背景要逐像素重建透明度。换职时提前分帧并行准备，避免等整张 IMG 完成。
	for track: Dictionary in priority_tracks.get(job, []):
		_scan(track)
	# 独立攻击对象的 ATK 可由控制器动态选择，声音来自共用命中表。
	var attacks: Dictionary = HitFeedback.data().get("attacks", {})
	for path: String in attacks:
		if _player._char_name == "Gunner_female":
			if "/gunner/atattackinfo/" not in path and "/changqing_atgunner/attackinfo/" not in path:
				continue
		elif female:
			if "/swordman/atattackinfo/" not in path and "/changqing_atswordman/attackinfo/" not in path:
				continue
		elif "/swordman/attackinfo/" not in path:
			continue
		_request_sound(str(attacks[path].get("hit_audio", "")))
	var role: Dictionary = HitFeedback.data().get("roles", {}).get(_player._char_name, {})
	for group: Variant in role.get("normal_hit_groups", {}).values():
		if group is Array:
			for id: String in group:
				_request_sound(id)
		elif group is String:
			_request_sound(group)

func _request_sound(id: String) -> void:
	if not id.is_empty() and not _audio_seen.has(id):
		_audio_seen[id] = true
		_sounds[id] = true

func _scan(value: Variant) -> void:
	if value is Dictionary:
		# 身体 ANI、命中 ATK 和特效轨道分别派发声音，三者都要覆盖。
		if value.get("animations") is Dictionary:
			for animation: String in value.animations:
				var clip: Dictionary = _player._anim_clips_data.get(animation, {})
				for ids: Array in clip.get("sounds", {}).values():
					for id: String in ids:
						_request_sound(id)
		for field: String in ["end_sound", "hit_sound", "loop_audio"]:
			if value.get(field) is String:
				_request_sound(value[field])
		for field: String in ["slash_voice", "swing", "sound", "drain_sound"]:
			if value.get(field) is Array:
				for cue: Variant in value[field]:
					if cue is String:
						_request_sound(cue)
		if value.has("id") and (value.has("frame") or value.has("time_ms")):
			_request_sound(str(value.id))
		if value.has("ani") and value.has("frames"):
			for frame: Dictionary in value.frames:
				for sound: String in frame.get("sounds", []):
					_request_sound(sound)
				var img: String = frame.get("img", "")
				if img.is_empty():
					continue
				var index := int(frame.index)
				var blend := int(frame.get("blend", 0))
				var key := Renderer.texture_key(img, index, blend)
				if _seen.has(key) or _renderer._cache.has(key):
					continue
				_seen[key] = true
				var batch := key if value.get("split_decode", false) else img
				if not _images.has(batch):
					_images[batch] = {"img": img, "keys": {}}
				_images[batch]["keys"][key] = Vector2i(index, blend)
			return
		value = value.values()
	# 单个觉醒技能可能带上百条轨道。跨帧遍历，先合并同一技能内对同一 IMG 的请求。
	for child: Variant in value:
		if child is Dictionary or child is Array:
			_nodes.append(child)

func _start_image(batch: String) -> void:
	var job := DecodeJob.new()
	var img: String = _images[batch].img
	job.keys = _images[batch]["keys"]
	_images.erase(batch)
	job.source = _source(img)
	if job.source.is_empty():
		for key: String in job.keys:
			_uploads.append({"key": key, "data": {"missing": true}})
		return
	job.generation = _generation
	job.task = WorkerThreadPool.add_task(job.run, false, "鬼剑士技能 IMG 解码")
	_jobs.append(job)

func _warm_sound() -> void:
	# 一个随机音效 ID 可对应多条流，每次只读一条，给主循环留出检查预算的机会。
	if _audio_events.is_empty():
		var id: String = _sounds.keys()[0]
		_sounds.erase(id)
		_audio_events.append_array(_player._animation_audio_events.get(id, []))
		return
	var event: Dictionary = _audio_events.pop_back()
	if event.get("silent", false):
		return
	var pack := str(event.get("npk", ""))
	var source := str(event.get("source_root", ""))
	if source.is_empty():
		source = _player._char_name
	var file := str(event.file).get_file()
	if pack.is_empty():
		DnfRuntimeAssets.sound_stream_any(_player._sound_char_code(), file, source)
	else:
		DnfRuntimeAssets.packed_sound_stream(pack, file, source)

func _process(_delta: float) -> void:
	var until := Time.get_ticks_usec() + FRAME_BUDGET_US
	if _refresh:
		_plan()
	for i in range(_jobs.size() - 1, -1, -1):
		var job := _jobs[i]
		if WorkerThreadPool.is_task_completed(job.task):
			WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.remove_at(i)
			if job.generation == _generation:
				_uploads.append_array(job.output)
	while Time.get_ticks_usec() < until:
		if not _retire.is_empty():
			var key: String = _retire.pop_back()
			var group := int(_renderer._cache.get(key, {}).get("group", -1))
			if group >= 0 and group != _job:
				_renderer.discard_frame(key)
			if _retire.is_empty():
				_renderer.byte_limit = _target_bytes
		elif not _uploads.is_empty():
			var item: Dictionary = _uploads.pop_back()
			if not _renderer.install_frame(item.key, item.data, true):
				_at_capacity = true
		elif not _nodes.is_empty():
			_scan(_nodes.pop_back())
		elif _jobs.size() < MAX_WORKERS and not _images.is_empty():
			_start_image(_images.keys()[0])
		elif not _sounds.is_empty() or not _audio_events.is_empty():
			_warm_sound()
		elif _images.is_empty() and not _pending.is_empty():
			_nodes.append(_pending.pop_front())
		else:
			set_process(not _jobs.is_empty())
			if _jobs.is_empty():
				_sources.clear()
				_source_bytes = 0
			return

func _exit_tree() -> void:
	for job: DecodeJob in _jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()
