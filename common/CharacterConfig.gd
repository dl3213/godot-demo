class_name CharacterConfig
extends RefCounted

## 角色 JSON 配置工具：将嵌套 JSON 配置展平为 _apply_config 兼容的平铺字典。

static func vec2(val, default: Variant = null) -> Vector2:
	if val is Vector2:
		return val
	if val is Array and val.size() >= 2:
		return Vector2(val[0], val[1])
	if default != null:
		return vec2(default, Vector2.ZERO)
	return Vector2.ZERO

static func v2(val, default: Variant = null) -> Vector2:
	return vec2(val, default)

## 将嵌套 JSON 配置展平为 _apply_config 兼容的平铺字典。
## 平铺字段供旧的 _apply_config() 使用；嵌套字段以 _ 前缀保留，供 _play_animation 等使用。
static func to_flat(cfg: Dictionary) -> Dictionary:
	var r: Dictionary = {}

	# 路径字段（顶层）
	r["asset_dir"] = cfg.get("asset_dir", "")
	# 自定义路径：只有显式设置时才覆盖，否则留空让 _apply_config 走默认拼接
	if cfg.has("anim_dir") and not cfg.get("anim_dir", "").is_empty():
		r["anim_dir"] = cfg["anim_dir"]
	if cfg.has("anim_clips_path") and not cfg.get("anim_clips_path", "").is_empty():
		r["anim_clips_path"] = cfg["anim_clips_path"]
	r["stats_path"] = cfg.get("stats_path", "")
	r["attack_frame_config_path"] = cfg.get("attack_frame_config_path", "")
	r["character_id"] = cfg.get("character_id", "")

	# params 嵌套 → 平铺
	var p: Dictionary = cfg.get("params", {})
	r["speed"] = p.get("speed", 340.0)
	r["dash_speed"] = p.get("dash_speed", 620.0)
	r["jump_height"] = p.get("jump_height", 85.0)
	r["jump_duration"] = p.get("jump_duration", 0.55)
	r["attack_combo_window"] = p.get("attack_combo_window", 0.3)
	r["combo_count"] = p.get("combo_count", 3)
	r["run_speed_multiplier"] = p.get("run_speed_multiplier", 1.6)
	r["double_tap_window"] = p.get("double_tap_window", 0.25)
	r["run_stop_delay"] = p.get("run_stop_delay", 0.1)
	r["death_wait_time"] = p.get("death_wait_time", 3.0)

	# collision 嵌套 → 平铺 + vec2 转换
	var c: Dictionary = cfg.get("collision", {})
	r["collision_size"] = vec2(c.get("size"), Vector2(28, 64))
	r["hitbox_size"] = vec2(c.get("hitbox_size"), Vector2(55, 38))
	r["hitbox_offset"] = vec2(c.get("hitbox_offset"), Vector2(40, -30))

	# 嵌套配置，以 _ 前缀保留，供 _play_animation / coat 等使用
	r["_state_animations"] = cfg.get("state_animations", {})
	r["_use_dual_layer"] = cfg.get("use_dual_layer", false)
	r["_coat"] = cfg.get("coat", {})
	r["_use_weapon"] = cfg.get("use_weapon", false)
	r["_weapon"] = cfg.get("weapon", {})
	r["_use_equip"] = cfg.get("use_equip", false)
	r["_equipment"] = cfg.get("equipment", {})
	r["_anim_clips_data"] = cfg.get("anim_clips", {})
	r["_attack_frames_data"] = cfg.get("attack_frames", {})
	r["_body_coords_data"] = cfg.get("body_coords", [])
	r["_coat_coords_data"] = cfg.get("coat_coords", [])
	r["_weapon_coords_data"] = cfg.get("weapon_coords", [])
	r["_weapon_b_coords_data"] = cfg.get("weapon_b_coords", [])
	r["_hitbox_frames_data"] = cfg.get("hitbox_frames", {})

	return r
