extends Control
## DNF 风格技能栏窗口（技能树布局）
## 完全使用 sprite_interface2_ui_skillshop.NPK 解包素材
## K 键呼出/隐藏，根据角色当前转职渲染技能树

const SKILL_ICON_SIZE := Vector2(40, 40)
const SKILL_SLOT_SIZE := Vector2(48, 56)
const LEVEL_ROW_HEIGHT := 150.0
const COL_WIDTH := 60.0

var _player: Node = null
var _skills_json = {}
var _active_skills: Array = []
var _growtype_names: Array = []
var _current_growtype: int = 0
var _selected_skill = {}
var _skill_buttons: Array = []

@onready var _skill_icons: Control = $SkillTreeScroll/SkillTree/SkillIcons
@onready var _connection_lines: Node2D = $SkillTreeScroll/SkillTree/ConnectionLines
@onready var _sp_label: Label = $TopBar/SPLabel
@onready var _tp_label: Label = $TopBar/TPLabel
@onready var _init_btn: Button = $TopBar/InitBtn
@onready var _learn_btn: Button = $BottomBar/LearnBtn
@onready var _cancel_btn: Button = $BottomBar/CancelBtn
@onready var _close_btn: Button = $BottomBar/CloseBtn2
@onready var _close_x: Button = $CloseBtn
@onready var _selected_glow: TextureRect = $SelectedGlow
@onready var _skill_tree: Control = $SkillTreeScroll/SkillTree


func _ready() -> void:
	_learn_btn.pressed.connect(_on_learn_pressed)
	_cancel_btn.pressed.connect(_on_cancel_pressed)
	_close_btn.pressed.connect(_on_close_pressed)
	_close_x.pressed.connect(_on_close_pressed)
	_init_btn.pressed.connect(_on_init_pressed)
	hide()


func _sync_growtype() -> void:
	if _player == null:
		return
	var gt = _player.get("growtype_index")
	if gt != null:
		_current_growtype = int(gt)
	print("[技能栏] 当前转职槽 growtype_index = ", _current_growtype)


func setup(player: Node) -> void:
	_player = player
	if _player and _player.has_method("_get_skills_json"):
		_skills_json = _player._get_skills_json()
	if _player and _player.has_method("_get_growtype_names"):
		_growtype_names = _player._get_growtype_names()
	_sync_growtype()
	_refresh()


func open() -> void:
	_sync_growtype()
	_refresh()
	show()


func _refresh() -> void:
	_filter_active_skills()
	_build_skill_tree()
	_update_sp_tp()


func _filter_active_skills() -> void:
	_active_skills.clear()
	var skill_list = []
	if typeof(_skills_json) == TYPE_DICTIONARY:
		skill_list = _skills_json.values()
	elif typeof(_skills_json) == TYPE_ARRAY:
		skill_list = _skills_json
	for skill in skill_list:
		if typeof(skill) != TYPE_DICTIONARY:
			continue
		var type_str: String = skill.get("type", "")
		if "[active]" not in type_str:
			continue
		var restrict_growtype := true
		if _player != null and _player.has_method("_skill_growtype_restricted"):
			restrict_growtype = _player._skill_growtype_restricted()
		if not restrict_growtype:
			_active_skills.append(skill)
			continue
		var growtypes = skill.get("growtype", [])
		if typeof(growtypes) == TYPE_INT:
			growtypes = [growtypes]
		elif typeof(growtypes) != TYPE_ARRAY:
			growtypes = []
		var in_growtype := false
		for gv in growtypes:
			if int(gv) == _current_growtype or int(gv) == 0:
				in_growtype = true
				break
		if in_growtype:
			_active_skills.append(skill)
	_active_skills.sort_custom(func(a, b):
		var la: int = a.get("required_level", 1)
		var lb: int = b.get("required_level", 1)
		return la < lb)


func _build_skill_tree() -> void:
	for btn in _skill_buttons:
		if is_instance_valid(btn):
			btn.queue_free()
	_skill_buttons.clear()
	for child in _connection_lines.get_children():
		child.queue_free()

	if _active_skills.is_empty():
		return

	var level_groups: Dictionary = {}
	for skill in _active_skills:
		var lv: int = skill.get("required_level", 1)
		if lv < 1:
			lv = 1
		if not level_groups.has(lv):
			level_groups[lv] = []
		level_groups[lv].append(skill)

	var sorted_levels: Array = level_groups.keys()
	sorted_levels.sort()

	var row_idx: int = 0
	var max_cols: int = 0
	for lv in sorted_levels:
		var group: Array = level_groups[lv]
		var col: int = 0
		for skill in group:
			var btn := _create_skill_button(skill)
			var x: float = col * COL_WIDTH
			var y: float = row_idx * LEVEL_ROW_HEIGHT
			btn.position = Vector2(x, y)
			_skill_icons.add_child(btn)
			_skill_buttons.append(btn)
			col += 1
		max_cols = max(max_cols, col)
		row_idx += 1

	var tree_width: float = max_cols * COL_WIDTH + 80
	var tree_height: float = row_idx * LEVEL_ROW_HEIGHT + 80
	_skill_tree.custom_minimum_size = Vector2(tree_width, tree_height)


