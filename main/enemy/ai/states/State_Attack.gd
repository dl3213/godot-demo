class_name State_Attack extends AIState



func enter(host: Node) -> void:
	host.animated_sprite.play("attack")
	if host.hit_box:
		host.hit_box.reset_hits()


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	if host.animated_sprite.is_playing():
		return

	for body in host.detection_area.get_overlapping_bodies():
		if body.is_in_group("player"):
			host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
			return
	host.ai_state_machine.switch_state(AIStateMachine.StateType.PATROL)
