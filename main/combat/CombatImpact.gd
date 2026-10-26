class_name CombatImpact extends Node2D
## 原生公共命中ANI；只消费真实接受的命中快照，不发伤害/声音/顿帧。
const CONFIG := "res://config/combat_impact.json"
static var _data: Dictionary = {}
static var _textures: Dictionary = {}
static var _prepared := false
var layers: Array[Dictionary] = []
var elapsed_ms := 0.0
var facing := 1.0
var custom_rotation := 0.0
var follow_target: WeakRef
var _target_offset := Vector2.ZERO

static func data() -> Dictionary:
	if _data.is_empty(): _data = ConfigStore.read_dict(CONFIG)
	return _data

static func prepare() -> void:
	if _prepared: return
	_prepared = true
	for clip: Dictionary in data().get("clips", {}).values():
		for frame: Dictionary in clip.frames:
			texture_for(frame)

static func texture_for(frame: Dictionary) -> Dictionary:
	var img := str(frame.get("img", ""))
	if img.is_empty(): return {}
	var key := "%s:%d:%d" % [img, int(frame.index), int(frame.blend)]
	if _textures.has(key): return _textures[key]
	var frames := DnfRuntimeAssets.img_frames_by_path(img, "HitFX")
	var index := int(frame.index)
	if index < 0 or index >= frames.size():
		push_warning("命中特效原帧缺失："+key)
		_textures[key] = {}
		return {}
	var metadata: Dictionary = frames[index]
	var image: Image = metadata.get("image")
	if image == null: return {}
	if int(frame.blend) == 2 and bool(metadata.get("luminance_alpha", false)):
		var bytes := image.get_data()
		for pixel in range(3,bytes.size(),4): bytes[pixel] = 255
		image = Image.create_from_data(image.get_width(),image.get_height(),false,Image.FORMAT_RGBA8,bytes)
	_textures[key] = {"texture":ImageTexture.create_from_image(image), "crop":Vector2(float(metadata.x),float(metadata.y))}
	return _textures[key]

static func select_layers(visual: Dictionary, large: bool, organic: bool) -> Array[String]:
	var result: Array[String] = []
	var size := "large" if large else "small"
	var direction := str(visual.get("direction", ""))
	# ATK+f4是攻击方向，不是+30的物理/魔法类型。
	var variant := int({"[hit lift up]":3,"[hit horizon]":2,"[hit down]":1}.get(direction, 0))
	var material := str(visual.get("material", ""))
	var elements: Array = visual.get("elements", [])
	var has_element := false
	for element: String in ["fire", "water", "dark", "light"]:
		if not elements.has("["+element+" element]"): continue
		has_element = true
		result.append("elementalhiteffect/"+element+"_bg.ani")
		if element in ["water", "dark"]: result.append("elementalhiteffect/"+element+"_glow.ani")
		result.append("elementalhiteffect/"+element+"_normal.ani")
	if not has_element and str(visual.get("attack_type", "")) == "[magic]" and material != "[etc]":
		result.append("elementalhiteffect/none_normal.ani")
	if material == "[blow]": result.append("knock"+size+".ani")
	elif material == "[cut]" and variant > 0: result.append("slash"+size+str(variant)+".ani")
	var custom := str(visual.get("custom_clip", ""))
	if material == "[etc]" and data().get("clips", {}).has(custom): result.append(custom)
	if organic and str(visual.get("blood", "")) == "[blood]":
		if large: result.append("splashbloodlarge.ani")
		elif variant > 0: result.append("splashbloodsmall"+str(4-variant)+".ani")
	return result

