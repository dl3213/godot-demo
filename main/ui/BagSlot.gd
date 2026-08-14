class_name BagSlot extends Control
## 背包物品格控件：背景(0049.png) + 图标层(28×28 居中)。
## 支持 Godot 内置拖拽（_get_drag_data/_can_drop_data/_drop_data）用于背包格
## 交换排序，右键发射 right_clicked 信号供面板处理装备。由 EquipmentPanel 创建。

signal right_clicked(index: int)
signal tooltip_requested(item_data: Dictionary, mouse_global_pos: Vector2)
signal tooltip_hide

var slot_index: int = -1
var icon_rect: TextureRect
var bg_rect: TextureRect
var item_data: Dictionary = {}   # 当前格物品数据（EquipmentPanel._fill_bag_page 注入）

const DRAG_DATA_TYPE := "bag_slot"


## 构建背景 + 图标层。bg_tex = 0049.png 物品格背景。
func setup(index: int, bg_tex: Texture2D) -> void:
	slot_index = index
	size = Vector2(30, 30)
	bg_rect = TextureRect.new()
	bg_rect.name = "Bg"
	bg_rect.texture = bg_tex
	bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg_rect)
	bg_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon_rect = TextureRect.new()
	icon_rect.name = "Icon"
	icon_rect.size = Vector2(28, 28)
	icon_rect.position = (size - icon_rect.size) * 0.5
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(icon_rect)


## 设置图标（null = 空）。occupied=false 时同时隐藏背景（空格子不显示）。
func set_icon(tex: Texture2D) -> void:
	icon_rect.texture = tex
	bg_rect.visible = tex != null


## 注入当前格物品数据（装备条目），供鼠标移入 tooltip 使用。
func set_item_data(data: Dictionary) -> void:
	item_data = data


## 鼠标移入/移出 → 发信号让面板显示/隐藏装备属性悬浮框。
func _ready() -> void:
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _on_mouse_entered() -> void:
	if not item_data.is_empty():
		tooltip_requested.emit(item_data, get_global_mouse_position())


func _on_mouse_exited() -> void:
	tooltip_hide.emit()


## 右键 → 信号（面板处理装备）。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		right_clicked.emit(slot_index)
		accept_event()


# ── Godot 内置拖拽 ──
func _get_drag_data(at_position: Vector2) -> Variant:
	if icon_rect.texture == null:
		return null
	var preview := TextureRect.new()
	preview.texture = icon_rect.texture
	preview.size = Vector2(28, 28)
	preview.modulate = Color(1, 1, 1, 0.7)
	set_drag_preview(preview)
	return {"type": DRAG_DATA_TYPE, "index": slot_index}


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("type") == DRAG_DATA_TYPE


func _drop_data(at_position: Vector2, data: Variant) -> void:
	var from: int = data.get("index", -1)
	if from == slot_index:
		return
	var panel := get_parent()
	if panel and panel.has_method("_on_bag_drop"):
		panel._on_bag_drop(from, slot_index)
