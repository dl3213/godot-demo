extends Node

const TownArrival := preload("res://common/TownArrival.gd")

## 当前场景 id（由 goto 写入；示例："intro" / "serias_room" / "elvengard_return"）。
var current_scene_id: String = ""


func _ready() -> void:
	log.info("SceneManager 初始化完成")


## 清栈换场景：释放旧 current_scene → 挂新场景并设为 current_scene。
## **单一入口**（2026-10-03）：旧「叠层栈」push/pop/pop_all 无任何调用者，已整体删除——
## 需要叠加 UI 时请用 CanvasLayer（如 GameHUD）而不是再引入场景栈。
func goto(scene_node: Node, scene_id: String = "") -> void:
	var tree := get_tree()
	if tree == null:
		push_error("SceneManager: 无法获取 SceneTree")
		return

	if scene_node == null:
		push_error("SceneManager.goto: 新场景参数为 null! scene_id=" + scene_id)
		return
	# 初始房间须先按角色存档确定城镇上下文，再配对门；不能先按默认艾尔文捕获。
	if scene_node.has_method("_restore_initial_town"):
		scene_node.call("_restore_initial_town")
	var arrival := TownArrival.capture(tree.current_scene,scene_node)
	# 新场景生成玩家后重新绑定；先清旧绑定，开场/选择/加载界面不残留战斗 HUD。
	var hud := tree.root.get_node_or_null("GameHUD")
	if hud != null:
		hud.call("clear_player")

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
	TownArrival.apply(scene_node,arrival)
	tree.current_scene = scene_node
	current_scene_id = scene_id
	var saves := tree.root.get_node_or_null("SaveManager")
	if saves != null and scene_node.get("_player_instance") != null:
		saves.call("remember_character_scene", scene_node, PlayerFactory.current_cid())

	log.info("SceneManager.goto: 切换完成, 场景树 current_scene=[{}]", tree.current_scene.name)
