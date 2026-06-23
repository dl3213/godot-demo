class_name BaseStats extends Resource

@export var hp: float = 100
@export var mp: float = 100
@export var sp: float = 100 # 战意?精力条?
@export var attack: float = 10 # 攻击
@export var armor: float = 10 # 防御
@export var attack_speed: float = 10 # 攻速
@export var move_speed: float = 10 # 移速
@export var hp_max: float = 100
@export var mp_max: float = 100
@export var sp_max: float = 100
@export var hit_stun_duration: float = 0.3  # 受击僵直时间（秒）

func _init():
	pass
