@tool
class_name Gunner_female extends BasePlayerCharacter

static var instance: Gunner_female

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Gunner_female.new()
		instance.name = "Gunner_female"
		instance.visible = false
		parent.add_child(instance)
		log.info("Gunner_female 单例初始化完成")

# Gunner_female.json 注入到 cfg 的字段列表
const _INJECT_KEYS: Array[String] = [
	"anim_clips", "attack_frames",
]

func _get_class_config() -> Dictionary:
	# 从同目录 Gunner_female.json 读取完整配置（config 节 + 根层级数据注入）
	var json_path: String = get_script().resource_path.get_base_dir().path_join("Gunner_female.json")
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

## X 连击段数按武器类型（DNF 枪手手感：左轮三连发/自动连发多/手弩步枪单发/手炮一发）
func _get_max_combo() -> int:
	match _get_weapon_type():
		"revolver":
			return 3
		"automatic":
			return 4
		"hcannon":
			return 1
	return 2  # bowgun / musket / 默认

## 攻击段动画：段1=抬手1+射击1（Attack1 组合），中间段=射击1（attack1shootdown），
## 最后段=抬手2+射击2（Attack2 组合）
func _attack_anim_name(step: int, max_combo: int) -> String:
	if step == 1:
		return "Attack1"
	if step >= max_combo:
		return "Attack2"
	return "attack1shootdown"


## 女枪使用预输入式连击（段播完切段 + 连击等待窗口），男鬼/女鬼保持打断式
func _use_buffered_combo() -> bool:
	return true


func _combo_hold_window() -> float:
	return 0.6

## 普攻射击音效：按当前装备武器类型分派（revolver→wrevolver / automatic→9milli / bowgun→bowgun /
## hcannon→hdcannon / musket→musket），对应 audio.xml 枪手（gunner）GROUP：
## G_WREVOLVERA（女左轮）/ G_9MILLIA / G_BOWGUNA / G_HDCANNONA / G_MUSKETA + B 组单音
func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/Gunner_female/sound/weapon/"
	match _get_weapon_type():
		"automatic":
			return [
				base + "9millia_01.ogg", base + "9millia_02.ogg", base + "9millib.ogg",
			]
		"bowgun":
			return [
				base + "bowguna_01.ogg", base + "bowguna_02.ogg", base + "bowgunb.ogg",
			]
		"hcannon":
			return [
				base + "hdcannona_01.ogg", base + "hdcannona_02.ogg", base + "hdcannonb.ogg",
			]
		"musket":
			return [
				base + "musketa_01.ogg", base + "musketa_02.ogg", base + "musketb.ogg",
			]
		# revolver / 默认 → 女枪左轮 wrevolver 组（w=女枪手，audio.xml G_WREVOLVERA）
		_:
			return [
				base + "wrevolvera_01.ogg", base + "wrevolvera_02.ogg", base + "wrevolverb.ogg",
			]

## 普攻命中音效（通用枪械命中，随机）
func _get_attack_hit_sfx_paths() -> Array[String]:
	return [
		"res://main/player/Gunner_female/sound/weapon/gun_hit_01.ogg",
		"res://main/player/Gunner_female/sound/weapon/gun_hit_02.ogg",
	]
