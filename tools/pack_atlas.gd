@tool
extends SceneTree
## 打包器 v2：扫描 assets/dnf/{char}/equipment/ 下所有部件/套装/图层，逐个打成 Atlas + Manifest。
## 用法: Godot --headless --path . --script tools/pack_atlas.gd
## 输入: assets/dnf/{char}/equipment/{part}/{set}/{layer}/0000.png + {layer}_coords.json
##       以及 body: assets/dnf/{char}/equipment/skin/body/ + body_coords.json
## 输出: assets/packed/{char}/equipment/{part}/{set}/{layer}_atlas.png + {layer}_atlas.json
##       以及 body_atlas.png/json
## 幂等可重跑：源改动后重跑即可覆盖。

const SOURCE_PREFIX := "res://assets/dnf/"
const PACKED_PREFIX := "res://assets/packed/"
const MAX_ATLAS := 4096

var _characters: Array[String] = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]
var _packed_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	for c in _characters:
		_pack_character(c)
	print("打包完成：共 ", _packed_count, " 层，耗时 ", Time.get_ticks_msec() - t0, "ms")
	quit()


func _pack_character(c: String) -> void:
	var equip_root := SOURCE_PREFIX + c + "/equipment/"
	var abs_root := ProjectSettings.globalize_path(equip_root)
	if not DirAccess.dir_exists_absolute(abs_root):
		print("跳过 ", c, "：", equip_root, " 不存在")
		return
	_pack_effect(c)
	_pack_growtype(c)

	var parts := DirAccess.get_directories_at(abs_root)
	for part in parts:
		var part_abs := abs_root.path_join(part)
		var sets := DirAccess.get_directories_at(part_abs)
		for set in sets:
			var set_abs := part_abs.path_join(set)
			var files := DirAccess.get_files_at(set_abs)
			for fn in files:
				if not fn.ends_with("_coords.json"):
					continue
				var layer := fn.trim_suffix("_coords.json")
				var frames_dir := SOURCE_PREFIX + c + "/equipment/" + part + "/" + set + "/" + layer + "/"
				var coords_path := SOURCE_PREFIX + c + "/equipment/" + part + "/" + set + "/" + fn
				_pack_layer(part, set, layer, frames_dir, coords_path)

	# body（skin/body 是身体帧，layer 名固定 body）
	var body_frames := SOURCE_PREFIX + c + "/equipment/skin/body/"
	var body_coords := SOURCE_PREFIX + c + "/equipment/skin/body/body_coords.json"
	_pack_layer("skin", "skin", "body", body_frames, body_coords)


func _pack_effect(c: String) -> void:
	## 技能特效：assets/dnf/{char}/effect/{skill}/{anim}/0000.png + coords.json
	## → assets/packed/{char}/effect/{skill}/{anim}_atlas.{png,json}
	## 与装备层同一套 atlas 格式（{atlas_w,atlas_h,frames[{x,y,w,h,ax,ay}]}），消费端零适配。
	var effect_root := SOURCE_PREFIX + c + "/effect/"
	var abs_root := ProjectSettings.globalize_path(effect_root)
	if not DirAccess.dir_exists_absolute(abs_root):
		print("跳过特效 ", c, "：", effect_root, " 不存在")
		return
	var skills := DirAccess.get_directories_at(abs_root)
	for skill in skills:
		var skill_abs := abs_root.path_join(skill)
		var anims := DirAccess.get_directories_at(skill_abs)
		for anim in anims:
			var frames_dir := effect_root + skill + "/" + anim + "/"
			var coords_path := frames_dir + "coords.json"
			if not FileAccess.file_exists(coords_path):
				continue
			_pack_layer("effect", skill, anim, frames_dir, coords_path)


func _pack_growtype(c: String) -> void:
	## 转职特效：assets/dnf/{char}/growtype/{layer}/0000.png + coords.json
	## → assets/packed/{char}/growtype/{layer}_atlas.{png,json}
	## 结构为 growtype/{layer}/（无 part/set 层），layer 名 = 目录名。
	var grow_root := SOURCE_PREFIX + c + "/growtype/"
	var abs_root := ProjectSettings.globalize_path(grow_root)
	if not DirAccess.dir_exists_absolute(abs_root):
		print("跳过转职特效 ", c, "：", grow_root, " 不存在")
		return
	var layers := DirAccess.get_directories_at(abs_root)
	for layer in layers:
		var frames_dir := grow_root + layer + "/"
		var coords_path := frames_dir + "coords.json"
		if not FileAccess.file_exists(coords_path):
			continue
		_pack_layer("growtype", "growtype", layer, frames_dir, coords_path)


func _pack_layer(part: String, set: String, layer: String, frames_dir: String, coords_path: String) -> void:
	if not frames_dir.begins_with(SOURCE_PREFIX):
		return

	# 派生 packed 输出路径
	var rel: String = frames_dir.trim_prefix(SOURCE_PREFIX).trim_suffix(layer + "/")
	var packed_dir := PACKED_PREFIX + rel
	var atlas_path := packed_dir + layer + "_atlas.png"
	var manifest_path := packed_dir + layer + "_atlas.json"

	var coords_data := _read_json(coords_path)
	var src_frames: Array = coords_data.get("frames", [])
	if src_frames.is_empty():
		print("  [跳过] ", part, "/", set, "/", layer, "：coords 为空")
		return

	# shelf 装箱
	var atlas := Image.create(MAX_ATLAS, MAX_ATLAS, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0, 0, 0, 0))
	var items: Array = []           # [{idx, img, w, h}]
	var manifest_frames: Array = [] # 按帧号索引 {x,y,w,h,ax,ay}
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
		print("  [跳过] ", part, "/", set, "/", layer, "：无可用帧")
		return

	# 按帧索引顺序打包（非按高度降序），保证 atlas 布局与源帧序一致，便于核对是否有漏帧。
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["idx"] < b["idx"])

	const PAD := 1  # 帧四周 1px 透明间距，防止 AtlasTexture 区域采样渗到相邻帧
	var x := 0
	var y := 0
	var row_h := 0
	var max_x := 0
	for it in items:
		if x + it["w"] + PAD * 2 > MAX_ATLAS:
			x = 0
			y += row_h
			row_h = 0
		if y + it["h"] + PAD * 2 > MAX_ATLAS:
			push_error("atlas 溢出: " + frames_dir)
			break
		atlas.blit_rect(it["img"], Rect2(0, 0, it["w"], it["h"]), Vector2i(x + PAD, y + PAD))
		var rect: Dictionary = manifest_frames[it["idx"]]
		rect["ax"] = x + PAD
		rect["ay"] = y + PAD
		x += it["w"] + PAD * 2
		max_x = max(max_x, x)
		row_h = max(row_h, it["h"] + PAD * 2)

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
	print("打包: ", part, "/", set, "/", layer, " 帧=", items.size(), " atlas=", atlas.get_width(), "x", atlas.get_height(),
			" err=", err)


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var t: String = f.get_as_text()
	if t.begins_with("﻿"):
		t = t.substr(1)
	var d: Variant = JSON.parse_string(t)
	return d if d is Dictionary else {}
