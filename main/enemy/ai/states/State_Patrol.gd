class_name State_Patrol extends AIState

var _current_index: int = 0

func enter(host: Node) -> void:
	host.animated_sprite.play("walk")
	_current_index = 0

func exit(host: Node) -> void:
	host.velocity = Vector2.ZERO

func update(host: Node, delta: float) -> void:
	for body in host.detection_area.get_overlapping_bodies():
		if body.is_in_group("player"):
			host.ai_state_machine.switch_state(AIStateMachine.StateType.ALERT)
			return

	var points = host.get("patrol_points")
	if points == null or points.size() == 0:
		return

	var target = points[_current_index]
	var target_pos = target.global_position if target is Node else target
	var dist = host.global_position.distance_to(target_pos)

	if dist < 4.0:
		_current_index = wrapi(_current_index + 1, 0, points.size())
		return

	var dir = host.global_position.direction_to(target_pos)
	var speed = host.stats.move_speed if host.stats else 100.0
	host.velocity = dir * speed
	host.move_and_slide()

	if dir.x != 0:
		host.animated_sprite.flip_h = dir.x < 0
