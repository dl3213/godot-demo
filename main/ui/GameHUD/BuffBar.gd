extends Control
## 增益图标条（2026-11-22）：显示 SkillBuffs 里当前生效的增益，图标取对应技能的 NPK 原图。
##
## 轻量运行时组件：不新建场景，GameHUD 绑定玩家时实例化并挂在 HUD 根下。
## 每 0.1s 轮询一次，按 buff id 增量维护条目；到期/解绑自动移除。

const REFRESH_INTERVAL := 0.1

var player: Node = null
var _box: HBoxContainer
var _entries: Dictionary = {}
var _next_refresh_ms: int = 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box = HBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", 4)
	add_child(_box)

func setup(owner_player: Node) -> void:
	player = owner_player
	clear()

func clear() -> void:
	for id: String in _entries.keys():
		var item: Dictionary = _entries[id]
		if is_instance_valid(item.root):
			item.root.queue_free()
	_entries.clear()

func _process(_delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(_box):
		return
	# 用墙钟节流：--script/headless 下 delta 可能接近 0，不能用累加 delta。
	var now: int = Time.get_ticks_msec()
	if now < _next_refresh_ms:
		return
	_next_refresh_ms = now + int(REFRESH_INTERVAL * 1000.0)
	_refresh()

func _refresh() -> void:
	var buffs: Variant = player.get("_buffs")
	if buffs == null:
		clear()
		return
	var entries: Array = buffs.call("active_entries")
	var seen: Dictionary = {}
	for entry: Dictionary in entries:
		var id: String = str(entry.id)
		seen[id] = true
		var item: Dictionary = _entries.get(id, {})
		if item.is_empty():
			item = _make_entry(str(entry.get("icon_skill_key", "")))
			_entries[id] = item
		if is_instance_valid(item.label):
			item.label.text = "∞" if bool(entry.get("persistent", false)) else "%d" % ceili(float(entry.left_ms) / 1000.0)
	for id: String in _entries.keys():
		if not seen.has(id):
			var entry: Dictionary = _entries[id]
			if is_instance_valid(entry.root):
				entry.root.queue_free()
			_entries.erase(id)

func _make_entry(skill_key: String) -> Dictionary:
	var root := Control.new()
	root.custom_minimum_size = Vector2(34, 34)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	bg.size = Vector2(34, 34)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)
	var icon := TextureRect.new()
	icon.position = Vector2(1, 1)
	icon.size = Vector2(32, 32)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = _icon_texture(skill_key)
	root.add_child(icon)
	var label := Label.new()
	label.position = Vector2(0, 21)
	label.size = Vector2(33, 13)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 3)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(label)
	_box.add_child(root)
	return {"root": root, "icon": icon, "label": label}

## 图标唯一来源 = 该角色 skills JSON 的 icon_img + icon_index（与快捷栏同链路）。
func _icon_texture(skill_key: String) -> Texture2D:
	if skill_key.is_empty() or not is_instance_valid(player) or not player.has_method("_get_skills_json"):
		return null
	var entry: Variant = player._get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return null
	var img := str((entry as Dictionary).get("icon_img", ""))
	if img.is_empty():
		return null
	return DnfRuntimeAssets.img_frame_texture(img, int((entry as Dictionary).get("icon_index", -1)), _char_dir(entry as Dictionary))

func _char_dir(skill: Dictionary) -> String:
	var parts: PackedStringArray = str(skill.get("icon_path", "")).split("/")
	if parts.size() >= 3 and parts[0] == "assets" and parts[1] == "dnf":
		return parts[2]
	if is_instance_valid(player):
		var cid: Variant = player.get("character_id")
		if cid != null and str(cid) != "":
			return str(cid)
	return ""
