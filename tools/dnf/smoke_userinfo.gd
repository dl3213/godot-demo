extends SceneTree
## 三职业个人信息窗：M输入、真属性/资源池信号、页签/滚动与关闭；不碰存盘。
var fails := 0
func _initialize() -> void: call_deferred("run")
func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL ",label)
func run() -> void:
	DirAccess.make_dir_recursive_absolute("res://.tmp/profile")
	root.size = Vector2i(1119,600)
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var background := ColorRect.new()
	background.color = Color(0.19,0.27,0.22)
	background.size = Vector2(1119,600)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(background)
	var menu := (load("res://main/ui/TownMenu.gd") as GDScript).new() as Node
	holder.add_child(menu)
	for char: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var player := (load("res://main/player/%s/%s.tscn" % [char,char]) as PackedScene).instantiate() as Node2D
		holder.add_child(player)
		player.position = Vector2(600,350)
		for i in 50: await process_frame
		var window := player.get_node("EquipmentUI/UserInfo") as Control
		check(player.get("_userinfo_ui") == window,"shared M window binds "+char)
		check(not window.visible,"M starts hidden")
		Input.action_press("ui_userinfo")
		await process_frame
		await process_frame
		Input.action_release("ui_userinfo")
		check(window.visible,"M opens "+char)
		check(window.size == Vector2(274,382),"native fixed panel dimensions")
		var attrs: Dictionary = player.call("get_attrs")
		check(window.find_child("Row_STR",true,false).get_node("Value").text == str(int(attrs["physical attack"])),"STR uses chr strength")
		check(window.find_child("Row_PATK",true,false).get_node("Value").text == "—","no fabricated weapon attack")
		check(window.find_child("Row_ASPD",true,false).get_node("Value").text == "+0.0%","speed displays bonus, not base per mille as percent")
		window.call("setup",player)
		window.call("setup",player)
		var subscriptions := 0
		for c: Dictionary in player.get_signal_connection_list("hp_changed"):
			if c.callable.get_object() == window: subscriptions += 1
		check(subscriptions == 1,"rebind does not duplicate subscriptions")
		check(player.get_signal_connection_list("speed_changed").size() == 1,"speed refresh subscription is unique")
		player.call("set_speed_bonus_percent","userinfo_test",{"attack speed":25.0,"cast speed":10.0,"move speed":15.0})
		check(window.find_child("Row_ASPD",true,false).get_node("Value").text == "+25.0%","attack bonus updates without reopening")
		check(window.find_child("Row_CSPD",true,false).get_node("Value").text == "+10.0%","cast bonus has separate display")
		check(window.find_child("Row_MSPD",true,false).get_node("Value").text == "+15.0%","movement bonus has separate display")
		player.call("remove_speed_bonus","userinfo_test")
		check(window.find_child("Row_ASPD",true,false).get_node("Value").text == "+0.0%","remove buff restores display")
		var old_hp: float = player.call("get_hp")
		player.get("stats").hp = old_hp-1
		player.emit_signal("hp_changed",old_hp,old_hp-1,player.call("get_hp_max"))
		check(window.find_child("Row_HP",true,false).get_node("Value").text.begins_with(str(int(old_hp-1))+"/"),"HP signal updates live")
		player.get("stats").hp = old_hp
		window.call("refresh")
		for tab in 3:
			window.get_node("Tabs/Tab%d" % tab).pressed.emit()
			for i in 3: check(window.get_node(window.TAB_PAGES[i]).visible == (i == tab),"one information page visible")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://.tmp/profile/%s_%d.png" % [char,tab])
		window.get_node("Tabs/Tab0").pressed.emit()
		var scroll := window.get_node("Character/Scroll") as ScrollContainer
		scroll.scroll_vertical = 10000
		await process_frame
		await process_frame
		check(scroll.scroll_vertical > 0,"extra attributes can scroll")
		var last := window.find_child("Row_DARKR",true,false) as Control
		check(last.get_global_rect().end.y <= scroll.get_global_rect().end.y+1,"bottom resistance is reachable")
		scroll.scroll_vertical = 0
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		root.push_input(escape)
		await process_frame
		check(not window.visible and not menu.get("_is_open"),"Esc closes info without town menu")
		window.show()
		window.get_node("TitleBar/Close").pressed.emit()
		check(not window.visible,"close button works")
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("USERINFO DONE fail=",fails)
	quit(fails)
