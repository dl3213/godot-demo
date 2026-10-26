@tool
class_name DnfInventoryWindow
extends Control
const Explanation := preload("res://main/ui/dnf/ExplanationTooltip.gd")
## 三职业共享物品窗：场景负责外观，脚本切页并调用原有换装入口。
const PARTS := {"hair": "头发", "cap": "帽子", "face": "脸部", "neck": "胸部", "coat": "上衣", "skin": "皮肤", "belt": "腰部", "pants": "下装", "shoes": "鞋", "weapon": "武器"}
const PAGES := ["Equipment", "Fashion", "Pet"]
const CATEGORIES := [["装备", "消耗品", "材料", "副职业", "任务"], ["时装", "徽章", "预设"], ["宠物", "宠物装备", "消耗品"]]
const WEAPON_TABS := {
	"swordman": [["短剑", "ssword"], ["太刀", "katana"], ["钝器", "club"], ["巨剑", "hsword"], ["光剑", "beamsword"]],
	"gunner": [["左轮", "revolver"], ["自动", "automatic"], ["步枪", "musket"], ["手炮", "hcannon"], ["手弩", "bowgun"]],
}
const PAGE_SIZE := 48
var _player: Node = null
var _active_tab := 0
var _sub_tabs: Array[int] = [0, 0, 0]
var _page := 0
var _items: Array[Dictionary] = []
var _orders: Dictionary = {}
var _dragging := false
var _drag_offset := Vector2.ZERO
var _weapon_tab := -1
var _preset_names: Array[String] = []

func _ready() -> void:
	for i in PAGES.size(): get_node("Tabs/Tab%d" % i).pressed.connect(_switch_tab.bind(i))
	for i in 5: get_node("Categories/Tab%d" % i).pressed.connect(_switch_category.bind(i))
	for i in 5: get_node("WeaponTabs/Tab%d" % i).pressed.connect(_switch_weapon.bind(i))
	$Presets/List.item_selected.connect(_select_preset)
	$Presets/List.item_activated.connect(_activate_preset)
	$Presets/Apply.pressed.connect(_apply_selected_preset)
	for i in PAGE_SIZE:
		var cell: Control = $BagGrid.get_child(i)
		cell.set("slot_index", i)
		cell.set("window_id", get_instance_id())
		cell.connect("activated", _equip_item)
		cell.connect("moved", _move_item)
	$TitleBar.gui_input.connect(_on_titlebar_gui)
	$TitleBar/Close.pressed.connect(hide)
	$Footer/Previous.pressed.connect(_turn_page.bind(-1))
	$Footer/Next.pressed.connect(_turn_page.bind(1))
	$Footer/Sort.pressed.connect(_sort_items)
	$Equipment/ShowFashion.pressed.connect(_toggle_preview.bind("show_fashion"))
	$Equipment/ShowWeapon.pressed.connect(_toggle_preview.bind("show_weapon"))
	visibility_changed.connect(_on_visibility_changed)
	if not Engine.is_editor_hint():
		add_to_group("inventory_windows")
		get_viewport().size_changed.connect(_clamp_window)
	_switch_tab(0)

func setup(player: Node) -> void:
	_player = player
	_weapon_tab = -1
	$Equipment/Preview.player = player
	$Fashion/Preview.player = player
	refresh()

func refresh() -> void:
	_refresh_worn()
	_rebuild_items()

func _on_visibility_changed() -> void:
	if is_visible_in_tree() and is_node_ready(): refresh()
	if not visible: _dragging = false

func _switch_tab(index: int) -> void:
	_active_tab = clampi(index, 0, 2)
	_page = 0
	for i in PAGES.size():
		get_node(PAGES[i]).visible = i == _active_tab
		get_node("Tabs/Tab%d" % i).set_pressed_no_signal(i == _active_tab)
	var names: Array = CATEGORIES[_active_tab]
	for i in 5:
		var button := get_node("Categories/Tab%d" % i) as Button
		button.visible = i < names.size()
		if i < names.size(): button.text = str(names[i])
	_switch_category(_sub_tabs[_active_tab])

