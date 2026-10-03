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
	if loop and loop.current_scene:
		var g: Node = loop.root.get_node_or_null("Global")
		if g != null:
			cid = str(g.current_character_id)
	if cid.is_empty():
		cid = "swordman"
	return cid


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
	if parent:
		parent.add_child(ci)
	if ci.has_method("set_active"):
		ci.set_active(true)
	return ci
