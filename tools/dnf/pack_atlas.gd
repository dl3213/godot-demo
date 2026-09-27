@tool
extends SceneTree
## 打包器 v2：扫描 assets/dnf/{char}/equipment/ 下所有部件/套装/图层，逐个打成 Atlas + Manifest。
## 用法: Godot --headless --path . --script tools/dnf/pack_atlas.gd
## 输入: assets/dnf/{char}/equipment/{part}/{set}/{layer}/0000.png + {layer}_coords.json
##       以及 body: assets/dnf/{char}/equipment/skin/body/ + body_coords.json
## 输出: main/player/{char}/equipment/{part}/{set}/{layer}_atlas.png + {layer}_atlas.json
##       以及 body_atlas.png/json
## 幂等可重跑：源改动后重跑即可覆盖。

# SOURCE_DIR: source asset root containing {char}/equipment|effect|growtype.
# Default in-project assets/dnf/; change to external abs path like "D:/dnf_sources/" (trailing slash required).
# FileAccess/DirAccess/globalize_path all accept absolute paths, so the rest of the pipeline is unchanged.
const SOURCE_DIR := "C:/Workspace/4dev/godot/dnf-asset/"
const PACKED_PREFIX := "res://main/player/"  # + {char}/, atlas 直接输出到角色目录，按角色动态拼接
const MAX_ATLAS := 4096

## 特效"线性减淡"选项（LINEARDODGE，2026-09-26）：DNF 光效用 additive/lineardodge 混合直出，
## 直接按 RGBA 打包会留下不透明黑底（实测男鬼 88 个特效里 63 个有黑底，最高 85%）。
## 开启后**仅对"背景为不透明黑"的特效帧**烘焙 alpha = max(r,g,b)（黑→透明、光斑保留，语义同
## tools/dnf/lum_alpha.py）；已带正常 alpha 的帧不判定、不动，避免破坏常规混合特效。
## 只作用于 effect/（equipment/growtype 不受影响）。
const EFFECT_LINEARDODGE := true

var _characters: Array[String] = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]
var _packed_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	# 可选定向重打包（冒烟/单技能调试）：Godot ... --script tools/dnf/pack_atlas.gd -- <char> [skill]
	# 无参数 = 全量打包（原行为）
	var args := OS.get_cmdline_user_args()
	for c in _characters:
		if args.size() > 0 and c != args[0]:
			continue
		if args.size() > 1:
			_pack_effect_skill(c, SOURCE_DIR + c + "/effect/", args[1])
		else:
			_pack_character(c)
	print("打包完成：共 ", _packed_count, " 层，耗时 ", Time.get_ticks_msec() - t0, "ms")
	quit()


func _pack_character(c: String) -> void:
	var equip_root := SOURCE_DIR + c + "/equipment/"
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
				var frames_dir := SOURCE_DIR + c + "/equipment/" + part + "/" + set + "/" + layer + "/"
				var coords_path := SOURCE_DIR + c + "/equipment/" + part + "/" + set + "/" + fn
				_pack_layer(part, set, layer, frames_dir, coords_path)

	# body（skin/body 是身体帧，layer 名固定 body）
	var body_frames := SOURCE_DIR + c + "/equipment/skin/body/"
	var body_coords := SOURCE_DIR + c + "/equipment/skin/body/body_coords.json"
	_pack_layer("skin", "skin", "body", body_frames, body_coords)


func _pack_effect(c: String) -> void:
	## 技能特效（v3 按技能合并）：assets/dnf/{char}/effect/{skill}/{anim}/0000.png + coords.json
	## → main/player/{char}/effect/{skill}/{skill}_atlas_{N}.png + {skill}_atlas.json
	## 一个 skill 下所有 anim 的帧合并装箱到 1~N 张 4096 图集，manifest 含 anim 帧映射 + 帧级图集索引。
	var effect_root := SOURCE_DIR + c + "/effect/"
	var abs_root := ProjectSettings.globalize_path(effect_root)
	if not DirAccess.dir_exists_absolute(abs_root):
		print("跳过特效 ", c, "：", effect_root, " 不存在")
		return
	var skills := DirAccess.get_directories_at(abs_root)
	for skill in skills:
		_pack_effect_skill(c, effect_root, skill)


