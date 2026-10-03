class_name State_Death extends AIState


func enter(host: Node) -> void:
	host.animated_sprite.play("death")


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	if host.animated_sprite.is_playing():
		return
	# 节点释放唯一入口。died 信号统一由 BaseEnemy.die() 发射，此处不重复 emit
	# （2026-09-02 修复：原重复发射导致波次计数 ×2；LevelManager 已 2026-10-03 整删）
	host.queue_free()
