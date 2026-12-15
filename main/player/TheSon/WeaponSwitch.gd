extends AnimatedSprite2D
## 交汇特效是换装的唯一时钟。姿势仅引用纹理，不播放攻击动画、不触发判定和发射。

const PULSE := &"pulse"
const CROSS_OFFSET := Vector2(-32, -106)

@onready var _pose: Sprite2D = $Pose
@onready var _body: AnimatedSprite2D = $"../Body"
var _crossed: Texture2D
var _poses: Dictionary = {}
var _outgoing: Array
var _incoming: Array


func configure(data: Dictionary, clips: Dictionary, attacks: Dictionary) -> void:
	var atlas := PlayerFactory._preview_texture(data.pulse)
	_crossed = PlayerFactory._preview_texture(data.crossed)
	var frames := SpriteFrames.new()
	if _crossed == null or not PlayerFactory._add_town_clip(frames, PULSE, atlas,
			Vector2i(112, 106), 4, 12, data.fps):
		push_warning("太子切换特效或交叉姿势缺失")
		return
	frames.set_animation_loop(PULSE, false)
	sprite_frames = frames
	for id: StringName in attacks:
		var source: SpriteFrames = attacks[id].get("switch_frames", attacks[id].frames)
		var stow: Array = clips[id].stow
		var equip: Array = clips[id].equip
		if stow.size() != 4 or equip.size() != 6:
			push_warning("太子切换帧序长度不符 " + id)
			continue
		var poses := {}
		for part: String in ["stow", "equip"]:
			var track: Array = []
			for index: Variant in clips[id][part]:
				var i := int(index)
				if i < 0 or i >= source.get_frame_count(id):
					break
				track.append([source.get_frame_texture(id, i), attacks[id].offset])
			if track.size() == clips[id][part].size():
				poses[part] = track
		if poses.size() == 2:
			_poses[id] = poses
		else:
			push_warning("太子切换姿势索引越界 " + id)
	frame_changed.connect(_refresh_pose)
	animation_finished.connect(_finish)


func begin(previous: StringName, next: StringName, standing: bool) -> void:
	# 连按时以最新选择为准，先还原旧动作可能隐藏的身体。
	_finish()
	if not _poses.has(previous) or not _poses.has(next):
		return
	_outgoing = _poses[previous].stow
	_incoming = _poses[next].equip
	_pose.visible = standing
	_body.visible = not standing
	scale.x = -1.0 if _body.flip_h else 1.0
	show()
	play(PULSE)
	_refresh_pose()


func _refresh_pose() -> void:
	if not visible or not _pose.visible:
		return
	# 第 5、6 帧（从 1 计）以交叉手衔接两个不同锚点的动作，脚底始终对齐。
	if frame == 4 or frame == 5:
		_pose.texture = _crossed
		_pose.offset = CROSS_OFFSET
		return
	var pose: Array = _outgoing[frame] if frame < 4 else _incoming[frame - 6]
	_pose.texture = pose[0]
	_pose.offset = pose[1]


func release_pose() -> void:
	# 移动和攻击优先，特效仍可自然播完。
	_pose.hide()
	_body.show()


func _finish() -> void:
	hide()
	release_pose()
	stop()
