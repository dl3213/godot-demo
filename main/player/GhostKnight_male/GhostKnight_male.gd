@tool
class_name GhostKnight_male extends BasePlayerCharacter

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"
const BasicSkills := preload("res://main/player/GhostKnight_male/MaleBasicSkills.gd")
const SwordSoulSkills := preload("res://main/player/GhostKnight_male/SwordSoulSkills.gd")
const BerserkerSkills := preload("res://main/player/GhostKnight_male/BerserkerSkills.gd")
const SoulBenderSkills := preload("res://main/player/GhostKnight_male/SoulBenderSkills.gd")
const AsuraSkills := preload("res://main/player/GhostKnight_male/AsuraSkills.gd")
const Buffs := preload("res://main/player/SkillBuffs.gd")
var _basic_skills: BasicSkills
var _swordsoul: SwordSoulSkills
var _berserker: BerserkerSkills
var _soulbender: SoulBenderSkills
var _asura: AsuraSkills
var _buffs: Buffs

func _ready() -> void:
	_setup()
	if not Engine.is_editor_hint():
		_buffs = Buffs.new(self)
		_basic_skills = BasicSkills.new(self)
		_swordsoul = SwordSoulSkills.new(self)
		_berserker = BerserkerSkills.new(self)
		_soulbender = SoulBenderSkills.new(self)
		_asura = AsuraSkills.new(self)
	_refresh_name_tag()

func _native_skill_active() -> bool:
	return (_basic_skills != null and _basic_skills.active) \
		or (_swordsoul != null and _swordsoul.active) \
		or (_berserker != null and _berserker.active) \
		or (_soulbender != null and _soulbender.active) \
		or (_asura != null and _asura.active)

func _process_native_skill(delta: float) -> bool:
	if _buffs != null:
		_buffs.tick(delta)
	if _swordsoul != null and _swordsoul.process(delta):
		return true
	if _berserker != null and _berserker.process(delta):
		return true
	if _soulbender != null and _soulbender.process(delta):
		return true
	if _asura != null and _asura.process(delta):
		return true
	return _basic_skills.process(delta) if _basic_skills != null else false

func _try_cast_skill(skill: SkillData) -> void:
	if _swordsoul != null and _swordsoul.begin(skill):
		return
	if _berserker != null and _berserker.begin(skill):
		return
	if _soulbender != null and _soulbender.begin(skill):
		return
	if _asura != null and _asura.begin(skill):
		return
	if _basic_skills != null and _basic_skills.begin(skill):
		return
	super._try_cast_skill(skill)

func release_skill_key(skill_key: String) -> bool:
	if _swordsoul != null:
		_swordsoul.release(skill_key)
	if _berserker != null:
		_berserker.release(skill_key)
	if _soulbender != null:
		_soulbender.release(skill_key)
	if _asura != null:
		_asura.release(skill_key)
	if _basic_skills != null:
		_basic_skills.release(skill_key)
	return super.release_skill_key(skill_key)

func _on_anim_finished(state: State) -> void:
	if _swordsoul != null and _swordsoul.animation_finished():
		return
	if _berserker != null and _berserker.animation_finished():
		return
	if _soulbender != null and _soulbender.animation_finished():
		return
	if _asura != null and _asura.animation_finished():
		return
	if _basic_skills != null and _basic_skills.animation_finished():
		return
	super._on_anim_finished(state)

func _on_animated_frame_changed() -> void:
	super._on_animated_frame_changed()
	if _basic_skills != null:
		_basic_skills.frame_changed()
	if _swordsoul != null:
		_swordsoul.frame_changed()
	if _berserker != null:
		_berserker.frame_changed()
	if _soulbender != null:
		_soulbender.frame_changed()
	if _asura != null:
		_asura.frame_changed()

