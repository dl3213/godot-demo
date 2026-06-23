class_name State_Damage extends AIState

var _timer: float = 0.0
var stun_duration: float = 0.3

func enter(host: Node) -> void:
	host.animated_sprite.play("damage")
	host.velocity = Vector2.ZERO
	_timer = 0.0

func exit(host: Node) -> void:
	pass

func update(host: Node, delta: float) -> void:
	if host.stats and host.stats.hp <= 0:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.DEATH)
		return

	var duration = host.stats.hit_stun_duration if host.stats else stun_duration
	_timer += delta
	if _timer < duration:
		return

	if not host.animated_sprite.is_playing():
		for body in host.detection_area.get_overlapping_bodies():
			if body.is_in_group("player"):
				host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
				return
		host.ai_state_machine.switch_state(AIStateMachine.StateType.PATROL)
