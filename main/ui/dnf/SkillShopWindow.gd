extends Control
## 职业技能目录：不设等级/SP门槛，接入状态与玩家施放/快捷栏共用。
const SkillIconScene := preload("res://main/ui/dnf/SkillIcon.tscn")
const ExplanationData := preload("res://main/ui/dnf/ExplanationData.gd")
var _player: Node = null
var _active_skills: Array[Dictionary] = []
var _skill_buttons: Array[Button] = []
var _selected_key: String = ""
var _page_type: int = 0
var _dragging: bool = false
var _drag_offset := Vector2.ZERO
@onready var _icons: Control = $SkillTreeScroll/SkillGrid
@onready var _common: HBoxContainer = $CommonScroll/CommonSkills
@onready var _profession: Label = $Profession
@onready var _status: Label = $Status
@onready var _details: RichTextLabel = $Details
@onready var _default_hint: String = $Hint.text

func _ready() -> void:
	add_to_group("skillshop_windows")
	$CloseBtn.pressed.connect(hide)
	$BottomClose.pressed.connect(hide)
	$Cancel.pressed.connect(hide)
	$Reset.pressed.connect(_clear_hotbar)
	$Type1.pressed.connect(_switch_type.bind(0))
	$Type2.pressed.connect(_switch_type.bind(1))
	$TitleBar.gui_input.connect(_title_input)
	get_viewport().size_changed.connect(_fit_viewport)
	_fit_viewport()
	hide()

func setup(player: Node) -> void:
	if is_instance_valid(_player) and _player.skills_changed.is_connected(_refresh):
		_player.skills_changed.disconnect(_refresh)
	_player = player
	_player.skills_changed.connect(_refresh)
	_refresh()

func open() -> void:
	_refresh()
	show()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_dragging = false
	if _dragging and event is InputEventMouseMotion:
		var limit: Vector2 = (get_viewport_rect().size - size * scale).max(Vector2.ZERO)
		position = (get_global_mouse_position() - _drag_offset).clamp(Vector2.ZERO,limit).round()
	if visible and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()

func _title_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_drag_offset = get_global_mouse_position() - position
		accept_event()

