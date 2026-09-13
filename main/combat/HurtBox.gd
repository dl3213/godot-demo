class_name HurtBox extends Area2D

signal damage_received(damage: float, knockback: Vector2)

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

func _on_area_entered(area: Area2D) -> void:
	if _invincible:
		return
	var hit_box := area as HitBox
	if not hit_box:
		return
	damage_received.emit(hit_box.damage, hit_box.knockback)
	if invincible_time <= 0.0:
		return  # 无无敌帧：下一次命中立即生效
	_invincible = true
	_invincible_timer.start(invincible_time)

func _on_invincible_timeout() -> void:
	_invincible = false

func is_invincible() -> bool:
	return _invincible
