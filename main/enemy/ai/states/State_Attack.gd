class_name State_Attack extends AIState

## 攻击状态
## 播放攻击动画，重置 HitBox 命中记录
## 动画结束后根据目标是否存在切回 CHASE 或 PATROL


func enter(host: Node) -> void:
	host.animated_sprite.play("attack")
	# 重置 HitBox 命中记录，允许新的攻击判定
	if host.hit_box:
		host.hit_box.reset_hits()


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	# 等待攻击动画播放完毕
	if host.animated_sprite.is_playing():
		return

	# 动画结束 → 检查是否仍有目标
	for body in host.detection_area.get_overlapping_bodies():
		if body.is_in_group("player"):
			host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
			return
	host.ai_state_machine.switch_state(AIStateMachine.StateType.PATROL)
