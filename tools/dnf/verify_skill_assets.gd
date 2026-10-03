@tool
extends SceneTree
## 技能特效「baked atlas ↔ runtime 直读」**逐像素对拍**工具（headless）。
##
## 用途：runtime 模式下启用新技能前的**自动门禁**。把 `effect/{slug}/{slug}_atlas.json`
##   的烘焙帧，与 `common/DnfRuntimeAssets` 直读 NPK/IMG 解出的帧逐个逐像素比较，
##   输出逐动画差异报告。0 差异 = 两条路画面上是同一份素材（alpha 口径一致）。
##
## 用法（cwd=项目根；引擎用 Godot 4.7）：
##   Godot --headless --path . --script tools/dnf/verify_skill_assets.gd
##       → 校验 config/skill_asset_source.json 里 source=runtime 的全部技能（三角色扫一遍）
##   ... --script tools/dnf/verify_skill_assets.gd -- GhostKnight_male
##       → 只校验该角色下 config 列出的 runtime 技能
##   ... --script tools/dnf/verify_skill_assets.gd -- GhostKnight_male gorecross
##       → 只校验单个技能（即使未列在 config 也可核对）
##
## 退出码：0=全一致；1=存在像素差异 / 运行时缺帧 / 帧数不符（可作 CI / 脚本门禁）。
##
## ⚠️ 前提：`npk_source`（config/skill_asset_source.json）指向的 NPK 副本要存在；
##   project 模式下需 `main/player/{char}/npk/*.NPK`（二进制本地产物，不入库，见 npk/素材来源.md）。
## ⚠️ 只比像素与帧画布坐标（fx_coords 来源）；帧时长/段选取由 _load_effect_frames*.() 的
##   同规则保证，本工具不重复校验。

const PLAYER_ROOT := "res://main/player/"
const CONFIG_PATH := "res://config/skill_asset_source.json"

## 角色目录 → PVF 角色码（决定 NPK 名 `sprite_character_{code}_effect_*.NPK`）。
## 与 BasePlayerCharacter._pvf_char_code() 的 skill_id 第 2 段一致（男鬼 swordman / 女鬼 atswordman / 女枪 atgunner）。
const CHAR_CODES := {
	"GhostKnight_male": "swordman",
	"GhostKnight_female": "atswordman",
	"Gunner_female": "atgunner",
}

## 已知「烘焙侧缺陷」白名单：这些动画的 baked 参考本身是错的（旧 pack_atlas 产物），runtime 才是正确一侧
## → 像素差异只告警、不计失败（**缺帧不计入豁免**：那永远是 runtime 的问题）。键 = "{char}/{slug}/{anim}"。
## 记录（2026-10-03 逐帧排查）：
##   Gunner_female/windmill/windmilldodge* —— 烘焙帧 α255=整帧（把加法光效的黑底写成不透明黑框），
##   runtime 由 RGB 反推 alpha；两侧 RGB 完全一致，只有 alpha 口径不同。
## 注：烘焙 manifest 缺帧画布坐标（x/y 全 0）只影响「坐标差」计数，本就不计失败。
const KNOWN_BAKED_DEFECTS := {
	"Gunner_female/windmill/windmilldodge": "烘焙帧整帧不透明（黑框），runtime 用 RGB 反推 alpha",
	"Gunner_female/windmill/windmilldodgeat": "同上",
}

var _anim_total := 0
var _anim_fail := 0
var _frame_total := 0
var _px_diff_total := 0
var _coord_diff_total := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var targets: Array = []
	if args.size() >= 2:
		targets.append([String(args[0]), String(args[1])])
	elif args.size() == 1:
		for slug: String in _runtime_slugs_for(String(args[0])):
			targets.append([String(args[0]), slug])
	else:
		for cd: String in CHAR_CODES.keys():
			# 只扫有 NPK 副本的角色（project 模式下其余角色 runtime 本就不可用，避免噪音）
			if DnfRuntimeAssets.npk_source() == "project" and not DirAccess.dir_exists_absolute(
					ProjectSettings.globalize_path("%s%s/npk" % [PLAYER_ROOT, cd])):
				print("跳过 %s：无 npk/ 副本目录（runtime 不可用）" % cd)
				continue
			for slug: String in _runtime_slugs_for(cd):
				targets.append([cd, slug])

	print("=== 技能素材对拍 baked vs runtime ===")
	print("目标 %d 个（角色×技能）；npk_source=%s" % [targets.size(), DnfRuntimeAssets.npk_source()])
	for t: Array in targets:
		_verify_skill(String(t[0]), String(t[1]))

	print("\n--- 汇总 ---")
	print("动画 %d（不一致 %d）｜帧 %d｜像素差异合计 %d｜坐标差异帧 %d" % [
		_anim_total, _anim_fail, _frame_total, _px_diff_total, _coord_diff_total])
	_verify_icons()
	_verify_body()
	_verify_audio()
	if _anim_fail > 0 or _px_diff_total > 0:
		print("结果：FAIL")
		quit(1)
	else:
		print("结果：PASS（逐像素一致）")
		quit(0)


