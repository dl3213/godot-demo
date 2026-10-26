extends RefCounted
## 86原空中Ready/Shoot/End和五枪air_limit/PTL；输入阶段为明确二维适配。
var player: BasePlayerCharacter
var active: bool = false
var phase: int = 0 # ready / pre-wait / shoot / end
var shots: int = 0
var queued: bool = false
var wait_ms: float = 0.0
var since_fire_ms: float = 0.0
var post_ms: float = 0.0
var started_frame: int = -1

func _init(owner: BasePlayerCharacter) -> void:
	player = owner

func reset_jump() -> void:
	stop()
	shots = 0

func limit() -> int:
	var row: Dictionary = player._normal_attack.config.defaults.get(player._get_weapon_type(), {})
	return int(row.get("integer", [0,0])[1])

func begin() -> bool:
	if shots >= limit(): return false
	player._normal_attack.gun = player._normal_attack.config.defaults[player._get_weapon_type()].duplicate(true)
	active = true
	queued = false
	phase = 0
	started_frame = Engine.get_process_frames()
	play("jumpattackready", float(player._normal_attack.rates().draw)/1000.0)
	return true

func stop() -> void:
	active = false
	queued = false

func queue() -> void:
	if shots < limit(): queued = true

func play(animation: String, speed: float) -> void:
	player._melee_play_id += 1
	player.animated_sprite.play(animation)
	player.animated_sprite.set_frame_and_progress(0,0.0)
	player._body_clock.restart(player.animated_sprite)
	player._set_anim_speed(speed)
	player._on_animated_frame_changed()

func start_wait(consume_queue: bool = true) -> void:
	phase = 1
	if consume_queue: queued = false
	wait_ms = float(player._normal_attack.rates().pre)
	play("jumpattackshoot",1.0)

func fire() -> void:
	phase = 2
	shots += 1
	since_fire_ms = 0.0
	post_ms = float(player._normal_attack.rates().post)
	player._normal_attack.play_group(str(player._normal_attack.gun.string[3]))
	player._spawn_bullet(false,true)
	play("jumpattackshoot",1.0)

func animation_finished() -> bool:
	if not active: return false
	match phase:
		0: start_wait(false)
		2:
			phase = 3
			play("jumpattackend",player.get_speed_rate("attack speed"))
		3:
			stop()
			player._change_state(player.State.Jump if player.is_jumping else player.State.Stay)
	return true

func advance(seconds: float) -> void:
	if player._hitstop_scale() == 0.0: return
	var left: float = seconds
	while active and left > 0.000000001:
		if not player.is_jumping:
			stop()
			return
		if phase in [2,3] and queued and shots < limit() and since_fire_ms + 0.000001 >= post_ms:
			start_wait()
			continue
		if phase == 1:
			var step: float = minf(left,wait_ms * 0.001)
			wait_ms = maxf(0.0,wait_ms-step*1000.0)
			left -= step
			if wait_ms <= 0.000001: fire()
		else:
			var sprite: AnimatedSprite2D = player.animated_sprite
			var remaining: float = player._body_clock.frame_seconds(sprite,sprite.frame) * (1.0-sprite.frame_progress)
			var step: float = minf(left,maxf(0.000000001,remaining))
			if phase in [2,3] and queued and shots < limit():
				step = minf(step,maxf(0.000000001,(post_ms-since_fire_ms)*0.001))
			if phase in [2,3]: since_fire_ms += step*1000.0
			player._body_clock.advance(sprite,step,player._body_can_advance)
			left -= step
	if not active and left > 0.000000001:
		player._body_clock.advance(player.animated_sprite,left,player._body_can_advance)
