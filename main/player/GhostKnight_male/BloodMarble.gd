extends Node
## 魔煞血陨，原对象 24370 / 230。蓄力、飞行独立于人物动作，跟随角色节点销毁。
## 场地坐标固定在施法完成时的位置；PTL 的 X/Z 按二维投影，未模拟原生粒子物理。

const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
enum Stage { CHARGE = 10, FLIGHT = 11, IMPACT = 12, EXPLOSION = 13 }
var stage: int = Stage.CHARGE
var player: BasePlayerCharacter
var data: Dictionary
var parts: Dictionary
var orb: Attack
var action: String
var released: bool
var accelerated: bool = false
var elapsed: float = 0.0
var next_extract: float = 0.0
var size_rate: float = 1.0
var origin: Vector2
var facing: float
var velocity: Vector2
var landing_ms: float

func setup(actor: BasePlayerCharacter, skill: Dictionary, hold: String, already_released: bool) -> void:
	player = actor
	data = skill.marble
	parts = skill.attack_objects
	action = hold
	released = already_released
	origin = actor.global_position + Vector2(0, 47)
	facing = actor._facing_sign()
	orb = _spawn("charge", origin - Vector2(0, data.height), 1.0, data.max_charge_ms + data.wait_ms)
	_extract()
	if released or not Input.is_action_pressed(action):
		_launch()

func _spawn(part: String, point: Vector2, rate: float, duration: float = 0.0) -> Attack:
	var source: Dictionary = parts[part].duplicate()
	source.ground_anchored = true
	source.size_rate = rate
	if duration > 0.0:
		# 原血球的十帧盒完全相同，保持最后一帧的判定，画面按原 600ms 周期循环。
		source.frames = source.frames.duplicate(true)
		source.frames.back().delay += duration
		source.life_ms = duration
	var obj := Attack.new()
	player.add_child(obj)
	obj.setup(player, source, point, facing)
	if part != "extract":
		obj.set_process(false)
	return obj

func _extract() -> void:
	_spawn("extract", origin, 1.0)
	next_extract += float(data.extract_ms)

func _launch() -> void:
	stage = Stage.FLIGHT
	elapsed = 0.0
	orb.stop()
	orb.queue_free()
	var angle := deg_to_rad(float(data.angle))
	velocity = Vector2(cos(angle), sin(angle)) * float(data.speed)
	landing_ms = float(data.height) * 1000.0 / velocity.y
	orb = _spawn("flight", origin - Vector2(0, data.height), size_rate, landing_ms)
	orb.definition.motion_velocity = [velocity.x, velocity.y]
	orb.definition.motion_ms = landing_ms

func accelerate() -> void:
	if stage != Stage.FLIGHT or accelerated:
		return
	accelerated = true
	# 保留原飞行计时和命中账本。变速时平移参考原点，防止血球瞬移。
	var ratio := float(data.fast_speed) / float(data.speed)
	orb.origin -= Vector2(velocity.x * facing, velocity.y) * (elapsed * 0.001 * (ratio - 1.0))
	landing_ms = elapsed + (landing_ms - elapsed) / ratio
	velocity *= ratio
	orb.definition.motion_velocity = [velocity.x, velocity.y]

func _process(delta: float) -> void:
	if not is_instance_valid(orb) or not is_instance_valid(player):
		queue_free()
		return
	var step := delta * 1000.0
	match stage:
		Stage.CHARGE:
			if released or not Input.is_action_pressed(action):
				_launch()
				return
			elapsed += step
			while next_extract < float(data.max_charge_ms) and elapsed >= next_extract:
				_extract()
			var progress := clampf(elapsed / float(data.max_charge_ms), 0.0, 1.0)
			size_rate = lerpf(1.0, float(data.max_pct) * 0.01, progress)
			orb.renderer.scale = Vector2.ONE * size_rate
			orb.advance(delta)
			if elapsed >= float(data.max_charge_ms) + float(data.wait_ms):
				_launch()
		Stage.FLIGHT:
			elapsed += step
			orb.advance(minf(step, maxf(0.0, landing_ms - orb.age_ms)) * 0.001)
			if elapsed >= landing_ms:
				var point := Vector2(orb.origin.x + velocity.x * facing * landing_ms * 0.001, origin.y)
				orb.stop()
				orb.queue_free()
				stage = Stage.IMPACT
				orb = _spawn("impact", point, size_rate)
		Stage.IMPACT:
			orb.advance(delta)
			if orb.finished:
				stage = Stage.EXPLOSION
				orb = _spawn("explosion", orb.origin, size_rate)
				orb.set_process(true)
				queue_free()
