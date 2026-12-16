extends "res://main/player/NativeSkillEffects.gd"
## 角色动作同步层交给装备系统，短帧特效独立播放，不随技能收招清理。
const BASE_PRESET := {"GhostKnight_male": "鬼剑士", "GhostKnight_female": "女鬼剑", "Gunner_female": "枪手"}
var idle_clip: StringName = &""
## 按转职、一觉、二觉取整组。没有单独觉醒层时只换装，继续保留转职层。
const JOBS := {
	"GhostKnight_male": {
		1: ["weaponmaster", "weaponmaster", "weaponmaster+jianshen"],
		2: ["soulbringer", "soulbringer", "darklord"],
		3: ["berserker", "berserker", "berserker+bloodevil"],
		4: ["asura", "asura", "indaratian"],
	},
	"GhostKnight_female": {
		1: ["swordmaster", "swordmaster", "swordmaster_2nd"],
		2: ["vegabond", "vegabond", "vegabond_2nd"],
		3: ["daemonslayer", "daemonslayer", "daemonslayer_2nd"],
		4: ["darktempler", "darktempler", "darktempler_2nd"],
		5: ["blade", "blade", "blade"],
	},
	"Gunner_female": {
		1: ["ranger", "bloodia", "crimsonrose"],
		2: ["launcher", "launcher", "stormtrooper"],
		3: ["mechanic", "mechanic", "mechanic"],
		4: ["spitfire", "spitfire", "freyja"],
	},
}

static func supports(role: String, job: int) -> bool:
	return JOBS.get(role, {}).has(job)

static func compose(role: String, db: Dictionary, job: int, stage: int) -> Dictionary:
	if not supports(role, job):
		return {}
	var parts := str(JOBS[role][job][stage]).split("+")
	var layers := {}
	var effects := {}
	var appearance := {"id": "", "layers": layers, "effects": effects}
	for id: String in parts:
		var item: Dictionary = db.get(id, {})
		layers.merge(item.get("layers", {}))
		effects.merge(item.get("effects", {}))
		if item.has("preview_extent"):
			appearance.preview_extent = item.preview_extent
	# 合成层不写成可穿戴物品，切换武器时也不会把二觉外观存进时装预设。
	return appearance

func refresh(actor: Node2D, effects: Dictionary) -> void:
	stop()
	idle_clip = &""
	if effects.is_empty():
		return
	follow_owner_clock = false
	var definitions: Array[Dictionary] = []
	var center: Vector2 = actor.get("_body_ref_center")
	for id: String in effects:
		var spec: Dictionary = effects[id]
		var img := str(spec.img)
		if spec.has("frames"):
			# 90us 的 SwordMaster2nd_Rest.ani.als 从第 0 帧挂载整条特效，包含前后空帧。
			var when := str(spec.get("when", ""))
			var sync_clip := StringName(spec.get("idle_clip", ""))
			if sync_clip != &"":
				idle_clip = sync_clip
			elif when == "rest":
				sync_clip = &"Rest"
			# 转职 ANI 坐标以脚底为原点；机械助手在角色后上方的挂点为工程映射。
			var frames: Array = spec.frames.duplicate(true)
			for frame: Dictionary in frames:
				if frame.has("index"):
					frame.img = img
			var offset := [-45, -110] if id.begins_with("mechanic") else [0, 0]
			definitions.append({"frames": frames, "layer": spec.layer, "offset": offset,
				"loop": sync_clip == &"", "when": when, "ani": spec.ani, "sync_clip": sync_clip})
			continue
		if id == "soulbringer":
			_append_ghost(definitions, img)
			continue
		var source := DnfRuntimeAssets.img_frames_by_path(img, str(actor.get("_char_name")))
		if source.is_empty():
			push_warning("职业特效缺少素材：" + img)
			continue
		if spec.has("when"):
			# 尚未接入配套 ANI 的独立 IMG 按原画布中心作工程映射。
			var sequence: Array[Dictionary] = []
			var height := float(spec.get("anchor_height", 56))
			for i in source.size():
				var meta: Dictionary = source[i]
				var xy := [-float(meta.canvas_w) * 0.5, -float(meta.canvas_h) * 0.5 - height]
				sequence.append({"img": img, "index": i, "blend": spec.blend, "delay": spec.delay, "pos": xy})
			definitions.append({"frames": sequence, "layer": spec.layer, "loop": true, "when": spec.when})
			continue
		# 二觉 IMG 没有配套 ANI。工程映射：剑神四轨以最长轨为一轮，短轨留空；
		# 黑暗君主三轨同拍，位置使用 Stay 身体的原始画布中心。
		var sword := id.begins_with("jianshen_")
		var frames: Array[Dictionary] = []
		for i in source.size():
			frames.append({"img": img, "index": i, "blend": spec.blend, "delay": 60 if sword else 100})
		if sword and source.size() < 38:
			frames.append({"delay": (38 - source.size()) * 60})
		definitions.append({"frames": frames, "layer": spec.layer, "loop": true,
			"object_space": true, "offset": [-center.x, -center.y]})
	play_tracks(actor, definitions)
	# 同 z 的后景排到身体前绘制，换装重排过 Equipment 后也要恢复。
	if is_instance_valid(_rear_root):
		_rear_root.get_parent().move_child(_rear_root, 0)

