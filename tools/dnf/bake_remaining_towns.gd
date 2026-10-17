extends SceneTree

## 四个原生城镇共用builder，首次内容烘焙；赛利亚薄继承入口保持不动。
const PACKAGES := {"Slough":4,"GuildAgit":4,"TimeGate":1,"TimeGateRequiem":1}
const GROUPS := ["far","middle","near","distantback","middleback","tile","closeback","close","bottom","below","normal","NpcContainer","PlayerContainer"]


func _initialize() -> void:
	var fails := 0
	for package in PACKAGES:
		if not OS.get_cmdline_user_args().is_empty() and not OS.get_cmdline_user_args().has(package): continue
		for aid in int(PACKAGES[package]):
			if package == "Slough" and aid == 3: continue # 房间只有SharedSeriasRoom一份
			var path := "res://main/scene/%s/%s%s.tscn" % [package,package,"" if aid == 0 else "_area%d" % aid]
			var packed := load(path) as PackedScene
			if packed == null:
				fails += 1
				continue
			var node := packed.instantiate()
			if node.get_script().resource_path.ends_with("SharedSeriasRoom.gd"):
				node.free()
				continue
			for name in GROUPS:
				for child in node.get_node(NodePath(name)).get_children(): child.free()
			for child in node.get_children():
				if String(child.name).begins_with("ExitArea_") or String(child.name).begins_with("DungeonGateArea"): child.free()
			node.call("bake_build")
			_assign_owner(node,node)
			node.set_meta("baked",true)
			var result := PackedScene.new()
			var status := result.pack(node)
			if status == OK: status = ResourceSaver.save(result,path)
			if status != OK: fails += 1
			print("BAKE %s area%d nodes=%d result=%d" % [package,aid,node.find_children("*","",true,false).size(),status])
			node.free()
	print("DONE fail=%d" % fails)
	quit(0 if fails == 0 else 1)


func _assign_owner(node: Node,owner_node: Node) -> void:
	for child in node.get_children():
		child.owner = owner_node
		_assign_owner(child,owner_node)
