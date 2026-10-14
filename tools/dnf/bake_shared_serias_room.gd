extends SceneTree

## One shared interior, rebuilt only before user edits; city wrappers retain town/area context.
func _initialize() -> void:
	var path := "res://main/scene/SeriasRoom/SharedSeriasRoom.tscn"
	var node := (load(path) as PackedScene).instantiate()
	for group_name in ["far","middle","near","distantback","middleback","tile","closeback","close","bottom","below","normal","NpcContainer","PlayerContainer"]:
		for child in node.get_node(NodePath(group_name)).get_children(): child.free()
	for child in node.get_children():
		if String(child.name).begins_with("ExitArea_"): child.free()
	node.call("bake_build")
	_assign_owner(node,node)
	node.set_meta("baked",true)
	var packed := PackedScene.new()
	var result := packed.pack(node)
	if result == OK: result = ResourceSaver.save(packed,path)
	node.free()
	print("SHARED ROOM BAKED result=%d" % result)
	quit(0 if result == OK else 1)


func _assign_owner(node: Node, owner_node: Node) -> void:
	for child in node.get_children():
		child.owner = owner_node
		if not child.scene_file_path.is_empty(): continue
		_assign_owner(child,owner_node)
