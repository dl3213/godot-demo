# headless 验证：DnfInventoryWindow 场景骨架
# 运行: Godot --headless --path . --script tools/test_dnf_inventory_window.gd
extends SceneTree


func _initialize() -> void:
	var packed: PackedScene = load("res://main/ui/dnf/DnfInventoryWindow.tscn")
	if packed == null:
		push_error("场景加载失败")
		quit(1)
		return
	var win: Control = packed.instantiate()
	root.add_child(win)
	await process_frame
	for page_name in ["装备栏", "装扮栏", "宠物栏"]:
		var page: Control = win.get_node_or_null(page_name)
		if page == null:
			push_error("缺节点: " + page_name)
			quit(1)
			return
		var board: TextureRect = page.get_node_or_null("BaseBoard")
		if board == null or board.texture == null:
			push_error(page_name + " 缺底板")
			quit(1)
			return
		log.info("  {} OK 底板={}", page_name, board.texture.resource_path.get_file())
	# ── 标题栏: 存在 + 标题文字 + 关闭钮 ──
	var bar: Panel = win.get_node_or_null("TitleBar")
	if bar == null:
		push_error("缺标题栏 TitleBar")
		quit(1)
		return
	var title: Label = bar.get_node_or_null("Title")
	if title == null or title.text.is_empty():
		push_error("缺标题文字")
		quit(1)
		return
	if bar.get_node_or_null("BtnClose") == null:
		push_error("缺关闭钮")
		quit(1)
		return
	log.info("  标题栏 OK「{}」+ 关闭钮", title.text)
	# ── 主标签行: 三按钮存在 + 切换显隐 ──
	if win._tab_buttons.size() != 3:
		push_error("标签按钮数 != 3: %d" % win._tab_buttons.size())
		quit(1)
		return
	for i in 3:
		if win._tab_buttons[i] == null or win._tab_buttons[i].text.is_empty():
			push_error("标签按钮 %d 缺失/无文字" % i)
			quit(1)
			return
	win._switch_tab(1)
	await process_frame
	if win.get_node("装备栏").visible or not win.get_node("装扮栏").visible:
		push_error("切换到装扮栏失败（页显隐错误）")
		quit(1)
		return
	win._switch_tab(2)
	await process_frame
	if win.get_node("装扮栏").visible or not win.get_node("宠物栏").visible:
		push_error("切换到宠物栏失败（页显隐错误）")
		quit(1)
		return
	log.info("  主标签切换 OK（装备栏→装扮栏→宠物栏）")
	log.info("=== PASS ===")
	quit(0)
