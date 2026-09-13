class_name HitBox extends Area2D

signal hit_landed(target: Node, damage: float)

@export var damage: float = 10.0
@export var knockback: Vector2 = Vector2(50, -20)

# ┌───────────────────┬──────────────────┬──────────────────┐
# ├───────────────────┼──────────────────┼──────────────────┤
# └───────────────────┴──────────────────┴──────────────────┘

var _already_hit: Array[Node] = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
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

	var target_armor: float = 0.0
	if "owner_stats" in hurtbox:
		var ts: Variant = hurtbox.owner_stats
		if ts and "armor" in ts:
			target_armor = ts.armor

	# ⚠️ 本路径(body_entered)与 HurtBox 路径(area_entered)都会做 armor 减免：
	#    同一目标只应走其中一条（当前玩家/敌人攻击盒均走 area 路径，本路径仅备用于打 PhysicsBody）；
	#    若将来两者同时可达，需改为"只在受击方结算"
	var final_dmg: float = max(1.0, attacker_atk - target_armor * 0.5)

	var target_node := hurtbox.get_parent()
	if target_node and target_node.has_method(&"take_damage"):
		target_node.take_damage(final_dmg, attacker_node)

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
