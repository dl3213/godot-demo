class_name State_Chase extends AIState

func enter(host: Node) -> void:
	host.play_ai_animation("run")
func exit(host: Node) -> void:
	host.velocity = Vector2.ZERO
func update(host: Node, delta: float) -> void:
	var target: Node2D = host.find_ai_target()
	if target == null:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)
		return
	host.face_target(target)
	if host.can_attack_target(target):
		host.velocity = Vector2.ZERO
		if host.attack_is_ready(): host.ai_state_machine.switch_state(AIStateMachine.StateType.ATTACK)
		else: host.play_ai_animation("idle")
		return
	host.play_ai_animation("run")
	host.move_ai_towards(host.chase_destination(target),delta)
