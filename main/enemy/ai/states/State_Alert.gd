class_name State_Alert extends AIState

var _timer := 0.0
func enter(host: Node) -> void:
	host.play_ai_animation("alert")
	_timer = 0.0
	host.velocity = Vector2.ZERO
func update(host: Node, delta: float) -> void:
	var target: Node2D = host.find_ai_target()
	if target == null:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)
		return
	host.face_target(target)
	_timer += delta
	if _timer >= float(host.ai_config.alert_ms)/1000.0:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