## config `skills` 里对**该角色** source=runtime 的 slug 列表（= effect 目录名）。条目声明 `chars` 时需命中。
func _runtime_slugs_for(char_dir: String) -> Array:
	var cfg := _read_json(CONFIG_PATH)
	var listed: Variant = cfg.get("skills", {})
	var out: Array = []
	if listed is Dictionary:
		for k: String in (listed as Dictionary).keys():
			var v: Variant = (listed as Dictionary)[k]
			if _entry_source(v) != "runtime":
				continue
			if v is Dictionary and (v as Dictionary).has("chars"):
				var cs: Variant = (v as Dictionary)["chars"]
				if cs is Array and not (cs as Array).has(char_dir):
					continue
			out.append(k)
	return out


func _entry_source(v: Variant) -> String:
	if v is Dictionary:
		return str((v as Dictionary).get("source", ""))
	if v == null:
		return ""
	return str(v)


func _verify_skill(char_dir: String, slug: String) -> void:
	var manifest_path := "%s%s/effect/%s/%s_atlas.json" % [PLAYER_ROOT, char_dir, slug, slug]
	if not FileAccess.file_exists(manifest_path):
		return  # 该角色没有此技能的烘焙产物 → 静默跳过（默认全扫时会有大量此类组合）
	var manifest := _read_json(manifest_path)
	var anims: Variant = manifest.get("anims", {})
	if not (anims is Dictionary) or (anims as Dictionary).is_empty():
		return
	var code: String = str(CHAR_CODES.get(char_dir, ""))
	var manifest_frames: Array = manifest.get("frames", [])
	var atlas_files: Array = manifest.get("atlas_files", [])
	var extras: Array = DnfRuntimeAssets.extra_npk("", slug)
	var atlas_cache: Dictionary = {}
	# 打印**生效**的 code/slug（`effect_naming` 会把女鬼/女枪的 atswordman/atgunner 改写成 swordman/gunner + at 前缀）
	var naming := DnfRuntimeAssets.effect_naming(char_dir)
	var eff_code := str(naming.get("char_code", code))
	var prefix := str(naming.get("slug_prefix", ""))
	var eff_slug := slug if prefix.is_empty() or slug.begins_with(prefix) else prefix + slug
	print("\n[%s / %s] code=%s→%s slug=%s→%s 动画 %d 帧 %d 额外包 %s" % [
		char_dir, slug, code, eff_code, slug, eff_slug,
		(anims as Dictionary).size(), manifest_frames.size(), str(extras)])
	for anim: String in (anims as Dictionary).keys():
		_verify_anim(char_dir, code, slug, anim, (anims as Dictionary)[anim],
			manifest_frames, atlas_files, extras, atlas_cache)


