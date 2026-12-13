class_name HitBox extends Area2D

signal hit_landed(target: Node, damage: float)
signal hit_resolved(target: Node, damage: float, feedback: Dictionary)
signal contact_detected(target: Node)

@export var damage: float = 10.0
@export var knockback: Vector2 = Vector2(50, -20)

# ┌───────────────────┬──────────────────┬──────────────────┐
# ├───────────────────┼──────────────────┼──────────────────┤
# └───────────────────┴──────────────────┴──────────────────┘

var _already_hit: Array[Node] = []
## 仅经原生基础盒接入的近战段开启；旧敌人/子弹保持原行为。
var segment_ledger: bool = false
var contact_only: bool = false
var guard_current_shapes: bool = false
var _segment_active: bool = false
var _segment_key: String = ""
var _segment_targets: Dictionary = {}
## 身体用实时provider；独立弹/对象用生成时快照，避免换装后串上下文。
var feedback_provider: Callable
## 只在命中通过门禁后计算当前目标的倍率，不写回同一攻击段共享的 damage。
var target_multiplier: Callable
var feedback_snapshot: Dictionary = {}
var last_hit_feedback: Dictionary = {}

func capture_feedback(target: HurtBox) -> Dictionary:
	var value: Dictionary = feedback_provider.call() if feedback_provider.is_valid() else feedback_snapshot
	last_hit_feedback = value.duplicate(true)
	last_hit_feedback["point"] = HitFeedback.impact_point(self, target)
	return last_hit_feedback


func set_attack_segment(active: bool, key: String) -> void:
	_segment_active = active
	if active and key != _segment_key:
		_segment_key = key
		# 已离体的剑气仍需保留上一段的命中记录。
		_segment_targets = {}


## 仅供同一攻击拆成身体与飞行判定时使用。任何一方开始下一段即自动分离。
func share_current_segment(other: HitBox) -> void:
	if segment_ledger and _segment_active and other.segment_ledger and other._segment_active:
		_segment_targets = other._segment_targets


## 持续攻击帧进入下一次多段判定。沿用当前形状，不能把上一轮目标直接算作命中。
func sample_next_pulse() -> void:
	if not segment_ledger or not _segment_active:
		return
	_segment_targets = {}
	sample_attack_segment()


func accept_segment_hit(target: Node, ignore_guard: bool = false) -> bool:
	if is_queued_for_deletion() or target.is_queued_for_deletion(): return false
	if ignore_guard:
		# 技能主动结算（如暴风式剑阵把目标举在身前，斩击帧本身没有盒）：跳过形状/段账本门槛，
		# 但把目标记进本段账本，避免同一段里再被真实重叠重复吃一次。
		if segment_ledger:
			_segment_targets[target.get_instance_id()] = true
		return true
	if guard_current_shapes and not _intersects_target(target):
		return false
	if not segment_ledger:
		return true
	if not _segment_active or _segment_targets.has(target.get_instance_id()):
		return false
	_segment_targets[target.get_instance_id()] = true
	return true


func _intersects_target(target: Node) -> bool:
	# area_entered/overlap缓存可能来自上一物理帧；先核当前形状，避免换段/取消后误击。
	for attack: Node in get_children():
		if not attack is CollisionShape2D or attack.disabled or attack.shape == null:
			continue
		for hurt: Node in target.get_children():
			if hurt is CollisionShape2D and not hurt.disabled and hurt.shape != null:
				if attack.shape.collide(attack.global_transform, hurt.shape, hurt.global_transform):
					return true
	return false


func _physics_process(_delta: float) -> void:
	sample_attack_segment()


func sample_attack_segment() -> void:
	if not segment_ledger or not _segment_active:
		return
	# 原始短帧可能在两次物理同步间结束；换帧立即查询当前原盒，持续帧再由物理时钟查询。
	# 不延长盒寿命、不把缺帧补成大盒，也不依赖延迟一帧的Area overlap缓存。
	var space := get_world_2d().direct_space_state
	for child: Node in get_children():
		if not child is CollisionShape2D or child.disabled or child.shape == null:
			continue
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = child.shape
		query.transform = child.global_transform
		query.collision_mask = collision_mask
		query.collide_with_areas = true
		query.collide_with_bodies = false
		for result: Dictionary in space.intersect_shape(query,128):
			var area: Node = result.collider
			if area is HurtBox and (area.collision_mask & collision_layer) != 0:
				var key_before := _segment_key
				area.receive_hit(self)
				if _segment_key != key_before or not _segment_active:
					return # 接触可能触发技能换段；不把旧查询结果喂给新段。


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if segment_ledger:
		return  # 本路径由HurtBox统一结算，避免body与area双发。
	CombatLog.hit(self, body, "[本段已命中过，忽略]" if body in _already_hit else "")
	if body in _already_hit:
		return

	var hurtbox := _find_hurtbox(body)
	if hurtbox == null:
		return

	_already_hit.append(body)

	var attacker_node: Node = owner if owner and "stats" in owner else get_parent()
	var attacker_atk: float = damage
	if attacker_node and "stats" in attacker_node:
		var s: Variant = attacker_node.stats
		if s and "attack" in s:
			attacker_atk = s.attack

	# 伤害直接用原值（2026-09-23 起去掉 armor 减免公式，待后续重定公式）
	var final_dmg: float = attacker_atk

	var target_node := hurtbox.get_parent()
	if target_node and target_node.has_method(&"take_damage"):
		target_node.take_damage(final_dmg, attacker_node)

	hit_resolved.emit(hurtbox, final_dmg, {}) # 未映射旧物理体路径，明确保留旧反馈。
	hit_landed.emit(hurtbox, final_dmg)


func _find_hurtbox(node: Node) -> Node:
	if node.has_method(&"hurt") or node.is_in_group(&"hurtbox"):
		return node
	for child in node.get_children():
		var found := _find_hurtbox(child)
		if found != null:
			return found
	return null


func reset_hits() -> void:
	_already_hit.clear()
