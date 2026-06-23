class_name State_Alert extends AIState

## 警戒状态
## 检测到玩家后停顿 0.5 秒，然后切换到 CHASE

var _timer: float = 0.0


func enter(host: Node) -> void:
	host.animated_sprite.play("alert")
	_timer = 0.0
	host.velocity = Vector2.ZERO


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	_timer += delta
	if _timer >= 0.5:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
