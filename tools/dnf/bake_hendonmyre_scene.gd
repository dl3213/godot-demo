extends SceneTree

## B（2026-10-08）：把 HendonMyre 11 区的「运行期现建内容」离线烘焙进各自 .tscn。
##
## 动机（计划 §8.1 问题1）：HendonMyre.gd 非 @tool、无 is_editor_hint 分支 → 编辑器只见空分组骨架，
## tile/背景/摆件/NPC/出口区全在运行期由 manifest 现建。用户要在编辑器里微调位置 → 需把内容固化进 tscn。
##
## 方案（规避 @tool 坑，见根 AGENTS「@tool 编辑器脚本铁律」）：
##   ① 实例化 tscn（**不** add_child → 不跑 _ready：不生成玩家、不起 BGM）；
##   ② 手工喂 _areas_cfg + _baking=true，then 调同一套 builder（_build_scene_content /
##      _setup_exits / _setup_dungeon_gate_areas / _setup_town_gate_area）——`_baking` 抑制信号连线
##      （`body_entered.bind(row)` 存不进 tscn → 由 HendonMyre._wire_baked_signals 运行期补）；
##   ③ 递归 owner=根节点（PackedScene 只序列化 owner=根 的节点）+ set_meta("baked", true)；
##   ④ PackedScene.pack + ResourceSaver.save 回写 tscn（保留原文件头 `;` 注释）。
##
## 用法（cwd=项目根）：
##   Godot --headless --path . --script tools/dnf/bake_hendonmyre_scene.gd
## 判据：每区打印「area<N> baked nodes=<n>」→ 末尾「BAKED DONE areas=11」；退出码 0。
## ⚠️ 本工具读取各区 manifest（assets/ 本地保留，git 忽略）→ 须在本机有素材时运行。
## ⚠️ 改 builder（TILE_Y/填充/摆件/data）后须重跑本工具，否则 tscn 与运行期 builder 脱节。

const HM_GD := "res://main/scene/HendonMyre/HendonMyre.gd"
const CFG := "res://main/scene/HendonMyre/hendonmyre_areas.json"
const AREA_ORDER := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
## 运行期内容挂载组（骨架组，bake 前清空其子节点 → 幂等：重跑不会叠图）。
const CONTENT_GROUPS := ["far", "middle", "near", "distantback", "middleback", "tile",
	"closeback", "bottom", "close", "below", "normal", "NpcContainer", "PlayerContainer"]


func _initialize() -> void:
	var gd: GDScript = load(HM_GD)
	if gd == null:
		print("BAKE FAIL: HendonMyre.gd 加载失败")
		quit(1)
		return
	var cmap: Dictionary = gd.get_script_constant_map()
	var scenes_v: Variant = cmap.get("AREA_SCENES")
	if not (scenes_v is Dictionary):
		print("BAKE FAIL: AREA_SCENES 常量缺失")
		quit(1)
		return
	var scenes := scenes_v as Dictionary
	var cfg: Dictionary = gd.load_areas(CFG)
	if cfg.is_empty():
		print("BAKE FAIL: config 缺失/为空 → " + CFG)
		quit(1)
		return
	var done := 0
	var fails := 0
	for aid: int in AREA_ORDER:
		var tscn := str(scenes.get(aid, ""))
		if tscn.is_empty():
			print("BAKE SKIP area%d: AREA_SCENES 未注册" % aid)
			continue
		if _bake_one(gd, cfg, tscn, aid):
			done += 1
		else:
			fails += 1
	print("BAKED DONE areas=%d fails=%d" % [done, fails])
	quit(0 if fails == 0 and done > 0 else 1)


func _bake_one(gd: GDScript, cfg: Dictionary, tscn: String, aid: int) -> bool:
	if aid == 5: return true # 房间只在唯一共享场景编辑
	var ps: PackedScene = load(tscn)
	if ps == null:
		print("BAKE FAIL area%d: tscn 加载失败 %s" % [aid, tscn])
		return false
	var src: Node = ps.instantiate()
	if src != null and src.get_script().resource_path.ends_with("SharedSeriasRoom.gd"):
		src.free()
		print("area%d uses shared SeriasRoom; keep inherited scene" % aid)
		return true
	if src == null:
		print("BAKE FAIL area%d: instantiate 失败 %s" % [aid, tscn])
		return false
	# 不 add_child → _ready 不跑；手工喂 builder 依赖的两项（area_id 来自 tscn，再显式兜底）
	src.set("area_id", aid)
	src.set("_areas_cfg", cfg)
	src.set("_baking", true)
	# 幂等：先清掉上一轮烘焙进骨架组的子节点 + 根下出口/门区（未烘焙的骨架本就为空 → 无操作）
	_clear_content(src)
	src.call("_build_scene_content")
	src.call("_setup_exits")
	src.call("_setup_dungeon_gate_areas")
	src.call("_setup_town_gate_area")
	_assign_owner(src, src)
	src.set_meta("baked", true)
	var packed := PackedScene.new()
	var err: int = packed.pack(src)
	if err != OK:
		print("BAKE FAIL area%d: pack err=%d" % [aid, err])
		src.free()
		return false
	var header := _read_comment_header(tscn)
	var nodes := _count_nodes(src)
	err = ResourceSaver.save(packed, tscn)
	src.free()
	if err != OK:
		print("BAKE FAIL area%d: save err=%d" % [aid, err])
		return false
	if not header.is_empty():
		_prepend_text(tscn, header)
	print("area%d baked nodes=%d → %s" % [aid, nodes, tscn])
	return true


## 幂等：清空骨架组子节点 + 根下出口/门区区（使重跑 bake 不叠图；未烘焙骨架为空 → 无操作）。
func _clear_content(src: Node) -> void:
	for gname in CONTENT_GROUPS:
		var g := src.get_node_or_null(NodePath(gname))
		if g != null:
			for c in g.get_children():
				c.free()
	for c in src.get_children():
		var nm := String(c.name)
		if nm.begins_with("ExitArea_") or nm == "DungeonGateArea" or nm == "TownGateArea":
			c.free()


## PackedScene 只序列化 owner=根节点（或根）的节点；运行期 add_child 建的子节点 owner=null → 全部指回根。
func _assign_owner(node: Node, root_node: Node) -> void:
	for c in node.get_children():
		c.owner = root_node
		_assign_owner(c, root_node)


func _count_nodes(n: Node) -> int:
	var k := 1
	for c in n.get_children():
		k += _count_nodes(c)
	return k


## 取原 tscn 中 `[gd_scene` 之前的 `;` 注释行（z 映射表等）——ResourceSaver 会丢注释，故 save 后前置回写。
func _read_comment_header(path: String) -> String:
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		return ""
	var out: Array[String] = []
	for ln in txt.split("\n"):
		var s := str(ln)
		if s.begins_with("["):
			break
		if s.begins_with(";"):
			out.append(s)
	if out.is_empty():
		return ""
	return "\n".join(out) + "\n"


func _prepend_text(path: String, header: String) -> void:
	var cur := FileAccess.get_file_as_string(path)
	if cur.is_empty():
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("BAKE: 头注释回写打开失败 " + path)
		return
	f.store_string(header + cur)
	f.close()