func update_at(time_ms: float) -> void:
	if not is_instance_valid(player):
		return
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	var animation := sprite.animation
	var clip_ms := 0.0
	if animation == &"Rest" or animation == idle_clip:
		var delays: Array = player.get("_anim_clips_data").get(animation, {}).get("delay", [])
		if sprite.frame < delays.size():
			for i in sprite.frame:
				clip_ms += float(delays[i])
			clip_ms += float(delays[sprite.frame]) * sprite.frame_progress
	for track: Dictionary in tracks:
		var sync_clip: StringName = track.definition.get("sync_clip", &"")
		if sync_clip != &"":
			track.definition.start_ms = time_ms - clip_ms if animation == sync_clip else time_ms + 1.0
	super.update_at(time_ms)
	var moving := animation in [&"Move", &"Dash"]
	for track: Dictionary in tracks:
		match track.definition.get("when", ""):
			"stay": track.sprite.visible = track.sprite.visible and animation in [&"Stay", &"Rest"]
			"move": track.sprite.visible = track.sprite.visible and moving
			"idle": track.sprite.visible = track.sprite.visible and not moving

## I/M 共用当前轨道的时钟；预览恒朝右，普通 Canvas 绘制需要带透明度的原帧。
func append_preview_layers(layers: Array[Dictionary]) -> void:
	var center: Vector2 = player.get("_body_ref_center")
	for track: Dictionary in tracks:
		var sprite: Sprite2D = track.sprite
		if not sprite.visible or track.index < 0:
			continue
		var frame: Dictionary = track.definition.frames[track.index]
		var tex := _preview_texture(frame)
		if tex == null:
			continue
		var offset := sprite.position
		if sprite.flip_h:
			offset.x = -offset.x
		var size := tex.get_size() * sprite.scale
		layers.append({"texture": tex, "position": center + offset - size * 0.5, "size": size,
			"color": sprite.modulate, "z": sprite.z_index, "order": -1})

## 面板按普通透明度叠图。以最亮通道估算加色帧的覆盖率，避免剑帝火光的黑底遮住人物。
func _preview_texture(frame: Dictionary) -> Texture2D:
	var img: String = frame.img
	var index := int(frame.get("index", 0))
	if int(frame.get("blend", 0)) != 2:
		return _frame_texture(img, index, 0).get("texture")
	var key := "%s|%d|preview" % [img, index]
	if _cache.has(key):
		return _cache[key].texture
	var source := DnfRuntimeAssets.img_frames_by_path(img, str(player.get("_char_name")))
	if index < 0 or index >= source.size():
		return null
	var image: Image = source[index].get("image")
	if image == null:
		return null
	var pixels := image.get_data()
	var luminance := bool(source[index].get("luminance_alpha", false))
	for i in range(0, pixels.size(), 4):
		var peak := maxi(pixels[i], maxi(pixels[i + 1], pixels[i + 2]))
		pixels[i + 3] = peak if luminance else roundi(peak * pixels[i + 3] / 255.0)
		if peak > 0 and peak < 255:
			for channel in 3:
				pixels[i + channel] = roundi(pixels[i + channel] * 255.0 / peak)
	var preview := Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels)
	var texture := ImageTexture.create_from_image(preview)
	_cache[key] = {"texture": texture}
	if _cache.size() > MAX_TEXTURES:
		_cache.erase(_cache.keys()[0])
	return texture

func _append_ghost(definitions: Array[Dictionary], img: String) -> void:
	# soulbringer1/2.ani 的原始缩放、位置、颜色和帧延迟。左右挂点为工程映射。
	var fade := {"img": img, "pos": [-7, -65], "delay": 500, "rate": [0.2, 0.05], "rgba": [255, 255, 255, 0]}
	var peak := {"img": img, "pos": [-7, -65], "delay": 500, "rate": [0.6, 0.6], "rgba": [255, 255, 255, 255]}
	var glow := {"img": img, "pos": [-7, -65], "delay": 500, "rate": [0.4, 0.2], "rgba": [60, 0, 255, 255], "blend": 2}
	var wide := glow.duplicate()
	wide.rate = [1.0, 0.8]
	definitions.append({"frames": [fade, peak, fade], "layer": 10000, "loop": true,
		"object_space": true, "interpolate_tint_scale": true, "offset": [19, 0]})
	definitions.append({"frames": [glow, wide], "layer": 9999, "loop": true,
		"object_space": true, "interpolate_tint_scale": true, "offset": [-21, 0]})