func _switch_category(index: int) -> void:
	_sub_tabs[_active_tab] = clampi(index, 0, CATEGORIES[_active_tab].size() - 1)
	if _active_tab == 0: _weapon_tab = -1
	_page = 0
	for i in 5: get_node("Categories/Tab%d" % i).set_pressed_no_signal(i == _sub_tabs[_active_tab])
	_rebuild_items()

func _weapon_categories() -> Array:
	var id := str(_player.get("character_id")) if is_instance_valid(_player) else ""
	return WEAPON_TABS.gunner if id == "f_gunner" or id == "atgunner" else WEAPON_TABS.swordman

func _switch_weapon(index: int) -> void:
	if _active_tab != 0: return
	_weapon_tab = clampi(index, 0, 4)
	_page = 0
	for i in 5: get_node("Categories/Tab%d" % i).set_pressed_no_signal(false)
	_rebuild_items()

func _refresh_filters() -> void:
	$WeaponTabs.visible = _active_tab == 0
	var categories := _weapon_categories()
	for i in 5:
		var tab := get_node("WeaponTabs/Tab%d" % i) as Button
		tab.text = categories[i][0]
		tab.set_pressed_no_signal(_weapon_tab == i)
	$BagGrid.position.y = 254 if _active_tab == 0 else 232
	var is_preset := _active_tab == 1 and _sub_tabs[1] == 2
	$Presets.visible = is_preset
	$BagGrid.visible = not is_preset
	if is_preset: _refresh_presets()

func _refresh_presets() -> void:
	var selected: PackedInt32Array = $Presets/List.get_selected_items()
	var previous := _preset_names[selected[0]] if not selected.is_empty() and selected[0] < _preset_names.size() else ""
	_preset_names.clear()
	$Presets/List.clear()
	$Presets/Apply.disabled = true
	if not is_instance_valid(_player): return
	var presets: Dictionary = _player.call("get_equipment_presets")
	for name: String in presets:
		_preset_names.append(name)
		$Presets/List.add_item(name)
		var error := str(_player.call("get_equipment_preset_error", name))
		$Presets/List.set_item_tooltip(_preset_names.size() - 1, name + ("\n" + error if not error.is_empty() else "\n双击或点击穿戴预设"))
		$Presets/List.set_item_custom_fg_color(_preset_names.size() - 1, Color(0.5, 0.5, 0.5) if not error.is_empty() else Color(0.95, 0.9, 0.75))
		if name == previous:
			$Presets/List.select(_preset_names.size() - 1)
			_select_preset(_preset_names.size() - 1)

func _select_preset(index: int) -> void:
	var error := str(_player.call("get_equipment_preset_error", _preset_names[index]))
	$Presets/Apply.disabled = not error.is_empty()
	$Presets/Apply.tooltip_text = error

func _activate_preset(index: int) -> void:
	$Presets/List.select(index)
	_select_preset(index)
	_apply_selected_preset()

func _apply_selected_preset() -> void:
	var selected: PackedInt32Array = $Presets/List.get_selected_items()
	if not is_instance_valid(_player) or selected.is_empty(): return
	if bool(_player.call("apply_equipment_preset", _preset_names[selected[0]])):
		refresh()

func _refresh_worn() -> void:
	if not is_instance_valid(_player): return
	var config: Dictionary = _player.get("_equipment_config")
	var base: String = _player.get("_packed_prefix")
	for part: String in PARTS:
		var path := "Equipment/Weapon/Icon" if part == "weapon" else "Fashion/Slots/" + part + "/Icon"
		var slot := get_node(path) as TextureRect
		var item: Dictionary = config.get(part, {})
		slot.texture = EquipIconLoader.make_icon_auto(base, item) if not item.is_empty() else null
		Explanation.bind_item(slot.get_parent(),_player,item)

