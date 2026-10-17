extends SceneTree

## 六区共用 Alfhlyra.bake_build；不入树，不启动玩家和音频。
const AREAS := [0, 1, 2, 3, 4, 5]
const GROUPS := ["far", "middle", "near", "distantback", "middleback", "tile",
	"closeback", "close", "bottom", "below", "normal", "NpcContainer", "PlayerContainer"]


func _initialize() -> void:
	var fails := 0
	for aid in AREAS:
		if aid == 1: continue # 唯一共享房间不由城镇baker保存
		var path := "res://main/scene/Alfhlyra/Alfhlyra%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
		var scene := load(path) as PackedScene
		if scene == null:
			fails += 1
			continue
		var node := scene.instantiate()
		if node != null and node.get_script().resource_path.ends_with("SharedSeriasRoom.gd"):
			node.free()
			print("area%d uses shared SeriasRoom; keep inherited scene" % aid)
			continue
		if node == null or not node.has_method("bake_build"):
			fails += 1
			if node != null:
				node.free()
			continue
		for group_name in GROUPS:
			var group := node.get_node_or_null(NodePath(group_name))
			if group != null:
				for child in group.get_children():
					child.free()
		for child in node.get_children():
			if String(child.name).begins_with("ExitArea_") or child.name == "DungeonGateArea":
				child.free()
		node.set("area_id", aid)
		node.call("bake_build")
		_assign_owner(node, node)
		node.set_meta("baked", true)
		var packed := PackedScene.new()
		var result := packed.pack(node)
		if result == OK:
			result = ResourceSaver.save(packed, path)
		if result != OK:
			fails += 1
		print("area%d baked nodes=%d result=%d" % [aid, node.find_children("*", "", true, false).size(), result])
		node.free()
	print("BAKED DONE areas=6 fails=%d" % fails)
	quit(0 if fails == 0 else 1)


func _assign_owner(node: Node, root_node: Node) -> void:
	for child in node.get_children():
		child.owner = root_node
		_assign_owner(child, root_node)
