@tool
extends SceneTree
## 打包器：把 DNF 解包散图（帧 PNG + coords JSON）按部件层合成 Atlas + Manifest。
## 用法: Godot --headless --path . --script tools/pack_atlas.gd
## 输入: assets/dnf/{char}/equipment/{part}/{set}/{layer}/0000.png + {layer}_coords.json
## 输出: assets/packed/{char}/equipment/{part}/{set}/{layer}_atlas.png + {layer}_atlas.json
## 幂等可重跑：源散图改动后重新运行即可覆盖。

const SOURCE_PREFIX := "res://assets/dnf/"
const PACKED_PREFIX := "res://assets/packed/"
const MAX_ATLAS := 4096

var _characters: Array[String] = ["GhostKnight_male", "GhostKnight_female"]
var _packed_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	for c in _characters:
		var data := _read_json("res://main/player/%s/%s.json" % [c, c])
		if data.is_empty():
			print("跳过 ", c, "：角色配置读取失败")
			continue
		var cfg: Dictionary = data.get("config", {})
		var equipment: Dictionary = cfg.get("equipment", {})
		for part: String in equipment:
			var id_str: String = str(equipment[part])
			if id_str.is_empty() or id_str == "body":
				continue
			var equip_data := _resolve_equip(c, part, id_str)
			if equip_data.is_empty():
				print("  [跳过] ", part, "=", id_str, " 不在 equip/%s.json 中" % part)
				continue
			var layers: Dictionary = equip_data.get("layers", {})
			for layer_id: String in layers:
				var layer_cfg: Dictionary = layers[layer_id]
				_pack_layer(c, part, layer_id, layer_cfg)
	print("打包完成：共 ", _packed_count, " 个部件层，耗时 ", Time.get_ticks_msec() - t0, "ms")
	quit()


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var t: String = f.get_as_text()
	if t.begins_with("﻿"):
		t = t.substr(1)
	var d: Variant = JSON.parse_string(t)
	return d if d is Dictionary else {}


func _resolve_equip(c: String, part: String, id: String) -> Dictionary:
	var data := _read_json("res://main/player/%s/equip/%s.json" % [c, part])
	var e: Variant = data.get(id)
	return e if e is Dictionary else {}


func _pack_layer(c: String, part: String, layer_id: String, layer_cfg: Dictionary) -> void:
	var frames_dir: String = layer_cfg.get("frames_dir", "")
	var coords_path: String = layer_cfg.get("coords_path", "")
	if frames_dir.is_empty() or coords_path.is_empty():
		return
	if not frames_dir.begins_with(SOURCE_PREFIX):
		return

	# 派生 packed 输出路径
	var rel: String = frames_dir.trim_prefix(SOURCE_PREFIX).trim_suffix(layer_id + "/")
	var packed_dir := PACKED_PREFIX + rel
	var atlas_path := packed_dir + layer_id + "_atlas.png"
	var manifest_path := packed_dir + layer_id + "_atlas.json"

	var coords_data := _read_json(coords_path)
	var src_frames: Array = coords_data.get("frames", [])
	if src_frames.is_empty():
		print("  [跳过] ", part, "/", layer_id, "：coords 为空 (", coords_path, ")")
		return

	# shelf 装箱：先把全部帧图像载入
	var atlas := Image.create(MAX_ATLAS, MAX_ATLAS, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	var items: Array = []           # [{idx, img, w, h}]
	var manifest_frames: Array = [] # 按帧号索引，含 {x,y,w,h,ax,ay}
	manifest_frames.resize(src_frames.size())

	for i in src_frames.size():
		var fr: Dictionary = src_frames[i]
		var w: int = int(fr.get("w", 0))
		var h: int = int(fr.get("h", 0))
		var rect := {"x": int(fr.get("x", 0)), "y": int(fr.get("y", 0)), "w": w, "h": h, "ax": 0, "ay": 0}
		manifest_frames[i] = rect
		if w <= 0 or h <= 0:
			continue
		var png := frames_dir.path_join("%04d.png" % i)
		if not FileAccess.file_exists(png):
			continue
		var img := Image.load_from_file(ProjectSettings.globalize_path(png))
		if not img:
			continue
		items.append({"idx": i, "img": img, "w": w, "h": h})

	if items.is_empty():
		print("  [跳过] ", part, "/", layer_id, "：无可用帧")
		return

	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["h"] > b["h"])

	var x := 0
	var y := 0
	var row_h := 0
	var max_x := 0
	for it in items:
		if x + it["w"] > MAX_ATLAS:
			x = 0
			y += row_h
			row_h = 0
		if y + it["h"] > MAX_ATLAS:
			push_error("atlas 溢出: " + frames_dir)
			break
		atlas.blit_rect(it["img"], Rect2(0, 0, it["w"], it["h"]), Vector2i(x, y))
		var rect: Dictionary = manifest_frames[it["idx"]]
		rect["ax"] = x
		rect["ay"] = y
		x += it["w"]
		max_x = max(max_x, x)
		row_h = max(row_h, it["h"])

	var used_h := y + row_h
	atlas.crop(max(max_x, 1), max(used_h, 1))

	# 保存
	var abs_dir := ProjectSettings.globalize_path(packed_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var err := atlas.save_png(ProjectSettings.globalize_path(atlas_path))
	var manifest := {"atlas_w": atlas.get_width(), "atlas_h": atlas.get_height(), "frames": manifest_frames}
	var mf := FileAccess.open(manifest_path, FileAccess.WRITE)
	if mf:
		mf.store_string(JSON.stringify(manifest, "\t"))
		mf.close()
	_packed_count += 1
	print("打包: ", part, "/", layer_id, " 帧=", items.size(), " atlas=", atlas.get_width(), "x", atlas.get_height(),
			" err=", err)
