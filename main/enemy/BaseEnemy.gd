class_name BaseEnemy extends CharacterBody2D


signal died
signal hp_changed(old_value: float, new_value: float, max_value: float)
signal damage_taken(amount: float, source)

@export var stats: BaseStats

## 通用受击音效（sounds_effect.npk 解包，所有敌人共用；空则无受击音）
const HIT_SFX_PATHS: Array[String] = [
	"res://main/enemy/sound/hit/hit_slash_01.ogg",
	"res://main/enemy/sound/hit/hit_slash_02.ogg",
	"res://main/enemy/sound/hit/hit_slash_03.ogg",
	"res://main/enemy/sound/hit/hit_slash_04.ogg",
	"res://main/enemy/sound/hit/hit_slash_05.ogg",
]

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var hurt_box: HurtBox = $HurtBox
@onready var hit_box: HitBox = $HitBox
@onready var detection_area: Area2D = $DetectionArea
@onready var ai_state_machine: AIStateMachine = $AIStateMachine

var _hit_sfx: AudioStreamPlayer = null


func _ready() -> void:
	add_to_group("enemy")

	if hurt_box:
		hurt_box.damage_received.connect(_on_hurtbox_damage_received)

	# 代码构建受击音效播放器（不依赖具体敌人 tscn 是否有音频节点）
	_hit_sfx = AudioStreamPlayer.new()
	_hit_sfx.name = "HitSFX"
	_hit_sfx.volume_db = -8.0
	add_child(_hit_sfx)


func _on_hurtbox_damage_received(damage: float, knockback: Vector2) -> void:
	if stats and stats.hp <= 0:
		return
	_play_hit_sfx()
	# 伤害结算：攻击力 - 防御*0.5（与 HitBox 伤害公式一致），最低 1
	var final_dmg: float = max(1.0, damage - (stats.armor if stats else 0.0) * 0.5)
	take_damage(final_dmg, null)
	if ai_state_machine:
		ai_state_machine.switch_state(AIStateMachine.StateType.DAMAGE)


## 播放通用受击音效（随机取一）
func _play_hit_sfx() -> void:
	if _hit_sfx == null or HIT_SFX_PATHS.is_empty():
		return
	var stream: AudioStream = load(HIT_SFX_PATHS[randi() % HIT_SFX_PATHS.size()]) as AudioStream
	if stream == null:
		return
	_hit_sfx.stream = stream
	_hit_sfx.play()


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
