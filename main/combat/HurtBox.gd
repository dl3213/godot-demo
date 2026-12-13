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
## 命中账本通过后、结算前可由接招方消费本段。未注册时沿用普通伤害流程。
var intercept_hit: Callable
## 通过免疫、格挡和命中去重后才计入目标身上的附加伤害。
var hit_bonus: Callable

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
	if not ignore_guard and intercept_hit.is_valid() and intercept_hit.call(hit_box):
		return
	var previous := current_hit_feedback
	var snapshot := hit_box.capture_feedback(self)
	var amount := hit_box.damage
	if hit_box.target_multiplier.is_valid():
		amount *= float(hit_box.target_multiplier.call(self, snapshot))
	if amount > 0.0 and hit_bonus.is_valid():
		amount += float(hit_bonus.call())
	CombatLog.hit(hit_box, self)
	CombatLog.line("结算：伤害 %s  击退 %s" % [str(amount), str(hit_box.knockback)])
	current_hit_feedback = snapshot
	# 提前设保护，防同步回调重入；无敌和命中账本仍为独立机制。
	if invincible_time > 0.0:
		_invincible = true
		_invincible_timer.start(invincible_time)
	damage_received.emit(amount, hit_box.knockback)
	CombatImpact.emit_hit(self, snapshot)
	hit_box.hit_resolved.emit(self, amount, snapshot)
	hit_box.hit_landed.emit(self, amount)
	current_hit_feedback = previous

func _on_invincible_timeout() -> void:
	_invincible = false

func is_invincible() -> bool:
	return _invincible

func clear_invincibility() -> void:
	_invincible_timer.stop()
	_invincible = false
