extends Node

## 加载过渡场景
##
## 在场景切换之间显示加载画面，短暂停留后跳转。

const LOAD_TIME := 0.3


static func goto(target: Node, target_id: String) -> void:
	var loading := new()
	loading._target = target
	loading._target_id = target_id
	SceneManager.instance.goto(loading, "loading")


var _target: Node = null
var _target_id: String = ""


func _ready() -> void:
	_build_ui()
	await get_tree().create_timer(LOAD_TIME).timeout
	_finish()


func _build_ui() -> void:
	var screen := r.windowSize()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08)
	bg.size = screen
	add_child(bg)

	# 加载图标 — 居中
	var tex := _make_tex("res://assets/ui/nowloading_png/0000.png")
	if tex:
		tex.size = tex.texture.get_size()
		tex.position = (screen - tex.size) / 2
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)

	# 加载图标 — 右下角
	var tex2 := _make_tex("res://assets/ui/nowloading_png/0003.png")
	if tex2:
		tex2.position = Vector2(screen.x - 190, screen.y - 50)
		tex2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex2)


func _finish() -> void:
	if _target:
		SceneManager.instance.goto(_target, _target_id)


static func _make_tex(path: String) -> TextureRect:
	var img := Image.new()
	if img.load(path) != OK:
		return null
	var tex := TextureRect.new()
	tex.texture = ImageTexture.create_from_image(img)
	tex.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	return tex
