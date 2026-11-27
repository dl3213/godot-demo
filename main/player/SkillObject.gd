extends Node2D
## 独立对象层 v1（2026-11-21）：把原生特效轨道从施法者身上"摘下来"，按世界坐标播放。
##
## 只负责**视觉与时钟**：地面法阵、墓碑、召唤阵这类"放下就不该跟着人走"的层。
## 碰撞/伤害仍走 HitBox（MaleSkillObject）那套，未在本层接。
## 播放规则是 NativeSkillEffects 的子集：start_ms / delay / IMG 帧 / 裁剪偏移 / rate / flip / rgba / blend；
## 不含 alpha_curve、travel/motion、loop、逐帧 rotation。

var player: Node2D
var tracks: Array[Dictionary] = []
var elapsed_ms: float = 0.0
var life_ms: float = 0.0
var _items: Array[Dictionary] = []
var _char: String = ""
var _crop_cache: Dictionary = {}

func setup(owner_player: Node2D, definitions: Array, point: Vector2, facing: float) -> void:
	player = owner_player
	_char = str(owner_player.get("_char_name"))
	top_level = true
	global_position = point
	scale.x = facing
	z_index = 3000
	for definition: Dictionary in definitions:
		if not definition.has("ani") or not definition.has("frames"):
			continue
		var frames: Array = definition.get("frames", [])
		var duration: float = 0.0
		for frame: Dictionary in frames:
			duration += maxf(1.0, float(frame.get("delay", 1.0)))
		var start: float = float(definition.get("start_ms", 0.0))
		var sprite := Sprite2D.new()
		sprite.centered = true
		add_child(sprite)
		_items.append({"sprite": sprite, "definition": definition.duplicate(true), "start_ms": start})
		tracks.append(definition)
		life_ms = maxf(life_ms, start + duration)
	set_process(true)
	update_at(0.0)

func _process(delta: float) -> void:
	update_at(elapsed_ms + delta * 1000.0)

func update_at(time_ms: float) -> void:
	elapsed_ms = time_ms
	for item: Dictionary in _items:
		var definition: Dictionary = item.definition
		var sprite: Sprite2D = item.sprite
		var tick: float = time_ms - float(item.start_ms)
		if tick < 0.0:
			sprite.visible = false
			continue
		var frames: Array = definition.get("frames", [])
		var index: int = -1
		for i in frames.size():
			tick -= maxf(1.0, float(frames[i].get("delay", 1.0)))
			if tick < 0.0:
				index = i
				break
		if index < 0:
			sprite.visible = false
			continue
		var frame: Dictionary = frames[index]
		var img: String = str(frame.get("img", ""))
		if img.is_empty():
			sprite.visible = false
			continue
		var source_index: int = int(frame.get("index", 0))
		var texture: Texture2D = DnfRuntimeAssets.img_frame_texture(img, source_index, _char)
		if texture == null:
			sprite.visible = false
			continue
		var crop: Vector2 = _crop_of(img, source_index)
		var rate_data: Array = frame.get("rate", [1.0, 1.0])
		var rate := Vector2(float(rate_data[0]), float(rate_data[1]))
		var position_data: Array = frame.get("pos", [0, 0])
		var offset_data: Array = definition.get("offset", [0, 0])
		var center: Vector2 = Vector2(float(position_data[0]), float(position_data[1])) + crop \
			+ texture.get_size() * 0.5 + Vector2(float(offset_data[0]), float(offset_data[1]))
		sprite.texture = texture
		sprite.scale = rate.abs()
		sprite.flip_h = rate.x < 0.0
		sprite.flip_v = rate.y < 0.0
		sprite.position = center
		var rgba: Array = frame.get("rgba", [255, 255, 255, 255])
		sprite.modulate = Color(float(rgba[0]) / 255.0, float(rgba[1]) / 255.0,
			float(rgba[2]) / 255.0, float(rgba[3]) / 255.0)
		if int(frame.get("blend", 0)) == 2:
			if sprite.material == null:
				var material := CanvasItemMaterial.new()
				material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				sprite.material = material
		else:
			sprite.material = null
		sprite.visible = true
	if elapsed_ms >= life_ms:
		set_process(false)
		queue_free()

## IMG 帧在画布里的左上角偏移（与 NativeSkillEffects 的 crop 同义），按 IMG+帧号缓存。
func _crop_of(img: String, index: int) -> Vector2:
	var key := "%s|%d" % [img, index]
	if _crop_cache.has(key):
		return _crop_cache[key]
	var crop := Vector2.ZERO
	var frames: Array = DnfRuntimeAssets.img_frames_by_path(img, _char)
	if index >= 0 and index < frames.size():
		var metadata: Dictionary = frames[index]
		crop = Vector2(float(metadata.get("x", 0)), float(metadata.get("y", 0)))
	_crop_cache[key] = crop
	return crop
