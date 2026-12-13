class_name SkillData extends Resource

## 测试阶段统一调整实际耗蓝和施放冷却，保留原始副本数据。蓄力、连段和持续时间独立。
const MP_COST_SCALE: float = 0.0
const COOLDOWN_SCALE: float = 0.0

static func effective_mp_cost(source_cost: float) -> float:
	return source_cost * MP_COST_SCALE

static func effective_cooldown(source_seconds: float) -> float:
	return source_seconds * COOLDOWN_SCALE

enum SkillType {
	ACTIVE,
	PASSIVE,
	BUFF
}

enum SkillCategory {
	NONE,
	PHYSICAL,
	MAGICAL,
	HEAL,
	SUPPORT,
	SPECIAL
}

@export var skill_id: String = ""
@export var name: String = ""
@export var description: String = ""
@export var icon: Texture2D
@export var animation_name: String = ""
@export var animation_names: Array[String] = []  # 多段技能动画序列（顺序播放）
@export var key_chain: bool = false  # true=段间等按键推进（像普攻连招）；false=一次按键自动连播全部段
@export var damage: int = 0
@export var mp_cost: int = 0
@export var sp_cost: int = 0
@export var cooldown: float = 0.0
@export var level_required: int = 1
@export var max_level: int = 1
@export var type: SkillType = SkillType.ACTIVE
@export var category: SkillCategory = SkillCategory.NONE
@export var airborne_castable: bool = false
