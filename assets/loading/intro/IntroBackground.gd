extends CanvasLayer
##
# DNF 风格启动动画背景
# 基于 PVF .ani 文件精确还原
#
# .ani 坐标系统：
#   IMAGE POS = 图片左上角在 800x600 视口中的位置
#   IMAGE RATE = 缩放倍数
#   RGBA = 颜色+透明度
#
# 使用 Sprite2D + centered=false 直接对应 DNF 渲染方式
##

signal intro_finished

const FRAMES_DIR := "res://assets/loading/intro/frames/"
const REVIEW_DIR := "res://assets/loading/intro/review_grade/"

# intro.img 原生分辨率
const BASE_W := 800
const BASE_H := 600

var _tween: Tween

func _ready() -> void:
	var screen_size := get_viewport().get_visible_rect().size
	# 按比例缩放，保持 800x600 比例居中
	var scale_f := minf(screen_size.x / BASE_W, screen_size.y / BASE_H)
	var offset_x := (screen_size.x - BASE_W * scale_f) / 2
	var offset_y := (screen_size.y - BASE_H * scale_f) / 2

	_tween = create_tween()
	_tween.set_parallel(false)
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)

	# 背景层
	_create_sprite("bg",      FRAMES_DIR + "0000.png", 0, 0, scale_f, offset_x, offset_y)
	_create_sprite("smog",    FRAMES_DIR + "0004.png", 200, 120, scale_f, offset_x, offset_y)
	_create_sprite("logo02",  FRAMES_DIR + "0002.png", -133, -89, scale_f, offset_x, offset_y)
	_create_sprite("logo",    FRAMES_DIR + "0001.png", -4, 13, scale_f, offset_x, offset_y)
	_create_sprite("brush",   FRAMES_DIR + "0005.png", 130, 200, scale_f, offset_x, offset_y)
	_create_sprite("grade",   REVIEW_DIR + "0003.png", 4, -4, scale_f, offset_x, offset_y)
	_create_sprite("flash1",  FRAMES_DIR + "0009.png", 227, 204, scale_f, offset_x, offset_y)
	_create_sprite("flash2",  FRAMES_DIR + "0010.png", 227, 204, scale_f, offset_x, offset_y)
	_create_sprite("flash3",  FRAMES_DIR + "0011.png", 227, 204, scale_f, offset_x, offset_y)

	# 执行动画
	_animate()

	_tween.tween_callback(func(): intro_finished.emit()).set_delay(7.0)


func _create_sprite(name_id: String, path: String,
		ani_x: int, ani_y: int,
		scale_f: float, ox: float, oy: float) -> Sprite2D:

	var tex = _load_tex(path)
	var s := Sprite2D.new()
	s.name = name_id
	s.texture = tex
	s.centered = false                              # 左上角定位，匹配 DNF IMAGE POS
	s.position = Vector2(ox + ani_x * scale_f, oy + ani_y * scale_f)
	s.scale = Vector2(scale_f, scale_f)
	s.modulate = Color(1, 1, 1, 0)                  # 初始透明
	add_child(s)
	return s


func _spr(name_id: String) -> Sprite2D:
	return get_node(name_id) as Sprite2D


static func _load_tex(path: String) -> Texture2D:
	var img := Image.new()
	var err := img.load(path)
	if err != OK:
		push_error("IntroBackground: 无法加载 ", path, " err=", err)
		var fb := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		fb.fill(Color(0, 0, 0))
		return ImageTexture.create_from_image(fb)
	return ImageTexture.create_from_image(img)


# ============================================================
# 动画时序 — 按 .ani 文件精确还原
# ============================================================

