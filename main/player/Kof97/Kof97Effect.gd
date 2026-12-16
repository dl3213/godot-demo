extends Sprite2D
## 只播放归档对象的图层，命中由角色攻击盒负责。出生后不再跟随角色转身。
const Playback := preload("res://main/player/Kof97/Kof97Animation.gd")
const Assets := preload("res://main/player/Kof97/Kof97Assets.gd")

var clock := Playback.new()
var act_id: int
var _shake_ticks: float = 0.0
var _shake_delta: float = 0.0
var _anchor_y: float


func start(act: Dictionary, sheet: Texture2D, pose: Transform2D) -> void:
	act_id = int(act.act)
	texture = sheet
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	centered = false
	region_enabled = true
	region_filter_clip_enabled = true
	global_transform = pose
	clock.looping = false
	clock.entered.connect(_show_frame)
	clock.start(act.frame_list, true)


func _show_frame(index: int, _audible: bool) -> void:
	var frame: Dictionary = clock.frames[index]
	region_rect = Assets.frame_rect(frame)
	offset = Vector2(frame.offset[0], frame.offset[1])


func shake(spec: Dictionary) -> void:
	_anchor_y = position.y
	_shake_ticks = float(spec.ticks)
	_shake_delta = float(spec.delta)


func _physics_process(delta: float) -> void:
	if _shake_ticks > 0.0:
		_shake_ticks = maxf(0.0, _shake_ticks - delta * 60.0)
		position.y = _anchor_y + _shake_delta * (ceili(_shake_ticks) % 2)
	clock.advance(delta)
	if clock.ended:
		hide()
		queue_free()
