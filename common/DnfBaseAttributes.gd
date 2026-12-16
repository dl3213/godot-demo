extends RefCounted
## 神迹新生未转职、空装备栏。2026-12-15 同账号三职业 Lv1 / Lv90 实测。
## 等级成长只读取 CHR 第一组，保留原始三速、跳跃与各转职数据。

const ADVENTURE_STATS := 140 # 当前账号 Lv8 冒险团四维
const TITLE_BOOK_HP_MP := 150 # 称号簿默认生命、魔法上限
const EMPTY_INDEPENDENT := 23 # 三职业空槽面板减去地下城等级表，两个等级均为 23
const STAT_SCALE := 250
const DEFENSE_PER_STAT := 5
const DEFENSE_PER_LEVEL := 200

## etc/etcparameter.etc [skill damage base parameter dungeon] 第 2 列，索引从 Lv1 开始。
const INDEPENDENT_BY_LEVEL := [
	63, 72, 80, 89, 97, 105, 114, 122, 131, 139,
	147, 156, 164, 173, 181, 189, 198, 206, 215, 223,
	231, 240, 248, 257, 265, 273, 282, 290, 299, 307,
	315, 324, 332, 341, 349, 357, 366, 374, 383, 391,
	399, 408, 416, 425, 433, 441, 450, 458, 467, 475,
	486, 496, 507, 517, 528, 538, 549, 559, 570, 580,
	591, 601, 612, 622, 633, 643, 654, 664, 675, 685,
	696, 706, 717, 727, 738, 748, 759, 769, 780, 790,
	801, 811, 822, 832, 843, 853, 864, 874, 885, 895,
]

static func build(chr_data: Dictionary, base: Dictionary) -> Dictionary:
	if base.is_empty():
		return {}
	var initial: Dictionary = chr_data.get("initial_value", {})
	var types: Array = chr_data.get("growtypes", [])
	if initial.is_empty() or types.is_empty() or int(types[0].get("index", -1)) != 1:
		push_error("未转职属性缺少 CHR 初始值或第一组成长数据")
		return {}
	var growth: Dictionary = types[0]["attributes"]
	var level := clampi(int(base["level"]), 1, INDEPENDENT_BY_LEVEL.size())
	var result := {"level": level}
	# CHR 的 4.2 等成长是单精度浮点，按十分位累加后再截断，避免整数边界少一点。
	for key: String in growth:
		var first := roundi(float(initial[key]) * 10.0)
		var step := roundi(float(growth[key]) * 10.0)
		result[key] = floori((first + step * (level - 1)) / 10.0)
	# 女鬼剑空槽仍有额外加成，与默认上衣、头发、下装、鞋及 upperset 三件效果吻合。
	var avatar: Dictionary = base.get("default_avatar", {})
	for key: String in ["physical attack", "magical attack", "physical defense", "magical defense"]:
		result[key] += ADVENTURE_STATS + int(avatar.get("all_stats", 0))
	result["physical defense"] += int(avatar.get("vitality", 0))
	var vit: int = result["physical defense"]
	var spirit: int = result["magical defense"]
	result["HP MAX"] = scaled(result["HP MAX"] + TITLE_BOOK_HP_MP + int(avatar.get("hp", 0)), vit)
	result["MP MAX"] = scaled(result["MP MAX"] + TITLE_BOOK_HP_MP + int(avatar.get("mp", 0)), spirit)
	result["MP regen speed"] = 3 * scaled(floori(result["MP regen speed"] / 5.0), spirit)
	# 空槽基础攻取两端面板反算的有效整数，不将装备品级套到其他来源。
	result["panel physical attack"] = scaled(int(base["physical"]), result["physical attack"])
	result["panel magical attack"] = scaled(int(base["magical"]), result["magical attack"])
	result["independent attack"] = INDEPENDENT_BY_LEVEL[level - 1] + EMPTY_INDEPENDENT
	result["panel physical defense"] = vit * DEFENSE_PER_STAT
	result["panel magical defense"] = spirit * DEFENSE_PER_STAT
	result["hit rate"] = base["hit_rate"]
	for key: String in ["attack speed", "cast speed", "move speed"]:
		result["panel " + key] = float(base.get(key, 0)) + float(avatar.get(key, 0))
	for key: String in ["physical critical hit", "magical critical hit", "anti magic", "stuck",
			"HP regen speed", "rigidity", "fire attack", "water attack", "light attack", "dark attack",
			"fire resistance", "water resistance", "light resistance", "dark resistance"]:
		result[key] = initial.get(key, 0)
	return result

static func scaled(amount: int, stat: int) -> int:
	return floori(float(amount * (STAT_SCALE + stat)) / STAT_SCALE)

static func reduction_percent(defense: float, level: int) -> float:
	var value := maxf(0.0, defense)
	return 100.0 * value / (value + DEFENSE_PER_LEVEL * maxi(1, level))

## 三职业 basicattackup.skl 地下城前三列一致，每级 +48‰，Lv90 提示 +427.2%。
static func mastery_multiplier(level: int) -> float:
	return 1.0 + (level - 1) * 0.048
