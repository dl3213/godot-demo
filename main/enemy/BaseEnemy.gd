class_name BaseEnemy extends CharacterBody2D


signal died
signal hp_changed(old_value: float, new_value: float, max_value: float)
signal damage_taken(amount: float, source)

@export var stats: BaseStats

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hurt_box: HurtBox = $HurtBox
@onready var hit_box: HitBox = $HitBox
@onready var detection_area: Area2D = $DetectionArea
@onready var ai_state_machine: AIStateMachine = $AIStateMachine


func _ready() -> void:
	add_to_group("enemy")

	if hurt_box:
		hurt_box.damage_received.connect(_on_hurtbox_damage_received)


func _on_hurtbox_damage_received(_damage: float, _knockback: Vector2) -> void:
	if stats and stats.hp <= 0:
		return
	if ai_state_machine:
		ai_state_machine.switch_state(AIStateMachine.StateType.DAMAGE)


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


func die() -> void:
	died.emit()
