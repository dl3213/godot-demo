class_name BaseStats extends Resource

@export var hp: float = 100
@export var mp: float = 100
@export var sp: float = 100
## ⚠️ 语义（2026-09-23 考证）：承载 DNF PVF `[physical attack]` = **力量（STR）**，不是"物理攻击力"
## 普攻由力量与基础物攻计算，独立技能倍率仍按各自逻辑取值。
@export var attack: float = 10
## ⚠️ 语义：承载 DNF PVF `[physical defense]` = **体力（VIT）**，不是"物理防御力"。
@export var armor: float = 10
@export var attack_speed: float = 10
@export var move_speed: float = 10
@export var hp_max: float = 100
@export var mp_max: float = 100
@export var sp_max: float = 100
@export var hit_stun_duration: float = 0.3

func _init():
	pass