func _verify_anim(char_dir: String, code: String, slug: String, anim: String, range_d: Variant,
		manifest_frames: Array, atlas_files: Array, extras: Array, atlas_cache: Dictionary) -> void:
	_anim_total += 1
	var start := int((range_d as Dictionary).get("start", 0))
	var count := int((range_d as Dictionary).get("count", 0))
	var rt: Array = DnfRuntimeAssets.img_frames(code, slug, anim, char_dir, extras)
	var n := maxi(count, rt.size())
	var anim_px := 0
	var anim_coord := 0
	var anim_bad := false
	var anim_missing := false
	var defect_key := "%s/%s/%s" % [char_dir, slug, anim]
	var excused := KNOWN_BAKED_DEFECTS.has(defect_key)
	var notes: Array[String] = []
	for i in n:
		var has_b := i < count and start + i < manifest_frames.size()
		var has_r := i < rt.size()
		if not has_b or not has_r:
			anim_bad = true
			anim_missing = true
			notes.append("帧%d 缺%s" % [i, "baked" if not has_b else "runtime"])
			continue
		var bfr: Dictionary = manifest_frames[start + i]
		var rfr: Dictionary = rt[i]
		var bw := int(bfr.get("w", 0))
		var bh := int(bfr.get("h", 0))
		var rw := int(rfr.get("width", 0))
		var rh := int(rfr.get("height", 0))
		var b_ph := bw <= 1 or bh <= 1
		var r_ph := rw <= 1 or rh <= 1
		if b_ph or r_ph:
			# 1×1 占位帧：加载器两侧都跳过，只要"是否占位"一致即可
			if b_ph != r_ph:
				anim_bad = true
				anim_missing = true
				notes.append("帧%d 占位不一致 baked=%s runtime=%s" % [i, str(b_ph), str(r_ph)])
			continue
		_frame_total += 1
		# 帧画布坐标（fx_coords 来源）：baked 取 manifest x,y；runtime 取 IMG 帧 x,y
		if int(bfr.get("x", 0)) != int(rfr.get("x", 0)) or int(bfr.get("y", 0)) != int(rfr.get("y", 0)):
			anim_coord += 1
			_coord_diff_total += 1
		var bimg := _baked_frame_image(atlas_files, atlas_cache, char_dir, slug, bfr)
		var rimg: Image = rfr.get("image") if rfr.get("image") is Image else null
		var cmp := _compare(bimg, rimg)
		if not bool(cmp.get("ok", false)):
			var dpx := int(cmp.get("diff", 0))
			anim_px += dpx
			if not excused:
				_px_diff_total += dpx
			anim_bad = true
			if str(cmp.get("reason", "")).is_empty():
				notes.append("帧%d 差%d(RGB%d/A%d) α255 baked=%d runtime=%d" % [i, dpx,
					int(cmp.get("rgb", 0)), int(cmp.get("a", 0)),
					int(cmp.get("a255_baked", 0)), int(cmp.get("a255_runtime", 0))])
			else:
				notes.append("帧%d %s" % [i, str(cmp.get("reason", ""))])
	if not anim_missing and anim_px > 0 and excused:
		print("  WARN %-28s 帧=%d/%d 与烘焙有别（烘焙侧已知缺陷：%s）像素差=%d 坐标差=%d" % [
			anim, count, rt.size(), str(KNOWN_BAKED_DEFECTS[defect_key]), anim_px, anim_coord])
		return
	var flag := "OK" if not anim_bad else "FAIL"
	if anim_bad or anim_coord > 0:
		print("  %-4s %-28s 帧=%d/%d 像素差=%d 坐标差=%d %s" % [
			flag, anim, count, rt.size(), anim_px, anim_coord,
			("" if notes.is_empty() else ("｜" + "；".join(notes)))])
	if anim_bad:
		_anim_fail += 1


## baked 帧：从图集 PNG 裁出 (ax,ay,w,h)。atlas_cache 按图集序号缓存已加载的整图。
func _baked_frame_image(atlas_files: Array, atlas_cache: Dictionary, char_dir: String, slug: String,
		fr: Dictionary) -> Image:
	var ai := int(fr.get("atlas", 0))
	if ai < 0 or ai >= atlas_files.size():
		return null
	if not atlas_cache.has(ai):
		var p := "%s%s/effect/%s/%s" % [PLAYER_ROOT, char_dir, slug, str(atlas_files[ai])]
		atlas_cache[ai] = Image.load_from_file(ProjectSettings.globalize_path(p))
	var atlas: Image = atlas_cache[ai]
	if atlas == null:
		return null
	var w := int(fr.get("w", 0))
	var h := int(fr.get("h", 0))
	if w <= 0 or h <= 0:
		return null
	return atlas.get_region(Rect2i(int(fr.get("ax", 0)), int(fr.get("ay", 0)), w, h))


