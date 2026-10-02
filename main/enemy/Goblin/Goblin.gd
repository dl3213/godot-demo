class_name Goblin extends BaseEnemy
## 哥布林（洛兰普通怪）
## PVF 数据源: monster/Goblin/Goblin.mob（monster.lst id=1，Lv1-6 近战）
## 动作帧: sprite_monster_goblin_event.NPK → Animation_Goblin2/Stay|Move|Attack1|Damage1|Down
## 帧表: f0 待机蹲伏 / f1-4 攻击 / f5-6 受击 / f7-9 倒地 / f10 站立 / f11-15 行走 / f16 附加

const FRAME_DIR := "res://main/enemy/Goblin/assets/goblin/"
## 脚底 sprite 偏移（帧画布 200×200，脚底线 y≈156 → 居中偏移 -56）
const SPRITE_OFFSET := Vector2(0, -56)

## 帧目录（子类在 _init 覆盖，如投掷哥布林换 thrower 帧）
var frame_dir: String = FRAME_DIR

@export var attack_range: float = 60.0
## 面向（1 右 / -1 左），HitBox 判定盒随面向翻转
var facing: int = 1


func _ready() -> void:
	stats = BaseStats.new()
	stats.hp = 40
	stats.hp_max = 40
	stats.attack = 8
	stats.move_speed = 130
	stats.armor = 2

	super._ready()

	hurt_box.owner_stats = stats
	collision_layer = CombatLayers.ENEMY_BODY
	_setup_frames(FRAME_DIR)

	ai_state_machine.add_state(AIStateMachine.StateType.IDLE, State_Idle.new())
	ai_state_machine.add_state(AIStateMachine.StateType.PATROL, State_Patrol.new())
	ai_state_machine.add_state(AIStateMachine.StateType.CHASE, State_Chase.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ATTACK, State_Attack.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DAMAGE, State_Damage.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DEATH, State_Death.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ALERT, State_Alert.new())
	ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)


func _physics_process(_delta: float) -> void:
	# 行走带约束（feet 带 380~520，body 原点=脚底）
	position.y = clampf(position.y, 380.0, 520.0)
	# 面向同步（State_Chase 翻转 flip_h）→ 攻击判定盒随面向镜像
	# ⚠️ 偏移加在 CollisionShape2D 上（tscn 已含 (30,-24)），不可同时改 HitBox.position，
	#    否则与形状自身偏移叠加 → 判定盒跑到两倍偏移处，永远打不到目标
	facing = -1 if animated_sprite.flip_h else 1
	var hb_cs := hit_box.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if hb_cs:
		hb_cs.position.x = 30.0 * facing


## 动作帧组 → SpriteFrames（子类换帧目录/帧表覆盖 _build_anims）
func _setup_frames(dir: String) -> void:
	var sf := SpriteFrames.new()
	_build_anims(sf)
	animated_sprite.sprite_frames = sf
	animated_sprite.position = SPRITE_OFFSET
	animated_sprite.play("idle")
	animated_sprite.frame_changed.connect(_on_frame_hook)


func _build_anims(sf: SpriteFrames) -> void:
	_add_anim(sf, "idle", [0], true, 2.0)
	_add_anim(sf, "alert", [10], true, 2.0)
	_add_anim(sf, "walk", [11, 12, 13, 14, 15], true, 9.0)
	_add_anim(sf, "run", [11, 12, 13, 14, 15], true, 11.0)
	_add_anim(sf, "attack", [1, 2, 3, 4], false, 10.0)
	_add_anim(sf, "damage", [5, 6], false, 10.0)
	_add_anim(sf, "death", [7, 8, 9], false, 7.0)


func _add_anim(sf: SpriteFrames, anim: String, frames: Array, loop: bool, fps: float) -> void:
	if not sf.has_animation(anim):
		sf.add_animation(anim)
	sf.set_animation_speed(anim, fps)
	sf.set_animation_loop(anim, loop)
	for i: int in frames:
		sf.add_frame(anim, load(frame_dir + "frame_%02d.png" % i))


## 帧变化钩子：攻击判定盒仅在 attack 动画期间启用（避免站立也能打到玩家）；
## 投掷哥布林覆写时需 super._on_frame_hook()
func _on_frame_hook() -> void:
	var cs := hit_box.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs:
		cs.disabled = animated_sprite.animation != "attack"
