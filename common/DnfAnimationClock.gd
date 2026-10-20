extends RefCounted
## 身体动画的逐帧时钟。AnimatedSprite2D仅保留帧/播放状态与信号，不再内部重复推进。
## 每次跨帧重新读取时长，避免Godot变长帧跨边界沿用旧帧速率。
const Speed := preload("res://common/DnfSpeed.gd")
var revision: int = 0

func restart(sprite: AnimatedSprite2D) -> void:
	revision += 1
	sprite.set_process_internal(false)

## 返回本轮未消费秒数；guard可在hold帧立即停住，不吞掉下一阶段的时间。
func advance(sprite: AnimatedSprite2D, seconds: float, guard: Callable = Callable()) -> float:
	sprite.set_process_internal(false)
	var left: float = maxf(0.0, seconds)
	while left > 0.000000001 and sprite.is_playing():
		if guard.is_valid() and not bool(guard.call()):
			break
		var frames: SpriteFrames = sprite.sprite_frames
		var animation: StringName = sprite.animation
		var count: int = frames.get_frame_count(animation) if frames != null else 0
		var rate: float = sprite.get_playing_speed()
		if count == 0 or rate <= 0.0:
			break
		var frame: int = sprite.frame
		var duration: float = frame_seconds(sprite, frame)
		var remaining: float = duration * (1.0 - sprite.frame_progress)
		if left + 0.000000001 < remaining:
			sprite.set_frame_and_progress(frame, sprite.frame_progress + left / duration)
			return 0.0
		left = maxf(0.0, left - remaining)
		var old_revision: int = revision
		if frame + 1 < count:
			sprite.set_frame_and_progress(frame + 1, 0.0)
		elif frames.get_animation_loop(animation):
			sprite.set_frame_and_progress(0, 0.0)
			sprite.animation_looped.emit()
		else:
			sprite.set_frame_and_progress(frame, 1.0)
			sprite.pause()
			sprite.animation_finished.emit()
		# 换帧/结束回调可能换段、重播同名动画；不能再写旧动画的帧/进度。
		if revision != old_revision or sprite.animation != animation:
			sprite.set_process_internal(false)
	return left

static func frame_seconds(sprite: AnimatedSprite2D, frame: int) -> float:
	var frames: SpriteFrames = sprite.sprite_frames
	var original_ms: int = roundi(1000.0 * frames.get_frame_duration(sprite.animation, frame) / frames.get_animation_speed(sprite.animation))
	return float(Speed.animation_frame_ms(original_ms, sprite.get_playing_speed())) * 0.001
