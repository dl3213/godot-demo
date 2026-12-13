class_name State_Damage extends AIState

var _timer := 0.0
var stun_duration := 0.3
func enter(host: Node) -> void:
	host.play_ai_animation("damage",true)
	host.velocity = Vector2.ZERO
	_timer = 0.0
func update(host: Node, delta: float) -> void:
	if host.stats and host.stats.hp <= 0:
		host.ai_state_machine.switch_state(AIStateMachine.StateType.DEATH)
		return
	_timer += delta
	if host is BaseEnemy and (host.is_stunned() or host.in_forced_hit_stun()): return
	if _timer < (host.stats.hit_stun_duration if host.stats else stun_duration): return
	# 源10000ms是控制hold；硬直到期离开，不等素材十秒结束。
	if host.find_ai_target() != null: host.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
	else: host.ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)
