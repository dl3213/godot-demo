class_name BaseEnemy extends CharacterBody2D

## 基础敌人类
## 子节点结构：
##   AnimatedSprite2D  - 动画精灵
##   HurtBox           - 受击判定（接收伤害）
##   HitBox            - 攻击判定（造成伤害）
##   DetectionArea     - 检测区域（Area2D，用于发现玩家等目标）
##   AIStateMachine    - 状态机

signal died
signal hp_changed(old_value: float, new_value: float, max_value: float)
signal damage_taken(amount: float, source)

## 属性
@export var stats: BaseStats

## 子节点引用
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hurt_box: HurtBox = $HurtBox
@onready var hit_box: HitBox = $HitBox
@onready var detection_area: Area2D = $DetectionArea
@onready var ai_state_machine: AIStateMachine = $AIStateMachine


func _ready() -> void:
	add_to_group("enemy")

	if hurt_box:
		hurt_box.damage_received.connect(_on_hurtbox_damage_received)


## HurtBox 收到伤害信号时的处理
## 注意：实际 HP 扣除由 HitBox → take_damage() 流程处理
## 此函数仅处理状态切换和受击反应
func _on_hurtbox_damage_received(_damage: float, _knockback: Vector2) -> void:
	if stats and stats.hp <= 0:
		return
	if ai_state_machine:
		ai_state_machine.switch_state(AIStateMachine.StateType.DAMAGE)


## 承受伤害（由 HitBox 或外部系统调用）
func take_damage(amount: float, source = null) -> void:
	if not stats or stats.hp <= 0:
		return

	var old_hp := stats.hp
	stats.hp = max(0.0, stats.hp - amount)

	if old_hp != stats.hp:
		hp_changed.emit(old_hp, stats.hp, stats.hp_max)
	damage_taken.emit(amount, source)

	if stats.hp <= 0:
		die()


## 死亡处理
func die() -> void:
	died.emit()
