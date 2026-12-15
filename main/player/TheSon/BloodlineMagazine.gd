extends Button
## 两条刻度分别对应两手。两手同步消耗，计数以齐射次数为准。

const GOLD := Color("ffd66b")
const LOW := Color("ff7385")
const RELOADING := Color("66f5dd")

var _capacity: int
var _remaining: int
var _progress: float = -1.0


func update_display(remaining: int, capacity: int, progress: float = -1.0) -> void:
	_remaining = remaining
	_capacity = capacity
	_progress = progress
	var color := LOW if remaining * 4 <= capacity else GOLD
	$Count.text = "%02d / %02d" % [remaining * 2, capacity * 2]
	$Count.modulate = color
	$Hint.text = "换弹 %d%%" % int(progress * 100.0) if progress >= 0.0 else "R  换弹"
	$Hint.modulate = RELOADING if progress >= 0.0 else Color("e5dfcb")
	queue_redraw()


func _draw() -> void:
	if _capacity <= 0:
		return
	var color := LOW if _remaining * 4 <= _capacity else GOLD
	var filled := _remaining
	if _progress >= 0.0:
		color = RELOADING
		filled = floori(_capacity * _progress)
	for i in _capacity:
		var x := floorf(96.0 * i / _capacity)
		var w := maxf(1.0, floorf(96.0 * (i + 1) / _capacity) - x - 1.0)
		for y: int in [8, 15]:
			draw_rect(Rect2(67 + x, y, w, 5), color if i < filled else Color("544852"))