func _change_state(state: State) -> void:
	if state != State.SkillActive:
		if _basic_skills != null and _basic_skills.active:
			_basic_skills.finish(false)
		if _swordsoul != null and _swordsoul.active:
			_swordsoul.finish(false)
		if _berserker != null and _berserker.active:
			_berserker.finish(false)
		if _soulbender != null and _soulbender.active:
			_soulbender.finish(false)
		if _asura != null and _asura.active:
			_asura.finish(false)
	if state == State.Dead and _buffs != null:
		_buffs.clear()
	super._change_state(state)

func _on_attack_contact(target: Node) -> void:
	if _basic_skills != null: _basic_skills.request_grab(target)


func _normal_attack_uses_segment_ledger(anim_name: String) -> bool:
	return current_state in _get_attack_states() and anim_name in ["Attack1", "Attack2", "Attack3"]

func _on_damage_received(damage: float, knockback: Vector2) -> void:
	if _basic_skills != null:
		_basic_skills.guard_contact()
	super._on_damage_received(damage, knockback)

## 头顶名字显示（场景静态 NameTag Label）：文本 = 当前转职名，**从角色 JSON 读取**
## （`chr_attributes.growtype_names`，单一事实源）。转职切换（Tab → set_growtype）时同步刷新。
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
	if _basic_skills != null:
		_basic_skills.finish()
	if _swordsoul != null:
		_swordsoul.finish()
	if _berserker != null:
		_berserker.finish()
	if _soulbender != null:
		_soulbender.finish()
	if _asura != null:
		_asura.finish()
	if _buffs != null:
		_buffs.clear()
	super.set_growtype(idx)
	_refresh_name_tag()

## 技能槽位 → 技能 key（当前仅槽 0 = 上挑；其余留空待后续技能）
func _get_skill_key(slot: int) -> String:
	match slot:
		0: return "skill/swordman/upperslash.skl"
	return ""

## 转职列表（[0]=基础，[1..5]=转职；growtype 槽对应 _skills.json 的 growtype 字段）
func _get_growtype_names() -> Array:
	return get_native_skill_catalog().get("professions", ["鬼剑士", "剑魂", "鬼泣", "狂战士", "阿修罗"])

## 里·鬼剑术（weaponcombo）5 武器变体：武器类型 → 段名前缀。
## 短剑 short / 太刀 blade / 钝器 blunt / 巨剑 heavy / 光剑 light（勿按英文直觉误配）。
const WEAPONCOMBO_GROUPS := {
	"ssword": "weaponcomboshort",
	"katana": "weaponcomboblade",
	"club": "weaponcomboblunt",
	"hsword": "weaponcomboheavy",
	"beamsword": "weaponcombolight",
}

## 技能动画名筛选（覆盖基类恒等钩子）：里·鬼剑术按当前装备武器取对应变体子集，
## 其余技能保持原样（恒等）。段名是 `animation` 数组的 16 条，但按前缀分组（blunt4 位序错乱）。
func _filter_skill_animation_names(skill: SkillData) -> Array:
	var all: Array = skill.animation_names.duplicate() if skill else []
	# 第二次上挑仅剑魂佩戴短剑；只裁掉后段，首段仍走原有通用入口。
	if skill and skill.skill_id == "skill/swordman/upperslash.skl":
		if growtype_index != 1 or _get_weapon_type() != "ssword":
			all.erase("upperslashafter")
	if skill and skill.skill_id.contains("weaponcombo"):
		var wt := _get_weapon_type()
		# 单一事实源（2026-10-02）：WEAPONCOMBO_GROUPS 是唯一映射；未知武器**不猜分组**，报出后不筛选
		if not WEAPONCOMBO_GROUPS.has(wt):
			push_warning("里·鬼剑术：未知武器类型 '%s'（不在 WEAPONCOMBO_GROUPS）→ 不做武器筛选" % wt)
			return all
		var prefix: String = WEAPONCOMBO_GROUPS[wt]
		var picked: Array = []
		for a in all:
			if String(a).begins_with(prefix):
				picked.append(a)
		if not picked.is_empty():
			return picked
		push_warning("里·鬼剑术：武器分组 '%s' 在动画列表里没有匹配段（数据不一致）" % prefix)
	return all

