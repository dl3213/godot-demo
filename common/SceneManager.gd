extends Node

var _stack: Array[Dictionary] = []

var current_scene_id: String = ""


func _ready() -> void:
	log.info("SceneManager 初始化完成")


func goto(scene_node: Node, scene_id: String = "") -> void:
	pop_all()

	var tree := get_tree()
	if tree == null:
		push_error("SceneManager: 无法获取 SceneTree")
		return

	if scene_node == null:
		push_error("SceneManager.goto: 新场景参数为 null! scene_id=" + scene_id)
		return

	log.info("SceneManager.goto: 旧场景=[{}] id=[{}], 新场景=[{}] 子节点=[{}]",
		tree.current_scene.name if tree.current_scene else "null",
		current_scene_id,
		scene_node.name,
		scene_node.get_child_count())

	if tree.current_scene and is_instance_valid(tree.current_scene):
		log.info("SceneManager.goto: 开始释放旧场景 [{}]", tree.current_scene.name)
		tree.current_scene.queue_free()
	else:
		log.info("SceneManager.goto: 无旧场景需释放")

	tree.root.add_child(scene_node)
	tree.current_scene = scene_node
	current_scene_id = scene_id

	log.info("SceneManager.goto: 切换完成, 场景树 current_scene=[{}]", tree.current_scene.name)

	# 打印场景树结构
	# _dump_tree(tree.root, 0)


func _dump_tree(node: Node, depth: int) -> void:
	var indent := ""
	for i in range(depth):
		indent += "  "
	var info := node.name
	if node is Camera2D:
		info += " [Camera2D]"
	if node is CanvasLayer:
		info += " [CanvasLayer]"
	#log.info("{}├─ {} [{}]", indent, info, node.get_class())
	for child in node.get_children():
		_dump_tree(child, depth + 1)


func push(scene_node: Node, scene_id: String = "") -> void:
	var tree := get_tree()
	if tree == null:
		push_error("SceneManager: 无法获取 SceneTree")
		scene_node.queue_free()
		return

	tree.root.add_child(scene_node)
	_stack.push_back({ "node": scene_node, "id": scene_id })
	log.info("SceneManager: 压入叠层 [{}]，当前栈深度 {}", scene_id, _stack.size())


func pop() -> void:
	if _stack.is_empty():
		return

	var entry: Dictionary = _stack.pop_back()
	if entry and is_instance_valid(entry.node):
		entry.node.queue_free()
	log.info("SceneManager: 弹出叠层 [{}]，当前栈深度 {}", entry.get("id", ""), _stack.size())


func pop_all() -> void:
	while not _stack.is_empty():
		pop()


func stack_depth() -> int:
	return _stack.size()


func has_overlay() -> bool:
	return not _stack.is_empty()


func top_scene_id() -> String:
	if _stack.is_empty():
		return current_scene_id
	return _stack.back().get("id", "")
