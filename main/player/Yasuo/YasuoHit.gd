extends HitBox
## 角色起跳只改变高度，纵深按脚底所在行判定。旋风以发射行作为基准。
var lane: Node2D
var reach: float = 35.0


func accept_segment_hit(target: Node, ignore_guard: bool = false) -> bool:
	var actor := target.get_parent() as BaseEnemy
	if not is_instance_valid(actor) or actor._dead or actor.is_queued_for_deletion():
		return false
	if not ignore_guard and absf(actor.global_position.y - lane.global_position.y) > reach:
		return false
	return super.accept_segment_hit(target, ignore_guard)
