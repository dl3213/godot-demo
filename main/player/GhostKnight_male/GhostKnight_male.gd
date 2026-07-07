class_name GhostKnight_male extends BasePlayerCharacter

static var instance: GhostKnight_male

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = GhostKnight_male.new()
		instance.name = "GhostKnight_male"
		instance.visible = false
		parent.add_child(instance)
		log.info("GhostKnight_male 单例初始化完成")

func _get_class_config() -> Dictionary:
	return CharacterConfig.to_flat(CharacterConfig.load("swordman"))
