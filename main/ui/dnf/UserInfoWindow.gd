@tool
class_name UserInfoWindow
extends Control
const Explanation := preload("res://main/ui/dnf/ExplanationTooltip.gd")
const BaseAttributes := preload("res://common/DnfBaseAttributes.gd")
## 原生个人信息窗：静态节点，共享装备预览；属性只从玩家API读取。
const TAB_PAGES := ["Character", "FashionPet", "Proficiency"]
const FASHION_PARTS := ["hair", "cap", "face", "neck", "coat", "skin", "belt", "pants", "shoes"]
## chr的physical/magical attack/defense是力量/智力/体力/精神，不能冒充装备攻防。
## 面板攻防按未转职成长计算，装备和技能的额外贡献单独处理。
const ROW_MAP := {
	"HP": ["HP MAX", ""], "MP": ["MP MAX", ""],
	"STR": ["physical attack", ""], "INT": ["magical attack", ""],
	"VIT": ["physical defense", ""], "SPR": ["magical defense", ""],
	"PATK": ["panel physical attack", ""], "MATK": ["panel magical attack", ""], "IATK": ["independent attack", ""],
	"PDEF": ["panel physical defense", ""], "MDEF": ["panel magical defense", ""],
	"PCRIT": ["physical critical hit", "%.1f%%"], "MCRIT": ["magical critical hit", "%.1f%%"],
	"ASPD": ["attack speed", ""], "CSPD": ["cast speed", ""],
	"MSPD": ["move speed", ""], "RES": ["anti magic", ""],
	"HIT": ["hit rate", "%+.1f%%"], "EVA": ["stuck", "%.1f%%"],
	"HPRE": ["HP regen speed", ""], "MPRE": ["MP regen speed", ""],
	"STUN": ["rigidity", ""], "RECO": ["hit recovery", ""],
	"FIRE": ["fire attack", ""], "FIRER": ["fire resistance", ""],
	"ICE": ["water attack", ""], "ICER": ["water resistance", ""],
	"LIGHT": ["light attack", ""], "LIGHTR": ["light resistance", ""],
	"DARK": ["dark attack", ""], "DARKR": ["dark resistance", ""],
}
var _player: Node = null
var _active_tab := 0
var _dragging := false
var _drag_offset := Vector2.ZERO
var _last_growtype := -1

func _ready() -> void:
	for i in 3: get_node("Tabs/Tab%d" % i).pressed.connect(_switch_tab.bind(i))
	$Tabs/Awakening.pressed.connect(_cycle_awakening)
	$TitleBar.gui_input.connect(_on_titlebar_gui)
	$TitleBar/Close.pressed.connect(_close)
	visibility_changed.connect(_on_visibility_changed)
	if not Engine.is_editor_hint():
		add_to_group("userinfo_windows")
		get_viewport().size_changed.connect(_clamp_window)
	_switch_tab(0)

func setup(player: Node) -> void:
	_disconnect_player()
	_player = player
	$Character/Preview.player = player
	$FashionPet/Preview.player = player
	if is_instance_valid(_player):
		_player.hp_changed.connect(_on_resource_changed)
		_player.mp_changed.connect(_on_resource_changed)
		_player.speed_changed.connect(refresh)
	refresh()

func _disconnect_player() -> void:
	if not is_instance_valid(_player): return
	if _player.is_connected(&"speed_changed", refresh): _player.disconnect(&"speed_changed", refresh)
	for event: StringName in [&"hp_changed", &"mp_changed"]:
		if _player.is_connected(event, _on_resource_changed): _player.disconnect(event, _on_resource_changed)

func _exit_tree() -> void:
	_disconnect_player()

