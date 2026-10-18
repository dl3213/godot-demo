extends Node2D
## 播放原生ANI/ALS导出的时间轴。保留空帧、多IMG、逐帧位置/镜像/缩放及延迟。
var player: Node2D
var tracks: Array[Dictionary] = []
var elapsed_ms: float = 0.0
var _cache: Dictionary = {}
var _clock_speed: float = 1.0
var _audio: Array[Dictionary] = []
var _origins: Dictionary = {}
var _skill_id: String = ""
var _rear_root: Node2D
const MAX_TEXTURES: int = 512

func play_tracks(owner_player: Node2D, definitions: Array, append: bool = false, audio: Array = []) -> void:
	if not append:
		stop()
		elapsed_ms = 0.0
	player = owner_player
	var skill: SkillData = player.get("current_skill_data")
	_skill_id = skill.skill_id if skill != null else ""
	_clock_speed = float(player.get("_anim_speed_normal"))
	for event: Dictionary in audio:
		_audio.append({"id": event.id, "time_ms": float(event.time_ms) + elapsed_ms, "played": false})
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
		if timed.has("motion_start_ms"):
			timed.motion_start_ms = float(timed.motion_start_ms) + elapsed_ms
		tracks.append({"definition": timed, "sprite": sprite, "index": -1, "anchor": Vector2(player.get("_fx_dnf_k"))})
	var rear_sprites: Array[Node] = _rear_root.get_children()
	rear_sprites.sort_custom(func(a: Node, b: Node) -> bool: return int(a.get_meta("native_layer")) < int(b.get_meta("native_layer")))
	for i in rear_sprites.size():
		_rear_root.move_child(rear_sprites[i], i)
	set_process(not tracks.is_empty())
	update_at(elapsed_ms)

func stop() -> void:
	set_process(false)
	for track: Dictionary in tracks:
		var sprite: Sprite2D = track.sprite
		sprite.get_parent().remove_child(sprite)
		sprite.queue_free()
	tracks.clear()
	_audio.clear()
	_origins.clear()

func _exit_tree() -> void:
	if is_instance_valid(_rear_root):
		_rear_root.queue_free()

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		stop()
		return
	# 与本体共用当前速率，中途buff变化不重置elapsed、不使用施放瞬间的旧倍率。
	_clock_speed = float(player.get("_anim_speed_normal"))
	# 蓄力hold只停身体，循环蓄力特效仍推进；hit stop才冻结整个技能时钟。
	update_at(elapsed_ms + delta * 1000.0 * _clock_speed * float(player.call("_hitstop_scale")))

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
			if skill != null and skill.skill_id == _skill_id:
				player.call("_emit_skill_audio_id", str(event.id))
	for track: Dictionary in tracks:
		var k: Vector2 = track.anchor
		var sprite: Sprite2D = track.sprite
		var definition: Dictionary = track.definition
		var tick: float = time_ms - float(definition.get("start_ms", 0.0))
		var frames: Array = definition.get("frames", [])
		var age: float = tick
		var lifetime: float = float(definition.get("lifetime_ms", 0.0))
		if tick >= 0.0 and (bool(definition.get("loop", false)) or (lifetime > 0.0 and tick < lifetime)):
			var cycle: float = 0.0
			for frame: Dictionary in frames:
				cycle += maxf(1.0, float(frame.get("delay", 0.0)))
			if cycle > 0.0:
				tick = fmod(tick, cycle)
		elif lifetime > 0.0 and tick >= lifetime:
			tick = -1.0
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
		var key: String = "%s|%d|%d" % [img, source_index, blend]
		if not _cache.has(key):
			var source: Array = DnfRuntimeAssets.img_frames_by_path(img, str(player.get("_char_name")))
			if source_index >= 0 and source_index < source.size():
				var metadata: Dictionary = source[source_index]
				var image: Image = metadata.get("image")
				# 原生LINEARDODGE黑底帧直接做RGB加法；亮度alpha只用于普通混合兼容，不能再乘一次。
				if image != null and blend == 2 and bool(metadata.get("luminance_alpha", false)):
					var pixels: PackedByteArray = image.get_data()
					for pixel in range(3, pixels.size(), 4):
						pixels[pixel] = 255
					image = Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels)
				_cache[key] = {"texture": ImageTexture.create_from_image(image) if image != null else null,
					"crop": Vector2(float(metadata.x), float(metadata.y))}
			else:
				push_warning("原生技能特效缺帧：%s #%d" % [img, source_index])
				_cache[key] = {"texture": null}
			while _cache.size() > MAX_TEXTURES:
				_cache.erase(_cache.keys()[0])
		var data: Dictionary = _cache[key]
		var texture: Texture2D = data.get("texture")
		if texture == null or texture.get_width() <= 1 or texture.get_height() <= 1:
			continue
		var xy: Array = definition.get("anchor_override", frame.get("pos", [0, 0]))
		var rate_data: Array = frame.get("rate", [1.0, 1.0])
		var rate: Vector2 = Vector2(float(rate_data[0]), float(rate_data[1]))
		var center: Vector2 = (Vector2(float(xy[0]), float(xy[1])) + Vector2(data.crop) + texture.get_size() * 0.5 - k) * rate
		var offset_data: Array = definition.get("offset", [0, 0])
		center += Vector2(float(offset_data[0]), float(offset_data[1]))
		var flip_h: bool = animator.flip_h
		if bool(definition.get("detached", false)):
			flip_h = bool(track.flip_h)
			var travel: Array = definition.get("travel", [0, 0])
			var travel_age: float = time_ms - float(definition.get("motion_start_ms", definition.start_ms))
			center += Vector2(float(travel[0]), float(travel[1])) * clampf(travel_age / maxf(lifetime, 1.0), 0.0, 1.0)
		var flip: int = int(frame.get("flip", 0))
		sprite.texture = texture
		sprite.flip_h = (flip_h != (rate.x < 0.0)) != (flip in [1, 3])
		sprite.flip_v = (rate.y < 0.0) != (flip in [2, 3])
		sprite.scale = rate.abs()
		sprite.position = Vector2(-center.x if flip_h else center.x, center.y)
		if track.has("origin"):
			sprite.global_position = Vector2(track.origin) + sprite.position
		sprite.rotation = float(frame.get("rotation", 0)) * (-1.0 if flip_h else 1.0)
		var rgba: Array = frame.get("rgba", [255, 255, 255, 255])
		sprite.modulate = Color(float(rgba[0]) / 255.0, float(rgba[1]) / 255.0, float(rgba[2]) / 255.0, float(rgba[3]) / 255.0)
		if blend == 2:
			if sprite.material == null:
				var material: CanvasItemMaterial = CanvasItemMaterial.new()
				material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				sprite.material = material
		else:
			sprite.material = null
		sprite.visible = true
