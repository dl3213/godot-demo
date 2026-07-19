class_name CharacterConfig
extends RefCounted

## 角色 JSON 配置加载器
## base.json 提供通用默认值，角色.json 只写差异，运行时深度合并。

static var base_path: String = "res://config/characters/"

static var _cache: Dictionary = {}

static func load(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]

	# @tool 编辑器下 static var 可能未初始化, 兜底
	var bp: String = base_path
	if bp.is_empty():
		bp = "res://config/characters/"
	var base := _read_json(bp.path_join("base.json"))
	var role_path := bp.path_join("%s.json" % id)
	if FileAccess.file_exists(role_path):
		var role := _read_json(role_path)
		var merged := _deep_merge(base, role)
		_cache[id] = merged
		return merged

	_cache[id] = base
	return base

static func clear_cache() -> void:
	_cache.clear()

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
	r["hurtbox_size"] = vec2(c.get("hurtbox_size"), Vector2(28, 64))
	r["attack_layer"] = c.get("attack_layer", 4)
	r["attack_mask"] = c.get("attack_mask", 64)
	r["hurt_layer"] = c.get("hurt_layer", 32)
	r["hurt_mask"] = c.get("hurt_mask", 8)

	# visual 嵌套 → 平铺
	var v: Dictionary = cfg.get("visual", {})
	r["animated_sprite_offset"] = vec2(v.get("animated_sprite_offset"), Vector2(0, -40))
	r["shadow_position"] = vec2(v.get("shadow_position"), Vector2(0, 16))
	r["shadow_scale"] = vec2(v.get("shadow_scale"), Vector2(0.55, 0.25))
	r["body_dir"] = v.get("body_dir", "")
	var sm: Array = v.get("shadow_modulate", [0, 0, 0, 0.25])
	r["shadow_modulate"] = Color(sm[0], sm[1], sm[2], sm[3]) if sm.size() >= 4 else Color(0, 0, 0, 0.25)

	# 嵌套配置，以 _ 前缀保留，供 _play_animation / coat 等使用
	r["_state_animations"] = cfg.get("state_animations", {})
	r["_state_audio"] = cfg.get("state_audio", {})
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


# ── 内部 ──

static func _read_json(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("CharacterConfig: 无法读取 " + path)
		return {}
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	if err != OK:
		push_error("CharacterConfig: JSON 解析失败 %s: %s" % [path, json.get_error_message()])
		return {}
	return json.data if json.data is Dictionary else {}

static func _deep_merge(base: Dictionary, override: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in base:
		if override.has(key):
			var bv = base[key]
			var ov = override[key]
			if bv is Dictionary and ov is Dictionary:
				result[key] = _deep_merge(bv, ov)
			else:
				result[key] = ov
		else:
			result[key] = base[key]
	for key in override:
		if not result.has(key):
			result[key] = override[key]
	return result
