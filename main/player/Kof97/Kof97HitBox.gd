extends HitBox
## 试玩把横版动作放入带纵深的场地。双方脚底差超出配置时不消费命中次数。
## 高度和方向由 VisualRoot 的变换作用于原始矩形，纵深仅看地面投影。
var depth_limit: float
var fighter: CharacterBody2D
var held: Node


## 身体、离体对象和投技分别记录自己的声音，命中时不再查角色当前动作。
func set_impact(act: int, sound_id: int) -> void:
	feedback_snapshot = {"source_actor": weakref(fighter), "act": act, "impact_sfx_id": sound_id}


func in_depth(victim: CharacterBody2D) -> bool:
	return absf(victim.global_position.y - fighter.global_position.y) <= depth_limit


func accept_segment_hit(target: Node, ignore_guard: bool = false) -> bool:
	if fighter.is_ancestor_of(target):
		return false
	if is_instance_valid(held):
		# 举起后目标已离开原始地面纵深。仍检查当帧形状和命中账本。
		if target != held:
			return false
	elif not ignore_guard:
		var victim := target.owner as CharacterBody2D
		if victim == null:
			victim = target.get_parent() as CharacterBody2D
		if victim == null or not in_depth(victim):
			return false
	return super.accept_segment_hit(target, ignore_guard)