func _refresh() -> void:
	if not is_instance_valid(_player):
		return
	for button: Button in _skill_buttons:
		button.get_parent().remove_child(button)
		button.queue_free()
	_skill_buttons.clear()
	_active_skills.clear()
	for child: Node in _icons.get_children():
		if child.name != "ConnectionLines":
			_icons.remove_child(child)
			child.queue_free()
	for child: Node in $SkillTreeScroll/SkillGrid/ConnectionLines.get_children():
		child.queue_free()
	_selected_key = ""
	var names: Array = _player._get_growtype_names()
	var index: int = _player.growtype_index
	_profession.text = "%s · 技能" % str(names[index])
	var skills: Dictionary = _player._get_skills_json()
	var catalog: Dictionary = _player.get_native_skill_catalog()
	$Hint.text = _default_hint
	$Type2.show()
	if not catalog.is_empty():
		_refresh_native_tree(catalog, skills)
		return
	$Type1.text = "主动技能"
	$Type2.text = "被动技能"
	$CommonTag.show()
	$CommonScroll.show()
	$SkillTreeScroll.offset_top = 116.0
	var keys: Array = skills.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var first_enabled: bool = _player.is_skill_available(a)
		var second_enabled: bool = _player.is_skill_available(b)
		if first_enabled != second_enabled:
			return first_enabled
		var first: int = int(skills[a].get("required_level", 0)) if skills[a].get("required_level") != null else 0
		var second: int = int(skills[b].get("required_level", 0)) if skills[b].get("required_level") != null else 0
		return a < b if first == second else first < second)
	var enabled_count: int = 0
	var layouts: Dictionary = {}
	var indexed: Dictionary = {}
	var occupied: Dictionary = {}
	var stages: Dictionary = {}
	var tail_y: float = 0.0
	for key: String in keys:
		var entry: Dictionary = skills[key]
		if not _player._skill_in_current_growtype(entry):
			continue
		var layout: Dictionary = entry.get("skill_tree", {}).get(str(index), {})
		if not layout.is_empty():
			layouts[key] = layout
			tail_y = maxf(tail_y, float(layout.position[1]) + 67.0)
	var extra: int = 0
	var max_y: float = 0.0
	for key: String in keys:
		var entry: Dictionary = skills[key]
		if not _player._skill_in_current_growtype(entry):
			continue
		if entry.get("type", "") != ("[active]" if _page_type == 0 else "[passive]"):
			continue
		_active_skills.append(entry)
		var enabled: bool = _player.is_skill_available(key)
		if enabled:
			enabled_count += 1
		var texture := _icon_texture(key, entry)
		var button: Button = SkillIconScene.instantiate()
		button.configure(_player, key, texture, enabled, str(entry.get("name", "")), _disabled_icon_texture(entry) if not enabled else null)
		if entry.get("automatic", false):
			# 自动反击保留亮色和详情，禁止作为主动技能拖出。
			button.set("available", false)
		button.set_meta("skill_key", key)
		button.pressed.connect(_select_skill.bind(key))
		# 禁用按钮仍可悬停查看名称与说明，但不会产生拖放或施放。
		button.mouse_entered.connect(_describe_skill.bind(key))
		var common: bool = str(entry.get("icon_img", "")).to_lower().contains("character/common/")
		if common:
			_common.add_child(button)
		else:
			var layout: Dictionary = layouts.get(key, {})
			var point: Vector2 = Vector2.ZERO
			if not layout.is_empty():
				point = Vector2(40 + float(layout.position[0]), float(layout.position[1]))
			if layout.is_empty() or occupied.has(point):
				point = Vector2(40 + (extra % 11) * 47, tail_y + int(extra / 11) * 67)
				extra += 1
			occupied[point] = true
			_icons.add_child(button)
			button.position = point
			max_y = maxf(max_y, point.y + 58.0)
			if not layout.is_empty():
				indexed[int(layout.index)] = {"position":point, "next":layout.next}
				if layout.has("stage"):
					stages[point.y + 14.0] = layout.stage
				if layout.has("caption"):
					button.get_node("State").text = layout.caption
		_skill_buttons.append(button)
	_icons.custom_minimum_size = Vector2(560,maxf(354,max_y))
	_build_native_lines(indexed)
	var markers := stages.duplicate()
	if stages.is_empty():
		for row in int(max_y / 134.0) + 1:
			markers[row * 134] = str(row * 10)
	for y: Variant in markers:
		var mark := Label.new()
		mark.text = markers[y]
		mark.position = Vector2(2, float(y))
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.add_theme_color_override("font_color",Color(0.91,0.78,0.3))
		mark.add_theme_font_size_override("font_size",12)
		_icons.add_child(mark)
	$Type1.modulate = Color.WHITE if _page_type == 0 else Color(0.6,0.6,0.6)
	$Type2.modulate = Color.WHITE if _page_type == 1 else Color(0.6,0.6,0.6)
	_status.text = "已接入 %d / 全部 %d" % [enabled_count, _active_skills.size()]
	_details.text = "亮色技能可拖入底部快捷栏。\n\n灰色技能尚未接入，暂不可使用。\n\n切换转职后显示对应职业技能，快捷栏布局分别保存。"
	if not stages.is_empty():
		$CommonTag.hide()
		$CommonScroll.hide()
		$Type2.hide()
		$Type1.text = "连招路线"
		_status.text = "共 %d 招 · 连段 / 反击 / 超必杀 / 特技" % enabled_count
		$Hint.text = "主动招式可拖入快捷栏 · 自动反击无需占槽 · 右键移除"
		_details.text = "命中后，快捷栏会点亮可接续的招式。\n\n空格 鵺摘，自动反击\nJ 大蛇薙，按住蓄力\nL 无式\n普通命中可积攒能量。\n\n近身 U 釟铁，O 背负投\n地面 B 轰斧阳，H 八十八式\n空中 B 奈落落"
		if _player.config.has("catalog"):
			_status.text = "共 %d 招 · %s" % [enabled_count, _player.config.catalog.title]
			$Hint.text = _player.config.catalog.hint
			_details.text = _player.config.catalog.details
	$SkillTreeScroll.scroll_vertical = 0
	$CommonScroll.scroll_horizontal = 0
	$DetailIcon.texture = null

func _icon_texture(key: String, entry: Dictionary) -> Texture2D:
	if _player.has_method("skill_icon_texture"):
		return _player.skill_icon_texture(key)
	return DnfRuntimeAssets.img_frame_texture(str(entry.get("icon_img", "")), int(entry.get("icon_index", -1)), _player.get_script().resource_path.get_base_dir().get_file())


func _select_skill(key: String) -> void:
	_selected_key = key
	_describe_skill(key)

func _native_button(key: String, skills: Dictionary) -> Button:
	var entry: Dictionary = skills[key]
	var enabled: bool = _player.is_skill_available(key)
	var texture := _icon_texture(key, entry)
	var button: Button = SkillIconScene.instantiate()
	button.configure(_player, key, texture, enabled, str(entry.get("name", "")), _disabled_icon_texture(entry) if not enabled else null)
	button.set_meta("skill_key", key)
	button.pressed.connect(_select_skill.bind(key))
	button.mouse_entered.connect(_describe_skill.bind(key))
	_skill_buttons.append(button)
	_active_skills.append(entry)
	return button

