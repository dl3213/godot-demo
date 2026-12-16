@tool
extends Control
## 共用玩家的转职待机帧和特效，其他动作期间独立播放 Stay。无额外玩家、碰撞、技能或音频。
var player: Node = null
var show_fashion := true
var show_weapon := true
var _time := 0.0

func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not is_visible_in_tree(): return
	_time += delta
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(player): return
	var coords: Dictionary = player.get("_equip_layer_coords")
	var textures: Dictionary = player.get("_equip_layer_textures")
	var config: Dictionary = player.get("_equipment_config")
	var sequences: Dictionary = player.get("anim_frame_seq")
	var starts: Dictionary = player.get("anim_start_frames")
	var seq: Array = sequences.get("Stay", [])
	var reference: int = int(seq[0]) if not seq.is_empty() else int(starts.get("Stay", 0))
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	var local_frame := 0
	var idle: StringName = player.job_idle_animation() if show_fashion and player.has_method("job_idle_animation") else &""
	var hide_weapon := false
	if idle != &"":
		seq = sequences.get(idle, [])
		local_frame = animator.frame
		hide_weapon = player.is_weapon_hidden_at(player.get("_anim_clips_data").get(idle, {}), local_frame)
	elif animator != null and animator.sprite_frames != null and animator.sprite_frames.has_animation("Stay"):
		var frames := animator.sprite_frames
		var count := frames.get_frame_count("Stay")
		var duration := 0.0
		for i in count: duration += frames.get_frame_duration("Stay", i) / maxf(frames.get_animation_speed("Stay"), 0.01)
		var tick := fmod(_time, maxf(duration, 0.01))
		for i in count:
			tick -= frames.get_frame_duration("Stay", i) / maxf(frames.get_animation_speed("Stay"), 0.01)
			if tick <= 0.0:
				local_frame = i
				break
	var start := int(starts.get(idle if idle != &"" else &"Stay", 0))
	var index: int = int(seq[local_frame % seq.size()]) if not seq.is_empty() else start + local_frame
	var layers: Array[Dictionary] = []
	var bounds := Rect2()
	var has_bounds := false
	for part: String in coords:
		if part != "skin" and not config.has(part): continue
		if part == "weapon" and (not show_weapon or hide_weapon): continue
		if part not in ["skin", "weapon"] and not show_fashion: continue
		var part_coords: Dictionary = coords[part]
		for layer: String in part_coords:
			var sequence: Array = part_coords[layer]
			if reference >= sequence.size() or index >= sequence.size(): continue
			var origin: Dictionary = sequence[reference]
			if part not in ["weapon", "growtype"] and int(origin.get("w", 0)) > 1:
				var rectangle := Rect2(float(origin.x), float(origin.y), float(origin.w), float(origin.h))
				bounds = bounds.merge(rectangle) if has_bounds else rectangle
				has_bounds = true
			var tex: Texture2D = textures.get(part, {}).get(layer, {}).get(index)
			if tex == null: continue
			var frame: Dictionary = sequence[index]
			var z := int(config.get(part, {}).get("layers", {}).get(layer, {}).get("layer_variation", 0))
			var order: int = player.EQUIP_RENDER_ORDER.find(part)
			layers.append({"texture": tex, "position": Vector2(float(frame.x), float(frame.y)), "z": z, "order": order})
	if not has_bounds: return
	if show_fashion and player.has_method("append_job_preview_layers"):
		player.call("append_job_preview_layers", layers)
	layers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.z) < int(b.z) if int(a.z) != int(b.z) else int(a.order) < int(b.order))
	var zoom := minf(1.0, minf((size.x - 6.0) / maxf(bounds.size.x, 1.0), (size.y - 6.0) / maxf(bounds.size.y, 1.0)))
	var anchor := Vector2(bounds.get_center().x, bounds.end.y)
	var feet := Vector2(size.x * 0.5, size.y - 3.0)
	# 工程映射：按整套待机动作预留左宽、右宽、上高。固定缩放和脚底，避免剑尖被裁或随帧缩放。
	var extent: Array = config.get("growtype", {}).get("preview_extent", [])
	if show_fashion and extent.size() == 3:
		zoom = minf(zoom, minf((size.x - 6.0) / (extent[0] + extent[1]), (size.y - 6.0) / extent[2]))
		feet.x = clampf(feet.x, 3.0 + extent[0] * zoom, size.x - 3.0 - extent[1] * zoom)
	for layer: Dictionary in layers:
		var tex: Texture2D = layer.texture
		var layer_size: Vector2 = layer.get("size", tex.get_size())
		draw_texture_rect(tex, Rect2(feet + (Vector2(layer.position) - anchor) * zoom, layer_size * zoom), false, layer.get("color", Color.WHITE))
