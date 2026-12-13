@tool
extends Sprite2D
## 原生场景轨道。静态节点位置可在编辑器调整，脚本只更新素材帧，不重置摆位。
@export var track_id: String = ""
@export var tile_index: int = -1
@export var editor_only: bool = false
var _frames: Array = []
var _textures: Array[Texture2D] = []
var _offsets: Array[Vector2] = []
var _index: int = 0
var _elapsed: float = 0.0

func _ready() -> void:
	if editor_only and not Engine.is_editor_hint():
		hide()
		set_process(false)
		return
	centered = false
	var data: Dictionary = ConfigStore.read_dict("res://main/scene/HendonMyre/training_room.json")
	if tile_index >= 0:
		var tile: Dictionary = data.tiles[tile_index]
		# 同名560/600px源并存，必须按清单指定包读取，不能被规范包优先规则抢回旧版。
		var source: Dictionary = DnfRuntimeAssets.config().client_training_floor if DnfRuntimeAssets.npk_source() == "client" else tile
		texture = DnfRuntimeAssets.packed_img_frame_texture(source.npk, source.img, int(tile.frame), "TrainingRoom")
		# 完整地板不是加法黑底特效：源alpha恒满时显示原RGB，不让兼容亮度alpha二次变暗。
		if bool(tile.get("opaque",false)):
			var opaque := ShaderMaterial.new()
			opaque.shader = preload("res://main/scene/TrainingRoom/OpaqueFloor.gdshader")
			material = opaque
		set_process(false)
		return
	_frames = data.tracks.get(track_id, [])
	for frame: Dictionary in _frames:
		_textures.append(DnfRuntimeAssets.img_frame_texture(frame.img, int(frame.param), "TrainingRoom"))
		var decoded: Array = DnfRuntimeAssets.img_frames_by_path(frame.img, "TrainingRoom")
		var index: int = int(frame.param)
		var origin := Vector2(float(frame.x), float(frame.y))
		if index >= 0 and index < decoded.size():
			origin += Vector2(float(decoded[index].x), float(decoded[index].y))
		_offsets.append(origin)
	if not _frames.is_empty():
		_apply_frame()
	set_process(_frames.size() > 1)

func _process(delta: float) -> void:
	_elapsed += delta * 1000.0
	var count: int = 0
	while count < 256 and _elapsed >= maxf(1.0, float(_frames[_index].delay)):
		_elapsed -= maxf(1.0, float(_frames[_index].delay))
		_index = (_index+1) % _frames.size()
		count += 1
	if count > 0:
		_apply_frame()

func _apply_frame() -> void:
	var frame: Dictionary = _frames[_index]
	texture = _textures[_index]
	offset = _offsets[_index]
	scale = Vector2(float(frame.rx), float(frame.ry))
	rotation = float(frame.rotation)
	var rgba: Array = frame.rgba
	self_modulate = Color(float(rgba[0])/255.0, float(rgba[1])/255.0, float(rgba[2])/255.0, float(rgba[3])/255.0)
	flip_h = int(frame.flip_type) in [1,3]
	flip_v = int(frame.flip_type) in [2,3]
