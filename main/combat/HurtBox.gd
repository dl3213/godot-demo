class_name HurtBox extends Area2D

signal damage_received(damage: float, knockback: Vector2)

@export var owner_stats: BaseStats
## 受击后无敌时长（秒）：0 = 无无敌（敌人用，保证连段每一击都生效）；
## 玩家侧可设 0.5 做受击保护
@export var invincible_time: float = 0.5

var _invincible: bool = false
var _invincible_timer: Timer
## 只在本次同步damage_received回调期间有效；嵌套命中恢复上层上下文。
var current_hit_feedback: Dictionary = {}

func _ready() -> void:
	CombatImpact.prepare()
	area_entered.connect(_on_area_entered)
	_invincible_timer = Timer.new()
	_invincible_timer.one_shot = true
	_invincible_timer.timeout.connect(_on_invincible_timeout)
	add_child(_invincible_timer)


func _on_area_entered(area: Area2D) -> void:
	var hit_box := area as HitBox
	if hit_box:
		receive_hit(hit_box)


func receive_hit(hit_box: HitBox, ignore_guard: bool = false) -> void:
	if _invincible:
		return
	if not hit_box.accept_segment_hit(self, ignore_guard):
		return
	if hit_box.contact_only:
		hit_box.contact_detected.emit(self)
		return
	CombatLog.hit(hit_box, self)
	CombatLog.line("结算：伤害 %s  击退 %s" % [str(hit_box.damage), str(hit_box.knockback)])
	var previous := current_hit_feedback
	var snapshot := hit_box.capture_feedback(self)
	current_hit_feedback = snapshot
	# 提前设保护，防同步回调重入；无敌和命中账本仍为独立机制。
	if invincible_time > 0.0:
		_invincible = true
		_invincible_timer.start(invincible_time)
	damage_received.emit(hit_box.damage, hit_box.knockback)
	CombatImpact.emit_hit(self, snapshot)
	hit_box.hit_resolved.emit(self, hit_box.damage, snapshot)
	hit_box.hit_landed.emit(self, hit_box.damage)  # 通知攻击方：命中成功（攻击方据此播命中音效/特效）
	current_hit_feedback = previous

func _on_invincible_timeout() -> void:
	_invincible = false

func is_invincible() -> bool:
	return _invincible
