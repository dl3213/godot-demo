extends Node

##

const LOAD_TIME := 0.3
## 副本 loading 背景模式停留时长（原版进副本插画至少整屏展示）
const BG_LOAD_TIME := 1.0


## 副本进入 loading：全屏副本插画背景（按副本区分，dungeons.json loading_bg）
static func goto_with_bg(target: Node, target_id: String, bg_path: String) -> void:
	var loading := new()
	loading._target = target
	loading._target_id = target_id
	loading._bg_path = bg_path
	SceneManager.goto(loading, "loading")


static func goto(target: Node, target_id: String) -> void:
	var loading := new()
	loading._target = target
	loading._target_id = target_id
	SceneManager.goto(loading, "loading")


var _target: Node = null
var _target_id: String = ""
## 副本 loading 背景图（空串走原 nowloading 样式）
var _bg_path := ""


func _ready() -> void:
	_build_ui()
	var wait := BG_LOAD_TIME if _bg_path != "" else LOAD_TIME
	await get_tree().create_timer(wait).timeout
	_finish()


func _build_ui() -> void:
	var screen := r.windowSize()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08)
	bg.size = screen
	add_child(bg)

	if _bg_path != "":
		# 副本插画全屏铺满（800×600 → 窗口）
		var tex := _make_tex(_bg_path)
		if tex:
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_SCALE
			tex.size = screen
			tex.position = Vector2.ZERO
			tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(tex)
			return

	var tex := _make_tex("res://assets/ui/nowloading_png/0000.png")
	if tex:
		tex.size = tex.texture.get_size()
		tex.position = (screen - tex.size) / 2
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)

	var tex2 := _make_tex("res://assets/ui/nowloading_png/0003.png")
	if tex2:
		tex2.position = Vector2(screen.x - 190, screen.y - 50)
		tex2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex2)


func _finish() -> void:
	if _target:
		SceneManager.goto(_target, _target_id)


static func _make_tex(path: String) -> TextureRect:
	var img := Image.new()
	if img.load(path) != OK:
		return null
	var tex := TextureRect.new()
	tex.texture = ImageTexture.create_from_image(img)
	tex.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	return tex
