extends CanvasLayer
## 一觉按 ultimate_function 滑入滑出，二觉按 cutin_function 逐帧播放。
## 画面定位为当前视口的工程映射，独立于摄像机、角色攻速和命中停顿。
const Effect := preload("res://main/player/SkillObject.gd")
var portrait: Effect
var _side := 1.0
var _base := Vector2.ZERO
var _slide_ms := 0.0
var _slide_px := 0.0

func _ready() -> void:
	set_process(false)

func play(actor: BasePlayerCharacter, data: Dictionary) -> void:
	stop()
	var layers: Array = data.tracks
	if layers.is_empty():
		return
	_side = actor._facing_sign()
	var size := actor.get_viewport_rect().size
	_base = Vector2(0.0 if _side > 0.0 else size.x, 0.0)
	_slide_ms = float(data.get("slide_ms", 0))
	_slide_px = float(data.get("slide_px", 0))
	if _slide_ms > 0.0:
		# 男鬼和女枪按原脚本在 480 高的画布底部绘制。女鬼插画补丁已带 600 高裁切偏移。
		_base.y = size.y - 120.0
		if actor._char_name == "GhostKnight_female":
			_base.y = size.y - 600.0 - float(layers[0].frames[0].pos[1])
	elif not data.reverse_offset:
		# 原脚本从 1066 宽画面减去 266。此处按实际视口对齐插画的裁切边，
		# 避免在 1119 宽的战场中间出现一条硬边。剑皇的插画从相反方向展开。
		var width := 800.0 + float(data.offset_x) + 1.0
		_base.x = size.x - width if _side > 0.0 else width
		# 血舞祭的原 ANI 横向倍率为负，围绕右边缘向左展开。保留源镜像，改用另一侧锚点。
		if float(layers[0].frames[0].rate[0]) < 0.0:
			_base.x += _side * width
	portrait = Effect.new()
	add_child(portrait)
	portrait.setup(actor, layers, _base, _side)
	portrait.set_process(false)
	advance(0.0)
	set_process(true)

func _process(delta: float) -> void:
	advance(portrait.elapsed_ms + delta * 1000.0)

func advance(ms: float) -> void:
	if ms >= portrait.life_ms:
		stop()
		return
	if _slide_ms > 0.0:
		var edge := minf(ms, portrait.life_ms - ms)
		var progress := clampf(edge / _slide_ms, 0.0, 1.0)
		portrait.position.x = _base.x - _side * _slide_px * (1.0 - smoothstep(0.0, 1.0, progress))
	portrait.update_at(ms)

func stop() -> void:
	set_process(false)
	if is_instance_valid(portrait):
		portrait.retire()
	portrait = null
