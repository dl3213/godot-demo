class_name Gunner extends BasePlayerCharacter

static var instance: Gunner

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Gunner.new()
		instance.name = "Gunner"
		instance.visible = false
		parent.add_child(instance)
		log.info("Gunner 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/gunner/",
		"stats_path": "res://config/stats/gunner_base.tres",
		"attack_frame_config_path": "res://config/gunner_attack_frames.json",
		"hitbox_offset": Vector2(50, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 370.0,
		"dash_speed": 650.0,
		"jump_height": 90.0,
		"jump_duration": 0.50,
		"attack_combo_window": 0.3,
		"combo_count": 2,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "gunner",
	}
