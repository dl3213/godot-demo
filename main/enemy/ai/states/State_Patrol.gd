class_name State_Patrol extends AIState

var _destination := Vector2.ZERO
var _timer := 0.0
func enter(host: Node) -> void:
	host.play_ai_animation("walk")
	_destination = host.choose_wander_point()
	_timer = 0.0
func exit(host: Node) -> void:
	host.velocity = Vector2.ZERO
func update(host: Node, delta: float) -> void:
	if host.find_ai_target() != null:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.ALERT)
		return
	_timer += delta
	if _timer >= float(host.ai_config.destination_ms)/1000.0 or host.global_position.distance_to(_destination) < 1.0:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)
		return
	host.move_ai_towards(_destination,delta)