## 技能特效变体键（覆盖基类）：里·鬼剑术返回武器类型，对齐 effect 的 `segment_effects_by_weapon`。
func _get_skill_effect_variant(skill: SkillData) -> String:
	if skill and skill.skill_id.contains("weaponcombo"):
		return _get_weapon_type()
	return ""

## 普攻挥击音效：按当前装备武器类型分派（katana→kata 组 / ssword→minswd / club→stick / hsword→sqrswd / beamsword→beamswd）
func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_male/sound/weapon/"
	match _get_weapon_type():
		"ssword":
			return [
				base + "minswda_01.ogg", base + "minswda_02.ogg", base + "minswda_03.ogg",
				base + "minswdb.ogg",
			]
		"club":
			return [
				base + "sticka_01.ogg", base + "sticka_02.ogg", base + "stickb_01.ogg",
			]
		"hsword":
			return [
				base + "sqrswda_01.ogg", base + "sqrswda_02.ogg", base + "sqrswdb.ogg",
			]
		"beamsword":
			return [
				base + "beamswda_01.ogg", base + "beamswda_02.ogg", base + "beamswda_03.ogg",
				base + "beamswdb.ogg",
			]
		"katana":
			return [
				base + "kata_01.ogg", base + "kata_02.ogg", base + "kata_03.ogg",
				base + "katb.ogg",
			]
		# 单一事实源：未知武器不冒充太刀音，报出并不出声
		_:
			push_warning("男鬼挥击音：未知武器类型 '%s'（不在武器分组表）→ 无声" % _get_weapon_type())
			return []

## 攻击喊声（sounds_char_swordman.npk 的 sm_atk 组）：按连段精确匹配——
## 第 1/2/3 击分别用 sm_atk_01/02/03（DNF 原版每段固定喊声），跳攻用 sm_jumpatk 随机
func _get_attack_voice_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_male/sound/char/"
	match current_state:
		State.Attack1:
			return [base + "sm_atk_01.ogg"]
		State.Attack2:
			return [base + "sm_atk_02.ogg"]
		State.Attack3:
			return [base + "sm_atk_03.ogg"]
		State.JumpAttack:
			return [base + "sm_jumpatk_01.ogg", base + "sm_jumpatk_02.ogg"]
	return []

## 普攻命中音效：按武器类型分派（kata_hit / minswd_hit / stick_hit / sqrswd_hit / beamswd_hit 组）
func _get_attack_hit_sfx_paths() -> Array[String]:
	var base := "res://main/player/GhostKnight_male/sound/weapon/"
	match _get_weapon_type():
		"ssword":
			return [
				base + "minswda_hit_01.ogg", base + "minswda_hit_02.ogg", base + "minswda_hit_03.ogg",
				base + "minswdb_hit.ogg",
			]
		"club":
			return [
				base + "sticka_hit_01.ogg", base + "sticka_hit_02.ogg", base + "stickb_hit_01.ogg",
			]
		"hsword":
			return [
				base + "sqrswda_hit_01.ogg", base + "sqrswda_hit_02.ogg", base + "sqrswdb_hit.ogg",
			]
		"beamsword":
			return [
				base + "beamswda_hit_01.ogg", base + "beamswda_hit_02.ogg",
				base + "beamswdb_hit.ogg",
			]
		"katana":
			return [
				base + "kata_hit_01.ogg", base + "kata_hit_02.ogg", base + "katb_hit.ogg",
			]
		# 单一事实源：未知武器不冒充太刀音，报出并不出声
		_:
			push_warning("男鬼命中音：未知武器类型 '%s'（不在武器分组表）→ 无声" % _get_weapon_type())
			return []
