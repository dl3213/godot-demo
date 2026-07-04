class_name Priest extends BasePlayerCharacter

static var instance: Priest

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Priest.new()
		instance.name = "Priest"
		instance.visible = false
		parent.add_child(instance)
		log.info("Priest 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/priest/",
		"stats_path": "res://config/stats/priest_base.tres",
		"attack_frame_config_path": "res://config/priest_attack_frames.json",
		"hitbox_offset": Vector2(40, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 300.0,
		"dash_speed": 550.0,
		"jump_height": 70.0,
		"jump_duration": 0.70,
		"attack_combo_window": 0.3,
		"combo_count": 4,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "priest",
	}
