class_name State_Idle extends AIState



func enter(host: Node) -> void:
	host.animated_sprite.play("idle")


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	for body in host.detection_area.get_overlapping_bodies():
		if body.is_in_group("player"):
			host.ai_state_machine.switch_state(AIStateMachine.StateType.ALERT)
			return
