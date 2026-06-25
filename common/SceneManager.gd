class_name SceneManager

## 场景管理器
##
## 纯代码场景切换的核心调度器，管理场景生命周期与叠层栈。
##
### 用法:
## ```gdscript
## # 初始化（在 main.gd._ready() 中）
## SceneManager._initialize(self)
##
## # 完全切换到新场景（清空栈）
## SceneManager.instance.goto(IntroScene.new(), "intro")
##
## # 叠层场景（保留下层，如暂停菜单）
## SceneManager.instance.push(PauseMenuScene.new())
##
## # 弹出叠层
## SceneManager.instance.pop()
## ```

static var instance: SceneManager = null

## 场景栈：存储叠层场景（如暂停菜单）
## 每项: { node: Node, id: String }
var _stack: Array[Dictionary] = []

## 当前场景的 ID（方便调试和查询）
var current_scene_id: String = ""

## 缓存的 SceneTree 引用（初始化时保存，避免依赖 Global.main）
var _tree: SceneTree = null


static func _initialize(root: Node = null) -> void:
	if instance == null:
		instance = SceneManager.new()
	if root:
		instance._tree = root.get_tree()
	log.info("SceneManager 初始化完成")


## 完全切换到场景节点 scene_node，清空叠层栈
## 这是纯代码场景切换的核心方法。
func goto(scene_node: Node, scene_id: String = "") -> void:
	pop_all()

	var tree := _get_tree()
	if tree == null:
		push_error("SceneManager: 无法获取 SceneTree")
		return

	# 先移除当前场景
	if tree.current_scene and is_instance_valid(tree.current_scene):
		tree.current_scene.queue_free()

	# 添加新场景到根节点并设为 current_scene
	tree.root.add_child(scene_node)
	tree.current_scene = scene_node
	current_scene_id = scene_id

	log.info("SceneManager: 切换到场景 [{}]", scene_id)
		if EventBus.instance:
			EventBus.instance.scene_changed.emit(scene_id)


## 压入叠层场景（保留当前场景，在它上面叠加显示）
## 适用于暂停菜单、弹窗等
func push(scene_node: Node, scene_id: String = "") -> void:
	var tree := _get_tree()
	if tree == null:
		push_error("SceneManager: 无法获取 SceneTree")
		scene_node.queue_free()
		return

	tree.root.add_child(scene_node)
	_stack.push_back({ "node": scene_node, "id": scene_id })
	log.info("SceneManager: 压入叠层 [{}]，当前栈深度 {}", scene_id, _stack.size())


## 弹出栈顶的叠层场景
func pop() -> void:
	if _stack.is_empty():
		return

	var entry: Dictionary = _stack.pop_back()
	if entry and is_instance_valid(entry.node):
		entry.node.queue_free()
	log.info("SceneManager: 弹出叠层 [{}]，当前栈深度 {}", entry.get("id", ""), _stack.size())


## 弹出所有叠层场景
func pop_all() -> void:
	while not _stack.is_empty():
		pop()


## 当前栈深度
func stack_depth() -> int:
	return _stack.size()


## 是否有叠层场景
func has_overlay() -> bool:
	return not _stack.is_empty()


## 获取栈顶场景（用于判断当前最上层是什么）
func top_scene_id() -> String:
	if _stack.is_empty():
		return current_scene_id
	return _stack.back().get("id", "")


## 获取 SceneTree（优先使用缓存的引用）
func _get_tree() -> SceneTree:
	if _tree and _tree.root:
		return _tree
	# 回退：从 Global 获取
	if Global.instance and Global.instance.main:
		_tree = Global.instance.main.get_tree()
		return _tree
	return null