static func emit_hit(target: HurtBox, snapshot: Dictionary) -> CombatImpact:
	if not bool(snapshot.get("native", false)) or not is_instance_valid(target) or not target.is_inside_tree(): return null
	var actor := target.get_parent()
	if not actor.is_in_group("enemy"): return null # 当前请求仅怪物/沙包，玩家受击不扩展。
	var organic := bool(actor.get_meta("native_hit_blood", false))
	var selected := select_layers(snapshot.get("visual", {}), randi_range(0,1)==1, organic)
	if selected.is_empty(): return null
	var scene := target.get_tree().current_scene
	if not is_instance_valid(scene) or not scene.is_ancestor_of(target): scene = actor.get_parent()
	if scene == null or scene.is_queued_for_deletion(): return null
	# 有界场景对象，密集攻击不无限堆积；上限是项目资源保护策略。
	var count := 0
	for item: Node in target.get_tree().get_nodes_in_group("combat_impacts"):
		if scene.is_ancestor_of(item): count += 1
	if count >= 64: return null
	var effect := CombatImpact.new()
	scene.add_child(effect)
	effect.top_level = true
	effect.global_position = Vector2(snapshot.get("point", target.global_position))
	effect.facing = float(snapshot.get("facing", 1.0))
	var visual: Dictionary = snapshot.get("visual", {})
	effect.custom_rotation = float(visual.get("custom_rotation", 0.0))
	if bool(visual.get("follow_target", false)):
		effect.follow_target = weakref(target)
		effect._target_offset = target.to_local(effect.global_position)
	effect.start(selected)
	return effect

func start(selected: Array[String]) -> void:
	add_to_group("combat_impacts")
	z_index = 4090
	for name: String in selected:
		var clip: Dictionary = data().get("clips", {}).get(name, {})
		if clip.is_empty(): continue
		var sprite := Sprite2D.new()
		add_child(sprite)
		layers.append({"name":name,"frames":clip.frames,"sprite":sprite,"index":-1})
	update_at(0.0)

func _process(delta: float) -> void:
	# 独立命中对象时钟，不跟随攻方停帧/攻速或下一招的姿态。
	if follow_target != null:
		var target: Node2D = follow_target.get_ref()
		if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion():
			queue_free()
			return
		global_position = target.to_global(_target_offset)
	update_at(elapsed_ms + delta*1000.0)

func update_at(time_ms: float) -> void:
	elapsed_ms = time_ms
	var alive := false
	for layer: Dictionary in layers:
		var remaining := time_ms
		var index := -1
		var frames: Array = layer.frames
		for i in frames.size():
			if remaining < float(frames[i].delay):
				index = i
				break
			remaining -= float(frames[i].delay)
		var sprite: Sprite2D = layer.sprite
		layer.index = index
		sprite.visible = false
		if index < 0: continue
		alive = true
		var frame: Dictionary = frames[index]
		var source := texture_for(frame)
		var texture: Texture2D = source.get("texture")
		if texture == null: continue
		var rate := Vector2(float(frame.rate[0]),float(frame.rate[1]))
		var pos := Vector2(float(frame.pos[0]),float(frame.pos[1]))
		var color := Color(float(frame.rgba[0])/255.0,float(frame.rgba[1])/255.0,float(frame.rgba[2])/255.0,float(frame.rgba[3])/255.0)
		var rotation_value := float(frame.rotation)
		if bool(frame.get("interpolation",false)) and index+1 < frames.size():
			var next: Dictionary = frames[index+1]
			var t := remaining/maxf(1.0,float(frame.delay))
			rate = rate.lerp(Vector2(float(next.rate[0]),float(next.rate[1])),t)
			pos = pos.lerp(Vector2(float(next.pos[0]),float(next.pos[1])),t)
			color = color.lerp(Color(float(next.rgba[0])/255.0,float(next.rgba[1])/255.0,float(next.rgba[2])/255.0,float(next.rgba[3])/255.0),t)
			rotation_value = lerpf(rotation_value,float(next.rotation),t)
		var center := (pos+Vector2(source.crop)+texture.get_size()*0.5)*rate
		if str(layer.name).begins_with("gunner/"):
			center = center.rotated(custom_rotation)
			rotation_value += custom_rotation
		sprite.texture = texture
		sprite.position = Vector2(center.x*facing,center.y)
		sprite.scale = rate.abs()
		sprite.flip_h = (facing<0.0) != ((rate.x<0.0) != (int(frame.flip) in [1,3]))
		sprite.flip_v = (rate.y<0.0) != (int(frame.flip) in [2,3])
		sprite.rotation = rotation_value*facing
		sprite.modulate = color
		if int(frame.blend)==2:
			if sprite.material == null:
				var mat := CanvasItemMaterial.new()
				mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				sprite.material = mat
		else: sprite.material = null
		sprite.visible = true
	if not alive: queue_free()
