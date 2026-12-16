extends Node2D
## 播放原生ANI/ALS导出的时间轴。保留空帧、多IMG、逐帧位置/镜像/缩放及延迟。
var player: Node2D
var tracks: Array[Dictionary] = []
var elapsed_ms: float = 0.0
var _cache: Dictionary = {}
var _clock_speed: float = 1.0
var _audio: Array[Dictionary] = []
var _audio_sequence: int = 0
var _origins: Dictionary = {}
var _skill_id: String = ""
var _rear_root: Node2D
## 独立出生的剑气/法阵使用自己的时钟，不继承施法者后来切换的动作速度和顿帧。
var follow_owner_clock: bool = true
const MAX_TEXTURES: int = 512
## 男女鬼剑在当前职业内共享更多纹理，同时限制 RGBA 字节。独立对象使用同一份计数。
var texture_limit := MAX_TEXTURES
var byte_limit := 0
var texture_bytes := 0
var cold_frames := 0
var cache_group := -1
var fetch_frame: Callable
const WATERLINE := preload("res://main/player/SkillWaterline.gdshader")

## 角色初始化时预解码并创建纹理；施放中的新对象复用同一个有界缓存。
func use_texture_cache(cache: Dictionary) -> void:
	_cache = cache

func prepare_tracks(owner_player: Node2D, definitions: Array) -> void:
	player = owner_player
	for definition: Dictionary in definitions:
		for frame: Dictionary in definition.get("frames", []):
			var img: String = str(frame.get("img", ""))
			if not img.is_empty():
				_frame_texture(img, int(frame.get("index", 0)), int(frame.get("blend", 0)))

static func texture_key(img: String, index: int, blend: int) -> String:
	return "%s|%d|%d" % [img, index, blend]

## 仅处理 CPU 图像；加色帧独立改写透明度，不能污染其他混合模式复用的图像。
static func prepare_frame(metadata: Dictionary, blend: int) -> Dictionary:
	var image: Image = metadata.get("image")
	if image != null and blend == 2 and bool(metadata.get("luminance_alpha", false)):
		var pixels: PackedByteArray = image.get_data()
		for pixel in range(3, pixels.size(), 4):
			pixels[pixel] = 255
		image = Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels)
	return {"image": image, "crop": Vector2(float(metadata.x), float(metadata.y))}

## 仅主线程创建纹理。后台预读不得逐出已经驻留的快捷栏帧，实放缺帧才按最近使用顺序替换。
func install_frame(key: String, prepared: Dictionary, speculative: bool) -> bool:
	if _cache.has(key):
		return true
	var image: Image = prepared.get("image")
	var cost := image.get_width() * image.get_height() * 4 if image != null else 0
	while not _cache.is_empty() and (_cache.size() >= texture_limit or (byte_limit > 0 and texture_bytes + cost > byte_limit)):
		if speculative:
			return false
		discard_frame(_cache.keys()[0])
	_cache[key] = {"texture": ImageTexture.create_from_image(image) if image != null else null,
		"crop": prepared.get("crop", Vector2.ZERO), "bytes": cost, "group": cache_group}
	if prepared.has("missing"):
		_cache[key]["missing"] = true
	texture_bytes += cost
	return true

func discard_frame(key: String) -> void:
	if _cache.has(key):
		texture_bytes -= int(_cache[key].get("bytes", 0))
		_cache.erase(key)

func _frame_texture(img: String, source_index: int, blend: int) -> Dictionary:
	var key := texture_key(img, source_index, blend)
	if _cache.has(key):
		var hit: Dictionary = _cache[key]
		if hit.erase("missing"):
			push_warning("原生技能特效缺帧：%s #%d" % [img, source_index])
		if _cache.size() > MAX_TEXTURES:
			_cache.erase(key)
			_cache[key] = hit
		return hit
	var host: Node = player.get("_native_effect_player")
	if not is_instance_valid(host) or not is_same(host.get("_cache"), _cache):
		host = self
	host.cold_frames += 1
	# 换职后立刻出招时只取当前帧。独立对象和角色从同一宿主取图。
	if host.fetch_frame.is_valid():
		var frame: Dictionary = host.fetch_frame.call(img, source_index, blend)
		if not frame.is_empty():
			host.install_frame(key, frame, false)
			return _cache[key]
	var source: Array = DnfRuntimeAssets.img_frames_by_path(img, str(player.get("_char_name")))
	var prepared: Dictionary = {}
	if source_index >= 0 and source_index < source.size():
		prepared = prepare_frame(source[source_index], blend)
	else:
		push_warning("原生技能特效缺帧：%s #%d" % [img, source_index])
	host.install_frame(key, prepared, false)
	return _cache[key]