func _animate() -> void:
	var t := _tween

	# ---------- base.ani: 背景 800x600 ----------
	var bg := _spr("bg")
	t.tween_property(bg, "modulate:a", 1.0, 0.0)
	t.tween_interval(4.4)
	t.tween_property(bg, "modulate:a", 0.0, 0.3)  # INTERPOLATION frame 1
	t.tween_property(bg, "modulate:a", 0.0, 0.3)  # frame 2

	# ---------- smog.ani: 烟雾 376x357 ----------
	var smog := _spr("smog")
	# Frame 0: trans
	t.tween_interval(0.45)
	t.tween_property(smog, "modulate:a", 0.0, 0.0)
	# Frame 1: pos(300,195) scale(0.8)
	t.tween_callback(func(): _ani_frame(smog, 300, 195, 0.8, 0.8, 1.0)).set_delay(0.1)
	# Frame 2: pos(140,80) scale(1.2) a=205
	t.tween_callback(func(): _ani_frame(smog, 140, 80, 1.2, 1.2, 0.8)).set_delay(0.1)
	# Frame 3: pos(80,20) scale(1.5) a=105
	t.tween_callback(func(): _ani_frame(smog, 80, 20, 1.5, 1.5, 0.4)).set_delay(0.1)
	# Frame 4: pos(35,0) scale(1.8) a=55
	t.tween_callback(func(): _ani_frame(smog, 35, 0, 1.8, 1.8, 0.2)).set_delay(0.1)
	# Frame 5: pos(10,-30) scale(2) a=0
	t.tween_callback(func(): _ani_frame(smog, 10, -30, 2.0, 2.0, 0.0)).set_delay(0.1)

	# ---------- logo02.ani: 副标题 743x504 ----------
	var l2 := _spr("logo02")
	# Frame 0: pos(-133,-89) rate(3,3) a=0
	t.tween_interval(0.1)
	t.tween_callback(func(): _ani_frame(l2, -133, -89, 3, 3, 0.0)).set_delay(0.0)
	# Frame 1: pos(-196,-128) rate(2,2) a=205
	t.tween_callback(func(): _ani_frame(l2, -196, -128, 2, 2, 0.8)).set_delay(0.1)
	# Frame 2: pos(-128,-76) rate(1.5,1.5) a=225
	t.tween_callback(func(): _ani_frame(l2, -128, -76, 1.5, 1.5, 0.88)).set_delay(0.1)
	# Frame 3: pos(-65,-22) rate(1.2,1.2) a=255
	t.tween_callback(func(): _ani_frame(l2, -65, -22, 1.2, 1.2, 1.0)).set_delay(0.1)
	# Frame 4: pos(-2,32) a=155
	t.tween_callback(func(): _ani_frame(l2, -2, 32, 1.0, 1.0, 0.6)).set_delay(0.1)
	# Frame 5: pos(-1,35) a=50
	t.tween_callback(func(): _ani_frame(l2, -1, 35, 1.0, 1.0, 0.2)).set_delay(0.1)
	# Frame 6: pos(-2,35) a=0
	t.tween_callback(func(): _ani_frame(l2, -2, 35, 1.0, 1.0, 0.0)).set_delay(0.2)

	# Frames 7-9: 切换到 flash 子图
	var flash_names := ["flash1", "flash2", "flash3"]
	for fn in flash_names:
		var f := _spr(fn)
		t.tween_callback(func(): f.show()).set_delay(0.1)
		t.tween_callback(func(): _ani_frame(f, 227, 204, 1.0, 1.0, 1.0)).set_delay(0.0)
	# Frame 10: flash3 pos(-400,-600)
	t.tween_callback(func(): _ani_frame(_spr("flash3"), -400, -600, 1.0, 1.0, 0.0)).set_delay(0.08)

	# ---------- logo.ani: DNF Logo ----------
	var logo := _spr("logo")
	# Frame 0: pos(-4,13) rate(2,2) a=0 (400ms)
	t.tween_interval(0.4)
	# Frame 1: 切到 0003.png, pos(234,209) rate(0.98)
	t.tween_callback(func():
		logo.texture = _load_tex(FRAMES_DIR + "0003.png")
		_ani_frame(logo, 234, 209, 0.98, 0.98, 1.0)
	).set_delay(0.1)
	# Frame 2: pos(227,204) (800ms)
	t.tween_callback(func(): _ani_frame(logo, 227, 204, 1.0, 1.0, 1.0)).set_delay(0.8)
	# Frame 3: pos(227,204) (600ms)
	t.tween_interval(0.6)
	# Frames 4-8: 逐步淡出
	var alphas := [205, 155, 100, 50, 0]
	for a in alphas:
		var af = a / 255.0
		t.tween_callback(func(): logo.modulate.a = af).set_delay(0.1)

	# ---------- brush.ani: 笔刷效果 ----------
	var brush := _spr("brush")
	# Frame 0: a=0 (2500ms)
	t.tween_interval(2.5)
	# Frame 1: a=255, show image 0006
	t.tween_callback(func():
		brush.texture = _load_tex(FRAMES_DIR + "0006.png")
		brush.modulate.a = 0.8
	).set_delay(0.08)
	# Frame 2: image 0007
	t.tween_callback(func():
		brush.texture = _load_tex(FRAMES_DIR + "0007.png")
	).set_delay(0.08)
	# Frame 3: image 0008
	t.tween_callback(func():
		brush.texture = _load_tex(FRAMES_DIR + "0008.png")
	).set_delay(0.08)
	# Frame 4-5: hold (200ms + 1460ms)
	t.tween_interval(0.2 + 1.46)
	# Frame 6-7: fade out
	t.tween_callback(func(): brush.modulate.a = 0.5).set_delay(0.2)
	t.tween_callback(func(): brush.modulate.a = 0.0).set_delay(0.2)

	# ---------- grade.ani: 年龄评级 ----------
	var grade := _spr("grade")
	# Frame 0: a=0 (2700ms)
	t.tween_interval(2.7)
	# Frame 1: interpolation fade in (400ms)
	t.tween_property(grade, "modulate:a", 1.0, 0.4)
	# Frame 2: hold (1300ms)
	t.tween_interval(1.3)
	# Frame 3-4: interpolation fade out
	t.tween_property(grade, "modulate:a", 0.0, 0.6)


# 辅助：设置 Sprite2D 的帧参数（在 800x600 坐标空间）
func _ani_frame(spr: Sprite2D, x: int, y: int, sx: float, sy: float, a: float) -> void:
	var ss := get_viewport().get_visible_rect().size
	var sc := minf(ss.x / BASE_W, ss.y / BASE_H)
	var ox := (ss.x - BASE_W * sc) / 2
	var oy := (ss.y - BASE_H * sc) / 2
	spr.position = Vector2(ox + x * sc, oy + y * sc)
	spr.scale = Vector2(sx * sc, sy * sc)
	spr.modulate.a = a
