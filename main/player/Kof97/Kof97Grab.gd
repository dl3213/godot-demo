extends "res://main/player/SkillGrab.gd"
## 琴月阳的冲刺只看身前同纵深的敌人，实际抓取须经肘击伤害确认。
## 目标位置、举起高度和引爆伤害为工程适配。静态沙包只结算，不搬动。

const Attack := preload("res://main/player/Kof97/Kof97HitBox.gd")
var hit: Attack
var spec: Dictionary = {}
var active: bool = false


func _init(actor: BasePlayerCharacter, attack: Attack) -> void:
	super(actor)
	hit = attack
	player.tree_exiting.connect(release)


func nearest(facing_scale: float, reach: float) -> HurtBox:
	var candidate: HurtBox
	var distance := INF
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var enemy := node as BaseEnemy
		if enemy == null or enemy.is_queued_for_deletion() or not enemy.can_process() or not hit.in_depth(enemy):
			continue
		var gap := (enemy.global_position.x - player.global_position.x) / facing_scale
		if gap <= 0.0 or gap > reach or gap >= distance:
			continue
		if _acceptable(enemy.hurt_box) and not enemy.hurt_box.is_queued_for_deletion() and not enemy.hurt_box.is_invincible():
			candidate = enemy.hurt_box
			distance = gap
	return candidate


func throw_frame(index: int, facing_scale: float, windup: bool = false) -> void:
	# 投技没有主动攻击盒。锚点是按出手帧和落点做的工程映射，随角色朝向翻转。
	var point: Array = spec.windup[index] if windup else spec.anchors[index]
	hold_at(player.global_position + Vector2(float(point[0]) * facing_scale, float(point[1]) * absf(facing_scale)))
	if is_instance_valid(moved) and moved.has_method("bound_ai_point"):
		var bounded: Vector2 = moved.call("bound_ai_point", moved.global_position)
		moved.global_position.x = bounded.x


func contact(victim: Node) -> void:
	if active or not victim.get_parent() is BaseEnemy:
		return
	hit.set_attack_segment(false, "")
	if confirm(victim):
		active = true
		hit.held = target


func valid_target() -> bool:
	return active and is_instance_valid(target) and target.is_inside_tree() and not target.is_queued_for_deletion() and not target.get_parent().is_queued_for_deletion() and not target_dead()


func place(facing_scale: float, raised: bool) -> void:
	var anchor: Array = spec.anchor
	var y := float(anchor[1]) + (float(spec.get("burst_offset_y", -32.0)) if raised else 0.0)
	hold_at(player.global_position + Vector2(float(anchor[0]) * facing_scale, y * absf(facing_scale)))


func burst(impact_sound: int) -> void:
	if not valid_target():
		release()
		return
	var victim := target as HurtBox
	# 屑风只换位，不能派发零伤害命中或触发受击保护。
	if float(spec.burst_damage) <= 0.0:
		release()
		return
	hit.damage = float(spec.burst_damage)
	hit.set_impact(int(spec.burst_act), impact_sound)
	# 引爆或摔落只对已抓住的目标结算一次，先恢复目标再让死亡处理接管。
	release()
	victim.receive_hit(hit, true)


func release() -> void:
	if is_instance_valid(moved) and target_dead():
		actor_physics = false
		ai_process = false
	super.release()
	if is_instance_valid(hit):
		hit.held = null
	active = false
