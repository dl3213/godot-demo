@tool
class_name TownMap
extends CanvasLayer

## 仅地区选择与三张原生地图；所有切片、右侧展示图和布局均在tscn中。
const DESIGN_SIZE := Vector2(1066,600)
const REGIONS := ["arad","heaven","shonan"]
const REGION_NODES := ["Arad","Heaven","Shonan"]

@export_enum("arad", "heaven", "shonan") var preview_continent := "arad":
	set(value):
		preview_continent = value
		if Engine.is_editor_hint() and is_node_ready():
			set_continent(value)

var _is_open := false
var _continent_id := "arad"


func _ready() -> void:
	$MapRoot/TopBar/RegionSelect.item_selected.connect(_on_region_selected)
	get_viewport().size_changed.connect(_resize)
	_resize()
	set_continent(preview_continent if Engine.is_editor_hint() else "arad")
	if not Engine.is_editor_hint():
		add_to_group("town_maps")
		_hide()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event.is_action_pressed("ui_worldmap"):
		toggle()
		get_viewport().set_input_as_handled()
	elif _is_open and event.is_action_pressed("ui_cancel"):
		_hide()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	if _is_open:
		_hide()
	else:
		_show()


func _show() -> void:
	_is_open = true
	_resize()
	visible = true


func _hide() -> void:
	_is_open = false
	visible = false


func set_continent(id: String) -> void:
	var index := REGIONS.find(id)
	if index < 0:
		push_warning("TownMap: 未知地区 " + id)
		return
	_continent_id = id
	for i in REGIONS.size():
		(get_node("MapRoot/"+REGION_NODES[i]) as Control).visible = i == index
	($MapRoot/TopBar/RegionSelect as OptionButton).select(index)


func _on_region_selected(index: int) -> void:
	set_continent(REGIONS[index])


func _resize() -> void:
	var screen := get_viewport().get_visible_rect().size
	if Engine.is_editor_hint():
		screen = Vector2(float(ProjectSettings.get_setting("display/window/size/viewport_width",1119)),float(ProjectSettings.get_setting("display/window/size/viewport_height",600)))
	$MapRoot.position = Vector2.ZERO
	$MapRoot.size = DESIGN_SIZE
	$MapRoot.scale = screen / DESIGN_SIZE
