class_name DarkSlayer extends BaseEnemy


@export var attack_range: float = 100.0
@export var detection_range: float = 400.0
@export var attack_cooldown: float = 1.5

var _attack_cooldown_left: float = 0.0


func _ready() -> void:
	super._ready()

	stats = BaseStats.new()
	stats.hp = 200.0
	stats.hp_max = 200.0
	stats.attack = 30.0
	stats.move_speed = 140.0
	stats.armor = 15.0
	stats.attack_speed = 1.0
	stats.hit_stun_duration = 0.5

	collision_layer = CombatLayers.ENEMY_BODY
	detection_area.collision_mask = CombatLayers.PLAYER_BODY

	ai_state_machine.add_state(AIStateMachine.StateType.IDLE,   State_Idle.new())
	ai_state_machine.add_state(AIStateMachine.StateType.PATROL, State_Patrol.new())
	ai_state_machine.add_state(AIStateMachine.StateType.CHASE,  State_Chase.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ATTACK, State_Attack.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DAMAGE, State_Damage.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DEATH,  State_Death.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ALERT,  State_Alert.new())

	ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)


func _process(delta: float) -> void:
	if _attack_cooldown_left > 0.0:
		_attack_cooldown_left -= delta


func can_attack() -> bool:
	return _attack_cooldown_left <= 0.0


func start_attack_cooldown() -> void:
	_attack_cooldown_left = attack_cooldown
