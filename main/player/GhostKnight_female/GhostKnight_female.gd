@tool
class_name GhostKnight_female extends BasePlayerCharacter

static var instance: GhostKnight_female

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = GhostKnight_female.new()
		instance.name = "GhostKnight_female"
		instance.visible = false
		parent.add_child(instance)
		log.info("GhostKnight_female 单例初始化完成")

# GhostKnight_female.json 注入到 cfg 的字段列表
const _INJECT_KEYS: Array[String] = [
	"anim_clips", "attack_frames",
]

func _get_class_config() -> Dictionary:
	# 从同目录 GhostKnight_female.json 读取完整配置（config 节 + 根层级数据注入）
	var json_path: String = get_script().resource_path.get_base_dir().path_join("GhostKnight_female.json")
	var file: FileAccess = FileAccess.open(json_path, FileAccess.READ)
	var cfg: Dictionary = {}
	if file:
		var json_text: String = file.get_as_text()
		# Strip UTF-8 BOM if present
		if json_text.length() > 0 and json_text.unicode_at(0) == 0xFEFF:
			json_text = json_text.substr(1)
		var json_data: Variant = JSON.parse_string(json_text)
		if json_data is Dictionary:
			# 使用 config 节作为基础配置
			cfg = json_data.get("config", {})
			# 注入根层级的动画/坐标数据（覆盖 config 中同名 key）
			for key: String in _INJECT_KEYS:
				if json_data.has(key):
					cfg[key] = json_data[key]
		file.close()

	return CharacterConfig.to_flat(cfg)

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

## 技能清单（DNF 指令 → 技能）：Z=浮空击、↓→+Z=波动斩、←→+Z=十字剑、
## ↓↑+Z=穿云破空剑、→→+Z=蛇腹剑舞、↑↑+Z=蛇腹剑灭
func _get_skill_roster() -> Array[String]:
	return [
		"skill/atswordman/liftslash.skl",
		"skill/atswordman/siryun.skl",
		"skill/atswordman/gorecross.skl",
		"skill/atswordman/thunderslash.skl",
		"skill/atswordman/snakedance.skl",
		"skill/atswordman/wildwhip.skl",
	]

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
