extends SceneTree

## B（2026-10-10）：把 WestCoast 11 区的「运行期现建内容」离线烘焙进各自 .tscn。
##
## 动机：WestCoast.gd 非 @tool、无 is_editor_hint 分支 → 编辑器只见空分组骨架，
## tile/背景/摆件/NPC/出口区全在运行期由 scene_data.json + config 现建。用户要在编辑器里看/调 → 需固化进 tscn。
##
## 方案（规避 @tool 坑，同 bake_hendonmyre_scene.gd）：
##   ① 实例化 tscn（**不** add_child → 不跑 _ready：不生成玩家/不起 BGM）；
##   ② set area_id + _baking=true，调 WestCoast.bake_build()（读数据 + 建内容 + 出口；_baking 抑制信号连线）；
##   ③ 递归 owner=根 + set_meta("baked", true)；
##   ④ PackedScene.pack + ResourceSaver.save 回写 tscn（保留原 `;` 注释头）。
## 运行期 WestCoast.gd 见 has_meta("baked") → 跳过现建，仅 _wire_baked_signals() 补出口连线。
##
## 用法（cwd=项目根）：Godot --headless --path . --script tools/dnf/bake_westcoast_scene.gd
## 判据：每区「area<N> baked nodes=<n>」→ 末尾「BAKED DONE areas=11 fails=0」；退出码 0。
## ⚠️ 须本机有素材（assets/ 本地保留，git 忽略）。⚠️ 改 builder 后须重跑，否则 tscn 与运行期脱节。

const SCENES := {
	0: "res://main/scene/WestCoast/WestCoast.tscn",
	1: "res://main/scene/WestCoast/WestCoast_area1.tscn",
	2: "res://main/scene/SeriasRoom/SharedSeriasRoom.tscn",
	3: "res://main/scene/WestCoast/WestCoast_area3.tscn",
	4: "res://main/scene/WestCoast/WestCoast_area4.tscn",
	5: "res://main/scene/WestCoast/WestCoast_area5.tscn",
	6: "res://main/scene/WestCoast/WestCoast_area6.tscn",
	7: "res://main/scene/WestCoast/WestCoast_area7.tscn",
	8: "res://main/scene/WestCoast/WestCoast_area8.tscn",
	9: "res://main/scene/WestCoast/WestCoast_area9.tscn",
	10: "res://main/scene/WestCoast/WestCoast_area10.tscn",
}
## 运行期内容挂载组（骨架组，bake 前清空其子节点 → 幂等：重跑不叠图）。
const CONTENT_GROUPS := ["far", "middle", "near", "distantback", "middleback", "tile",
	"closeback", "bottom", "below", "normal", "NpcContainer", "PlayerContainer"]


func _initialize() -> void:
	var gd: GDScript = load("res://main/scene/WestCoast/WestCoast.gd")
	if gd == null:
		print("BAKE FAIL: WestCoast.gd 加载失败")
		quit(1)
		return
	var done := 0
	var fails := 0
	for aid: int in SCENES.keys():
		if _bake_one(aid, str(SCENES[aid])):
			done += 1
		else:
			fails += 1
	print("BAKED DONE areas=%d fails=%d" % [done, fails])
	quit(0 if fails == 0 and done > 0 else 1)


func _bake_one(aid: int, tscn: String) -> bool:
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
	src.set("area_id", aid)
	src.set("_baking", true)
	_clear_content(src)
	src.call("bake_build")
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


func _clear_content(src: Node) -> void:
	for gname in CONTENT_GROUPS:
		var g := src.get_node_or_null(NodePath(gname))
		if g != null:
			for c in g.get_children():
				c.free()
	for c in src.get_children():
		if String(c.name).begins_with("ExitArea_"):
			c.free()


func _assign_owner(node: Node, root_node: Node) -> void:
	for c in node.get_children():
		c.owner = root_node
		_assign_owner(c, root_node)


func _count_nodes(n: Node) -> int:
	var k := 1
	for c in n.get_children():
		k += _count_nodes(c)
	return k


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
	return "" if out.is_empty() else "\n".join(out) + "\n"


func _prepend_text(path: String, header: String) -> void:
	var cur := FileAccess.get_file_as_string(path)
	if cur.is_empty():
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("BAKE: 头注释回写失败 " + path)
		return
	f.store_string(header + cur)
	f.close()