func _disabled_icon_texture(entry: Dictionary) -> Texture2D:
	var path: String = str(entry.get("icon_disabled_img", ""))
	var index: int = int(entry.get("icon_disabled_index", -1))
	if path.is_empty() or index < 0:
		return null
	return DnfRuntimeAssets.img_frame_texture(path,index,_player.get_script().resource_path.get_base_dir().get_file())

func _refresh_native_tree(catalog: Dictionary, skills: Dictionary) -> void:
	# 整树成员和几何来自明确职业组；不按主动/被动拆树，不用等级/末尾网格补节点。
	$Type1.text = "SP技能"
	$Type2.text = "TP技能"
	$Type1.tooltip_text = "完整SP技能树（含主动和被动）"
	$Type2.tooltip_text = "原生TP强化技能树"
	var page: String = "sp" if _page_type == 0 else "tp"
	var job: String = str(_player.growtype_index)
	var nodes: Array = catalog.pages[page].jobs[job].nodes
	var indexed: Dictionary = {}
	var max_y: float = 354.0
	var common: Array = catalog.common if page == "sp" else []
	$CommonTag.visible = not common.is_empty()
	$CommonScroll.visible = not common.is_empty()
	$SkillTreeScroll.offset_top = 116.0 if page == "sp" else 76.0
	for record: Dictionary in common:
		_common.add_child(_native_button(str(record.skill_key),skills))
	for record: Dictionary in nodes:
		var button: Button = _native_button(str(record.skill_key),skills)
		# 同一页有重叠节点时使用导入器计算的空位，连线也随按钮移动。
		var pos: Array = record.get("display_position", record.position)
		var point := Vector2(40.0 + float(pos[0]), float(pos[1]))
		_icons.add_child(button)
		button.position = point
		button.set_meta("native_index",int(record.index))
		indexed[int(record.index)] = {"position":point,"next":record.next}
		max_y = maxf(max_y,point.y + 58.0)
	_icons.custom_minimum_size = Vector2(560,max_y)
	_build_native_lines(indexed)
	for row in int(max_y/134.0) + 1:
		var mark := Label.new()
		mark.text = str(row * 10)
		mark.position = Vector2(2,row * 134)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.add_theme_color_override("font_color",Color(0.91,0.78,0.3))
		mark.add_theme_font_size_override("font_size",12)
		_icons.add_child(mark)
	var enabled: int = 0
	for button: Button in _skill_buttons:
		if not button.disabled:
			enabled += 1
	_status.text = "%s · 可用 %d / %d" % [page.to_upper(),enabled,_skill_buttons.size()]
	$Type1.modulate = Color.WHITE if _page_type == 0 else Color(0.6,0.6,0.6)
	$Type2.modulate = Color.WHITE if _page_type == 1 else Color(0.6,0.6,0.6)
	_details.text = "基础技能与当前转职原生分支。\n\n亮色技能可拖入快捷栏；灰色尚未接入。\n\n无人物等级或技能学习等级限制。"
	$SkillTreeScroll.scroll_vertical = 0
	$CommonScroll.scroll_horizontal = 0
	$DetailIcon.texture = null

func _describe_skill(key: String) -> void:
	var entry: Dictionary = _player._get_skills_json().get(key, {})
	$DetailIcon.texture = _icon_texture(key, entry)
	var explanation := ExplanationData.skill(_player,key)
	_details.bbcode_enabled = true
	_details.text = str(explanation.get("title", ""))+"\n\n"+str(explanation.get("body", ""))

func _fit_viewport() -> void:
	var viewport: Vector2 = get_viewport_rect().size
	var factor: float = minf(1.0,minf(viewport.x/800.0,maxf(1.0,viewport.y-90.0)/510.0))
	scale = Vector2.ONE * factor
	position = Vector2((viewport.x-800.0*factor)/2.0, minf(20.0,maxf(0.0,viewport.y-70.0-510.0*factor))).round()

func _switch_type(page: int) -> void:
	_page_type = page
	_refresh()

func _clear_hotbar() -> void:
	_player.clear_hotbar()

func _build_native_lines(indexed: Dictionary) -> void:
	# 仅绘制技能目录明确的 next 关系。归档角色用它表示连招，不设置学习门槛。
	for number: int in indexed:
		var first: Dictionary = indexed[number]
		for target: float in first.next:
			if not indexed.has(int(target)):
				continue
			var start: Vector2 = first.position + Vector2(18,48)
			var end: Vector2 = indexed[int(target)].position + Vector2(18,0)
			var line := Line2D.new()
			line.width = 2
			line.default_color = Color(0.4,0.4,0.36,0.8)
			line.points = PackedVector2Array([start,Vector2(start.x,end.y-8),Vector2(end.x,end.y-8),end])
			$SkillTreeScroll/SkillGrid/ConnectionLines.add_child(line)
