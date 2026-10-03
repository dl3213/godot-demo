@tool
extends SceneTree
## 敌人帧「离线 PNG ↔ runtime 直读」**逐像素对拍**门禁（headless）。
##
## 用途：`categories.enemy_frame` 开 runtime 前/后的自动门禁——把 `main/enemy/Goblin/assets/*/frame_NN.png`
## （离线导出的画布帧）与 `DnfRuntimeAssets` 直读 NPK/IMG 得到的画布帧（含 body+部件合成）逐帧逐像素比较。
##
## 用法：Godot --headless --path . --script tools/dnf/verify_enemy_frames.gd
## 退出码：0=全一致（除 KNOWN_BAKED_DEFECTS 白名单）；1=有差异/缺帧。
##
## ⚠️ IMG 名与部件配方从敌人脚本常量读（单一来源），不在本工具里复制。

const GOBLIN_SCRIPT := "res://main/enemy/Goblin/Goblin.gd"
const THROWER_SCRIPT := "res://main/enemy/Goblin/GoblinThrower.gd"

## 已知「离线侧缺陷」白名单：离线合成图本身缺东西 → 只告警不计失败。
## `GoblinThrower/帧5..16`：离线合成（monster_gear_compose.py）在这 12 帧丢了 `acc2`（背包）——
## asset 侧 IMG 每帧都有 890 个非透明像素；去掉 acc2 后 runtime 合成与离线图**逐像素一致**（0 差）
## ⇒ 差异全部来自离线缺件，runtime 才是客户端口径（body + 全部 equ 部件同序叠加）。
const KNOWN_BAKED_DEFECTS := {
	"GoblinThrower": "离线合成在帧 5..16 丢了 acc2（背包）部件；runtime 按客户端口径叠加全部部件",
}

var _fail := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var gmap: Dictionary = (load(GOBLIN_SCRIPT) as GDScript).get_script_constant_map()
	var tmap: Dictionary = (load(THROWER_SCRIPT) as GDScript).get_script_constant_map()
	var key := str(gmap.get("ENEMY_KEY", "Goblin"))
	print("=== 敌人帧对拍 baked PNG ↔ runtime NPK/IMG ===（enemy_frame=%s / npk_source=%s）" % [
		DnfRuntimeAssets.category_mode("enemy_frame", key), DnfRuntimeAssets.npk_source()])
	var jobs := [
		{
			"name": "Goblin",
			"png": "res://main/enemy/Goblin/assets/goblin/",
			"tex": DnfRuntimeAssets.img_canvas_textures(str(gmap.get("IMG_GOBLIN", "")), key),
		},
		{
			"name": "GoblinThrower",
			"png": "res://main/enemy/Goblin/assets/thrower/",
			"tex": DnfRuntimeAssets.compose_canvas_textures(str(tmap.get("IMG_THROWER_BODY", "")),
				tmap.get("IMG_THROWER_PARTS", []), key),
		},
	]
	for job: Dictionary in jobs:
		_verify(str(job["name"]), str(job["png"]), job["tex"] as Array)
	print("\n结果：%s（失败项 %d）" % ["PASS" if _fail == 0 else "FAIL", _fail])
	quit(1 if _fail > 0 else 0)


func _verify(name: String, png_dir: String, texs: Array) -> void:
	var pngs := _list_pngs(png_dir)
	var diff_frames := 0
	var total := 0
	var note := ""
	if pngs.size() != texs.size():
		_fail += 1
		note = "｜帧数不符"
	for i in mini(pngs.size(), texs.size()):
		var a: Image = Image.load_from_file(ProjectSettings.globalize_path(str(pngs[i])))
		var b: Image = (texs[i] as Texture2D).get_image()
		if a == null or b == null:
			_fail += 1
			note += "｜帧%d 加载失败" % i
			continue
		a.convert(Image.FORMAT_RGBA8)
		b.convert(Image.FORMAT_RGBA8)
		if a.get_width() != b.get_width() or a.get_height() != b.get_height():
			_fail += 1
			note += "｜帧%d 尺寸不符" % i
			continue
		var d := _diff(a, b)
		total += d
		if d > 0:
			diff_frames += 1
	if diff_frames > 0:
		if KNOWN_BAKED_DEFECTS.has(name):
			print("  WARN %-14s 帧 %d：有差 %d 帧｜不同像素 %d（离线侧已知缺陷：%s）" % [
				name, pngs.size(), diff_frames, total, str(KNOWN_BAKED_DEFECTS[name])])
		else:
			_fail += 1
			print("  FAIL %-14s 帧 %d：有差 %d 帧｜不同像素 %d%s" % [name, pngs.size(), diff_frames, total, note])
	else:
		print("  OK   %-14s 帧 %d：逐像素一致%s" % [name, pngs.size(), note])


func _diff(a: Image, b: Image) -> int:
	var da := a.get_data()
	var db := b.get_data()
	var n := 0
	for i in range(0, mini(da.size(), db.size()), 4):
		if da[i] != db[i] or da[i + 1] != db[i + 1] or da[i + 2] != db[i + 2] or da[i + 3] != db[i + 3]:
			n += 1
	return n


func _list_pngs(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if not d.current_is_dir() and f.ends_with(".png"):
			out.append(dir + f)
		f = d.get_next()
	d.list_dir_end()
	out.sort()
	return out
