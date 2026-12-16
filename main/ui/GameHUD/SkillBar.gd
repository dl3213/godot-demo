class_name SkillBar extends Control
## 技能快捷栏：上排 Q W E R T V，下排 A S D F G 左 Shift。七列模板另有左 Ctrl、左 Alt。
## 2026-11-21 用户改绑：原 Y→V、原 H→左Shift；InputMap 动作名仍为 skill_y / skill_h（改名会
## 使已保存的 hotbar 映射失效）。静态槽支持拖放；输入经GameHUD转发玩家，职业/接入合法性由玩家统一判断。

## 槽位按键触发时发出（action = 输入动作名如 "skill_q"；slot = 对应槽节点）
signal skill_triggered(action: String, slot: Control)

## 槽位按键松开时发出（蓄力技能需要"按住蓄力 / 松开施放"，如拔刀斩按 F）
signal skill_released(action: String, slot: Control)

## 输入动作 → 槽节点名（两行，按职业显示第七列）
const KEY_SLOTS: Dictionary = {
	"skill_q": "SlotQ", "skill_w": "SlotW", "skill_e": "SlotE",
	"skill_r": "SlotR", "skill_t": "SlotT", "skill_y": "SlotY", "skill_ctrl": "SlotCtrl",
	"skill_a": "SlotA", "skill_s": "SlotS", "skill_d": "SlotD",
	"skill_f": "SlotF", "skill_g": "SlotG", "skill_h": "SlotH", "skill_alt": "SlotAlt",
}


## 按当前玩家 hotbar 刷新图标。
## DNF 图标由角色技能 JSON 指向 NPK，归档角色由自身提供技能图标，与技能目录同源。
## 未映射的槽位、或取不到图标的槽位：清空贴图并隐藏（避免残留男鬼图标）。
func refresh_hotbar(hotbar: Dictionary, player: Node = null) -> void:
	var extended: bool = is_instance_valid(player) and player.has_method("has_extended_hotbar") and player.has_extended_hotbar()
	# 旧 HUD 的技能底板可用宽度约 200px。第七列向左扩展，固定右缘，避开 MP 球。
	var grid: GridContainer = $Slots
	grid.columns = 7 if extended else 6
	grid.get_node("SlotCtrl").visible = extended
	grid.get_node("SlotAlt").visible = extended
	for slot: Control in grid.get_children():
		slot.custom_minimum_size.x = 28.0 if extended else 30.0
	grid.position.x = -16.0 if extended else 0.0
	grid.size.x = 196.0 if extended else 180.0
	for action: String in KEY_SLOTS:
		var slot_name: String = KEY_SLOTS[action]
		var slot := get_node_or_null("Slots/%s" % slot_name) as Control
		if slot == null:
			continue
		var skill_key := str(hotbar.get(action, ""))
		if not is_instance_valid(player) or not player.is_skill_available(skill_key):
			skill_key = ""
		var tex: Texture2D = null if skill_key.is_empty() else _skill_icon_texture(skill_key, player)
		var gray: Texture2D = null if skill_key.is_empty() else _skill_icon_texture(skill_key, player, true)
		slot.configure(player, action, skill_key, tex, gray)


## 角色提供图标时仅使用该来源，其余角色按技能 JSON 的 icon_img + icon_index 直读。
## 读不到返回 null（DnfRuntimeAssets 已 push_warning），由调用方隐藏该槽图标——
## 遵循项目「素材单一事实源、不回落」约定。
func _skill_icon_texture(skill_key: String, player: Node, disabled: bool = false) -> Texture2D:
	if is_instance_valid(player) and player.has_method("skill_icon_texture"):
		return player.skill_icon_texture(skill_key)
	if player == null or not player.has_method("_get_skills_json"):
		return null
	var entry: Variant = player._get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return null
	var img := str((entry as Dictionary).get("icon_disabled_img" if disabled else "icon_img", ""))
	if img.is_empty():
		return null
	var char_dir := _icon_char_dir(entry as Dictionary, player)
	return DnfRuntimeAssets.img_frame_texture(
		img, int((entry as Dictionary).get("icon_disabled_index" if disabled else "icon_index", -1)), char_dir)


## 角色目录名（res://main/player/<char>/npk/ 的 <char>）：优先 icon_path（assets/dnf/<char>/icon/…），
## 其次问玩家 character_id。NPK 直读定位项目内 npk/ 副本用。
func _icon_char_dir(skill: Dictionary, player: Node) -> String:
	var parts: PackedStringArray = str(skill.get("icon_path", "")).split("/")
	if parts.size() >= 3 and parts[0] == "assets" and parts[1] == "dnf":
		return parts[2]
	if player != null:
		var cid: Variant = player.get("character_id")
		if cid != null and str(cid) != "":
			return str(cid)
	return ""


func _ready() -> void:
	set_process_unhandled_input(true)


func _unhandled_input(event: InputEvent) -> void:
	for action: String in KEY_SLOTS:
		if not get_node("Slots/" + KEY_SLOTS[action]).visible:
			continue
		if event.is_action_pressed(action, false):
			trigger_slot(action)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_released(action):
			release_slot(action)
			get_viewport().set_input_as_handled()
			return


## 触发指定槽（输入路径与其他系统均可调用）
func trigger_slot(action: String) -> void:
	var slot_name: String = KEY_SLOTS.get(action, "")
	var slot := get_node_or_null("Slots/%s" % slot_name) as Control
	if slot != null:
		slot.refresh_cast_state()
		if not slot.cast_enabled:
			return
	skill_triggered.emit(action, slot)
	if slot != null:
		_flash(slot)


## 松开指定槽（蓄力技能"松开施放"）：只发事件，不做高亮
func release_slot(action: String) -> void:
	var slot_name: String = KEY_SLOTS.get(action, "")
	var slot := get_node_or_null("Slots/%s" % slot_name) as Control
	skill_released.emit(action, slot)


## 触发反馈：槽短暂高亮
func _flash(slot: Control) -> void:
	slot.flash()
