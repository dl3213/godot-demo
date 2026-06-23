class_name State_Idle extends AIState

## 待机状态
## 静止不动，等待 Player 进入 DetectionArea 后切换到 ALERT


func enter(host: Node) -> void:
	host.animated_sprite.play("idle")


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	# 检测 DetectionArea 中是否有玩家进入
	for body in host.detection_area.get_overlapping_bodies():
		if body.is_in_group("player"):
			host.ai_state_machine.switch_state(AIStateMachine.StateType.ALERT)
			return
