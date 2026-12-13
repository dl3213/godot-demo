extends RefCounted
## 技能抓取组件（2026-11-21）：把"抓住一个 HurtBox 目标、按到指定点、暂停它的物理/AI、
## 结束时恢复地面 Y"这套逻辑从 MaleBasicSkills 抽出来，裂波（vane）与鲜血暴掠共用。
##
## 组件只管"目标的身体位置"，不管伤害/特效/技能阶段——那些留在各自控制器。
## 目标不是 BaseEnemy 时（训练假人/普通 Node2D）只移动节点，不动物理/AI。

var player: BasePlayerCharacter
var target: Node = null          # 抓到的 HurtBox
var pending: Node = null         # 待延迟确认的候选
var revision: int = 0
var moved: Node2D = null         # 实际被搬运的节点（BaseEnemy 优先）
var ground_y: float = 0.0
var actor_physics: bool = false
var ai_process: bool = false
var _held: bool = false

func _init(owner_player: BasePlayerCharacter) -> void:
	player = owner_player

func reset() -> void:
	target = null
	pending = null
	moved = null
	_held = false

## 攻击碰到目标时调用：延迟一帧确认，避免在物理回调内改树/搬节点。
func request(candidate: Node, cast_revision: int, on_ready: Callable = Callable()) -> bool:
	if not _acceptable(candidate):
		return false
	pending = candidate
	revision = cast_revision
	_commit.call_deferred(candidate, cast_revision, on_ready)
	return true

func _commit(candidate: Node, cast_revision: int, on_ready: Callable) -> void:
	if cast_revision != revision or not is_instance_valid(candidate) or pending != candidate:
		return
	if not is_instance_valid(player) or not player.is_inside_tree():
		return
	# 裂波斩由控制器同时确认目标和切换阶段。提前清空 pending 会吞掉后续动作。
	if not on_ready.is_null():
		if on_ready.is_valid():
			on_ready.call(candidate)
	else:
		confirm(candidate)

func confirm(candidate: Node) -> bool:
	if not _acceptable(candidate):
		return false
	target = candidate
	pending = null
	return true

func _acceptable(candidate: Node) -> bool:
	if not is_instance_valid(candidate) or not candidate is HurtBox:
		return false
	if not candidate.is_inside_tree():
		return false
	if candidate.owner_stats != null and candidate.owner_stats.hp <= 0.0:
		return false
	return true

func is_holding() -> bool:
	return _held and is_instance_valid(target)

func target_dead() -> bool:
	if not is_instance_valid(target):
		return true
	return target is HurtBox and target.owner_stats != null and target.owner_stats.hp <= 0.0

## 第一次调用会暂停目标的物理/AI 并记录地面 Y；之后重复调用只更新位置。
func hold_at(point: Vector2) -> void:
	if not is_instance_valid(target):
		return
	if _held:
		_place(point)
		return
	var actor := target.get_parent() as BaseEnemy
	# 静态训练沙包保持场景摆位（既有裂波约定）
	if actor != null and actor.is_in_group("training_targets"):
		return
	moved = actor if actor != null else target as Node2D
	if moved == null:
		return
	ground_y = moved.global_position.y
	if actor != null:
		actor_physics = actor.is_physics_processing()
		actor.set_physics_process(false)
		ai_process = actor.ai_state_machine.is_processing() if actor.ai_state_machine != null else false
		if actor.ai_state_machine != null:
			actor.ai_state_machine.set_process(false)
	_held = true
	_place(point)

## 已抓住后跟随（例如旋斩期间把目标保持在身前）。
func follow(point: Vector2) -> void:
	if _held and is_instance_valid(moved):
		_place(point)

func _place(point: Vector2) -> void:
	if not is_instance_valid(moved):
		return
	var anchor: Vector2 = (target as Node2D).global_position
	var shape := target.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape != null:
		anchor = shape.global_position
	moved.global_position += point - anchor

func release() -> void:
	if is_instance_valid(moved):
		moved.global_position.y = ground_y
		if moved is BaseEnemy:
			moved.set_physics_process(actor_physics)
			if is_instance_valid(moved.ai_state_machine):
				moved.ai_state_machine.set_process(ai_process)
	moved = null
	target = null
	pending = null
	_held = false
