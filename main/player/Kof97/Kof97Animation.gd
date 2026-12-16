extends RefCounted
## 检视器按归档的 duration_ms 播放，lapse 为原始指令，仅供核对。
## 手动定位只刷新画面，正常推进才按顺序发送经过的每一帧。

signal entered(index: int, audible: bool)

var frames: Array = []
var index: int = 0
var elapsed_ms: float = 0.0
var playing: bool = false
var looping: bool = true
var speed: float = 1.0
var ended: bool = false


func start(data: Array, autoplay: bool) -> void:
	frames = data
	playing = autoplay and not frames.is_empty()
	_enter(0, playing)


func _enter(number: int, audible: bool) -> void:
	index = number
	ended = false
	elapsed_ms = 0.0
	if not frames.is_empty():
		entered.emit(index, audible)


func seek(number: int) -> void:
	if not frames.is_empty():
		playing = false
		_enter(clampi(number, 0, frames.size() - 1), false)


func toggle() -> void:
	if frames.is_empty():
		return
	playing = not playing
	if playing and ended:
		_enter(0, true)


func advance(delta: float) -> void:
	if not playing:
		return
	var remaining := elapsed_ms + delta * 1000.0 * speed
	while playing and remaining >= float(frames[index].duration_ms):
		remaining -= float(frames[index].duration_ms)
		if index + 1 == frames.size() and not looping:
			playing = false
			ended = true
			elapsed_ms = float(frames[index].duration_ms)
			return
		_enter((index + 1) % frames.size(), true)
	elapsed_ms = remaining
