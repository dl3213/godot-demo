class_name State_Attack extends AIState

func enter(host: Node) -> void:
	host.velocity = Vector2.ZERO
	host.begin_ai_attack()
func exit(host: Node) -> void:
	host.end_ai_attack()
func update(host: Node, _delta: float) -> void:
	if host.animated_sprite.is_playing(): return
	if host.find_ai_target() != null: host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
	else: host.ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)
