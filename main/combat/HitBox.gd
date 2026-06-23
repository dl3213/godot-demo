class_name HitBox extends Area2D

## 命中时发射，target 是受伤的目标节点
signal hit_landed(target: Node, damage: float)

## 基础伤害值
@export var damage: float = 10.0
## 击退向量 (方向, 力度)
@export var knockback: Vector2 = Vector2(50, -20)
## 受击硬直时间 (秒)
@export var hit_stun: float = 0.3

# 碰撞层配置 (在编辑器属性面板中设置):
# ┌───────────────────┬──────────────────┬──────────────────┐
# │ 用途              │ collision_layer  │ mask             │
# ├───────────────────┼──────────────────┼──────────────────┤
# │ 玩家攻击 HitBox   │ 4  (第3层)       │ 64  (第7层)      │
# │ 敌人攻击 HitBox   │ 8  (第4层)       │ 32  (第6层)      │
# └───────────────────┴──────────────────┴──────────────────┘

var _already_hit: Array[Node] = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if body in _already_hit:
		return

	var hurtbox := _find_hurtbox(body)
	if hurtbox == null:
		return

	_already_hit.append(body)

	# ── 伤害公式：final_dmg = max(1, attacker_atk - target_armor * 0.5) ──
	var attacker_node: Node = owner if owner and "stats" in owner else get_parent()
	var attacker_atk: float = damage  # 默认使用 HitBox 的基础伤害
	if attacker_node and "stats" in attacker_node:
		var s: Variant = attacker_node.stats
		if s and "attack" in s:
			attacker_atk = s.attack

	var target_armor: float = 0.0
	if "owner_stats" in hurtbox:
		var ts: Variant = hurtbox.owner_stats
		if ts and "armor" in ts:
			target_armor = ts.armor

	var final_dmg: float = max(1.0, attacker_atk - target_armor * 0.5)

	# 调用 target 的 take_damage 方法（PlayerCharacter 已实现）
	var target_node := hurtbox.get_parent()
	if target_node and target_node.has_method(&"take_damage"):
		target_node.take_damage(final_dmg, attacker_node)

	hit_landed.emit(hurtbox, final_dmg)


## 递归查找节点及其子节点中是否包含 HurtBox 组件
func _find_hurtbox(node: Node) -> Node:
	if node.has_method(&"hurt") or node.is_in_group(&"hurtbox"):
		return node
	for child in node.get_children():
		var found := _find_hurtbox(child)
		if found != null:
			return found
	return null


## 重置命中记录（用于连续攻击 / 多段判定）
func reset_hits() -> void:
	_already_hit.clear()
