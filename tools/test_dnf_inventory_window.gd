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
	log.info("=== PASS ===")
	quit(0)
