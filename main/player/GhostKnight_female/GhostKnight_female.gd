@tool
class_name GhostKnight_female extends BasePlayerCharacter

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"

func _ready() -> void:
	_setup()
	_refresh_name_tag()

## 头顶名字显示（场景静态 NameTag Label）：文本 = 当前转职名，**从角色 JSON 读取**
## （`chr_attributes.growtype_names`）。转职切换（Tab → set_growtype）时同步刷新。
## ⚠️ JSON 有 6 项（末位占位），本角色 `.gd` 的 `_get_growtype_names()` 只有 5 项 → Tab 只到 index 4。
func _refresh_name_tag() -> void:
	var tag := get_node_or_null("NameTag") as Label
	if tag == null:
		return
	var json_path: String = get_script().resource_path.get_base_dir().path_join(
		get_script().resource_path.get_file().get_basename() + ".json")
	var data: Dictionary = ConfigStore.read_dict(json_path)
	var names: Array = (data.get("chr_attributes", {}) as Dictionary).get("growtype_names", [])
	if names.is_empty():
		return
	var idx: int = clampi(growtype_index, 0, names.size() - 1)
	tag.text = String(names[idx])

## 转职切换：基类重建指令表后，刷新头顶名字为新职业名
func set_growtype(idx: int) -> void:
	super.set_growtype(idx)
	_refresh_name_tag()


## 女鬼帝国剑术按当前装备筛选身体动画变体，避免把短剑/太刀/钝器/巨剑整套连播。
func _filter_skill_animation_names(skill: SkillData) -> Array:
	var all: Array = skill.animation_names.duplicate() if skill else []
	# 魔剑状态是另一套身体变体，不能当作普通版结束后的下一段。
	all = all.filter(func(anim: String) -> bool: return not anim.ends_with("_magic"))
	if skill == null or not skill.skill_id.contains("weaponcombo"):
		return all
	var groups := {
		"ssword": "weaponcomboshort",
		"katana": "weaponcombokatana",
		"club": "weaponcomboclub",
		"hsword": "weaponcomboheavy",
	}
	var weapon_type := _get_weapon_type()
	if not groups.has(weapon_type):
		push_warning("女鬼帝国剑术：未知武器类型 '%s'，不做变体筛选" % weapon_type)
		return all
	var prefix: String = groups[weapon_type]
	var picked: Array = []
	for anim in all:
		if String(anim).begins_with(prefix):
			picked.append(anim)
	if weapon_type == "hsword" and picked.has("weaponcomboheavy2charge_body"):
		picked.erase("weaponcomboheavy2charge_body")
		picked.insert(maxi(0, picked.find("weaponcomboheavy2_body")), "weaponcomboheavy2charge_body")
	if picked.is_empty():
		push_warning("女鬼帝国剑术：武器分组 '%s' 没有匹配动画" % prefix)
		return all
	return picked

## 普攻挥击音效：按当前装备武器类型分派（katana→swda / ssword→swdb / hsword→swdc / club→blunt / beamsword→beamswd）
## 对应 audio.xml 女剑士（swordman_f）标签：R_SWDA / R_SWDB / R_SWDC / R_BLUNT / R_BEAMSWD

func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_female/sound/weapon/"
	match _get_weapon_type():
		"katana":
			return [
				base + "swda_01.ogg", base + "swda_02.ogg", base + "swda_03.ogg",
				base + "swda_04.ogg", base + "swda_05.ogg", base + "swda_06.ogg",
			]
		"ssword":
			return [
				base + "swdb_01.ogg", base + "swdb_02.ogg", base + "swdb_03.ogg",
				base + "swdb_04.ogg", base + "swdb_05.ogg",
			]
		"hsword":
			return [
				base + "swdc_01.ogg", base + "swdc_02.ogg", base + "swdc_03.ogg",
				base + "swdc_04.ogg", base + "swdc_05.ogg",
			]
		"club":
			return [
				base + "blunt_01.ogg", base + "blunt_02.ogg", base + "blunt_03.ogg",
				base + "blunt_04.ogg", base + "blunt_05.ogg",
			]
		"beamsword":
			return [
				base + "beamswd_01.ogg", base + "beamswd_02.ogg", base + "beamswd_03.ogg",
				base + "beamswd_04.ogg", base + "beamswd_05.ogg",
			]
	return []

## 普攻命中音效：女剑士通用 swd_hit 组（audio.xml SWD_HIT_01~07），随机
func _get_attack_hit_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_female/sound/weapon/"
	return [
		base + "swd_hit_01.ogg", base + "swd_hit_02.ogg", base + "swd_hit_03.ogg",
		base + "swd_hit_04.ogg", base + "swd_hit_05.ogg", base + "swd_hit_06.ogg", base + "swd_hit_07.ogg",
	]

## 技能槽位 → 技能 key（槽 0 = 浮空击 liftslash：PVF command 字段唯一"操作指令 : Z"的技能）
func _get_skill_key(slot: int) -> String:
	match slot:
		0: return "skill/atswordman/liftslash.skl"
	return ""

## 转职列表（[0]=基础，[1..4]=转职）
func _get_growtype_names() -> Array:
	return ["鬼剑士", "驭剑士", "流浪武士", "契魔者", "暗殿骑士"]

## 攻击喊声（sounds_char_swordman_f.npk 的 sw_*atk 组）：按 4 段连招精确匹配——
## 第 1/2/3/4 击分别用 sw_1atk/2atk/3atk/4atk（各段多变体随机）；
## 第 4 击只有 professional（转职）版；跳攻用 sw_jumpatk
## （State 枚举无 DashAttack；sw_dashatk 留待冲刺攻动画接入）
func _get_attack_voice_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_female/sound/char/"
	match current_state:
		State.Attack1:
			return [base + "sw_1atk_01.ogg", base + "sw_1atk_02.ogg"]
		State.Attack2:
			return [
				base + "sw_2atk_01.ogg", base + "sw_2atk_02.ogg", base + "sw_2atk_03.ogg",
			]
		State.Attack3:
			return [
				base + "sw_3atk_01.ogg", base + "sw_3atk_02.ogg", base + "sw_3atk_03.ogg",
			]
		State.Attack4:
			return [base + "sw_4atk_professional_01.ogg", base + "sw_4atk_professional_02.ogg"]
		State.JumpAttack:
			return [base + "sw_jumpatk_01.ogg", base + "sw_jumpatk_02.ogg"]
	return []
