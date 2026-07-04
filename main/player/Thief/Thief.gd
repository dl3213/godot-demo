class_name Thief extends BasePlayerCharacter

static var instance: Thief

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Thief.new()
		instance.name = "Thief"
		instance.visible = false
		parent.add_child(instance)
		log.info("Thief 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/thief/",
		"stats_path": "res://config/stats/thief_base.tres",
		"attack_frame_config_path": "res://config/thief_attack_frames.json",
		"hitbox_offset": Vector2(40, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 380.0,
		"dash_speed": 680.0,
		"jump_height": 95.0,
		"jump_duration": 0.50,
		"attack_combo_window": 0.3,
		"combo_count": 4,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "thief",
	}