func _create_skill_button(skill: Dictionary) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = SKILL_SLOT_SIZE
	btn.size = SKILL_SLOT_SIZE
	btn.tooltip_text = skill.get("name", "?")

	var bg_rect := TextureRect.new()
	bg_rect.anchor_right = 1.0
	bg_rect.anchor_bottom = 1.0
	bg_rect.texture = load("res://assets/dnf/ui/skillshop/0055.png")
	bg_rect.expand_mode = 1
	bg_rect.stretch_mode = 5
	bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(bg_rect)

	# 素材来源（单一事实源，2026-10-03 收口）：技能图标只走 NPK 直读（icon_img + icon_index）。
	# 读不到就是没图标（DnfRuntimeAssets 已 push_warning），不再回落离线烘焙 png（icon_path）。
	var icd := _icon_char_dir(skill)
	var tex: Texture2D = DnfRuntimeAssets.img_frame_texture(
		str(skill.get("icon_img", "")), int(skill.get("icon_index", -1)), icd)

	var icon_rect := TextureRect.new()
	icon_rect.anchor_right = 1.0
	icon_rect.anchor_bottom = 1.0
	icon_rect.offset_left = 4
	icon_rect.offset_top = 4
	icon_rect.offset_right = -4
	icon_rect.offset_bottom = -12
	icon_rect.texture = tex
	icon_rect.expand_mode = 1
	icon_rect.stretch_mode = 5
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(icon_rect)

	var level_label := Label.new()
	level_label.anchor_left = 0.5
	level_label.anchor_right = 0.5
	level_label.anchor_top = 1.0
	level_label.anchor_bottom = 1.0
	level_label.offset_left = -24
	level_label.offset_top = -14
	level_label.offset_right = 24
	level_label.offset_bottom = 0
	level_label.text = "Lv %d" % skill.get("current_level", 0)
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.5, 1))
	level_label.add_theme_font_size_override("font_size", 9)
	level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(level_label)

	btn.set_meta("skill", skill)
	btn.pressed.connect(_on_skill_button_pressed.bind(btn))
	return btn


## 角色目录名（res://main/player/<char>/npk/ 的 <char>）：优先从 icon_path（assets/dnf/<char>/icon/…）取，
## 其次问玩家 character_id。供 NPK 直读定位项目内 `npk/` 副本（icon_path 仅作角色目录载体）。
func _icon_char_dir(skill: Dictionary) -> String:
	var parts: PackedStringArray = str(skill.get("icon_path", "")).split("/")
	if parts.size() >= 3 and parts[0] == "assets" and parts[1] == "dnf":
		return parts[2]
	if _player != null:
		var cid: Variant = _player.get("character_id")
		if cid != null and str(cid) != "":
			return str(cid)
	return ""


func _on_skill_button_pressed(btn: Button) -> void:
	_selected_skill = btn.get_meta("skill")
	var gp: Vector2 = btn.global_position + btn.size * 0.5
	_selected_glow.position = gp - _selected_glow.size * 0.5
	_selected_glow.show()
	print("[技能栏] 选中: ", _selected_skill.get("name", "?"),
		" Lv.", _selected_skill.get("current_level", 0),
		"/", _selected_skill.get("maximum_level", 1),
		" MP:", _selected_skill.get("mp_cost", 0),
		" 冷却:", _selected_skill.get("cooldown", 0), "s")


func _update_sp_tp() -> void:
	var sp: int = 0
	var tp: int = 0
	if _player and _player.has_method("_get_sp"):
		sp = _player._get_sp()
	if _player and _player.has_method("_get_tp"):
		tp = _player._get_tp()
	_sp_label.text = "SP: %d" % sp
	_tp_label.text = "TP: %d" % tp


func _on_learn_pressed() -> void:
	if _selected_skill.is_empty():
		print("[技能栏] 请先选择技能")
		return
	print("[技能栏] 学习技能: ", _selected_skill.get("name", "?"))


func _on_cancel_pressed() -> void:
	print("[技能栏] 取消学习")


func _on_init_pressed() -> void:
	print("[技能栏] 初始化技能点")


func _on_close_pressed() -> void:
	hide()
