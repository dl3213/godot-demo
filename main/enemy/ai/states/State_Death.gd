class_name State_Death extends AIState

## 死亡状态
## 播放死亡动画，发射 died 信号，动画结束后延迟释放 host

var _died_emitted: bool = false


func enter(host: Node) -> void:
	host.animated_sprite.play("death")
	_died_emitted = false


func exit(host: Node) -> void:
	pass


func update(host: Node, delta: float) -> void:
	# 发射一次死亡信号
	if not _died_emitted:
		_died_emitted = true
		host.died.emit()

	# 等待死亡动画播放完毕
	if host.animated_sprite.is_playing():
		return

	# 动画结束 → 延迟释放
	host.queue_free()