## 逐像素比较（RGBA8）。返回 {ok, diff, reason}。
func _compare(a: Image, b: Image) -> Dictionary:
	if a == null or b == null:
		return {"ok": false, "diff": 0, "rgb": 0, "a": 0,
			"reason": "空图(a=%s b=%s)" % [str(a != null), str(b != null)]}
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return {"ok": false, "diff": 0, "rgb": 0, "a": 0, "reason": "尺寸 %dx%d≠%dx%d" % [
			a.get_width(), a.get_height(), b.get_width(), b.get_height()]}
	var ia := a.duplicate() as Image
	var ib := b.duplicate() as Image
	if ia.get_format() != Image.FORMAT_RGBA8:
		ia.convert(Image.FORMAT_RGBA8)
	if ib.get_format() != Image.FORMAT_RGBA8:
		ib.convert(Image.FORMAT_RGBA8)
	var da := ia.get_data()
	var db := ib.get_data()
	var diff := 0
	var rgb_diff := 0
	var a_diff := 0
	var n := 0
	var a255_baked := 0
	var a255_runtime := 0
	var max_delta := 0
	for i in range(0, mini(da.size(), db.size()), 4):
		n += 1
		if da[i + 3] == 255:
			a255_baked += 1
		if db[i + 3] == 255:
			a255_runtime += 1
		for c in 3:
			var d := absi(int(da[i + c]) - int(db[i + c]))
			if d > max_delta:
				max_delta = d
		var px_changed := false
		if da[i] != db[i] or da[i + 1] != db[i + 1] or da[i + 2] != db[i + 2]:
			rgb_diff += 1
			px_changed = true
		if da[i + 3] != db[i + 3]:
			a_diff += 1
			px_changed = true
		if px_changed:
			diff += 1
	return {"ok": diff == 0, "diff": diff, "rgb": rgb_diff, "a": a_diff, "n": n,
		"a255_baked": a255_baked, "a255_runtime": a255_runtime, "max_delta": max_delta, "reason": ""}


## 音效对拍：categories.player_audio=runtime 时，逐文件看烘焙 ogg 能否在 SoundPacks 里找到（同名 .ogg）。
func _verify_audio() -> void:
	print("\n=== 音效对拍 烘焙 ogg ↔ runtime SoundPacks ===")
	for ch: String in CHAR_CODES.keys():
		if DnfRuntimeAssets.category_mode("player_audio", ch) != "runtime":
			print("  %-18s （player_audio 非 runtime，跳过）" % ch)
			continue
		var code := str(CHAR_CODES[ch])
		var n := 0
		var miss := 0
		for sub: String in ["char", "effect", "weapon"]:
			var d := DirAccess.open("%s%s/sound/%s" % [PLAYER_ROOT, ch, sub])
			if d == null:
				continue
			d.list_dir_begin()
			var fn := d.get_next()
			while fn != "":
				if not d.current_is_dir() and fn.ends_with(".ogg"):
					n += 1
					if DnfRuntimeAssets.sound_stream(code, sub, fn, ch, true) == null:
						miss += 1
				fn = d.get_next()
			d.list_dir_end()
		# 通用音（走路/跑步/跳跃/落地）走 sounds_effect.npk
		for cfn: String in ["stonewalk_01.ogg", "pub_run_01.ogg", "pub_landing_01.ogg", "pub_landing_02.ogg"]:
			n += 1
			if DnfRuntimeAssets.common_sound_stream(cfn, ch, true) == null:
				miss += 1
		print("  %-18s 音效 %d（找到 %d｜缺 %d）" % [ch, n, n - miss, miss])
		if miss > 0:
			_anim_fail += 1


