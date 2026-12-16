class_name CharacterConfig
extends RefCounted
const DnfSpeed := preload("res://common/DnfSpeed.gd")
const DnfBaseAttributes := preload("res://common/DnfBaseAttributes.gd")

## 角色 JSON 配置工具：将嵌套 JSON 配置展平为 _apply_config 兼容的平铺字典。
## 组合思维：职业子类不再各自复制"读 JSON → BOM 剥离 → config 节 → 根级注入"，
## 统一由本类的 load_class_config() 提供（基类 _get_class_config() 默认实现调用）。

## 从角色 JSON 根层级注入到 config 节的键（动画/坐标大数据在 config 节之外）
const _INJECT_KEYS: Array[String] = [
	"anim_clips", "attack_frames", "chr_attributes",
]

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

## 加载角色主配置 JSON（{脚本文件名}.json，与脚本同目录）：
## config 节作基础配置 + 根层级 _INJECT_KEYS 键注入（覆盖 config 同名键）→ to_flat 平铺。
## 子类只需传自身脚本路径（get_script().resource_path）。
static func load_class_config(script_path: String) -> Dictionary:
	var json_path: String = script_path.get_base_dir().path_join(
		script_path.get_file().get_basename() + ".json")
	var json_data: Variant = ConfigStore.read_json(json_path)
	var cfg: Dictionary = {}
	if json_data is Dictionary:
		cfg = json_data.get("config", {})
		for key: String in _INJECT_KEYS:
			if json_data.has(key):
				cfg[key] = json_data[key]
	return to_flat(cfg)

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
	# 暂无加点存档。每个角色独立持有测试等级，不能写回 ConfigStore 的共享字典。
	r["passive_levels"] = cfg.get("passive_levels", {}).duplicate(true)
	# PVF 原始属性层（chr_attributes.initial_value）：玩家属性 API 的数据源，UI 经 API 读取
	r["chr_attributes"] = cfg.get("chr_attributes", {})
	var base: Dictionary = cfg.get("unadvanced_base", {})
	r["unadvanced_profile"] = DnfBaseAttributes.build(r["chr_attributes"], base)
	r["unadvanced_base"] = base

	# 原始CHR保留原生单位；原生运动公式统一在DnfSpeed，controller只存输入/后跳工程参数。
	var p: Dictionary = cfg.get("controller", {})
	var initial: Dictionary = (cfg.get("chr_attributes", {}) as Dictionary).get("initial_value", {})
	r["_controller"] = p
	var move_raw: float = float(initial.get("move speed", 1000.0))
	r["speed"] = DnfSpeed.movement_velocity(Vector2.RIGHT, move_raw).x
	r["dash_speed"] = DnfSpeed.movement_velocity(Vector2.RIGHT, move_raw, true).x
	var jump: Vector2 = DnfSpeed.jump_motion(float(initial.get("jump power", 430.0)), float(initial.get("weight", 68000.0)), float(initial.get("jump speed", 95.0)))
	r["jump_height"] = jump.x * jump.x / maxf(0.001, -2.0 * jump.y)
	r["jump_duration"] = -2.0 * jump.x / minf(-0.001, jump.y)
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
	r["_presets"] = cfg.get("preset", {})
	r["_anim_clips_data"] = cfg.get("anim_clips", {})
	r["_attack_frames_data"] = cfg.get("attack_frames", {})
	return r