func refresh() -> void:
	if not is_node_ready() or not is_instance_valid(_player): return
	_refresh_identity()
	var attrs: Dictionary = _player.call("get_attrs")
	for id: String in ROW_MAP:
		var row := find_child("Row_" + id, true, false) as Control
		var label := row.get_node("Value") as Label
		var key: String = ROW_MAP[id][0]
		var format: String = ROW_MAP[id][1]
		if key.is_empty() or not attrs.has(key):
			label.text = "—"
			row.tooltip_text = "此项数据尚未接入"
		else:
			var value := float(attrs[key])
			row.tooltip_text = "基础属性"
			if key.begins_with("panel "):
				value += float(attrs.get(key.replace("panel ", "equipment "), 0.0))
				row.tooltip_text = "未转职裸装面板值与已接入的额外加成"
				if id in ["PDEF", "MDEF"] and attrs.has("level"):
					row.tooltip_text = "被同级敌人攻击时，伤害减少 %.1f%%" % BaseAttributes.reduction_percent(value, int(attrs.level))
				elif id in ["PATK", "MATK"]:
					row.tooltip_text = "对零防御目标的基础伤害为 %d 点" % int(value)
			elif id in ["MPRE", "HPRE"]:
				row.tooltip_text = "每分钟恢复 %d 点%s" % [int(value), id.left(2)]
			elif key == "stuck":
				value /= 10.0
			label.text = str(int(value)) if format.is_empty() else format % value
			if key in ["attack speed", "cast speed", "move speed"]:
				# M 面板自带的百分比只用于显示，不重复乘入动作速度。
				var baseline := float(attrs.get("panel " + key, 0.0))
				label.text = "%+.1f%%" % (baseline + float(_player.call("get_speed_bonus_percent", key)))
				row.tooltip_text = "裸装面板 %+.1f%%，当前动作倍率 %.1f%%" % [baseline, value / 10.0]
	_refresh_vitals()
	_refresh_equipment()

func _cycle_awakening() -> void:
	if is_instance_valid(_player) and _player.has_method("cycle_awakening"):
		_player.call("cycle_awakening")
		_refresh_identity()

func _refresh_identity() -> void:
	var names: Array = _player.call("_get_growtype_names")
	_last_growtype = int(_player.get("growtype_index"))
	var job := str(names[clampi(_last_growtype,0,names.size()-1)]) if not names.is_empty() else ""
	$Tabs/Awakening.visible = _last_growtype > 0 and _player.has_method("cycle_awakening")
	if $Tabs/Awakening.visible:
		job = _player.call("get_job_display_name")
		$Tabs/Awakening.text = ["转职", "一觉", "二觉"][int(_player.get("awakening_stage"))] + " · F6"
	var title := str(names[0]) if not names.is_empty() else str(_player.get("character_id"))
	var level := int(_player.call("get_attr", "level"))
	$Character/Identity/Name.text = "Lv.%d %s" % [level, title] if level > 0 else title
	$Character/Identity/Job.text = "[" + job + "]"
	$Proficiency/Job.text = job

func _refresh_vitals() -> void:
	if not is_instance_valid(_player): return
	for id: String in ["HP", "MP"]:
		var key := id.to_lower()
		var row := find_child("Row_" + id, true, false)
		row.get_node("Value").text = "%d/%d" % [int(_player.call("get_"+key)), int(_player.call("get_"+key+"_max"))]

func _refresh_equipment() -> void:
	var config: Dictionary = _player.get("_equipment_config")
	var base: String = _player.get("_packed_prefix")
	for part: String in FASHION_PARTS + ["weapon"]:
		var path := "Character/Weapon" if part == "weapon" else "FashionPet/Slots/" + part
		var slot := get_node(path) as Control
		var item: Dictionary = config.get(part, {})
		slot.get_node("Icon").texture = EquipIconLoader.make_icon_auto(base,item) if not item.is_empty() else null
		Explanation.bind_item(slot,_player,item)

func _on_resource_changed(_old: float, _value: float, _maximum: float) -> void:
	_refresh_vitals()

func _switch_tab(index: int) -> void:
	_active_tab = clampi(index,0,2)
	for i in 3:
		get_node(TAB_PAGES[i]).visible = i == _active_tab
		get_node("Tabs/Tab%d" % i).set_pressed_no_signal(i == _active_tab)

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint() and is_visible_in_tree() and is_instance_valid(_player):
		if int(_player.get("growtype_index")) != _last_growtype: _refresh_identity()

func _on_visibility_changed() -> void:
	if is_visible_in_tree(): refresh()
	else: _dragging = false

func _close() -> void:
	if not Engine.is_editor_hint(): hide()

func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not is_visible_in_tree(): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed: _dragging = false
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed:
		_close()
		get_viewport().set_input_as_handled()

func _on_titlebar_gui(event: InputEvent) -> void:
	if Engine.is_editor_hint(): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_drag_offset = get_global_mouse_position() - global_position
	elif event is InputEventMouseMotion and _dragging:
		global_position = get_global_mouse_position() - _drag_offset
		_clamp_window()

func _clamp_window() -> void:
	global_position = global_position.clamp(Vector2.ZERO,(get_viewport_rect().size-size).max(Vector2.ZERO))
