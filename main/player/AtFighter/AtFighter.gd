class_name AtFighter extends BasePlayerCharacter

static var instance: AtFighter

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = AtFighter.new()
		instance.name = "AtFighter"
		instance.visible = false
		parent.add_child(instance)
		log.info("AtFighter 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/atfighter/",
		"stats_path": "res://config/stats/atfighter_base.tres",
		"attack_frame_config_path": "res://config/atfighter_attack_frames.json",
		"hitbox_offset": Vector2(40, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 350.0,
		"dash_speed": 630.0,
		"jump_height": 85.0,
		"jump_duration": 0.55,
		"attack_combo_window": 0.3,
		"combo_count": 4,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "atfighter",
	}
