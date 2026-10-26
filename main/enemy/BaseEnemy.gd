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

## Hit stop（卡肉/顿帧）：P0 常量（P1 改数据驱动）；冻结 = speed_scale 乘 0
const HITSTOP_VICTIM_MS: float = 100.0
const HITSTOP_ATTACKER_MS: float = 60.0
var _hitstop_until_ms: int = 0
var _hitstop_timer: Timer = null
var _dead := false


func _ready() -> void:
	HitFeedback.data() # 初始化缓存；首次命中不做配置IO。
	add_to_group("enemy")
	# 碰撞层唯一来源 = CombatLayers（场景文件不再写裸数字）
	CombatLayers.apply(self, "enemy")

	if hurt_box:
		hurt_box.damage_received.connect(_on_hurtbox_damage_received)
	if hit_box and not hit_box.hit_resolved.is_connected(_on_hit_landed):
		hit_box.hit_resolved.connect(_on_hit_landed)

	# 代码构建受击音效播放器（不依赖具体敌人 tscn 是否有音频节点）
	_hit_sfx = AudioStreamPlayer.new()
	_hit_sfx.name = "HitSFX"
	_hit_sfx.volume_db = -8.0
	add_child(_hit_sfx)


func _on_hurtbox_damage_received(damage: float, _knockback: Vector2) -> void:
	if stats and stats.hp <= 0:
		return
	# 伤害直接用原值（2026-09-23 起去掉 armor 减免公式，待后续重定公式）
	take_damage(damage, HitFeedback.source_actor(hurt_box.current_hit_feedback))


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
	get_tree().root.get_node("EventBus").sfx_play_stream.emit(_hit_sfx_cache[randi() % _hit_sfx_cache.size()], -8.0, 0.0)


## 敌人作攻方命中目标（己方 HitBox.hit_landed 回发）：冻结自身（攻方 hit stop）
func _on_hit_landed(_target: Node, _damage: float, feedback: Dictionary = {}) -> void:
	apply_hitstop(HitFeedback.stop_ms(feedback, false, HITSTOP_ATTACKER_MS))


# ============================================================================
# Hit stop（卡肉/顿帧）
# ============================================================================

## 冻结自身动画时钟 ms 毫秒；多次命中取较晚到期（max 续期）。
## 到期用 Timer 唤醒（墙钟判定，不受节点冻结影响）：不用 _process——部分子类覆写
## _process 却不调 super（历史上 DarkSlayer 即如此，该敌人 2026-10-03 已删），基类 _process 不保证执行。
func apply_hitstop(ms: float) -> void:
	if ms <= 0.0:
		return
	_hitstop_until_ms = maxi(_hitstop_until_ms, Time.get_ticks_msec() + int(ms))
	if _hitstop_timer == null:
		_hitstop_timer = Timer.new()
		_hitstop_timer.one_shot = true
		_hitstop_timer.timeout.connect(_on_hitstop_timeout)
		add_child(_hitstop_timer)
	_refresh_anim_speed()
	_hitstop_timer.start(maxf(0.001, (_hitstop_until_ms - Time.get_ticks_msec()) * 0.001))


func _on_hitstop_timeout() -> void:
	if Time.get_ticks_msec() < _hitstop_until_ms:
		_hitstop_timer.start(maxf(0.001, (_hitstop_until_ms - Time.get_ticks_msec()) * 0.001))
		return
	_hitstop_until_ms = 0
	_refresh_anim_speed()


## 冻结因子：冻结中 = 0，否则 = 1。
func _hitstop_scale() -> float:
	return 0.0 if Time.get_ticks_msec() < _hitstop_until_ms else 1.0


## 敌人正常倍速恒 1.0（fps 烘进 SpriteFrames）→ 直接写冻结因子。
func _refresh_anim_speed() -> void:
	if is_instance_valid(animated_sprite):
		animated_sprite.speed_scale = _hitstop_scale()


func take_damage(amount: float, source = null) -> void:
	if not stats or stats.hp <= 0 or amount <= 0.0 or _dead:
		return
	var incoming: Dictionary = hurt_box.current_hit_feedback if is_instance_valid(hurt_box) else {}
	apply_hitstop(HitFeedback.stop_ms(incoming, true, HITSTOP_VICTIM_MS))
	if not bool(incoming.get("native", false)): _play_hit_sfx()

	var old_hp := stats.hp
	stats.hp = max(0.0, stats.hp - amount)

	if old_hp != stats.hp:
		hp_changed.emit(old_hp, stats.hp, stats.hp_max)
	damage_taken.emit(amount, source)

	if stats.hp <= 0:
		die()
	else:
		_flash_hurt()
		if ai_state_machine and ai_state_machine.has_state(AIStateMachine.StateType.DAMAGE):
			ai_state_machine.switch_state(AIStateMachine.StateType.DAMAGE, true)


func die() -> void:
	if _dead: return
	_dead = true
	velocity = Vector2.ZERO
	if hit_box:
		hit_box.set_attack_segment(false, "")
		for child: Node in hit_box.get_children():
			if child is CollisionShape2D: child.set_deferred("disabled", true)
	if ai_state_machine and ai_state_machine.has_state(AIStateMachine.StateType.DEATH):
		ai_state_machine.switch_state(AIStateMachine.StateType.DEATH)
	died.emit()
