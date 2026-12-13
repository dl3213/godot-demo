@tool
extends Control
## 画已加载的 Stay 装备层及职业外观；无额外玩家、碰撞、技能或音频。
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
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	var local_frame := 0
	if animator != null and animator.sprite_frames != null and animator.sprite_frames.has_animation("Stay"):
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
	var index: int = int(seq[local_frame % seq.size()]) if not seq.is_empty() else int(starts.get("Stay", 0)) + local_frame
	var reference: int = int(seq[0]) if not seq.is_empty() else int(starts.get("Stay", 0))
	var layers: Array[Dictionary] = []
	var bounds := Rect2()
	var has_bounds := false
	for part: String in coords:
		if part != "skin" and not config.has(part): continue
		if part == "weapon" and not show_weapon: continue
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
	for layer: Dictionary in layers:
		var tex: Texture2D = layer.texture
		var layer_size: Vector2 = layer.get("size", tex.get_size())
		draw_texture_rect(tex, Rect2(feet + (Vector2(layer.position) - anchor) * zoom, layer_size * zoom), false, layer.get("color", Color.WHITE))