func _rebuild_items() -> void:
	_items.clear()
	_refresh_filters()
	if is_instance_valid(_player) and ((_active_tab == 0 and _weapon_tab >= 0) or (_active_tab == 1 and _sub_tabs[1] == 0)):
		var db: Dictionary = _player.call("_get_equip_db")
		var config: Dictionary = _player.get("_equipment_config")
		for part: String in PARTS:
			if (_active_tab == 0) != (part == "weapon"): continue
			var entries: Dictionary = db.get(part, {})
			for id: String in entries:
				if part == "weapon":
					var path := str(entries[id].get("equ_path", ""))
					var type := path.get_slice("weapon/", 1).get_slice("/", 0)
					if type != _weapon_categories()[_weapon_tab][1]: continue
				if str(config.get(part, {}).get("id", "")) == id: continue
				var item: Dictionary = entries[id].duplicate()
				item.merge({"part": part, "eid": id, "part_label": PARTS[part]})
				_items.append(item)
		_items.sort_custom(_item_before)
	_fill_page()

func _item_before(a: Dictionary, b: Dictionary) -> bool:
	var a_key := str(a.part) + "/" + str(a.eid)
	var b_key := str(b.part) + "/" + str(b.eid)
	var a_order := int(_orders.get(a_key, a.get("order", 99999)))
	var b_order := int(_orders.get(b_key, b.get("order", 99999)))
	return a_order < b_order if a_order != b_order else a_key.naturalnocasecmp_to(b_key) < 0

func _fill_page() -> void:
	_page = clampi(_page, 0, maxi(0, (_items.size() - 1) / PAGE_SIZE))
	var base: String = _player.get("_packed_prefix") if is_instance_valid(_player) else ""
	for i in PAGE_SIZE:
		var index := _page * PAGE_SIZE + i
		var item: Dictionary = _items[index] if index < _items.size() else {}
		var icon := EquipIconLoader.make_icon_auto(base, item) if not item.is_empty() else null
		$BagGrid.get_child(i).call("show_item", item, icon, _player)
	$Footer/Page.text = "%d/%d" % [_page + 1, maxi(1, ceili(float(_items.size()) / PAGE_SIZE))]
	$Footer/Previous.disabled = _page == 0
	$Footer/Next.disabled = (_page + 1) * PAGE_SIZE >= _items.size()
	$Footer/Sort.disabled = _items.is_empty()
	var preset := _active_tab == 1 and _sub_tabs[1] == 2
	for name: String in ["Previous", "Next", "Page", "Sort"]:
		get_node("Footer/" + name).visible = not preset

func _equip_item(cell: int) -> void:
	var index := _page * PAGE_SIZE + cell
	if not is_instance_valid(_player) or index >= _items.size(): return
	var item: Dictionary = _items[index]
	_player.call("equip_item_from_bag", str(item.part), str(item.eid))
	refresh()

func _move_item(from: int, to: int) -> void:
	var source := _page * PAGE_SIZE + from
	var target := _page * PAGE_SIZE + to
	if source == target or source >= _items.size() or target >= _items.size(): return
	var swap: Dictionary = _items[source]
	_items[source] = _items[target]
	_items[target] = swap
	_remember_order()
	_fill_page()

func _remember_order() -> void:
	for i in _items.size(): _orders[str(_items[i].part) + "/" + str(_items[i].eid)] = i

func _sort_items() -> void:
	_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_key := str(a.part) + "/" + str(a.get("name", a.eid))
		var b_key := str(b.part) + "/" + str(b.get("name", b.eid))
		return a_key.naturalnocasecmp_to(b_key) < 0)
	_remember_order()
	_page = 0
	_fill_page()

func _turn_page(direction: int) -> void:
	_page += direction
	_fill_page()

func _toggle_preview(property: String) -> void:
	var value := not bool($Equipment/Preview.get(property))
	$Equipment/Preview.set(property, value)
	$Fashion/Preview.set(property, value)

func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not is_visible_in_tree(): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_dragging = false
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		hide()
		get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN: _turn_page(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP: _turn_page(-1)

func _on_titlebar_gui(event: InputEvent) -> void:
	if Engine.is_editor_hint(): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_drag_offset = get_global_mouse_position() - global_position
	elif event is InputEventMouseMotion and _dragging:
		global_position = get_global_mouse_position() - _drag_offset
		_clamp_window()

func _clamp_window() -> void:
	var viewport_size := get_viewport_rect().size
	global_position = global_position.clamp(Vector2.ZERO, (viewport_size - size).max(Vector2.ZERO))
