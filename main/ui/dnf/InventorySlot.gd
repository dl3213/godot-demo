@tool
extends TextureRect
## 静态物品格；拖动预览是临时控件。
signal activated(index: int)
signal moved(from: int, to: int)
const Explanation := preload("res://main/ui/dnf/ExplanationTooltip.gd")
var slot_index := -1
var window_id := 0
var item: Dictionary = {}

func show_item(value: Dictionary, icon: Texture2D, player: Node = null) -> void:
	item = value
	$Icon.texture = icon
	$Placeholder.text = str(value.get("part_label", "")) if icon == null else ""
	Explanation.bind_item(self,player,value)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if not item.is_empty(): activated.emit(slot_index)
		accept_event()

func _get_drag_data(_at_position: Vector2) -> Variant:
	if item.is_empty(): return null
	var preview := Label.new()
	preview.text = str(item.get("name", ""))
	set_drag_preview(preview)
	return {"inventory": window_id, "slot": slot_index}

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("inventory") == window_id and data.has("slot")

func _drop_data(_at_position: Vector2, data: Variant) -> void:
	moved.emit(int(data.slot), slot_index)
