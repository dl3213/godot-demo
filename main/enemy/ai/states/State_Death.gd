class_name State_Death extends AIState


var _died_emitted: bool = false


func enter(host: Node) -> void:
	host.animated_sprite.play("death")
	_died_emitted = false


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	if not _died_emitted:
		_died_emitted = true
		host.died.emit()

	if host.animated_sprite.is_playing():
		return

	host.queue_free()