func _pack_effect_skill(c: String, effect_root: String, skill: String) -> void:
	## 按技能合并打包：收集该 skill 下所有 anim 的帧，shelf 装箱到多张 4096 图集（满则分片）。
	## 输出: {skill}_atlas_{N}.png + {skill}_atlas.json
	## manifest: {"atlas_files": [...], "anims": {anim: {"start":i,"count":n}},
	##            "frames": [{"atlas":k,"ax":..,"ay":..,"w":..,"h":..}, ...]}（帧级 atlas 索引）
	var skill_abs := ProjectSettings.globalize_path(effect_root + skill + "/")
	if not DirAccess.dir_exists_absolute(skill_abs):
		return

	# 收集所有 anim 的帧
	var anim_meta: Dictionary = {}   # anim -> {start, count}
	var all_items: Array = []        # {anim, anim_idx, img, w, h}
	var all_frames: Array = []       # 帧级 {atlas, ax, ay, w, h}（占位，ax/ay 装箱后填）
	var anim_order: Array[String] = []

	var anims := DirAccess.get_directories_at(skill_abs)
	for anim in anims:
		var frames_dir := effect_root + skill + "/" + anim + "/"
		var coords_path := frames_dir + "coords.json"
		if not FileAccess.file_exists(coords_path):
			continue
		var coords_data := _read_json(coords_path)
		var src_frames: Array = coords_data.get("frames", [])
		if src_frames.is_empty():
			continue
		var start := all_items.size()
		var count := 0
		anim_order.append(anim)
		for i in src_frames.size():
			var fr: Dictionary = src_frames[i]
			var w: int = int(fr.get("w", 0))
			var h: int = int(fr.get("h", 0))
			all_frames.append({"atlas": 0, "ax": 0, "ay": 0, "w": w, "h": h,
					"x": int(fr.get("x", 0)), "y": int(fr.get("y", 0))})
			if w <= 0 or h <= 0:
				continue
			var png := frames_dir.path_join("%04d.png" % i)
			if not FileAccess.file_exists(png):
				continue
			var img := Image.load_from_file(ProjectSettings.globalize_path(png))
			if not img:
				continue
			# 线性减淡：仅当该帧背景为不透明黑时烘焙 alpha=max(r,g,b)（黑底→透明、光斑保留）
			if EFFECT_LINEARDODGE and _has_black_bg(img):
				_bake_lineardodge(img)
			all_items.append({"anim": anim, "anim_idx": i, "img": img, "w": w, "h": h})
			count += 1
		anim_meta[anim] = {"start": start, "count": count}

	if all_items.is_empty():
		print("  [跳过] effect/", skill, "：无可用帧")
		return

	# 按 (anim, anim_idx) 排序，保证帧序与源一致
	all_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["anim"] == b["anim"]:
			return int(a["anim_idx"]) < int(b["anim_idx"])
		return str(a["anim"]) < str(b["anim"]))

	# shelf 装箱，分片（每片 MAX_ATLAS²）
	const PAD := 1
	var atlas_files: Array[String] = []
	var atlas_imgs: Array[Image] = []
	var cur_img := Image.create(MAX_ATLAS, MAX_ATLAS, false, Image.FORMAT_RGBA8)
	cur_img.fill(Color(0, 0, 0, 0))
	var x := 0
	var y := 0
	var row_h := 0
	var max_x := 0
	var cur_atlas_idx := 0

	for it in all_items:
		var w: int = it["w"]
		var h: int = it["h"]
		if x + w + PAD * 2 > MAX_ATLAS:
			x = 0
			y += row_h
			row_h = 0
		if y + h + PAD * 2 > MAX_ATLAS:
			# 当前片满，收片并开新片
			var used_h := y + row_h
			cur_img.crop(max(max_x, 1), max(used_h, 1))
			var fname := skill + "_atlas_" + str(atlas_files.size()) + ".png"
			atlas_files.append(fname)
			atlas_imgs.append(cur_img)
			cur_img = Image.create(MAX_ATLAS, MAX_ATLAS, false, Image.FORMAT_RGBA8)
			cur_img.fill(Color(0, 0, 0, 0))
			x = 0
			y = 0
			row_h = 0
			max_x = 0
			cur_atlas_idx += 1
		cur_img.blit_rect(it["img"], Rect2(0, 0, w, h), Vector2i(x + PAD, y + PAD))
		# 回写帧坐标：需要 anim 帧偏移定位 all_frames 中的对应项
		var anim_start: int = int(anim_meta[it["anim"]]["start"])
		var fidx := anim_start + int(it["anim_idx"])
		all_frames[fidx]["atlas"] = cur_atlas_idx
		all_frames[fidx]["ax"] = x + PAD
		all_frames[fidx]["ay"] = y + PAD
		x += w + PAD * 2
		max_x = max(max_x, x)
		row_h = max(row_h, h + PAD * 2)

	# 收最后一页
	var used_h2 := y + row_h
	cur_img.crop(max(max_x, 1), max(used_h2, 1))
	var fname2 := skill + "_atlas_" + str(atlas_files.size()) + ".png"
	atlas_files.append(fname2)
	atlas_imgs.append(cur_img)

	# 输出路径：main/player/{char}/effect/{skill}/
	var packed_dir := PACKED_PREFIX + c + "/effect/" + skill + "/"
	var abs_dir := ProjectSettings.globalize_path(packed_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)

	# 保存图集
	for k in atlas_imgs.size():
		var err := atlas_imgs[k].save_png(ProjectSettings.globalize_path(packed_dir + atlas_files[k]))
		if err != OK:
			push_error("保存图集失败: " + atlas_files[k])

	# 保存 manifest
	var manifest := {
		"atlas_files": atlas_files,
		"anims": anim_meta,
		"frames": all_frames,
	}
	var mf := FileAccess.open(packed_dir + skill + "_atlas.json", FileAccess.WRITE)
	if mf:
		mf.store_string(JSON.stringify(manifest, "\t"))
		mf.close()
	_packed_count += atlas_files.size()
	var _sizes: Array = []
	for k in atlas_imgs.size():
		_sizes.append(atlas_imgs[k].get_width())
	print("打包 effect/", skill, " anims=", anim_order.size(), " 帧=", all_items.size(),
			" atlas×", atlas_files.size(), " 每片=", _sizes)


