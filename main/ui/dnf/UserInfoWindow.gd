class_name UserInfoWindow
extends Control
## 个人信息(M) 窗口：按 DNF 原版截图精确布局。三级 tab：角色 / 装扮·宠物 / 熟练度。
## 「角色」页 = 三区块（基础/攻防/元素）ScrollContainer，数据来自玩家属性 API（get_attrs()）。
## 图标静态写在 tscn（AtlasTexture SubResource），脚本只负责更新 Label 文本值。

const TAB_PAGES := ["角色页", "装扮宠物页", "熟练度页"]

# ── 截图精确属性定义 ──
# 每项：[图标帧下标, 显示名, charkey, 值格式化]。charkey 为空则显示 0（占位）。
# 图标帧下标对应 attr_icons_atlas.png 的 frames 数组（manifest v1）。

## tscn 静态节点名 → 属性定义的映射（运行时更新 Label 文本）
## ⚠️ PVF 键名陷阱（2026-09-23 考证）：DNF 的 `[physical attack]` / `[magical attack]` /
## `[physical defense]` / `[magical defense]` 实际是**力量 / 智力 / 体力 / 精神**（4 维主属性），
## **不是**物攻/魔攻/物防/魔防！真正的攻防用 `[equipment physical attack]` / `[separate attack]` 等键，
## 那些只出现在**装备条目**上、不在角色 chr `initial_value` 里 → 故 Row_PATK/MATK/PDEF/MDEF 留空
## charkey（显示 0，需后续从装备派生）。来源：PVF 参数对照表（多份独立资料 + 私服教程行内注释一致）。
const ROW_MAP := {
	"Row_HP": [0, "HP", "HP MAX", ""],
	"Row_MP": [1, "MP", "MP MAX", ""],
	"Row_STR": [2, "力量", "physical attack", ""],
	"Row_INT": [3, "智力", "magical attack", ""],
	"Row_VIT": [4, "体力", "physical defense", ""],
	"Row_SPL": [5, "精神", "magical defense", ""],
	"Row_PATK": [6, "物理攻击", "", ""],
	"Row_MATK": [7, "魔法攻击", "", ""],
	"Row_IATK": [-2, "独立攻击力", "", ""],
	"Row_PDEF": [8, "物理防御", "", ""],
	"Row_MDEF": [9, "魔法防御", "", ""],
	"Row_PCRIT": [10, "物理暴击", "", "%+.1f%%"],
	"Row_MCRIT": [11, "魔法暴击", "", "%.1f%%"],
	# 速度三项显示 DNF 内部基准值原数（非百分比加成；旧 `%+.1f%%` 会误显为 +850.0%）
	"Row_ASPD": [12, "攻击速度", "attack speed", ""],
	"Row_CSPD": [13, "施法速度", "cast speed", ""],
	"Row_MSPD": [14, "移动速度", "move speed", ""],
	"Row_RES": [15, "抗魔", "", ""],
	"Row_HIT": [16, "命中率", "", "%+.1f%%"],
	"Row_EVA": [17, "回避率", "", "%.1f%%"],
	"Row_HPRE": [18, "HP恢复量", "", ""],
	"Row_MPRE": [19, "MP恢复量", "MP regen speed", ""],
	"Row_STUN": [20, "僵直度", "", ""],
	"Row_RECO": [21, "硬直", "hit recovery", ""],
	"Row_FIRE": [22, "火属性强化", "", "%+.0f"],
	"Row_FIRER": [23, "火属性抗性", "", "%+.0f"],
	"Row_ICE": [24, "冰属性强化", "", "%+.0f"],
	"Row_ICER": [25, "冰属性抗性", "", "%+.0f"],
	"Row_LIGHT": [26, "光属性强化", "", "%+.0f"],
	"Row_LIGHTR": [27, "光属性抗性", "light resistance", "%+.0f"],
	"Row_DARK": [28, "暗属性强化", "", "%+.0f"],
	"Row_DARKR": [29, "暗属性抗性", "dark resistance", "%+.0f"],
}

