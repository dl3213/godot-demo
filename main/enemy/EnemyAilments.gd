extends Node
## 目标独立计时。出血单独扣血，不重新经过攻击盒、命中顿帧或感电结算。
signal bleed_tick(amount: float, source: Node)
signal speed_changed
signal thawed(state: Dictionary)

var active: Dictionary = {}

func _ready() -> void:
	set_process(false)

func apply(kind: String, level: int, duration_ms: int, power: float, source: Node,
		effect: Node2D, interval_ms: int = 0) -> void:
	# 工程映射：同种状态刷新时长，不叠层。密集落剑不重置首次出血的结算时刻。
	var next_tick := float(interval_ms)
	if active.has(kind):
		next_tick = active[kind].next_tick
		_remove(kind)
	active[kind] = {"level": level, "remaining": float(duration_ms), "power": power,
		"source": source, "effect": effect, "interval": interval_ms, "next_tick": next_tick}
	set_process(true)
	if kind in ["freeze", "rasa_slow_pct", "orb_slow_pct", "eye_slow_pct"]:
		speed_changed.emit()

func hit_bonus() -> float:
	# option_text_10：感电只附加在随后的有效命中上，不随时间空扣。
	return float(active.lightning.power) if active.has("lightning") else 0.0

func _process(delta: float) -> void:
	advance_ms(delta * 1000.0)

func advance_ms(ms: float) -> void:
	for kind: String in active.keys():
		if not active.has(kind):
			continue
		var state: Dictionary = active[kind]
		var elapsed := minf(ms, state.remaining)
		state.remaining -= elapsed
		if kind in ["bleeding", "poison", "burn"] and state.interval > 0:
			state.next_tick -= elapsed
			while state.next_tick <= 0.00001:
				state.next_tick += state.interval
				bleed_tick.emit(state.power, state.source if is_instance_valid(state.source) else null)
				if not is_same(active.get(kind), state):
					break
		if state.remaining <= 0.00001 and is_same(active.get(kind), state):
			_remove(kind)
			if kind == "freeze":
				thawed.emit(state)
	if active.is_empty():
		set_process(false)

func _remove(kind: String) -> void:
	var effect: Variant = active[kind].effect
	if is_instance_valid(effect):
		effect.hide()
		effect.queue_free()
	active.erase(kind)
	if kind in ["freeze", "rasa_slow_pct", "orb_slow_pct", "eye_slow_pct"]:
		speed_changed.emit()

func clear() -> void:
	for kind: String in active.keys():
		_remove(kind)
	set_process(false)
