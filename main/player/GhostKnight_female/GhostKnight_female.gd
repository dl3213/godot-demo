class_name GhostKnight_female extends BasePlayerCharacter

static var instance: GhostKnight_female

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = load("res://main/player/GhostKnight_female/GhostKnight_female.gd").new()
		instance.name = "GhostKnight_female"
		instance.visible = false
		parent.add_child(instance)
		log.info("GhostKnight_female 单例初始化完成")

# GhostKnight_female.json 注入到 cfg 的字段列表
const _INJECT_KEYS: Array[String] = [
	"anim_clips", "attack_frames",
	"body_coords",
]

func _get_class_config() -> Dictionary:
	var cfg: Dictionary = CharacterConfig.load("f_swordman")

	# 从同目录 GhostKnight_female.json 读取数据注入配置
	var json_path: String = get_script().resource_path.get_base_dir().path_join("GhostKnight_female.json")
	var file: FileAccess = FileAccess.open(json_path, FileAccess.READ)
	if file:
		var json_text: String = file.get_as_text()
		# Strip UTF-8 BOM if present
		if json_text.length() > 0 and json_text.unicode_at(0) == 0xFEFF:
			json_text = json_text.substr(1)
		var json_data: Variant = JSON.parse_string(json_text)
		if json_data is Dictionary:
			for key: String in _INJECT_KEYS:
				if json_data.has(key):
					cfg[key] = json_data[key]
		file.close()

	return CharacterConfig.to_flat(cfg)
