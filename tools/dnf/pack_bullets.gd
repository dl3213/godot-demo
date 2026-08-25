@tool
extends SceneTree
## 女枪子弹打包器：把 dnf-asset 里解出的子弹 PNG 打包成游戏用 atlas + manifest v3。
## 用法: Godot --headless --path . --script tools/dnf/pack_bullets.gd
## 输入: {SOURCE_DIR}/{素材}/{素材}/0000.png + coords.json（素材名 = anim 名）
## 输出: main/player/Gunner_female/effect/bullet/bullet_atlas_{N}.png + bullet_atlas.json
## manifest 与技能特效 v3 一致（atlas_files/anims/frames），运行时复用 _load_effect_frames()。

const SOURCE_DIR := "C:/Workspace/4dev/godot/dnf-asset/Gunner_female/effect/bullet/png/"
const CHAR_NAME := "Gunner_female"
const SKILL_NAME := "bullet"
const MAX_ATLAS := 4096
const PAD := 1
## 子弹 ATTACK_BOX 数据（extract_bullet_boxes.py 生成）：素材名 → 每帧盒列表
const BOXES_JSON := "C:/Workspace/4dev/godot/dnf-asset/Gunner_female/effect/bullet/bullet_boxes.json"

var _packed_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_pack()
	print("子弹打包完成：", _packed_count, " 帧，耗时 ", Time.get_ticks_msec() - t0, "ms")
	quit()


func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return data if data is Dictionary else {}


func _pack() -> void:
	var abs_root := ProjectSettings.globalize_path(SOURCE_DIR)
	if not DirAccess.dir_exists_absolute(abs_root):
		print("源目录不存在: ", SOURCE_DIR)
		return

	# 收集所有素材的帧（素材目录 = anim 名）
	var anim_meta: Dictionary = {}   # anim -> {start, count}
	var all_items: Array = []        # {anim, anim_idx, img, w, h}
	var all_frames: Array = []       # 帧级 {atlas, ax, ay, w, h}
	var anim_order: Array[String] = []

	var anims := DirAccess.get_directories_at(abs_root)
	anims.sort()
	for anim in anims:
		var frames_dir := SOURCE_DIR + anim + "/"
		var coords_path := frames_dir + "coords.json"
		if not FileAccess.file_exists(coords_path):
			print("  [跳过] ", anim, "：无 coords.json")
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
			all_frames.append({"atlas": 0, "ax": 0, "ay": 0, "w": w, "h": h})
			if w <= 0 or h <= 0:
				continue
			var png := frames_dir.path_join("%04d.png" % i)
			if not FileAccess.file_exists(png):
				print("  [跳过帧] ", anim, "/", i, "：PNG 缺失")
				continue
			var img := Image.load_from_file(ProjectSettings.globalize_path(png))
			if not img:
				continue
			all_items.append({"anim": anim, "anim_idx": i, "img": img, "w": w, "h": h})
			count += 1
		anim_meta[anim] = {"start": start, "count": count}

	if all_items.is_empty():
		print("无可用帧，退出")
		return

	# 按 (anim, anim_idx) 排序，保证帧序与源一致
	all_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["anim"] == b["anim"]:
			return int(a["anim_idx"]) < int(b["anim_idx"])
		return str(a["anim"]) < str(b["anim"]))

	# shelf 装箱，分片（每片 MAX_ATLAS²）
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
			var fname := SKILL_NAME + "_atlas_" + str(atlas_files.size()) + ".png"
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
		# 回写帧坐标：anim 帧偏移定位 all_frames 中的对应项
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
	var fname2 := SKILL_NAME + "_atlas_" + str(atlas_files.size()) + ".png"
	atlas_files.append(fname2)
	atlas_imgs.append(cur_img)

	# 输出路径：main/player/{char}/effect/{skill}/
	var packed_dir := "res://main/player/" + CHAR_NAME + "/effect/" + SKILL_NAME + "/"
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
		# 子弹攻击判定盒（ATTACK_BOX，.ani 提取）：素材名 → [帧0盒列表, 帧1盒列表, ...]
		"boxes": _load_bullet_boxes(),
	}
	var mf := FileAccess.open(packed_dir + SKILL_NAME + "_atlas.json", FileAccess.WRITE)
	if mf:
		mf.store_string(JSON.stringify(manifest, "\t"))
		mf.close()

	_packed_count = all_items.size()
	print("输出: ", packed_dir)
	print("atlas 片数: ", atlas_files.size(), "  素材数: ", anim_order.size(), "  总帧数: ", all_items.size())


## 读取子弹碰撞盒数据（bullet_boxes.json）；缺失时返回空字典（运行时 fallback 圆形判定）
func _load_bullet_boxes() -> Dictionary:
	if not FileAccess.file_exists(BOXES_JSON):
		print("  [提示] 无 bullet_boxes.json（运行 tools/dnf/extract_bullet_boxes.py），判定盒为空")
		return {}
	var f := FileAccess.open(BOXES_JSON, FileAccess.READ)
	if not f:
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return data if data is Dictionary else {}
