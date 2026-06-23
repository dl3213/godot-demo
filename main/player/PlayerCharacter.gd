class_name PlayerCharacter extends CharacterBody2D

# ── 导出变量 ──────────────────────────────────────────────
@export var stats: BaseStats
@export var character_id: String
@export var grow_type: int = 0  # 0=基础, 1=力量型, 2=敏捷型, 3=智力型（预留）

# ── 状态变量 ──────────────────────────────────────────────
var facing_right: bool = true

# ── 信号 ──────────────────────────────────────────────────
signal hp_changed(old_value: float, new_value: float, max_value: float)
signal mp_changed(old_value: float, new_value: float, max_value: float)
signal sp_changed(old_value: float, new_value: float, max_value: float)
signal damage_taken(amount: float, source)
signal skill_used(skill_id: String)
signal level_up(level: int)
signal died()

# ── 公共方法 ──────────────────────────────────────────────
func take_damage(damage: float, source = null) -> void:
	var old_hp := stats.hp
	stats.hp = max(0.0, stats.hp - damage)
	hp_changed.emit(old_hp, stats.hp, stats.hp_max)
	damage_taken.emit(damage, source)
	if stats.hp <= 0.0:
		died.emit()

func use_skill(skill_id: String) -> bool:
	push_warning("use_skill() 未在子类中实现: " + skill_id)
	return false

func is_facing_right() -> bool:
	return facing_right
