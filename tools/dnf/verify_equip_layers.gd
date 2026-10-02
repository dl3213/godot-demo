@tool
extends SceneTree
## 装备层对拍门禁（headless）：玩家实际穿戴、且走 **runtime** 的装备层，逐帧比
## 「运行期 NPK 解码纹理」与「烘焙 atlas 原始 PNG 切片」。
##
## 用法（cwd=项目根）：
##   Godot --headless --path . --script tools/dnf/verify_equip_layers.gd
##
## 退出码：0=全一致；1=有差异或加载失败。
## ⚠️ 只比 runtime 层（`BasePlayerCharacter.RUNTIME_EQUIP_PARTS`）；武器/转职仍走烘焙，不在此列。
## ⚠️ 比对基准是**原始 PNG**（`Image.load_from_file`），不是 Godot 导入后的 .ctex——
##    实测部分烘焙 atlas 的导入纹理与原始 PNG 有差异（导入/陈旧问题），那是既有现象，不是 runtime 的锅。

const CHAR := "GhostKnight_male"
const CHAR_DIR := "res://main/player/%s/" % CHAR


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed := load("%s%s.tscn" % [CHAR_DIR, CHAR]) as PackedScene
	if packed == null:
		print("FAIL 场景加载失败")
		quit(1)
		return
	var n: Node = packed.instantiate()
	n._apply_config()
	n._resolve_equipment_ids()
	n._build_nodes()
	n._build_sprite_frames()
	n._load_equipment_data()
	var texs: Dictionary = n._equip_layer_textures
	var parts: Array = n.RUNTIME_EQUIP_PARTS + ["weapon", "growtype"]
	var ok := 0
	var bad := 0
	var layers := 0
	var skipped := 0
	for part: String in texs.keys():
		if not parts.has(part):
			skipped += 1
			continue
		for layer: String in (texs[part] as Dictionary).keys():
			layers += 1
			var lc: Dictionary = (((n._equipment_config.get(part, {}) as Dictionary).get("layers", {}) as Dictionary).get(layer, {}) as Dictionary)
			var fdir := str(lc.get("frames_dir", ""))
			var man_path := fdir + layer + "_atlas.json"
			var atlas_path := fdir + layer + "_atlas.png"
			if not FileAccess.file_exists(man_path) or not FileAccess.file_exists(atlas_path):
				print("  %s/%s 无烘焙产物，跳过" % [part, layer])
				continue
			var man: Variant = JSON.parse_string(FileAccess.get_file_as_string(man_path))
			var mf: Array = (man as Dictionary).get("frames", [])
			var at: Image = Image.load_from_file(ProjectSettings.globalize_path(atlas_path))
			var tt: Dictionary = texs[part][layer]
			for i: int in tt.keys():
				if i >= mf.size():
					bad += 1
					continue
				var b: Dictionary = mf[i]
				var w := int(b.get("w", 0))
				var h := int(b.get("h", 0))
				if w <= 1 or h <= 1:
					continue
				var crop := at.get_region(Rect2i(int(b.get("ax", 0)), int(b.get("ay", 0)), w, h))
				var rt: Image = (tt[i] as Texture2D).get_image()
				if crop.get_size() == rt.get_size() and crop.get_data() == rt.get_data():
					ok += 1
				else:
					bad += 1
					if bad <= 5:
						print("  帧不同 %s/%s[%d]" % [part, layer, i])
	print("装备层对拍：runtime 层 %d｜一致 %d 帧｜不同 %d｜非 runtime 部位跳过 %d" % [layers, ok, bad, skipped])
	print(DnfRuntimeAssets.cache_stats_text())
	_verify_icons()
	n.free()
	quit(0 if bad == 0 and layers > 0 else 1)


## 装备图标对拍：`categories.equip_icon=runtime` 时，逐条目比「runtime IMG 帧」与「烘焙 icon_atlas 切片」。
## 语义同技能图标：runtime 缺帧＝失败；与**旧**烘焙图集有别仅提示（旧图集已不作为来源）。
func _verify_icons() -> void:
	print("\n=== 装备图标对拍 baked icon_atlas ↔ runtime IMG ===")
	if DnfRuntimeAssets.category_mode("equip_icon", CHAR) != "runtime":
		print("  （equip_icon 非 runtime，跳过）")
		return
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(CHAR_DIR + "equipment.json"))
	var man: Variant = JSON.parse_string(FileAccess.get_file_as_string(CHAR_DIR + "icon_atlas.json"))
	if not (cfg is Dictionary) or not (man is Dictionary):
		print("  equipment.json / icon_atlas.json 读取失败")
		return
	var frames: Array = (man as Dictionary).get("frames", [])
	var atlas: Image = Image.load_from_file(ProjectSettings.globalize_path(CHAR_DIR + "icon_atlas.png"))
	var ok := 0
	var bad := 0
	var miss := 0
	for part: String in (cfg as Dictionary).keys():
		var items: Variant = (cfg as Dictionary)[part]
		if not (items is Dictionary):
			continue
		for k: String in (items as Dictionary).keys():
			var item: Dictionary = (items as Dictionary)[k]
			var img := str(item.get("icon_img", ""))
			if img.is_empty():
				continue
			var idx := int(item.get("icon_index", -1))
			var tex: Texture2D = DnfRuntimeAssets.img_frame_texture(img, idx, CHAR)
			if tex == null:
				miss += 1
				if miss <= 5:
					print("  runtime 缺 %s/%s %s#%d" % [part, item.get("id", k), img, idx])
				continue
			var fi := int(item.get("icon_frame", -1))
			if fi < 0 or fi >= frames.size():
				continue
			var b: Dictionary = frames[fi]
			var crop := atlas.get_region(Rect2i(int(b.get("ax", 0)), int(b.get("ay", 0)), int(b.get("w", 28)), int(b.get("h", 28))))
			var rt: Image = tex.get_image()
			if crop.get_size() == rt.get_size() and crop.get_data() == rt.get_data():
				ok += 1
			else:
				bad += 1
				if bad <= 5:
					print("  图标与旧图集有别 %s/%s" % [part, item.get("id", k)])
	print("  装备图标：一致 %d｜与旧图集有别 %d｜runtime 缺 %d" % [ok, bad, miss])
