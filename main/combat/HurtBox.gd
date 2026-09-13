class_name HurtBox extends Area2D

signal damage_received(damage: float, knockback: Vector2)

## 碰撞日志开关：打印「谁的什么碰撞箱 → 谁的什么碰撞箱」（调试用，发布可关）
const LOG_HITS := true

@export var owner_stats: BaseStats
## 受击后无敌时长（秒）：0 = 无无敌（敌人用，保证连段每一击都生效）；
## 玩家侧可设 0.5 做受击保护
@export var invincible_time: float = 0.5

var _invincible: bool = false
var _invincible_timer: Timer

func _ready() -> void:
	area_entered.connect(_on_area_entered)
	_invincible_timer = Timer.new()
	_invincible_timer.one_shot = true
	_invincible_timer.timeout.connect(_on_invincible_timeout)
	add_child(_invincible_timer)


## 碰撞箱描述：「宿主名 的 节点名(类型)」——供日志使用
static func describe(area: Node) -> String:
	if area == null:
		return "<null>"
	var host: Node = area.get_parent()
	var host_name := str(host.name) if host != null else "?"
	return "%s 的「%s」(%s)" % [host_name, str(area.name), area.get_class()]


func _on_area_entered(area: Area2D) -> void:
	if LOG_HITS:
		print("[碰撞] 攻击方 %s  →  受击方 %s%s" % [
			describe(area), describe(self),
			"  [被无敌帧忽略]" if _invincible else ""])
	if _invincible:
		return
	var hit_box := area as HitBox
	if not hit_box:
		if LOG_HITS:
			print("      └ 对方不是 HitBox，忽略")
		return
	if LOG_HITS:
		print("      └ 结算：伤害 %s  击退 %s" % [str(hit_box.damage), str(hit_box.knockback)])
	damage_received.emit(hit_box.damage, hit_box.knockback)
	hit_box.hit_landed.emit(self, hit_box.damage)  # 通知攻击方：命中成功（攻击方据此播命中音效/特效）
	if invincible_time <= 0.0:
		return  # 无无敌帧：下一次命中立即生效
	_invincible = true
	_invincible_timer.start(invincible_time)

func _on_invincible_timeout() -> void:
	_invincible = false

func is_invincible() -> bool:
	return _invincible
