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
var _hurt_tween: Tween = null      # 受击闪白 tween（连续受击时先 kill 旧的）
static var _hit_sfx_cache: Array[AudioStream] = []  # 受击音效流缓存（全敌人共享，只加载一次）
var _knockback_tween: Tween = null # 击退位移 tween（连续受击时先 kill 旧的）

## 击退位移倍率/时长：knockback(50,-20) 为基准，×KNOCKBACK_SCALE 得实际位移
const KNOCKBACK_SCALE := 2.0
const KNOCKBACK_TIME := 0.12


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
	# 命中反馈：受击闪白 + 击退
	_flash_hurt()
	apply_knockback(knockback)
	if ai_state_machine:
		ai_state_machine.switch_state(AIStateMachine.StateType.DAMAGE)


## 受击闪白（modulate tween；时长取 stats.hit_stun_duration 的一半，成对回到白色）
func _flash_hurt() -> void:
	if animated_sprite == null:
		return
	if _hurt_tween != null and _hurt_tween.is_valid():
		_hurt_tween.kill()  # 连续受击时避免多个 tween 叠加
	animated_sprite.modulate = Color.WHITE
	var d: float = maxf(0.05, (stats.hit_stun_duration if stats else 0.3) * 0.5)
	_hurt_tween = create_tween()
	_hurt_tween.tween_property(animated_sprite, "modulate", Color(1.0, 0.45, 0.45), d)
	_hurt_tween.tween_property(animated_sprite, "modulate", Color.WHITE, d)


## 受击击退：按 HitBox.knockback 做短距位移（tween，不干扰 AI 移动/物理帧 clamp）
func apply_knockback(kb: Vector2) -> void:
	if kb == Vector2.ZERO:
		return
	if _knockback_tween != null and _knockback_tween.is_valid():
		_knockback_tween.kill()  # 连击时后一击接管位移，避免叠加飞出
	var target := position + kb * KNOCKBACK_SCALE
	_knockback_tween = create_tween()
	_knockback_tween.tween_property(self, "position", target, KNOCKBACK_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 播放通用受击音效（随机取一）
func _play_hit_sfx() -> void:
	if _hit_sfx == null or HIT_SFX_PATHS.is_empty():
		return
	if _hit_sfx_cache.is_empty():  # 首次预加载全部受击音（热路径不再 load）
		for p: String in HIT_SFX_PATHS:
			var st: AudioStream = load(p) as AudioStream
			if st != null:
				_hit_sfx_cache.append(st)
	if _hit_sfx_cache.is_empty():
		return
	_hit_sfx.stream = _hit_sfx_cache[randi() % _hit_sfx_cache.size()]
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
