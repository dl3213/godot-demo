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
	"anim_clips", "attack_frames", "hitbox_frames",
	"body_coords", "coat_coords", "weapon_coords", "weapon_b_coords",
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
