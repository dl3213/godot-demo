extends SceneTree
## 真实三角色UI/分页/换装门禁；代理只拦存盘，实际换装仍调用玩家。
## 不改角色JSON；带图形后端时导出.tmp/inventory九张预览。
class InventoryProxy extends Node:
	const EQUIP_RENDER_ORDER = BasePlayerCharacter.EQUIP_RENDER_ORDER
	var source: Node
	var calls := 0
	func _get(property: StringName) -> Variant: return source.get(property)
	func _get_equip_db() -> Dictionary: return source.call("_get_equip_db")
	func equip_item_from_bag(part: String, id: String) -> void:
		calls += 1
		source.call("switch_equip_part", part, id)
	func get_equipment_presets() -> Dictionary: return source.get_equipment_presets()
	func get_equipment_preset_error(name: String) -> String: return source.get_equipment_preset_error(name)
	func apply_equipment_preset(name: String) -> bool:
		calls += 1
		return source.apply_equipment_preset(name, false)

var fails := 0
func _initialize() -> void: call_deferred("run")
func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", label)
func run() -> void:
	DirAccess.make_dir_recursive_absolute("res://.tmp/inventory")
	root.size = Vector2i(1119, 600)
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var background := ColorRect.new()
	background.color = Color(0.19, 0.27, 0.22)
	background.size = Vector2(1119,600)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(background)
	var menu := (load("res://main/ui/TownMenu.gd") as GDScript).new() as Node
	holder.add_child(menu)
	for char: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var player := (load("res://main/player/%s/%s.tscn" % [char, char]) as PackedScene).instantiate() as Node2D
		holder.add_child(player)
		player.position = Vector2(180, 320)
		for i in 80: await process_frame
		var window := player.get_node("EquipmentUI/DnfInventory") as Control
		check(player.get("_equip_ui") == window, char + " binds shared inventory")
		check(not player.has_node("EquipmentUI/EquipPanel"),char + " has no duplicate panel")
		check(not window.visible, char + " starts closed")
		Input.action_press("ui_inventory")
		await process_frame
		await process_frame
		Input.action_release("ui_inventory")
		check(window.visible, char + " opens with I action")
		if not window.visible: window.show()
		for tab in 3:
			window.get_node("Tabs/Tab%d" % tab).pressed.emit()
			await process_frame
			check(int(window.get("_active_tab")) == tab,char + " main tab switches")
			for i in 3: check(window.get_node(window.PAGES[i]).visible == (i == tab),"exactly one board")
			for category in window.CATEGORIES[tab].size():
				window.get_node("Categories/Tab%d" % category).pressed.emit()
				check(window.get("_sub_tabs")[tab] == category,"category switches")
			window.get_node("Categories/Tab0").pressed.emit()
			check(window.get_node("BagGrid").get_child_count() == 48,"48 static cells")
			if tab == 2: check(window.get("_items").is_empty(),"no fabricated pets")
			if tab == 0:
				check(window.get("_items").is_empty(), "equipment category excludes weapons")
				for weapon_tab in 5:
					window.get_node("WeaponTabs/Tab%d" % weapon_tab).pressed.emit()
					var wanted: String = window.call("_weapon_categories")[weapon_tab][1]
					for item: Dictionary in window.get("_items"):
						check(str(item.equ_path).contains("weapon/" + wanted + "/"), "weapon category filters source EQU")
				check(window.get_node("BagGrid").position.y >= window.get_node("WeaponTabs").get_rect().end.y,"weapon row does not overlap bag")
			if tab == 1:
				var items: Array = window.get("_items")
				check(not items.is_empty(), "fashion library available")
				if items.size() > 48:
					window.get_node("Footer/Next").pressed.emit()
					check(window.get("_page") == 1,"fashion pagination")
					window.get_node("Footer/Previous").pressed.emit()
				if items.size() > 1:
					var first: String = items[0].eid
					window.call("_move_item",0,1)
					check(window.get("_items")[1].eid == first,"drag reorder")
					window.refresh()
					check(window.get("_items")[1].eid == first,"order retained on refresh")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://.tmp/inventory/%s_%d.png" % [char,tab])
		window.get_node("Tabs/Tab0").pressed.emit()
		# 真正右键发信号，使用只拦落盘的代理，避免门禁改玩家装备档。
		var json_path := "res://main/player/%s/%s.json" % [char, char]
		var before := ConfigStore.read_text(json_path).sha256_text()
		var proxy := InventoryProxy.new()
		proxy.source = player
		holder.add_child(proxy)
		window.call("setup", proxy)
		for tab in [0, 1]:
			window.get_node("Tabs/Tab%d" % tab).pressed.emit()
			if tab == 0: window.get_node("WeaponTabs/Tab0").pressed.emit()
			var item: Dictionary = window.get("_items")[0].duplicate()
			var part: String = item.part
			var config: Dictionary = player.get("_equipment_config")
			var old_id := str(config.get(part, {}).get("id", ""))
			window.get_node("BagGrid/Cell00").emit_signal("activated", 0)
			check(str(config.get(part, {}).get("id", "")) == str(item.eid), char + " right-click equips " + part)
			check(window.get_node("Equipment/Preview").get("player") == proxy,"preview follows bound character")
			player.call("switch_equip_part", part, old_id)
			window.call("refresh")
		check(proxy.calls == 2,"right-click routed once per item")
		var old_config: Dictionary = player.get("_equipment_config").duplicate(true)
		var old_weapon: Dictionary = old_config.get("weapon", {}).duplicate(true)
		window.get_node("Categories/Tab2").pressed.emit()
		var presets: Dictionary = player.get_equipment_presets()
		check(window.get("_preset_names") == presets.keys(), "preset names come from current role JSON")
		check(window.get_node("Presets").visible and not window.get_node("BagGrid").visible, "preset list replaces item grid")
		check(not presets.is_empty(), "role provides preset options")
		var usable := -1
		for i in presets.size():
			var name: String = presets.keys()[i]
			if player.get_equipment_preset_error(name).is_empty():
				if usable < 0: usable = i
			else:
				var unchanged: Dictionary = player.get("_equipment_config").duplicate(true)
				window.get_node("Presets/List").select(i)
				window.call("_select_preset", i)
				check(window.get_node("Presets/Apply").disabled, "missing preset asset disables apply")
				check(not player.apply_equipment_preset(name, false) and player.get("_equipment_config") == unchanged, "missing preset asset cannot leave partial invisible outfit")
		check(usable >= 0, "at least one complete preset available")
		if usable < 0: usable = 0
		window.get_node("Presets/List").select(usable)
		window.call("_select_preset", usable)
		window.get_node("Presets/Apply").pressed.emit()
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.tmp/inventory/%s_presets.png" % char)
		check(proxy.calls == 3, "preset button routes once")
		check(player.get("_equipment_config").get("weapon", {}) == old_weapon, "fashion preset preserves chosen weapon")
		var preset: Dictionary = presets.values()[usable]
		for part: String in ["skin", "hair", "cap", "face", "neck", "coat", "belt", "pants", "shoes"]:
			check(str(player.get("_equipment_config").get(part, {}).get("id", "")) == str(preset.get(part, "")), "full preset applies or clears " + part)
		check(not player.apply_equipment_preset("__missing_preset__", false), "unknown preset rejected")
		player.set("_equipment_config",old_config)
		player.get("_equip_layer_coords").clear()
		player.get("_equip_layer_textures").clear()
		player.call("_rebuild_equip_nodes")
		player.call("_load_equipment_data")
		check(ConfigStore.read_text(json_path).sha256_text() == before,"smoke does not write role equipment")
		window.call("setup", player)
		proxy.queue_free()
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		root.push_input(escape)
		await process_frame
		check(not window.visible and not menu.get("_is_open"),"Esc closes inventory without town menu")
		window.show()
		window.get_node("TitleBar/Close").pressed.emit()
		check(not window.visible,"close button")
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("INVENTORY DONE fail=", fails)
	quit(fails)
