class_name TownMap
extends CanvasLayer

## TOWN 场景世界地图
## 按 N 键弹出/关闭，arad_worldmap 19帧按原始坐标拼贴到背景上
## 纯代码，不依赖 tscn

const BG_TEX_PATH := "res://assets/dnf/worldmap/worldmap_background_png/0000.png"
const MAP_DIR := "res://assets/dnf/worldmap/arad_worldmap_png/"
const BG_W := 800.0
const BG_H := 600.0

# 每帧的原始坐标 (x, y, w, h) 从 IMG 索引提取
const FRAME_COORDS: Array[Vector4] = [
	Vector4(151,  23,  482, 443),   # 0
	Vector4(603, 337, 179,  71),   # 1
	Vector4(137, 110, 326, 311),   # 2
	Vector4(363, 193,  92,  59),   # 3
	Vector4(  2, 255, 168, 117),   # 4
	Vector4(652, 165, 142, 196),   # 5
	Vector4(603,  79, 184, 145),   # 6
	Vector4(486,  77, 141,  77),   # 7
	Vector4(393,  31,  95, 123),   # 8
	Vector4(294,  29, 128, 181),   # 9
	Vector4(145,  39, 109, 122),   # 10
	Vector4( 77, 136, 210, 132),   # 11
	Vector4(  1,   9, 110, 219),   # 12
	Vector4( 14, 346, 161, 138),   # 13
	Vector4(151,  23, 546, 503),   # 14
	Vector4(671, 400, 123, 106),   # 15
	Vector4(569, 459, 197, 125),   # 16
	Vector4(212, 416, 181, 131),   # 17
	Vector4(386,  99, 303, 236),   # 18
]

var _dim: ColorRect
var _map_container: Control
var _is_open := false


func _ready() -> void:
	layer = 128
	_build_ui()
	_hide()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_N:
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	if _is_open:
		_hide()
	else:
		_show()


func _show() -> void:
	_is_open = true
	_dim.visible = true
	_map_container.visible = true


func _hide() -> void:
	_is_open = false
	_dim.visible = false
	_map_container.visible = false


func _build_ui() -> void:
	var screen := r.windowSize()

	# 半透明遮罩
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.5)
	_dim.size = screen
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)

	# 地图容器（800x600，居中缩放）
	_map_container = Control.new()
	_map_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var scale := _fit_scale(screen.x, screen.y, BG_W, BG_H)
	_map_container.size = Vector2(BG_W, BG_H) * scale
	_map_container.position = (screen - _map_container.size) / 2
	add_child(_map_container)

	# 背景
	var bg := TextureRect.new()
	bg.texture = load(BG_TEX_PATH) as Texture2D
	bg.size = _map_container.size
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_container.add_child(bg)

	# 各帧按原始坐标拼贴
	for i in FRAME_COORDS.size():
		var c: Vector4 = FRAME_COORDS[i]
		var tex := load(MAP_DIR + "%04d.png" % i) as Texture2D
		if not tex:
			continue

		var piece := TextureRect.new()
		piece.texture = tex
		piece.size = Vector2(c.z, c.w) * scale     # w, h
		piece.position = Vector2(c.x, c.y) * scale  # x, y
		piece.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_map_container.add_child(piece)


static func _fit_scale(sw: float, sh: float, bw: float, bh: float) -> float:
	var sx := sw / bw
	var sy := sh / bh
	return min(sx, sy) * 0.85


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_hide()
