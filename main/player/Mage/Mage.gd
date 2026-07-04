class_name Mage extends BasePlayerCharacter

static var instance: Mage

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Mage.new()
		instance.name = "Mage"
		instance.visible = false
		parent.add_child(instance)
		log.info("Mage 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/mage/",
		"stats_path": "res://config/stats/mage_base.tres",
		"attack_frame_config_path": "res://config/mage_attack_frames.json",
		"hitbox_offset": Vector2(40, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 320.0,
		"dash_speed": 580.0,
		"jump_height": 80.0,
		"jump_duration": 0.60,
		"attack_combo_window": 0.3,
		"combo_count": 3,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "mage",
	}