func play_tracks(owner_player: Node2D, definitions: Array, append: bool = false, audio: Array = []) -> void:
	if not append:
		stop()
		elapsed_ms = 0.0
	player = owner_player
	var skill: SkillData = player.get("current_skill_data")
	_skill_id = skill.skill_id if skill != null else ""
	_clock_speed = float(player.get("_anim_speed_normal"))
	for event: Dictionary in audio:
		_schedule_audio(str(event.id), float(event.time_ms) + elapsed_ms)
	# ALS的负优先级表示角色后侧，不是整个场景的负z；否则下层刀光会被地板盖掉。
	if not is_instance_valid(_rear_root):
		_rear_root = Node2D.new()
		var equipment: Node = player.get_node("Equipment")
		equipment.add_child(_rear_root)
		equipment.move_child(_rear_root, 0)
	_rear_root.global_transform = global_transform
	var equipment_min: int = 3000
	var equipment_max: int = 0
	for part: Dictionary in player.get("_equip_layer_sprites").values():
		for layer_sprite: Sprite2D in part.values():
			equipment_min = mini(equipment_min, layer_sprite.z_index)
			equipment_max = maxi(equipment_max, layer_sprite.z_index)
	for definition: Dictionary in definitions:
		var sprite: Sprite2D = Sprite2D.new()
		sprite.centered = true
		sprite.z_as_relative = false
		var layer: int = int(definition.get("layer", 10000))
		sprite.z_index = clampi(layer - 10000 + maxi(3000, equipment_max + 1) if layer >= 10000 else equipment_min, 0, 4096)
		sprite.set_meta("native_layer", layer)
		if layer < 10000:
			_rear_root.add_child(sprite)
		else:
			add_child(sprite)
		var timed: Dictionary = definition.duplicate()
		timed.start_ms = float(definition.get("start_ms", 0.0)) + elapsed_ms
		var sound_time: float = float(timed.start_ms)
		var lifetime_ms: float = float(timed.get("lifetime_ms", 0.0))
		for frame: Dictionary in timed.get("frames", []):
			if lifetime_ms > 0.0 and sound_time >= float(timed.start_ms) + lifetime_ms:
				break
			for id: String in frame.get("sounds", []):
				_schedule_audio(id, sound_time, str(timed.get("ani", "")))
			sound_time += maxf(1.0, float(frame.get("delay", 0.0)))
		if timed.has("motion_start_ms"):
			timed.motion_start_ms = float(timed.motion_start_ms) + elapsed_ms
		tracks.append({"definition": timed, "sprite": sprite, "index": -1, "anchor": Vector2.ZERO if bool(definition.get("object_space",false)) else Vector2(player.get("_fx_dnf_k"))})
	var rear_sprites: Array[Node] = _rear_root.get_children()
	rear_sprites.sort_custom(func(a: Node, b: Node) -> bool: return int(a.get_meta("native_layer")) < int(b.get_meta("native_layer")))
	for i in rear_sprites.size():
		_rear_root.move_child(rear_sprites[i], i)
	_audio.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.sequence < b.sequence if a.time_ms == b.time_ms else a.time_ms < b.time_ms)
	set_process(not tracks.is_empty() or not _audio.is_empty())
	update_at(elapsed_ms)

func _schedule_audio(id: String, time_ms: float, animation_path: String = "") -> void:
	_audio.append({"id": id, "time_ms": time_ms, "played": false, "animation_path": animation_path,
		"sequence": _audio_sequence})
	_audio_sequence += 1

func stop() -> void:
	set_process(false)
	for track: Dictionary in tracks:
		_retire_sprite(track.sprite)
	tracks.clear()
	_audio.clear()
	_audio_sequence = 0
	_origins.clear()

func remove_animation_tracks(paths: Array[String]) -> void:
	# 轨道分离后，后续帧音由接管对象派发，保留与该轨道无关的声音。
	for i in range(tracks.size()-1,-1,-1):
		if str(tracks[i].definition.get("ani", "")) in paths:
			_retire_sprite(tracks[i].sprite)
			tracks.remove_at(i)
	for i in range(_audio.size() - 1, -1, -1):
		if not _audio[i].played and str(_audio[i].animation_path) in paths:
			_audio.remove_at(i)

