class_name AIState extends RefCounted

## AI 状态基类
## 所有具体状态需继承此类并实现虚方法

## 进入状态时调用
func enter(host: Node) -> void:
	pass

## 退出状态时调用
func exit(host: Node) -> void:
	pass

## 每帧更新（由 AIStateMachine._process 驱动）
func update(host: Node, delta: float) -> void:
	pass
