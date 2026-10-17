extends SceneTree

## T2-3→P1（2026-10-11）：把 StormPass area1/2/3 的「运行期现建内容」离线烘焙进各自 .tscn。
##   ⚠️ area0（StormPass.tscn）已在 P0 烘焙定稿（含用户编辑器微调）——**永不**入 SCENES、
##   永不重跑；本工具只烘 P1 新增三区。
##
## 动机：StormPass.gd 非 @tool、无 is_editor_hint 分支 → 编辑器只见空分组骨架，
## tile/背景/摆件/NPC/出口区/副本门全在运行期由 manifest + raw map 现建。用户要在编辑器里
## 看/微调位置 → 需固化进 tscn（问题①「场景编辑器里没东西」的修法）。
##
## 方案（规避 @tool 坑，同 bake_hendonmyre_scene.gd / bake_westcoast_scene.gd）：
##   ① 实例化 tscn（**不** add_child → 不跑 _ready：不生成玩家、不起 BGM、不出口接线）；
##   ② 手工喂 area_id，调 StormPass.bake_build()（读 config + 建内容 + 建出口区 +
##      建副本门 DungeonGateArea；_baking=true 抑制 body_entered 连线——bind(dict) 存不进
##      tscn，出口/副本门连线一律运行期 _wire_baked_signals 补）；
##   ③ 递归 owner=根节点 + set_meta("baked", true)；
##   ④ PackedScene.pack + ResourceSaver.save 回写 tscn（保留原文件头 `;` 注释）。
## 运行期 StormPass.gd 见 has_meta("baked") → 跳过现建、0.15s 后 _wire_baked_signals()
## 补出口连线 + 副本门 DungeonGateArea 连线。
##
## 用法（cwd=项目根）：Godot --headless --path . --script tools/dnf/bake_stormpass_scene.gd
## 判据：每区「area<N> baked nodes=<n>」→ 末尾「BAKED DONE areas=3 fails=0」；退出码 0。
## ⚠️ 须本机有素材（assets/ 本地保留，git 忽略：manifest.json +
##    raw/{stormpass,gate_storm,d_stormpass,d_stormpass2}.map + bgm/帧图）。
## ⚠️ 改 StormPass.gd 内容 builder 后须重跑，否则 tscn 与运行期脱节；
## ⚠️ 重跑会清空本 tscn 内容组重建（**覆盖用户编辑器手工微调**）——用户开始微调后 builder 不要再动。

## ⚠️ P1 只烘 area1/2/3；area0（StormPass.tscn）永不重烘焙（用户编辑器微调定稿）。
const SCENES := {
	1: "res://main/scene/SeriasRoom/SharedSeriasRoom.tscn",
	2: "res://main/scene/StormPass/StormPass_area2.tscn",
	3: "res://main/scene/StormPass/StormPass_area3.tscn",
}
## 运行期内容挂载组（= StormPass.tscn 骨架组；bake 前清空其子节点 → 幂等：重跑不叠图）。
## ⚠️ 与 WestCoast 不同：StormPass 有 close 组、无 below 组。
const CONTENT_GROUPS := ["far", "middle", "near", "distantback", "middleback", "tile",
	"closeback", "bottom", "normal", "close", "NpcContainer", "PlayerContainer"]


func _initialize() -> void:
	var gd: GDScript = load("res://main/scene/StormPass/StormPass.gd")
	if gd == null:
		print("BAKE FAIL: StormPass.gd 加载失败")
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
	if aid == 1: return true # 房间只在唯一共享场景编辑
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
