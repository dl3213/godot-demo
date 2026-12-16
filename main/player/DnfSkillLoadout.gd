extends RefCounted
## 每个角色独立存档，各转职保存各自快捷栏。工具默认不读写真实存档。
const ACTIONS: Array[String] = [
	"skill_q", "skill_w", "skill_e", "skill_r", "skill_t", "skill_y",
	"skill_a", "skill_s", "skill_d", "skill_f", "skill_g", "skill_h",
]
const EXTRA_ACTIONS: Array[String] = ["skill_ctrl", "skill_alt"]
var path: String = ""
var persistence_enabled: bool = false
var growtype: int = 0
var profiles: Dictionary = {}
## 与快捷栏分开存，旧档缺字段时各职业均从转职外观开始。
var awakening_stages: Dictionary = {}

func setup(role: String, override_path: String = "") -> void:
	persistence_enabled = not OS.get_cmdline_args().has("--script") or not override_path.is_empty()
	path = override_path if not override_path.is_empty() else "user://skills_%s.json" % role
	if not persistence_enabled:
		return
	var saved: Dictionary = ConfigStore.read_dict_optional(path)
	var value: Variant = saved.get("profiles", {})
	profiles = value.duplicate(true) if value is Dictionary else {}
	growtype = int(saved.get("growtype", 0))
	var stages: Variant = saved.get("awakening_stages", {})
	awakening_stages = stages.duplicate() if stages is Dictionary else {}

func get_profile(index: int, defaults: Dictionary) -> Dictionary:
	var value: Variant = profiles.get(str(index), defaults)
	var result: Dictionary = {}
	if value is Dictionary:
		for action: String in ACTIONS + EXTRA_ACTIONS:
			if value.get(action) is String:
				result[action] = value[action]
	return result

func store(index: int, hotbar: Dictionary) -> void:
	growtype = index
	profiles[str(index)] = hotbar.duplicate()
	_save()

func set_awakening_stage(stage: int) -> void:
	if growtype <= 0 or stage < 0 or stage > 2:
		return
	awakening_stages[str(growtype)] = stage
	_save()

func _save() -> void:
	if persistence_enabled:
		var data := {"version": 1, "growtype": growtype, "profiles": profiles}
		if not awakening_stages.is_empty():
			data.awakening_stages = awakening_stages
		ConfigStore.write_json(path, data)
