extends SceneTree
## 三职业个人信息窗：M输入、真属性/资源池信号、页签/滚动与关闭；不碰存盘。
var fails := 0
const BaseAttributes := preload("res://common/DnfBaseAttributes.gd")
## 同一冒险团下新建的三个空槽角色。此处保留实测整数，不能从成长表生成期望值。
const LEVEL_ONE := {
	"GhostKnight_male": [524,457,147,144,147,144,22,20,86,735,720,45,600],
	"GhostKnight_female": [1214,680,157,155,217,155,22,21,86,1085,775,48,600],
	"Gunner_female": [475,505,146,145,146,145,19,30,86,730,725,45,550],
}
## 2026-12-15 神迹新生，Lv90 未转职，装备、装扮、宠物全空，冒险团 Lv8。
const SAMPLES := {
	"GhostKnight_male": {"HP":14288, "MP":7726, "STR":574, "INT":518, "VIT":574, "SPR":518,
		"PATK":46, "MATK":39, "PDEF":2870, "MDEF":2590, "ASPD":-3.0, "CSPD":0.0, "MSPD":0.0, "HIT":1.0, "MPRE":495, "RECO":733},
	"GhostKnight_female": {"HP":18604, "MP":6696, "STR":602, "INT":511, "VIT":662, "SPR":511,
		"PATK":47, "MATK":39, "PDEF":3310, "MDEF":2555, "ASPD":-2.0, "CSPD":4.5, "MSPD":1.0, "HIT":1.0, "MPRE":492, "RECO":778},
	"Gunner_female": {"HP":11594, "MP":10227, "STR":547, "INT":546, "VIT":547, "SPR":546,
		"PATK":38, "MATK":60, "PDEF":2735, "MDEF":2730, "ASPD":0.0, "CSPD":0.0, "MSPD":0.0, "HIT":-1.0, "MPRE":513, "RECO":639},
}

func check_growth(player: Node, role: String, sample: Dictionary) -> void:
	var base: Dictionary = player.get("config").unadvanced_base.duplicate(true)
	var chr_data: Dictionary = player.call("get_chr_attributes")
	base.level = 1
	var initial := BaseAttributes.build(chr_data, base)
	var keys := ["HP MAX","MP MAX","physical attack","magical attack","physical defense","magical defense",
		"panel physical attack","panel magical attack","independent attack","panel physical defense",
		"panel magical defense","MP regen speed","hit recovery"]
	for i: int in keys.size():
		check(initial[keys[i]] == LEVEL_ONE[role][i], "%s Lv1 %s = %s" % [role, keys[i], initial[keys[i]]])
	check(player.call("get_attr", "level") == 90.0, role + " 测试一级属性不污染角色")
	check(BaseAttributes.mastery_multiplier(1) == 1.0, role + " 一级无基础精通加成")
	var stats: BaseStats = player.get("stats")
	stats.mp = stats.mp_max - 100.0
	player.call("_process", 1.0)
	check(is_equal_approx(stats.mp, stats.mp_max - 100.0 + float(sample.MPRE) / 60.0), role + " 每分钟回蓝")
	stats.mp = stats.mp_max
	print(role, " Lv1 ", initial["HP MAX"], "/", initial["MP MAX"], " 独立 ", initial["independent attack"])

