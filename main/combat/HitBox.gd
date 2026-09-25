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

	# 伤害直接用原值（2026-09-23 起去掉 armor 减免公式，待后续重定公式）
	var final_dmg: float = attacker_atk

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
