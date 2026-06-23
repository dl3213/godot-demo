class_name AIStateMachine extends Node

## AI 状态机
## 管理 7 个状态：IDLE / PATROL / CHASE / ATTACK / DAMAGE / DEATH / ALERT
## 使用方法：在 BaseEnemy（或子类）的 _ready 中注册状态，再调用 switch_state()
##
## 示例：
##   ai_state_machine.add_state(AIStateMachine.StateType.IDLE, IdleState.new())
##   ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)

enum StateType {
	IDLE,    ## 待机
	PATROL,  ## 巡逻
	CHASE,   ## 追击
	ATTACK,  ## 攻击
	DAMAGE,  ## 受击
	DEATH,   ## 死亡
	ALERT    ## 警戒
}

var _states: Dictionary = {}        # StateType -> AIState
var _current_type: StateType = StateType.IDLE
var _current_state: AIState = null
var _host: Node = null


func _ready() -> void:
	_host = get_parent()


## 注册状态实例到指定类型
func add_state(type: StateType, state: AIState) -> void:
	_states[type] = state


## 切换到新状态（自动调用 exit → enter）
func switch_state(new_type: StateType) -> void:
	if not _states.has(new_type):
		push_error("AIStateMachine: 状态未注册: ", StateType.keys()[new_type])
		return

	if new_type == _current_type:
		return

	if _current_state:
		_current_state.exit(_host)

	_current_type = new_type
	_current_state = _states[new_type]
	_current_state.enter(_host)


## 每帧驱动当前状态的 update
func _process(delta: float) -> void:
	if _current_state:
		_current_state.update(_host, delta)


## 获取当前状态类型
func get_current_type() -> StateType:
	return _current_type


## 检查某状态是否已注册
func has_state(type: StateType) -> bool:
	return _states.has(type)
