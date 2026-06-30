class_name SceneManager

##
##
## ```gdscript
## SceneManager._initialize(self)
##
## SceneManager.instance.goto(IntroScene.new(), "intro")
##
## SceneManager.instance.push(PauseMenuScene.new())
##
## SceneManager.instance.pop()
## ```

static var instance: SceneManager = null

var _stack: Array[Dictionary] = []

var current_scene_id: String = ""

var _tree: SceneTree = null


static func _initialize(root: Node = null) -> void:
	if instance == null:
		instance = SceneManager.new()
	if root:
		instance._tree = root.get_tree()
	log.info("SceneManager 初始化完成")


func goto(scene_node: Node, scene_id: String = "") -> void:
	pop_all()

	var tree := _get_tree()
	if tree == null:
		push_error("SceneManager: 无法获取 SceneTree")
		return

	if tree.current_scene and is_instance_valid(tree.current_scene):
		tree.current_scene.queue_free()

	tree.root.add_child(scene_node)
	tree.current_scene = scene_node
	current_scene_id = scene_id

	log.info("SceneManager: 切换到场景 [{}]", scene_id)


func push(scene_node: Node, scene_id: String = "") -> void:
	var tree := _get_tree()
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


func _get_tree() -> SceneTree:
	if _tree and _tree.root:
		return _tree
	if Global.instance and Global.instance.main:
		_tree = Global.instance.main.get_tree()
		return _tree
	return null
