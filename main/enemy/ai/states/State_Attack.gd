class_name State_Attack extends AIState



func enter(host: Node) -> void:
	# 攻击前朝向玩家（Chase 可能因"已在攻击距离内"直接切换而未经转向）
	var target: Node = host.get_tree().get_first_node_in_group("player")
	if target != null and is_instance_valid(target):
		var dx: float = target.global_position.x - host.global_position.x
		if absf(dx) > 0.001:
			host.animated_sprite.flip_h = dx < 0.0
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
