extends Node2D
## 原始ANI逐帧IMG/裁切/IMAGE POS/缩放。炮焰是独立定点对象，不跟着子弹飞。
var prepared: Array = []
var facing: float = 1.0
var hold_last: bool = false
var age_ms: float = 0.0
var frame_index: int = 0
var sprite: Sprite2D

static func prepare(frames: Array) -> Array:
	var result: Array = []
	for frame: Dictionary in frames:
		var entry: Dictionary = frame.duplicate(true)
		entry.texture = null
		entry.crop = Vector2.ZERO
		if not str(frame.img).is_empty():
			var source: Array = DnfRuntimeAssets.img_frames_by_path(str(frame.img), "Gunner_female")
			var info: Dictionary = source[int(frame.index)]
			entry.texture = DnfRuntimeAssets.img_frame_texture(str(frame.img), int(frame.index), "Gunner_female")
			entry.crop = Vector2(float(info.x), float(info.y))
		result.append(entry)
	return result

func _ready() -> void:
	sprite = Sprite2D.new()
	sprite.z_index = 300
	add_child(sprite)
	advance(0.0)

func _process(delta: float) -> void:
	advance(delta)

func advance(seconds: float) -> void:
	age_ms += seconds * 1000.0
	var remaining: float = age_ms
	frame_index = prepared.size() - 1
	for i in prepared.size():
		remaining -= float(prepared[i].delay)
		if remaining < 0.0:
			frame_index = i
			break
	if remaining >= 0.0 and not hold_last:
		queue_free()
		return
	if frame_index < 0 or not is_instance_valid(sprite):
		return
	var frame: Dictionary = prepared[frame_index]
	var texture: Texture2D = frame.texture
	sprite.visible = texture != null
	if texture == null:
		return
	var rate := Vector2(float(frame.rate[0]), float(frame.rate[1]))
	var center: Vector2 = (Vector2(float(frame.pos[0]), float(frame.pos[1])) + Vector2(frame.crop) + texture.get_size() * 0.5) * rate
	sprite.texture = texture
	sprite.position = Vector2(center.x * facing, center.y)
	sprite.flip_h = (facing < 0.0) != (rate.x < 0.0)
	sprite.flip_v = rate.y < 0.0
	sprite.scale = rate.abs()
	sprite.rotation = float(frame.rotation) * facing
	var rgba: Array = frame.rgba
	sprite.modulate = Color(float(rgba[0])/255.0, float(rgba[1])/255.0, float(rgba[2])/255.0, float(rgba[3])/255.0)
