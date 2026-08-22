@tool
class_name DnfInventoryWindow
extends Control
## DNF 装备栏窗口（按步骤搭建中）
## 已完成: 标题栏(可拖动+关闭钮) + 主标签行(3 个 tab 按钮) + 三页容器(装备栏/装扮栏/宠物栏)
##         + 各页底板。节点全部静态建于 tscn（UI 节点化开发），脚本只负责行为。
## 素材: 场景附件目录 main/ui/dnf/

const CELL_TEXTURE := preload("res://main/ui/dnf/cell_0049.png")
const CELL_SIZE := 30.0

## 标签页顺序（与 tscn 中 %Tab* 按钮一一对应）
const TAB_PAGES := ["装备栏", "装扮栏", "宠物栏"]

# 选中/未选中配色（初始外观在 tscn theme_override，切换时脚本覆盖高亮选中项）
const COLOR_TEXT_ACTIVE := Color(0.91, 0.8, 0.49)
const COLOR_TEXT_IDLE := Color(0.62, 0.55, 0.4)
const COLOR_BORDER_ACTIVE := Color(0.85, 0.72, 0.42)
const COLOR_BORDER_IDLE := Color(0.35, 0.3, 0.22)

## (GridContainer 节点路径, 格子数)
const GRIDS := [
	["装备栏/BagGrid", 48],      # 8×6（游戏截图实测）
	["装扮栏/FashionGrid", 28],  # 7×4（PVF grid 2110）
	["宠物栏/PetGrid", 28],      # 7×4（PVF grid 3106）
]

@onready var _tab_buttons: Array[Button] = [%Tab装备栏, %Tab装扮栏, %Tab宠物栏]

var _active_tab: int = -1
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO


func _ready() -> void:
	for i in _tab_buttons.size():
		_tab_buttons[i].pressed.connect(_switch_tab.bind(i))
	_switch_tab(0)
	for entry in GRIDS:
		var grid_path: String = entry[0]
		var count: int = entry[1]
		var grid: GridContainer = get_node_or_null(grid_path)
		if grid == null:
			push_warning("缺网格节点: " + grid_path)
			continue
		_fill_grid(grid, count)


## 切换显示第 i 页：仅当前页可见，选中标签金字+亮边框高亮。
func _switch_tab(i: int) -> void:
	if i == _active_tab or i < 0 or i >= TAB_PAGES.size():
		return
	_active_tab = i
	for k in TAB_PAGES.size():
		var page := get_node_or_null(TAB_PAGES[k]) as Control
		if page != null:
			page.visible = k == i
		var btn := _tab_buttons[k]
		var selected := k == i
		btn.add_theme_color_override("font_color",
			COLOR_TEXT_ACTIVE if selected else COLOR_TEXT_IDLE)
		btn.add_theme_stylebox_override("normal", _make_btn_style(selected))
		btn.add_theme_stylebox_override("hover", _make_btn_style(selected))
		btn.add_theme_stylebox_override("pressed", _make_btn_style(selected))


func _make_btn_style(selected: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.19, 0.25) if selected else Color(0.13, 0.12, 0.11)
	sb.border_color = COLOR_BORDER_ACTIVE if selected else COLOR_BORDER_IDLE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	return sb


## 标题栏拖拽：左键按下开始，移动跟随（原 DraggablePanel/EquipmentPanel 同款逻辑）。
## 由 tscn [connection] 绑定 TitleBar.gui_input。
func _on_titlebar_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_drag_offset = event.global_position - global_position
	elif _dragging and event is InputEventMouseMotion:
		global_position = event.global_position - _drag_offset


## 关闭钮（tscn [connection] 绑定）：隐藏窗口（编辑器内不响应，避免藏起正在编辑的场景）。
func _on_close_pressed() -> void:
	if Engine.is_editor_hint():
		return
	visible = false


## 用 0049.png 填充物品格
func _fill_grid(grid: GridContainer, count: int) -> void:
	for i in count:
		var cell := TextureRect.new()
		cell.name = "Cell%02d" % i
		cell.texture = CELL_TEXTURE
		cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
		cell.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		grid.add_child(cell)