func _retire_sprite(sprite: Variant) -> void:
	if is_instance_valid(sprite):
		sprite.hide()
		sprite.queue_free()

func _exit_tree() -> void:
	if is_instance_valid(_rear_root):
		_rear_root.queue_free()

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		stop()
		return
	# 与本体共用当前速率，中途buff变化不重置elapsed、不使用施放瞬间的旧倍率。
	_clock_speed = float(player.get("_anim_speed_normal")) if follow_owner_clock else 1.0
	# 蓄力hold只停身体，循环蓄力特效仍推进；hit stop才冻结整个技能时钟。
	var stop_scale: float = float(player.call("_hitstop_scale")) if follow_owner_clock else 1.0
	update_at(elapsed_ms + delta * 1000.0 * _clock_speed * stop_scale)

func update_at(time_ms: float) -> void:
	elapsed_ms = time_ms
	if not is_instance_valid(player):
		return
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	if is_instance_valid(_rear_root):
		_rear_root.global_transform = global_transform
	for event: Dictionary in _audio:
		if not bool(event.played) and time_ms >= float(event.time_ms):
			event.played = true
			var skill: SkillData = player.get("current_skill_data")
			if not follow_owner_clock or (skill != null and skill.skill_id == _skill_id):
				player.call("_emit_skill_audio_id", str(event.id))
	for track: Dictionary in tracks:
		var k: Vector2 = track.anchor
		var sprite: Variant = track.sprite
		if not is_instance_valid(sprite) or sprite.is_queued_for_deletion():
			continue
		var definition: Dictionary = track.definition
		var tick: float = time_ms - float(definition.get("start_ms", 0.0))
		var frames: Array = definition.get("frames", [])
		var age: float = tick
		var lifetime: float = float(definition.get("lifetime_ms", 0.0))
		if lifetime > 0.0 and tick >= lifetime:
			tick = -1.0
		elif tick >= 0.0 and (bool(definition.get("loop", false)) or lifetime > 0.0):
			var cycle: float = 0.0
			for frame: Dictionary in frames:
				cycle += maxf(1.0, float(frame.get("delay", 0.0)))
			if cycle > 0.0:
				tick = fmod(tick, cycle)
		var index: int = -1
		if tick >= 0.0:
			for i in frames.size():
				tick -= maxf(1.0, float(frames[i].get("delay", 0.0)))
				if tick < 0.0:
					index = i
					break
		sprite.visible = false
		track.index = index
		if index < 0:
			continue
		# 出生时就锁定，前置透明帧也属于投射物生命周期。
		if bool(definition.get("detached", false)):
			if not track.has("origin"):
				var group: String = str(definition.get("group", str(definition.start_ms)))
				if not _origins.has(group):
					_origins[group] = {"position": global_position, "flip_h": animator.flip_h}
				track.origin = _origins[group].position
				track.flip_h = _origins[group].flip_h
			sprite.global_position = Vector2(track.origin)
		var frame: Dictionary = frames[index]
		var img: String = str(frame.get("img", ""))
		if img.is_empty():
			continue
		var source_index: int = int(frame.get("index", 0))
		var blend: int = int(frame.get("blend", 0))
		var data: Dictionary = _frame_texture(img, source_index, blend)
		var texture: Texture2D = data.get("texture")
		if texture == null or texture.get_width() <= 1 or texture.get_height() <= 1:
			continue
		var xy: Array = definition.get("anchor_override", frame.get("pos", [0, 0]))
		var rate_data: Array = frame.get("rate", [1.0, 1.0])
		var rate: Vector2 = Vector2(float(rate_data[0]), float(rate_data[1]))
		var rgba: Array = frame.get("rgba", [255, 255, 255, 255])
		var rotation_angle := float(frame.get("rotation", 0))
		var pos := Vector2(float(xy[0]), float(xy[1]))
		var interpolate := bool(frame.get("interpolate", false))
		# 暴风式地阵是同一张图的两个控制点，按相邻帧的缩放和颜色过渡。
		if (interpolate or definition.get("interpolate_tint_scale", false)) and index + 1 < frames.size():
			var next: Dictionary = frames[index + 1]
			var weight := clampf(1.0 + tick / maxf(1.0, float(frame.delay)), 0.0, 1.0)
			if interpolate:
				pos = pos.lerp(Vector2(next.pos[0], next.pos[1]), weight)
				rotation_angle = lerp_angle(rotation_angle, float(next.rotation), weight)
			rate = rate.lerp(Vector2(next.rate[0], next.rate[1]), weight)
			rgba = rgba.duplicate()
			for channel in 4:
				rgba[channel] = lerpf(float(rgba[channel]), float(next.rgba[channel]), weight)
		var center: Vector2 = (pos + Vector2(data.crop) + texture.get_size() * 0.5 - k) * rate
		if definition.get("rotate_about_origin", false):
			# 怖拉修四片共用地面原点。只转纹理自身会让上下颚在破水时分开。
			rotation_angle = -rotation_angle
			center = center.rotated(rotation_angle)
		var offset_data: Array = definition.get("offset", [0, 0])
		center += Vector2(float(offset_data[0]), float(offset_data[1]))
		if str(definition.get("attachment", "")) == "buff_head":
			center += player.buff_head_effect_offset()
		var flip_h: bool = bool(definition.get("flip_h_override", animator.flip_h))
		if bool(definition.get("detached", false)):
			flip_h = bool(track.flip_h)
			var travel: Array = definition.get("travel", [0, 0])
			var travel_age: float = time_ms - float(definition.get("motion_start_ms", definition.start_ms))
			center += Vector2(float(travel[0]), float(travel[1])) * clampf(travel_age / maxf(lifetime, 1.0), 0.0, 1.0)
			var motion: Dictionary = definition.get("motion", {})
			if not motion.is_empty():
				var seconds: float = maxf(0.0, travel_age / 1000.0)
				var velocity: Array = motion.get("velocity", [0.0, 0.0])
				var acceleration: Array = motion.get("acceleration", [0.0, 0.0])
				var x_time: float = minf(seconds, float(motion.get("stop_x_ms", INF)) / 1000.0)
				center += Vector2(float(velocity[0]) * x_time + 0.5 * float(acceleration[0]) * x_time * x_time,
					float(velocity[1]) * seconds + 0.5 * float(acceleration[1]) * seconds * seconds)
		var flip: int = int(frame.get("flip", 0))
		sprite.texture = texture
		sprite.flip_h = (flip_h != (rate.x < 0.0)) != (flip in [1, 3])
		sprite.flip_v = (rate.y < 0.0) != (flip in [2, 3])
		sprite.scale = rate.abs()
		sprite.position = Vector2(-center.x if flip_h else center.x, center.y)
		if track.has("origin"):
			sprite.global_position = Vector2(track.origin) + sprite.position
		sprite.rotation = rotation_angle * (-1.0 if flip_h else 1.0)
		var alpha: float = float(rgba[3])
		var curve: Array = definition.get("alpha_curve", [])
		if not curve.is_empty():
			# 程序控制的对象透明度独立于ANI颜色和循环帧，使用对象年龄，不能随取模重现。
			var value: float = float(curve.back()[1])
			for i in range(1, curve.size()):
				var previous: Array = curve[i - 1]
				var current: Array = curve[i]
				if age <= float(current[0]):
					var progress: float = clampf((age - float(previous[0])) / maxf(1.0, float(current[0]) - float(previous[0])), 0.0, 1.0)
					value = float(int(lerpf(float(previous[1]), float(current[1]), progress)))
					break
			alpha *= value / 255.0
		sprite.modulate = Color(float(rgba[0]) / 255.0, float(rgba[1]) / 255.0, float(rgba[2]) / 255.0, alpha / 255.0)
		if definition.has("clip_ground_y"):
			if sprite.material == null:
				var water := ShaderMaterial.new()
				water.shader = WATERLINE
				sprite.material = water
			var transform_2d: Transform2D = sprite.transform
			sprite.material.set_shader_parameter("local_y", Vector3(transform_2d.x.y, transform_2d.y.y,
				transform_2d.origin.y - float(definition.clip_ground_y)))
		elif blend == 2:
			if sprite.material == null:
				var material: CanvasItemMaterial = CanvasItemMaterial.new()
				material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				sprite.material = material
		else:
			sprite.material = null
		sprite.visible = true