func _pack_growtype(c: String) -> void:
	## 转职特效：assets/dnf/{char}/growtype/{layer}/0000.png + coords.json
	## → main/player/{char}/growtype/{layer}_atlas.{png,json}
	## 结构为 growtype/{layer}/（无 part/set 层），layer 名 = 目录名。
	var grow_root := SOURCE_DIR + c + "/growtype/"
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
	if not frames_dir.begins_with(SOURCE_DIR):
		return

	# 派生 packed 输出路径
	var rel: String = frames_dir.trim_prefix(SOURCE_DIR).trim_suffix(layer + "/")
	# rel 形如 {char}/equipment/.../set/，去掉 {char}/ 段映射到 main/player/{char}/
	var char_name := rel.get_slice("/", 0)
	var rel_body := rel.trim_prefix(char_name + "/")
	var packed_dir := PACKED_PREFIX + char_name + "/" + rel_body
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


## 判定帧背景是否为"不透明黑"（四角 alpha≥128 且 RGB 近黑）：决定是否需线性减淡处理
func _has_black_bg(img: Image) -> bool:
	var w := img.get_width()
	var h := img.get_height()
	if w <= 0 or h <= 0:
		return false
	var corners := [Vector2i(0, 0), Vector2i(w - 1, 0), Vector2i(0, h - 1), Vector2i(w - 1, h - 1)]
	for p: Vector2i in corners:
		var c := img.get_pixelv(p)
		if c.a < 0.5 or c.r > 0.06 or c.g > 0.06 or c.b > 0.06:
			return false
	return true


## 线性减淡烘焙：alpha = max(r,g,b)（黑底→透明、光斑保留），RGB 不变（同 lum_alpha.py 语义）
func _bake_lineardodge(img: Image) -> void:
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	for i in w * h:
		var r: int = data[i * 4]
		var g: int = data[i * 4 + 1]
		var b: int = data[i * 4 + 2]
		data[i * 4 + 3] = maxi(r, maxi(g, b))
	img.set_data(w, h, false, Image.FORMAT_RGBA8, data)
