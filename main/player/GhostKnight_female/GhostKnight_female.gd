class_name GhostKnight_female extends BasePlayerCharacter

static var instance: GhostKnight_female

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = load("res://main/player/GhostKnight_female/GhostKnight_female.gd").new()
		instance.name = "GhostKnight_female"
		instance.visible = false
		parent.add_child(instance)
		log.info("GhostKnight_female 单例初始化完成")

func _get_class_config() -> Dictionary:
	return CharacterConfig.to_flat(CharacterConfig.load("f_swordman"))
