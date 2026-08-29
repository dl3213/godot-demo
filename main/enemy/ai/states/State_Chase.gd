class_name State_Chase extends AIState

func enter(host: Node) -> void:
	host.animated_sprite.play("run")

func exit(host: Node) -> void:
	host.velocity = Vector2.ZERO

func update(host: Node, delta: float) -> void:
	var target = _find_target(host)
	if target == null:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.PATROL)
		return

	var dist = host.global_position.distance_to(target.global_position)
	var attack_range = 30.0
	if host and "attack_range" in host:
		attack_range = host.attack_range

	if dist <= attack_range:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.ATTACK)
		return

	var dir = host.global_position.direction_to(target.global_position)
	var speed = host.stats.move_speed if host.stats else 100.0
	host.velocity = dir * speed
	host.move_and_slide()

	if dir.x != 0:
		host.animated_sprite.flip_h = dir.x < 0

func _find_target(host: Node) -> Node:
	for body in host.detection_area.get_overlapping_bodies():
		if body.is_in_group("player"):
			return body
	return null
