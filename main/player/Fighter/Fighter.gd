class_name Fighter extends BasePlayerCharacter

static var instance: Fighter

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Fighter.new()
		instance.name = "Fighter"
		instance.visible = false
		parent.add_child(instance)
		log.info("Fighter 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/fighter/",
		"stats_path": "res://config/stats/fighter_base.tres",
		"attack_frame_config_path": "res://config/fighter_attack_frames.json",
		"hitbox_offset": Vector2(40, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 340.0,
		"dash_speed": 620.0,
		"jump_height": 85.0,
		"jump_duration": 0.55,
		"attack_combo_window": 0.3,
		"combo_count": 4,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "fighter",
	}