## 身体帧对拍：categories.body_frame=runtime 时，逐帧比「runtime sm_body IMG 帧」与「旧烘焙 body_atlas 切片」。
func _verify_body() -> void:
	print("\n=== 身体帧对拍 baked body_atlas ↔ runtime sm_body IMG ===")
	for ch: String in CHAR_CODES.keys():
		if DnfRuntimeAssets.category_mode("body_frame", ch) != "runtime":
			print("  %-18s （body_frame 非 runtime，跳过）" % ch)
			continue
		var man := _read_json("%s%s/equipment/skin/body_atlas.json" % [PLAYER_ROOT, ch])
		var frames: Array = man.get("frames", [])
		if frames.is_empty():
			print("  %-18s 无 body_atlas.json" % ch)
			continue
		var img_path := "character/%s/equipment/avatar/skin/sm_body0000.img" % str(CHAR_CODES.get(ch, ""))
		var rt: Array = DnfRuntimeAssets.img_frames_by_path(img_path, ch)
		if rt.is_empty():
			print("  %-18s runtime 无帧（%s）" % [ch, img_path])
			_anim_fail += 1
			continue
		var atlas: Image = Image.load_from_file(ProjectSettings.globalize_path(
			"%s%s/equipment/skin/body_atlas.png" % [PLAYER_ROOT, ch]))
		var ok := 0
		var bad := 0
		for i in mini(frames.size(), rt.size()):
			var bf: Dictionary = frames[i]
			var w := int(bf.get("w", 0))
			var h := int(bf.get("h", 0))
			var rim: Variant = (rt[i] as Dictionary).get("image")
			if w <= 1 or h <= 1 or not (rim is Image):
				continue
			var bimg: Image = atlas.get_region(Rect2i(int(bf.get("ax", 0)), int(bf.get("ay", 0)), w, h)) if atlas != null else null
			var cmp := _compare(bimg, rim as Image)
			if bool(cmp.get("ok", false)):
				ok += 1
			else:
				bad += 1
		print("  %-18s 帧 %d/%d 一致=%d 差异=%d" % [ch, rt.size(), frames.size(), ok, bad])
		if bad > 0:
			_anim_fail += 1


## 技能图标对拍：categories.skill_icon=runtime 时，逐技能比「runtime IMG 帧」与「烘焙 png（icon_path）」。
## 图标是整帧小图（28×28），能直接逐像素比；runtime 缺帧计入失败（单一事实源：不回落）。
func _verify_icons() -> void:
	print("\n=== 技能图标对拍 baked png ↔ runtime IMG ===")
	for ch: String in CHAR_CODES.keys():
		if DnfRuntimeAssets.category_mode("skill_icon", ch) != "runtime":
			print("  %-18s （skill_icon 非 runtime，跳过）" % ch)
			continue
		var d := _read_json("%s%s/%s_skills.json" % [PLAYER_ROOT, ch, ch])
		if d.is_empty():
			continue
		var n := 0
		var ok := 0
		var miss := 0
		var bad := 0
		for k: String in d.keys():
			var v: Variant = d[k]
			if not (v is Dictionary):
				continue
			var sk: Dictionary = v
			var img_path := str(sk.get("icon_img", ""))
			if img_path.is_empty():
				continue
			n += 1
			var idx := int(sk.get("icon_index", -1))
			var rt: Texture2D = DnfRuntimeAssets.img_frame_texture(img_path, idx, ch)
			if rt == null:
				miss += 1
				continue
			var cp := str(sk.get("icon_path", ""))
			if cp.is_empty():
				ok += 1   # 无烘焙 png（只有 icon_img+index）→ runtime 是唯一来源，不算差异
				continue
			var bp := "res://" + cp
			var baked: Image = Image.load_from_file(ProjectSettings.globalize_path(bp)) if FileAccess.file_exists(bp) else null
			if baked == null:
				ok += 1   # 烘焙 png 未抽取（文件不存在）→ runtime 是唯一来源，不算差异
				continue
			var cmp := _compare(baked, rt.get_image())
			if bool(cmp.get("ok", false)):
				ok += 1
			else:
				bad += 1
				var why := str(cmp.get("reason", ""))
				if why.is_empty():
					why = "差%d(RGB%d/A%d) maxΔ=%d" % [int(cmp.get("diff", 0)), int(cmp.get("rgb", 0)), int(cmp.get("a", 0)), int(cmp.get("max_delta", 0))]
				print("  WARN %s %s icon#%d img=%s 与旧烘焙 png 有别：%s" % [ch, k, idx, img_path, why])
		print("  %-18s 图标 %d（一致 %d｜与旧 png 有别 %d｜runtime 缺 %d）" % [ch, n, ok, bad, miss])
		# 语义：runtime 缺帧＝真缺陷（计失败）；与**旧**烘焙 png 有别＝仅提示（旧 png 已不作为来源）
		if miss > 0:
			_anim_fail += 1


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var t := f.get_as_text()
	if t.begins_with("﻿"):
		t = t.substr(1)
	var d: Variant = JSON.parse_string(t)
	return d if d is Dictionary else {}