@onready var _tab_buttons: Array[Button] = [%Tab角色, %Tab装扮宠物, %Tab熟练度]

var _player: Node = null
var _active_tab: int = -1


func _ready() -> void:
	for i in _tab_buttons.size():
		_tab_buttons[i].pressed.connect(_switch_tab.bind(i))
	_switch_tab(0)


## 绑定玩家并填充属性面板。由 BasePlayerCharacter._find_userinfo_ui 调用。
func setup(player: Node) -> void:
	_player = player
	_build_attr_panel()
	_build_fashion_slots()


## refresh 别名：M 键打开时由 BasePlayerCharacter 调用，重刷属性（等级/装备变化后）。
func refresh() -> void:
	_build_attr_panel()


## 切换显示第 i 页：仅当前页可见，选中 tab 金字+亮边框高亮。
func _switch_tab(i: int) -> void:
	if i == _active_tab or i < 0 or i >= TAB_PAGES.size():
		return
	_active_tab = i
	for k in TAB_PAGES.size():
		var page := get_node_or_null(TAB_PAGES[k]) as Control
		if page != null:
			page.visible = k == i
		var selected := k == i
		_tab_buttons[k].add_theme_color_override("font_color",
			Color(0.91, 0.8, 0.49) if selected else Color(0.62, 0.55, 0.4))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.16, 0.19, 0.25) if selected else Color(0.13, 0.12, 0.11)
		sb.border_color = Color(0.85, 0.72, 0.42) if selected else Color(0.35, 0.3, 0.22)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(2)
		for state in ["normal", "hover", "pressed"]:
			_tab_buttons[k].add_theme_stylebox_override(state, sb)


## 关闭钮：隐藏窗口（编辑器内不响应）。
func _on_close_pressed() -> void:
	if Engine.is_editor_hint():
		return
	visible = false


## 读取玩家基础属性（经玩家属性 API，数据源 chr_attributes.initial_value）。
## 返回 { charkey: value }。
func _read_attrs() -> Dictionary:
	if _player == null or not _player.has_method("get_attrs"):
		return {}
	return _player.get_attrs()


## 更新「角色」页属性面板：找到 tscn 静态 Row_* 节点，更新 Label 文本。
func _build_attr_panel() -> void:
	var attrs := _read_attrs()
	for row_name in ROW_MAP:
		var def: Array = ROW_MAP[row_name]
		_update_row_label(row_name, def, attrs)


## 找到指定 Row 节点下的 Name/Value 标签，更新属性名+值文本。
func _update_row_label(row_name: String, def: Array, attrs: Dictionary) -> void:
	if def.size() < 4:
		return
	var attr_name: String = def[1]
	var attr_key: String = def[2]
	var fmt: String = def[3]
	if attr_name.is_empty() and attr_key.is_empty():
		return
	var val := 0.0
	if not attr_key.is_empty():
		val = float(attrs.get(attr_key, 0.0))
	var val_str: String
	if fmt.is_empty():
		val_str = str(int(val))
	else:
		val_str = fmt % val
	var row := find_child(row_name, true, false) as HBoxContainer
	if row == null:
		return
	var name_label := row.get_node_or_null("Name") as Label
	if name_label != null:
		name_label.text = attr_name
	var value_label := row.get_node_or_null("Value") as Label
	if value_label != null:
		value_label.text = val_str


# ── 装扮·宠物页 ──
var _fashion_slots: Dictionary = {}


func _build_fashion_slots() -> void:
	_fashion_slots.clear()
	var page := get_node_or_null("装扮宠物页") as Control
	if page == null:
		return
	for child in page.get_children():
		if child is Control and child.name.begins_with("FashionSlot_"):
			child.queue_free()
	# TODO: profile_base 若含九宫格标签，需补充 FASHION_SLOT_POS 对齐
