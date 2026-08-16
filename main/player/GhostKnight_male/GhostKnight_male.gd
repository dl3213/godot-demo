@tool
class_name GhostKnight_male extends BasePlayerCharacter

static var instance: GhostKnight_male

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = GhostKnight_male.new()
		instance.name = "GhostKnight_male"
		instance.visible = false
		parent.add_child(instance)
		log.info("GhostKnight_male 单例初始化完成")

# GhostKnight_male.json 注入到 cfg 的字段列表 
const _INJECT_KEYS: Array[String] = [
	"anim_clips", "attack_frames",
]

func _get_class_config() -> Dictionary:
	# 从同目录 GhostKnight_male.json 读取完整配置（config 节 + 根层级数据注入）
	var json_path: String = get_script().resource_path.get_base_dir().path_join("GhostKnight_male.json")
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

## 技能槽位 → 技能 key（当前仅槽 0 = 上挑；其余留空待后续技能）
func _get_skill_key(slot: int) -> String:
	match slot:
		0: return "skill/swordman/upperslash.skl"
	return ""

## 技能清单（DNF 指令 → 技能，见 _skills.json command_seq）：
## Z=上挑、→→+Z=邪光斩、←→+Z=十字斩、↓↑+Z=怒气爆发、→↓+Z=崩山击、→←→+Z=鬼影鞭
func _get_skill_roster() -> Array[String]:
	return [
		"skill/swordman/upperslash.skl",
		"skill/swordman/grandwave.skl",
		"skill/swordman/gorecross.skl",
		"skill/swordman/bloodblast.skl",
		"skill/swordman/hopsmash.skl",
		"skill/swordman/ghostsidewind.skl",
	]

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
		# katana / 默认 → 太刀 kata 组
		_:
			return [
				base + "kata_01.ogg", base + "kata_02.ogg", base + "kata_03.ogg",
				base + "katb.ogg",
			]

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
		# katana / 默认 → 太刀 kata_hit 组
		_:
			return [
				base + "kata_hit_01.ogg", base + "kata_hit_02.ogg", base + "katb_hit.ogg",
			]
