class_name State_Death extends AIState

func enter(host: Node) -> void:
	host.velocity = Vector2.ZERO
	host.play_ai_animation("death",true)
func update(host: Node, _delta: float) -> void:
	if not host.animated_sprite.is_playing(): host.queue_free()