func check_panel(player: Node, window: Control, role: String, sample: Dictionary) -> void:
	check(window.get_node("Character/Identity/Name").text.begins_with("Lv.90 "), role + " 等级")
	check(player.get("stats").attack == sample.STR and player.get("stats").armor == sample.VIT, role + " 力量与体力")
	check(player.call("get_attr", "MP regen speed") == sample.MPRE, role + " 回复值")
	check(player.call("get_chr_attributes").initial_value["HP MAX"] < 200, role + " 保留原始 CHR")
	check(window.find_child("Row_IATK",true,false).get_node("Value").text == "918", role + " 独立攻击")
	var resistance := 0 if role == "Gunner_female" else 20
	for id: String in ["FIRE","ICE","LIGHT","DARK","FIRER","ICER","LIGHTR","DARKR","STUN","HPRE","RES"]:
		var expected := {"LIGHTR":-resistance, "DARKR":resistance}.get(id, 0) as int
		check(window.find_child("Row_" + id,true,false).get_node("Value").text == str(expected), role + " " + id)
	for id: String in ["PCRIT","MCRIT","EVA"]:
		check(window.find_child("Row_" + id,true,false).get_node("Value").text == "0.0%", role + " " + id)
	if role == "GhostKnight_male":
		check(window.find_child("Row_PDEF",true,false).tooltip_text.contains("13.8%"), "同级减伤提示")
	for id: String in sample:
		var value := window.find_child("Row_" + id,true,false).get_node("Value") as Label
		var expected := str(sample[id])
		if id in ["HP", "MP"]:
			expected = "%d/%d" % [sample[id], sample[id]]
			var font := value.get_theme_font("font")
			check(font.get_string_size(expected, HORIZONTAL_ALIGNMENT_LEFT, -1, value.get_theme_font_size("font_size")).x <= value.size.x, role + " " + id + " 不截断")
		elif id in ["ASPD", "CSPD", "MSPD", "HIT"]:
			expected = "%+.1f%%" % sample[id]
		check(value.text == expected, "%s %s %s != %s" % [role, id, value.text, expected])

func _initialize() -> void: call_deferred("run")
func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL ",label)
func run() -> void:
	check("%.1f" % BaseAttributes.reduction_percent(1085, 1) == "84.4", "一级女鬼剑物防")
	check("%.1f" % BaseAttributes.reduction_percent(720, 1) == "78.3", "一级男鬼剑魔防")
	check("%.1f" % BaseAttributes.reduction_percent(2870, 90) == "13.8", "满级男鬼剑物防")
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
		check_growth(player, char, SAMPLES[char])
		var window := player.get_node("EquipmentUI/UserInfo") as Control
		check(player.get("_userinfo_ui") == window,"shared M window binds "+char)
		check(not window.visible,"M starts hidden")
		Input.action_press("ui_userinfo")
		await process_frame
		await process_frame
		Input.action_release("ui_userinfo")
		check(window.visible,"M opens "+char)
		check(window.size == Vector2(274,382),"native fixed panel dimensions")
		var sample: Dictionary = SAMPLES[char]
		check_panel(player, window, char, sample)
		var hud := root.get_node("GameHUD")
		hud.call("ensure_bound", player)
		await process_frame
		for pool: String in ["HP", "MP"]:
			var label := hud.get_node(pool + "Group/Socket/Value") as Label
			check(label.text == "%d/%d" % [sample[pool], sample[pool]], char + " HUD " + pool)
			check(is_equal_approx(label.get_rect().get_center().x, 28.0), char + " " + pool + " 居中")
			print(char, " ", pool, " ", label.text, " width=", label.size.x)
		hud.call("clear_player")
		window.call("setup",player)
		window.call("setup",player)
		var subscriptions := 0
		for c: Dictionary in player.get_signal_connection_list("hp_changed"):
			if c.callable.get_object() == window: subscriptions += 1
		check(subscriptions == 1,"rebind does not duplicate subscriptions")
		check(player.get_signal_connection_list("speed_changed").size() == 1,"speed refresh subscription is unique")
		player.call("set_speed_bonus_percent","userinfo_test",{"attack speed":25.0,"cast speed":10.0,"move speed":15.0})
		check(window.find_child("Row_ASPD",true,false).get_node("Value").text == "%+.1f%%" % (sample.ASPD + 25.0),"attack bonus updates without reopening")
		check(window.find_child("Row_CSPD",true,false).get_node("Value").text == "%+.1f%%" % (sample.CSPD + 10.0),"cast bonus has separate display")
		check(window.find_child("Row_MSPD",true,false).get_node("Value").text == "%+.1f%%" % (sample.MSPD + 15.0),"movement bonus has separate display")
		player.call("remove_speed_bonus","userinfo_test")
		check_panel(player, window, char, sample)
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
