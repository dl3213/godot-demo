class_name AIStateMachine extends Node

##
##   ai_state_machine.add_state(AIStateMachine.StateType.IDLE, IdleState.new())
##   ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)

enum StateType {
	IDLE,
	PATROL,
	CHASE,
	ATTACK,
	DAMAGE,
	DEATH,
	ALERT
}

var _states: Dictionary = {}        # StateType -> AIState
var _current_type: StateType = StateType.IDLE
var _current_state: AIState = null
var _host: Node = null


func _ready() -> void:
	_host = get_parent()


func add_state(type: StateType, state: AIState) -> void:
	_states[type] = state


func switch_state(new_type: StateType, restart: bool = false) -> void:
	if _current_state != null and _current_type == StateType.DEATH: return
	if not _states.has(new_type):
		push_error("AIStateMachine: 状态未注册: ", StateType.keys()[new_type])
		return

	# ⚠️ 必须带 _current_state != null 判断：_current_type 初值即 IDLE，
	# 首次 switch_state(IDLE) 若直接 return，_current_state 永远为 null → 所有状态不 update（AI 完全不动）
	if new_type == _current_type and _current_state != null and not restart:
		return

	if _current_state:
		_current_state.exit(_host)

	_current_type = new_type
	_current_state = _states[new_type]
	_current_state.enter(_host)


func _process(delta: float) -> void:
	if _host is BaseEnemy and _host._hitstop_scale() == 0.0:
		_host.velocity = Vector2.ZERO
		return
	if _host.has_method("advance_ai_clock"): _host.advance_ai_clock(delta)
	if _current_state:
		_current_state.update(_host, delta)


func get_current_type() -> StateType:
	return _current_type


func has_state(type: StateType) -> bool:
	return _states.has(type)
