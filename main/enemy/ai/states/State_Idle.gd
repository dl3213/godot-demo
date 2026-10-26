class_name State_Idle extends AIState

var _timer := 0.0
func enter(host: Node) -> void:
	_timer = 0.0
	host.velocity = Vector2.ZERO
	host.play_ai_animation("idle")
func update(host: Node, delta: float) -> void:
	if host.find_ai_target() != null:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.ALERT)
		return
	_timer += delta
	if _timer >= float(host.ai_config.think_ms)/1000.0:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.PATROL)
