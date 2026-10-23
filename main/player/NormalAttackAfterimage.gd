extends Node2D
## 默认取消的旧姿态副本。600ms/1.2→1来自86绘制链；白色轮廓混色为工程映射。
## 先用一次离屏绘制合成装备，避免每层单独染白在衣服边缘产生重叠轮廓。
const DURATION: float = 0.6
const WHITE_FADE: float = 0.45
const SILHOUETTE := preload("res://main/player/NormalAttackAfterimage.gdshader")
var elapsed: float = 0.0
var active: bool = false
var captured_count: int = 0
var _viewport: SubViewport
var _pose: Node2D
var _display: Sprite2D
var _material: ShaderMaterial


func _init() -> void:
	name = "NormalAttackAfterimage"
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_viewport = SubViewport.new()
	_viewport.name = "FrozenPose"
	_viewport.size = Vector2i(512, 512)
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.world_2d = World2D.new()
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(_viewport)
	_pose = Node2D.new()
	_viewport.add_child(_pose)
	_display = Sprite2D.new()
	_display.name = "Silhouette"
	_display.centered = false
	_material = ShaderMaterial.new()
	_material.shader = SILHOUETTE
	_display.material = _material
	add_child(_display)
	visible = false


## sources必须为当前可见装备层，不扫描特效、名字、阴影或判定盒子树。
func capture(render_root: Node2D, sources: Array[Sprite2D]) -> void:
	clear()
	var bounds: Rect2
	var entries: Array[Dictionary] = []
	var inverse: Transform2D = render_root.global_transform.affine_inverse()
	for source: Sprite2D in sources:
		if not is_instance_valid(source) or not source.is_visible_in_tree() or source.texture == null:
			continue
		var local: Transform2D = inverse * source.global_transform
		var rect: Rect2 = local * source.get_rect()
		bounds = rect if entries.is_empty() else bounds.merge(rect)
		entries.append({"source": source, "transform": local})
	if entries.is_empty():
		return
	# 留出一像素边界；按当前真实纹理范围取整，不裁掉长武器。
	var top_left: Vector2 = bounds.position.floor() - Vector2.ONE
	var bottom_right: Vector2 = bounds.end.ceil() + Vector2.ONE
	bounds = Rect2(top_left, bottom_right - top_left)
	_viewport.size = Vector2i(bounds.size)
	_pose.position = -bounds.position
	var lowest_z: int = 4096
	for entry: Dictionary in entries:
		var source: Sprite2D = entry.source
		var copy: Sprite2D = Sprite2D.new()
		# 复用已解码的纹理，取消瞬间没有NPK读取、像素回读或重新播放动画。
		copy.texture = source.texture
		copy.centered = source.centered
		copy.offset = source.offset
		copy.flip_h = source.flip_h
		copy.flip_v = source.flip_v
		copy.hframes = source.hframes
		copy.vframes = source.vframes
		copy.frame = source.frame
		copy.region_enabled = source.region_enabled
		copy.region_rect = source.region_rect
		copy.region_filter_clip_enabled = source.region_filter_clip_enabled
		copy.transform = entry.transform
		copy.modulate = source.modulate
		copy.self_modulate = source.self_modulate
		copy.z_index = source.z_index
		lowest_z = mini(lowest_z, source.z_index)
		_pose.add_child(copy)
	# 相同最低装备z，放Equipment首节点，在地板上且在新动作身体后面。
	z_index = lowest_z
	_display.texture = _viewport.get_texture()
	_display.position = bounds.position
	captured_count = entries.size()
	elapsed = 0.0
	active = true
	visible = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_apply_time()


func advance(delta: float) -> void:
	if not active:
		return
	elapsed += maxf(delta, 0.0)
	if elapsed >= DURATION - 0.0000001:
		clear()
		return
	_apply_time()


func _apply_time() -> void:
	scale = Vector2.ONE * lerpf(1.2, 1.0, clampf(elapsed / DURATION, 0.0, 1.0))
	var grey: int = int(lerpf(255.0, 128.0, clampf(elapsed / DURATION, 0.0, 1.0)))
	var alpha: int = int(lerpf(255.0, 0.0, clampf(elapsed / WHITE_FADE, 0.0, 1.0)))
	_material.set_shader_parameter("tone", float(grey) / 255.0)
	_material.set_shader_parameter("opacity", float(alpha) / 255.0)


func clear() -> void:
	active = false
	visible = false
	captured_count = 0
	_display.texture = null
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for child: Node in _pose.get_children():
		_pose.remove_child(child)
		child.queue_free()
