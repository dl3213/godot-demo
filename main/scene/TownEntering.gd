extends CanvasLayer

## 城镇进城插画共享布局；透明画布边距不参与全屏适配，不修改源素材。
var illustration: Texture2D
var heading: Texture2D


static func show_on(parent: Node, background: Texture2D, title: Texture2D) -> void:
	var scene := load("res://main/scene/TownEntering.tscn") as PackedScene
	var overlay := scene.instantiate() as CanvasLayer
	overlay.illustration = _visible_texture(background)
	overlay.heading = _visible_texture(title)
	parent.add_child(overlay)


static func _visible_texture(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null:
		return texture
	var used := image.get_used_rect()
	if used.size == Vector2i.ZERO or used == Rect2i(Vector2i.ZERO, image.get_size()):
		return texture
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(used)
	return atlas


func _ready() -> void:
	$Screen/Illustration.texture = illustration
	$Screen/Heading.texture = heading
	$Screen.resized.connect(_layout_heading)
	_layout_heading()
	$Screen.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property($Screen, "modulate:a", 1.0, 0.35)
	tween.tween_interval(1.4)
	tween.tween_property($Screen, "modulate:a", 0.0, 0.5)
	tween.tween_callback(queue_free)


func _layout_heading() -> void:
	if heading == null:
		return
	var screen: Vector2 = $Screen.size
	var factor := minf(screen.x / 1067.0, screen.y / 600.0)
	var title_size := heading.get_size() * factor
	$Screen/Heading.size = title_size
	$Screen/Heading.position = Vector2(screen.x * 0.5, screen.y * 0.53) - title_size * 0.5
