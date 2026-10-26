class_name PlayerFactory
extends RefCounted
## 玩家实例工厂（组合工具，2026-09-02 抽取）：
## 收敛 Elvengard/SeriasRoom 重复的"cid→角色映射 + 实例化 + stats 补全 + 挂载"逻辑。
## 场景只负责：决定出生点（position）、选择挂载父节点、viewport_clamp 开关。

## 当前选中角色 cid（Global.current_character_id；无则默认男鬼剑）。
## ⚠️ autoload 名必须**运行时解析**：`--script`/headless 上下文里，脚本会在 autoload 注册前编译，
##    直接写 `Global.xxx` 会 `Identifier not found: Global` 整脚本编译失败（原来就是这样，
##    导致任何 headless 门禁都无法覆盖玩家生成路径；2026-10-04 修）。
static func current_cid() -> String:
	var cid := ""
	var loop := Engine.get_main_loop()
	if loop:
		var g: Node = loop.root.get_node_or_null("Global")
		if g != null:
			cid = str(g.current_character_id)
	if cid.is_empty():
		cid = "swordman"
	return cid


## 原地替换玩家（2026-10-05，城镇/副本"` 换角色"用）：
## 先完整实例化新角色，成功后才释放 old_player；在**同一父节点 + 同一 position**生成。
## 返回新实例；加载/实例化失败时保留 old_player 并返回 null。
## ⚠️ 不碰场景其余状态（怪/门/相机/格）；调用方负责重绑 HUD/相机等引用。
static func swap_player(old_player: Node, cid: String, viewport_clamp: bool = true) -> Node:
	if old_player == null or not is_instance_valid(old_player):
		push_error("PlayerFactory.swap_player: old_player 无效")
		return null
	var parent: Node = old_player.get_parent()
	if parent == null:
		push_error("PlayerFactory.swap_player: old_player 无父节点")
		return null
	# 取旧角色的**局部**位置（spawn_player 内部按 ci.position 赋值 = 局部坐标）
	var pos: Vector2 = old_player.position
	if parent is Node2D:
		# 转回父局部（父容器通常在原点，此处兜底防偏移）
		pos = (parent as Node2D).to_local(old_player.global_position)
	var new_player := _instantiate_player(cid, pos, viewport_clamp)
	if new_player == null:
		return null
	parent.add_child(new_player)
	if new_player.has_method("set_active"):
		new_player.set_active(true)
	_remember_spawned_character(new_player, cid)
	# 新角色已成功进入场景树，再移除旧角色，失败时不会丢失当前玩家。
	if old_player.has_method("set_active"):
		old_player.set_active(false)
	old_player.remove_from_group("player")
	old_player.queue_free()
	var tree := parent.get_tree()
	var saves := tree.root.get_node_or_null("SaveManager")
	if saves != null:
		saves.call("remember_character_scene", tree.current_scene, cid)
	return new_player


## cid → {scene, stats} 映射（默认/未知 → 男鬼剑）
static func get_class_paths(cid: String) -> Dictionary:
	match cid:
		"swordman":
			return {
				"scene": "res://main/player/GhostKnight_male/GhostKnight_male.tscn",
				"stats": "res://main/player/GhostKnight_male/GhostKnight_male_base.tres",
			}
		"f_swordman":
			return {
				"scene": "res://main/player/GhostKnight_female/GhostKnight_female.tscn",
				"stats": "res://main/player/GhostKnight_female/GhostKnight_female_base.tres",
			}
		"f_gunner":
			return {
				"scene": "res://main/player/Gunner_female/Gunner_female.tscn",
				"stats": "res://main/player/Gunner_female/Gunner_female_base.tres",
			}
	return get_class_paths("swordman")


## 实例化当前角色并挂载：load scene → instantiate → stats 补全（缺省才赋）→
## position → viewport_clamp → add_child → set_active(true)。返回实例（失败 null）。
static func spawn_player(cid: String, parent: Node, pos: Vector2, viewport_clamp: bool = true) -> Node:
	var ci := _instantiate_player(cid, pos, viewport_clamp)
	if ci == null:
		return null
	if parent:
		parent.add_child(ci)
	if ci.has_method("set_active"):
		ci.set_active(true)
	_remember_spawned_character(ci, cid)
	return ci


static func _remember_spawned_character(player: Node, cid: String) -> void:
	if not player.is_inside_tree() or cid not in ["swordman", "f_swordman", "f_gunner"]:
		return
	var global := player.get_tree().root.get_node_or_null("Global")
	if global != null:
		global.current_character_id = cid


## 只负责构造和配置玩家，不挂场景树；供 spawn_player/swap_player 共用。
static func _instantiate_player(cid: String, pos: Vector2, viewport_clamp: bool) -> Node:
	var paths := get_class_paths(cid)
	var packed := load(paths.scene) as PackedScene
	if packed == null:
		push_error("PlayerFactory: 加载场景失败 " + paths.scene)
		return null
	var ci := packed.instantiate()
	if ci == null:
		push_error("PlayerFactory: 实例化场景失败 " + paths.scene)
		return null
	if ci.get("stats") == null:
		ci.set("stats", load(paths.stats))
	ci.position = pos
	# 场景级边界 clamp（Elvengard 场景自管边界故关；SeriasRoom 等默认开）
	if viewport_clamp == false:
		ci.set("_use_viewport_clamp", false)
	return ci
