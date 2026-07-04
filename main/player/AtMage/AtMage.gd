class_name AtMage extends BasePlayerCharacter

static var instance: AtMage

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = AtMage.new()
		instance.name = "AtMage"
		instance.visible = false
		parent.add_child(instance)
		log.info("AtMage 单例初始化完成")

func _get_class_config() -> Dictionary:
	return {
		"asset_dir": "res://assets/character/atmage/",
		"stats_path": "res://config/stats/atmage_base.tres",
		"attack_frame_config_path": "res://config/atmage_attack_frames.json",
		"hitbox_offset": Vector2(40, -30),
		"hitbox_size": Vector2(55, 38),
		"collision_size": Vector2(28, 64),
		"speed": 330.0,
		"dash_speed": 600.0,
		"jump_height": 80.0,
		"jump_duration": 0.60,
		"attack_combo_window": 0.3,
		"combo_count": 4,
		"animated_sprite_offset": Vector2(0, -40),
		"character_id": "atmage",
	}
