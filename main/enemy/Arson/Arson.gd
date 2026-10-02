class_name Arson extends BaseEnemy

## Arson - Basic enemy | stats: hp=80, attack=15, move_speed=120, attack_range=80, detection_range=300

@export var attack_range: float = 80.0

@onready var audio_player: AudioStreamPlayer = $AudioStreamPlayer


func _ready() -> void:
	# Set base stats before super._ready()
	stats = BaseStats.new()
	stats.hp = 80
	stats.hp_max = 80
	stats.attack = 15
	stats.move_speed = 120

	super._ready()

	# Set stats for HurtBox damage calculation
	hurt_box.owner_stats = stats

	# Set collision layer
	collision_layer = CombatLayers.ENEMY_BODY

	# Build 2-frame SpriteFrames (0.5s/frame = 2fps)
	_setup_breathing_animation()

	# Register 7 states for AI state machine
	ai_state_machine.add_state(AIStateMachine.StateType.IDLE, State_Idle.new())
	ai_state_machine.add_state(AIStateMachine.StateType.PATROL, State_Patrol.new())
	ai_state_machine.add_state(AIStateMachine.StateType.CHASE, State_Chase.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ATTACK, State_Attack.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DAMAGE, State_Damage.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DEATH, State_Death.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ALERT, State_Alert.new())

	# Start with IDLE
	ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)


func _setup_breathing_animation() -> void:
	## Build 2-frame SpriteFrames at 2fps
	var tex1: Texture2D = preload("res://main/enemy/Arson/frame_1.png")
	var tex2: Texture2D = preload("res://main/enemy/Arson/frame_2.png")

	var sf := SpriteFrames.new()
	var anim_names := ["idle", "walk", "run", "attack", "damage", "death", "alert"]
	var looping_anims := ["idle", "walk", "run", "alert"]

	for anim_name in anim_names:
		sf.add_animation(anim_name)
		sf.add_frame(anim_name, tex1, 0.5)
		sf.add_frame(anim_name, tex2, 0.5)
		sf.set_animation_loop(anim_name, anim_name in looping_anims)

	animated_sprite.sprite_frames = sf
	animated_sprite.play("idle")


func die() -> void:
	super.die()
	if audio_player and audio_player.stream:
		audio_player.play()
	# 节点释放统一由 State_Death 处理（2026-09-02 修复：删除 await+queue_free，消除双重释放）


