class_name DnfRuntimeAssets
extends RefCounted

## 技能素材「运行时直读」门面：把幻境客户端的 NPK/IMG/SoundPacks 直接解成 Godot 资源。
##
## 开关配置：`config/skill_asset_source.json`
##   { "client_root": "...", "default": "baked",
##     "skills": { "gorecross": "runtime" } }   # 未列出的技能一律走 baked（离线 atlas）
## 游戏内 F9 可临时强制覆盖（只对列出的技能生效，方便 A/B 对照）。
##
## 只做解码 + 缓存，不做任何渲染决策；SpriteFrames 组装仍在 BasePlayerCharacter 内，
## 保证 runtime 与 baked 两条路产出的对象契约完全一致（fx_coords / 逐帧时长）。
##
## NPK 位置**由配置 `npk_source` 显式决定（单一事实源，2026-10-02 用户要求）**，两处不再互查：
##   · "project"（默认）= 只读本工程副本 `res://main/player/{char_dir}/npk/{file}`（自包含；缺失就是缺失）
##   · "client"           = 只读客户端原目录 `{client_root}/ImagePacks2|SoundPacks/{file}`

const CONFIG_PATH := "res://config/skill_asset_source.json"
const DEFAULT_CLIENT_ROOT := "C:/Workspace/game/86幻境/86幻境客户端"

static var _cfg: Dictionary = {}
static var _cfg_loaded: bool = false
static var _force_mode: String = ""       # ""=按配置；"runtime"/"baked"=强制覆盖已列出的技能

static var _npk_cache: Dictionary = {}     # npk 绝对路径 -> DnfNpkReader
static var _frames_cache: Dictionary = {}  # npk|img名 -> Array（DnfImgDecoder 帧表）
static var _tex_cache: Dictionary = {}     # npk|img名|帧号 -> Texture2D
static var _stream_cache: Dictionary = {}  # npk|ogg名 -> AudioStream

# --- 素材溯源（默认关；开启后记录每次**命中**的 NPK 实际路径，供"要复制哪些包"这类工具用）---
static var track_sources: bool = false
static var _source_hits: Dictionary = {}   # "{char_dir}|{npk路径}" -> true
static var _frames_hit: Dictionary = {}    # frames 缓存键 -> 实际命中的 NPK 路径（缓存命中时也要能溯源）
static var _stream_hit: Dictionary = {}    # 音频缓存键 -> 实际命中的 NPK 路径


## 开始记录命中来源（会清空上次记录）。
static func sources_begin() -> void:
	track_sources = true
	_source_hits.clear()


## 命中来源列表（`"{char_dir}|{npk路径}"`，已排序去重）。
static func sources_list() -> Array:
	var out: Array = _source_hits.keys()
	out.sort()
	return out


static func _note_source(char_dir: String, npk_path: String) -> void:
	if track_sources and not npk_path.is_empty():
		_source_hits["%s|%s" % [char_dir, npk_path]] = true


# ============================================================================
# 配置 / 开关
# ============================================================================

static func config() -> Dictionary:
	if _cfg_loaded:
		return _cfg
	_cfg_loaded = true
	if FileAccess.file_exists(CONFIG_PATH):
		var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
		if f != null:
			var d: Variant = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_cfg = d
	return _cfg


static func client_root() -> String:
	var r := str(config().get("client_root", ""))
	return r if not r.is_empty() else DEFAULT_CLIENT_ROOT


## 配置 `skills` 条目：可以是字符串（"baked"/"runtime"），也可以是对象
## `{"source":"runtime","npk":["额外包.NPK",…]}`（跨包复用素材时用）。
static func _listed_entry(listed: Dictionary, skill_key: String, slug: String) -> Variant:
	if listed.has(skill_key):
		return listed[skill_key]
	if not slug.is_empty() and listed.has(slug):
		return listed[slug]
	return null


static func _entry_source(v: Variant) -> String:
	if v is Dictionary:
		return str((v as Dictionary).get("source", ""))
	if v == null:
		return ""
	return str(v)


## 该技能用哪种素材来源。未在配置 `skills` 里列出 → 一律 default（不参与 F9 切换）。
## char_dir 非空且条目声明了 `chars` 时：不在名单里的角色**不算已列出** → 走 default（baked）。
## 用于「同一 slug 只有某个角色才有该技能的 runtime NPK」的情形（如男鬼 7 技能 vs 女鬼/女枪同名 slug）。
static func mode_for(skill_key: String, slug: String = "", char_dir: String = "") -> String:
	var cfg := config()
	var entry: Variant = _listed_entry(cfg.get("skills", {}), skill_key, slug)
	if entry is Dictionary and (entry as Dictionary).has("chars"):
		var cs: Variant = (entry as Dictionary)["chars"]
		if cs is Array and not (cs as Array).has(char_dir):
			return str(cfg.get("default", "baked"))
	var m := _entry_source(entry)
	if m.is_empty():
		return str(cfg.get("default", "baked"))
	if not _force_mode.is_empty():
		return _force_mode
	return m


## 该技能声明的**额外 NPK 包**（文件名列表）：用于素材跨包复用的情形
## （如拔刀斩的 chargedodge1 在 momentaryslashex.NPK、里·鬼剑术的
## do_jumpchainattack_* 在 jumpattackmulti.NPK）。
static func extra_npk(skill_key: String, slug: String = "") -> Array:
	var v: Variant = _listed_entry(config().get("skills", {}), skill_key, slug)
	if v is Dictionary:
		var a: Variant = (v as Dictionary).get("npk", [])
		if a is Array:
			return a
	return []


## F9 循环：按配置 → runtime → baked → 按配置。返回当前状态的可读描述。
static func toggle_force() -> String:
	var order := ["", "runtime", "baked"]
	_force_mode = order[(order.find(_force_mode) + 1) % order.size()]
	return _force_mode if not _force_mode.is_empty() else "(按配置)"


static func force_mode() -> String:
	return _force_mode


# ============================================================================
# NPK / IMG
# ============================================================================

static func npk(path: String) -> DnfNpkReader:
	if _npk_cache.has(path):
		return _npk_cache[path] as DnfNpkReader
	var r := DnfNpkReader.open(path)
	_npk_cache[path] = r
	return r


## NPK 位置：由配置 `npk_source` 唯一决定（见文件头）。返回的路径**不保证存在**——
## 交给 `npk()` 去开，开不到就是 null（调用方按"该素材缺失"处理，不做跨源回退）。
static func npk_source() -> String:
	return "client" if str(config().get("npk_source", "project")) == "client" else "project"


static func _resolve_npk(char_dir: String, file_name: String, client_subdir: String) -> String:
	if npk_source() == "client":
		return "%s/%s/%s" % [client_root(), client_subdir, file_name]
	var root := npk_root(char_dir)
	return "%s/%s" % [root, file_name] if not root.is_empty() else ""


## project 模式下某"素材实体"的 NPK 根目录：默认 `res://main/player/{key}/npk`，
## 非玩家实体（如 `main/enemy/Goblin`）用 config `npk_roots` 显式声明。
static func npk_root(key: String) -> String:
	if key.is_empty():
		return ""
	var roots: Variant = config().get("npk_roots", {})
	if roots is Dictionary and (roots as Dictionary).has(key):
		return str((roots as Dictionary)[key])
	return "res://main/player/%s/npk" % key


## 特效素材的命名变体（女鬼/女枪的 `at` 变体）：config `effect_naming`，键 = 角色目录名。
## 返回 `{char_code, slug_prefix}`；未声明返回 {}。见配置 `_comment5`。
static func effect_naming(char_dir: String) -> Dictionary:
	if char_dir.is_empty():
		return {}
	var v: Variant = config().get("effect_naming", {})
	if v is Dictionary and (v as Dictionary).has(char_dir):
		var e: Variant = (v as Dictionary)[char_dir]
		if e is Dictionary:
			return e as Dictionary
	return {}


## 技能特效某条动画（= 一个 IMG）的帧表。缺失/解码失败返回空数组。
## 查找顺序：① 同名包 `{slug}.NPK` ② 同名前缀变体（_finish/_light/ex）
## ③ 技能声明的额外包 extra_npks（跨包复用）④ 通用包 `sprite_character_{code}_effect.NPK`
## IMG 名：先精确 `effect/{slug}/{anim}.img`，再扁平 `effect/{anim}.img`，最后按 `/{anim}.img` 后缀兜底。
## char_dir 声明的 `effect_naming` 会**覆盖** code 与 slug 前缀（女鬼/女枪：目录仍是基础职业 `swordman`/`gunner`，
## slug 带 `at` 前缀 —— 实测 `sprite_character_swordman_effect_atliftslash.NPK`、
## `sprite_character_gunner_effect_atnapalmbomb.NPK`），故调用方仍传 PVF 码（atswordman/atgunner）即可。
static func img_frames(char_code: String, slug: String, anim_name: String, char_dir: String = "",
		extra_npks: Array = []) -> Array:
	var naming := effect_naming(char_dir)
	var code := str(naming.get("char_code", char_code))
	var prefix := str(naming.get("slug_prefix", ""))
	var eff_slug := slug if prefix.is_empty() or slug.begins_with(prefix) else prefix + slug
	var key := "%s|%s|%s|%s|%s" % [char_dir, code, eff_slug, anim_name, str(extra_npks)]
	if _frames_cache.has(key):
		return _frames_cache[key]
	var files: Array = [
		"sprite_character_%s_effect_%s.NPK" % [code, eff_slug],
		"sprite_character_%s_effect_%s_finish.NPK" % [code, eff_slug],
		"sprite_character_%s_effect_%s_light.NPK" % [code, eff_slug],
		"sprite_character_%s_effect_%sex.NPK" % [code, eff_slug],
	]
	for e: Variant in extra_npks:
		files.append(str(e))
	files.append("sprite_character_%s_effect.NPK" % code)
	var names: Array = [
		"sprite/character/%s/effect/%s/%s.img" % [code, eff_slug, anim_name],
		"sprite/character/%s/effect/%s.img" % [code, anim_name],
	]
	var out: Array = []
	for fn: String in files:
		var reader := npk(_resolve_npk(char_dir, fn, "ImagePacks2"))
		if reader == null:
			continue
		var hit := ""
		for nm: String in names:
			if reader.has(nm):
				hit = nm
				break
		if hit.is_empty():
			hit = reader.find_by_suffix("/" + anim_name + ".img")
		if hit.is_empty():
			continue
		var data := reader.read_bytes(hit)
		if not data.is_empty():
			out = DnfImgDecoder.decode(data).get("frames", [])
		if not out.is_empty():
			_note_source(char_dir, _resolve_npk(char_dir, fn, "ImagePacks2"))
			break
	if out.is_empty():
		push_warning("运行时直读失败：%s / %s（code=%s 已试 %d 个包）" % [slug, anim_name, code, files.size()])
	_frames_cache[key] = out
	return out


static func frame_texture(char_code: String, slug: String, anim_name: String, frame_index: int,
		char_dir: String = "", extra_npks: Array = []) -> Texture2D:
	var key := "%s|%s|%s|%s|%d|%s" % [char_dir, char_code, slug, anim_name, frame_index, str(extra_npks)]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var frames := img_frames(char_code, slug, anim_name, char_dir, extra_npks)
	var tex: Texture2D = null
	if frame_index >= 0 and frame_index < frames.size():
		var img: Variant = (frames[frame_index] as Dictionary).get("image")
		if img is Image:
			tex = ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


# ============================================================================
# 通用 IMG 直读（任意 IMG 逻辑路径 → NPK → 帧纹理）
# ============================================================================

const IMAGE_PACKS_DIR := "ImagePacks2"

static var _dir_lower_cache: Dictionary = {}   # 目录(res:// 或绝对路径) -> {小写文件名: 实际文件名}


# ============================================================================
# 命名规则（**单一来源**：运行时代码与 tools/dnf/smoke_runtime_assets.gd 门禁共用，禁止各写一份）
# ============================================================================

## 音效包的**角色码**——⚠️ 与 PVF 码是两套东西（客户端没有 sounds_char_atswordman*.npk）。2026-10-03 实测。
const SOUND_CHAR_CODE := {
	"GhostKnight_male": "swordman",
	"GhostKnight_female": "swordman_f",
	"Gunner_female": "gunner_f",
}

## 默认皮肤的身体 IMG 逻辑路径（2026-10-03 扫遍 skin NPK 实测：男鬼 sm_ / 女鬼·女枪 at 树 + sg_/gg_）。
const BODY_IMG := {
	"GhostKnight_male": "character/swordman/equipment/avatar/skin/sm_body0000.img",
	"GhostKnight_female": "character/swordman/atequipment/avatar/skin/sg_body0000.img",
	"Gunner_female": "character/gunner/atequipment/avatar/skin/gg_body0000.img",
}

## equip_layer=runtime 覆盖的部位（avatar 类）。武器/转职的 IMG 名不等于 item id → 需先补 `img` 字段。
const RUNTIME_EQUIP_PARTS := ["belt", "cap", "coat", "face", "hair", "neck", "pants", "shoes", "skin"]


## 基础职业目录名（swordman/gunner）：女鬼/女枪的**精灵目录**仍是基础职业（= `effect_naming.char_code`）。
## 与 BasePlayerCharacter._pvf_char_code() 的「无技能上下文」分支等价。
static func base_job_dir(char_dir: String) -> String:
	return str(effect_naming(char_dir).get("char_code", ""))


static func sound_char_code(char_dir: String) -> String:
	return str(SOUND_CHAR_CODE.get(char_dir, ""))


static func body_img_path(char_dir: String) -> String:
	return str(BODY_IMG.get(char_dir, ""))


## equ_path → 该层 IMG 的逻辑路径（`equipment/character/{job}/{sub...}/x.equ` → `sprite/...`）。
## avatar 部位：`{id}{layer}.img`；`at_avatar` 树 → 精灵目录 `atequipment/avatar`；转职：IMG basename = layer key。
static func equip_layer_img(part_name: String, equ_path: String, item_id: String, layer: String,
		pvf_code: String) -> String:
	if part_name == "growtype":
		return "sprite/character/%s/equipment/growtype/%s.img" % [pvf_code, layer]
	var p := equ_path.replace("\\", "/")
	var ci := p.find("character/")
	if ci < 0 or item_id.is_empty():
		return ""
	var segs := p.substr(ci).split("/")   # character / {job} / {sub...} / x.equ
	if segs.size() < 4:
		return ""
	var rest := "/".join(segs.slice(2, segs.size() - 1))
	var type_dir := "equipment"
	if rest.begins_with("at_avatar"):
		type_dir = "atequipment"
		rest = rest.substr(3)   # 去掉 "at_" → avatar/...
	return "sprite/%s/%s/%s/%s/%s%s.img" % [segs[0], segs[1], type_dir, rest, item_id, layer]


## 女枪子弹/弹壳素材候选 IMG（按序试）：分散在三处子目录（2026-10-03 实测）。
static func bullet_img_candidates(char_dir: String, anim: String) -> Array:
	var code := str(effect_naming(char_dir).get("char_code", "gunner"))
	return [
		"sprite/character/%s/effect/bullet/%s.img" % [code, anim],
		"sprite/character/%s/effect/shooteffect/%s.img" % [code, anim],
		"sprite/character/%s/effect/%s.img" % [code, anim],
	]


## IMG 逻辑路径 → 所在 NPK 文件名。DNF 规则：NPK 名 = "sprite_" + IMG 目录（'/'→'_'）+ ".NPK"。
## 实测：sprite/character/swordman/effect/skillicon.img → sprite_character_swordman_effect.NPK；
## sprite/character/latentabilityicon.img → sprite_character.NPK。
static func npk_name_for_img(img_path: String) -> String:
	var p := img_path.replace("\\", "/").strip_edges()
	while p.begins_with("/"):
		p = p.substr(1)
	# NPK 内部名带 `sprite/` 前缀（如 sprite/character/...），NPK 文件名本身已含 "sprite_"，
	# 故先剥掉逻辑前缀，避免拼成 sprite_sprite_...（2026-10-03 修）
	if p.begins_with("sprite/"):
		p = p.substr(7)
	var dir := p.get_base_dir()
	if dir.is_empty():
		return ""
	return "sprite_" + dir.replace("/", "_") + ".NPK"


## 目录内容的小写索引（大小写不敏感查找用；.NPK/.npk 在客户端里混用）。
static func _dir_lower(dir: String) -> Dictionary:
	if _dir_lower_cache.has(dir):
		return _dir_lower_cache[dir]
	var m: Dictionary = {}
	var d := DirAccess.open(dir)
	if d != null:
		d.list_dir_begin()
		var n := d.get_next()
		while n != "":
			if not d.current_is_dir():
				m[n.to_lower()] = n
			n = d.get_next()
		d.list_dir_end()
	_dir_lower_cache[dir] = m
	return m


## IMG 逻辑路径 → 所在 NPK 的实际路径（找不到返回 ""；按 npk_source 单一来源，不跨源回退）。
static func img_npk_path(img_path: String, char_dir: String = "") -> String:
	var npk_name := npk_name_for_img(img_path)
	if npk_name.is_empty():
		return ""
	if npk_source() == "client":
		var dir_abs := "%s/%s" % [client_root(), IMAGE_PACKS_DIR]
		var hit := str(_dir_lower(dir_abs).get(npk_name.to_lower(), ""))
		return "%s/%s" % [dir_abs, hit] if not hit.is_empty() else ""
	if char_dir.is_empty():
		return ""
	var proj := npk_root(char_dir)
	var hit2 := str(_dir_lower(proj).get(npk_name.to_lower(), ""))
	return "%s/%s" % [proj, hit2] if not hit2.is_empty() else ""


## 任意 IMG 逻辑路径的某帧纹理（runtime 直读的通用入口；缓存）。char_dir 供 npk_source=project 定位副本。
static func img_frame_texture(img_path: String, frame_index: int, char_dir: String = "") -> Texture2D:
	var key := "img|%s|%d|%s|%s" % [img_path, frame_index, char_dir, npk_source()]
	if _tex_cache.has(key):
		img_frames_by_path(img_path, char_dir)   # 走一次帧查询以记录溯源（结果走缓存，开销可忽略）
		return _tex_cache[key]
	var tex: Texture2D = null
	var frames := img_frames_by_path(img_path, char_dir)
	if frame_index >= 0 and frame_index < frames.size():
		var im: Variant = (frames[frame_index] as Dictionary).get("image")
		if im is Image:
			tex = ImageTexture.create_from_image(im)
	if tex == null:
		push_warning("通用 IMG 直读失败：%s #%d（规范包=%s｜追加包 %d 个）" % [
			img_path, frame_index, img_npk_path(img_path, char_dir), img_packs(char_dir).size()])
	_tex_cache[key] = tex
	return tex


## 追加查找包（mod 覆盖包）名单：config `img_packs`，键 = 角色目录名（`"*"` 为全局）。
## 语义 = **只补缺**：规范包命中即返回，追加包永远不会覆盖已命中的结果
## （保证男鬼等已逐像素验证过的解析结果不受影响）。
## 用途：客户端把某些完整素材放在 mod 包里（如女鬼技能图标 `! 女鬼技能图标.NPK`），
## 规范包名对应的 NPK 存在但缺该 IMG。
static func img_packs(char_dir: String = "") -> Array:
	var v: Variant = config().get("img_packs", {})
	if not (v is Dictionary):
		return []
	var out: Array = []
	for key: String in ["*", char_dir]:
		if key.is_empty():
			continue
		var a: Variant = (v as Dictionary).get(key, [])
		if a is Array:
			for e: Variant in a:
				var s := str(e)
				if not s.is_empty() and not out.has(s):
					out.append(s)
	return out


## 追加包（mod 包）→ 实际 NPK 路径（大小写不敏感；按 npk_source 单一来源，找不到返回 ""）。
static func _extra_pack_path(pack_name: String, char_dir: String) -> String:
	if npk_source() == "client":
		var dir_abs := "%s/%s" % [client_root(), IMAGE_PACKS_DIR]
		var hit := str(_dir_lower(dir_abs).get(pack_name.to_lower(), ""))
		return "%s/%s" % [dir_abs, hit] if not hit.is_empty() else ""
	if char_dir.is_empty():
		return ""
	var proj := npk_root(char_dir)
	var hit2 := str(_dir_lower(proj).get(pack_name.to_lower(), ""))
	return "%s/%s" % [proj, hit2] if not hit2.is_empty() else ""


## 单个 NPK 内解一张 IMG 的帧表：先按逻辑路径精确名，再按 `/文件名` 后缀兜底。
## （NPK 内部名带 `sprite/` 前缀，而逻辑路径常不带 → 后缀兜底是命中的常规路径。）
static func _decode_img_at(npk_path: String, name: String) -> Array:
	var reader := npk(npk_path)
	if reader == null:
		return []
	var bytes := reader.read_bytes(name)
	if bytes.is_empty():
		var alt := reader.find_by_suffix("/" + name.get_file())
		if not alt.is_empty():
			bytes = reader.read_bytes(alt)
	if bytes.is_empty():
		return []
	return DnfImgDecoder.decode(bytes).get("frames", [])


# ============================================================================
# 画布帧 / 部件合成帧（怪物帧表用：旧 PNG 是 200×200「画布」口径，不是裁切帧）
# ============================================================================

static var _canvas_cache: Dictionary = {}   # key -> Array[Texture2D]


## IMG 的每帧贴回它自己的 `canvas_w×canvas_h` 画布 → 纹理表（索引 = 帧号）。
## ⚠️ 与 `img_frames_by_path` 的区别：那里返回**裁切帧 + x/y 元数据**（特效走坐标摆放）；
## 这里返回**整画布图**——怪物/怪物的部件帧表口径（旧 PNG 导出即此口径，逐像素一致）。
static func img_canvas_textures(img_path: String, key: String = "", use_cache: bool = true) -> Array:
	var ckey := "canvas|%s|%s|%s" % [img_path, key, npk_source()]
	if use_cache and _canvas_cache.has(ckey):
		return _canvas_cache[ckey]
	var out: Array = []
	for fr: Variant in img_frames_by_path(img_path, key, use_cache):
		var t := _canvas_texture(fr as Dictionary)
		if t != null:
			out.append(t)
	if use_cache:
		_canvas_cache[ckey] = out
	return out


## body + 部件逐帧合成（DNF 怪物 equ 机制）：每帧先取 body 画布，再把各部件同序帧 alpha 叠加。
## 跳过规则与离线工具 `tools/dnf/monster_gear_compose.py` 一致：部件该帧非透明像素 < 10 视为空帧。
## 缓存按整组键（跨实例共享，只算一次）。
static func compose_canvas_textures(body_img: String, part_imgs: Array, key: String = "",
		use_cache: bool = true) -> Array:
	var ckey := "compose|%s|%s|%s|%s" % [body_img, str(part_imgs), key, npk_source()]
	if use_cache and _canvas_cache.has(ckey):
		return _canvas_cache[ckey]
	var body: Array = img_frames_by_path(body_img, key, use_cache)
	var parts: Array = []
	for p: Variant in part_imgs:
		parts.append(img_frames_by_path(str(p), key, use_cache))
	var out: Array = []
	for i in body.size():
		var canvas := _canvas_image(body[i] as Dictionary)
		if canvas == null:
			continue
		for pf: Array in parts:
			if i >= pf.size():
				continue
			var part := _canvas_image(pf[i] as Dictionary)
			if part == null or _opaque_pixels(part) < 10:
				continue
			canvas.blend_rect(part, Rect2i(0, 0, part.get_width(), part.get_height()), Vector2i.ZERO)
		out.append(ImageTexture.create_from_image(canvas))
	if use_cache:
		_canvas_cache[ckey] = out
	return out


static func _canvas_texture(fr: Dictionary) -> Texture2D:
	var im := _canvas_image(fr)
	return ImageTexture.create_from_image(im) if im != null else null


## 把裁切帧贴回 canvas 尺寸（画布外越界部分由 blit 自动裁掉）。
static func _canvas_image(fr: Dictionary) -> Image:
	var src: Variant = fr.get("image")
	if not (src is Image):
		return null
	var cw := int(fr.get("canvas_w", 0))
	var ch := int(fr.get("canvas_h", 0))
	var s: Image = src
	if cw <= 0 or ch <= 0:
		return s
	var c := Image.create(cw, ch, false, Image.FORMAT_RGBA8)
	c.fill(Color(0, 0, 0, 0))
	var tmp := Image.new()
	tmp.copy_from(s)
	tmp.convert(Image.FORMAT_RGBA8)
	c.blit_rect(tmp, Rect2i(0, 0, tmp.get_width(), tmp.get_height()),
		Vector2i(int(fr.get("x", 0)), int(fr.get("y", 0))))
	return c


static func _opaque_pixels(im: Image) -> int:
	var n := 0
	for y in im.get_height():
		for x in im.get_width():
			if im.get_pixel(x, y).a > 0.03:
				n += 1
	return n


## 任意 IMG 逻辑路径 → 解码帧表（与 `img_frames` 同构；按「候选包列表|路径」缓存，整张只解一次）。
## 查找顺序：① 规范包（`npk_name_for_img` 推出）② config `img_packs` 追加包（逐个试，第一个有该 IMG 的胜出）。
## use_cache=false：不写缓存（大 IMG / 用完即弃场景，如装备层——避免几十层 242 帧常驻内存）。
static func img_frames_by_path(img_path: String, char_dir: String = "", use_cache: bool = true) -> Array:
	var name := img_path.replace("\\", "/")
	while name.begins_with("/"):
		name = name.substr(1)
	var candidates: Array = []
	var canonical := img_npk_path(img_path, char_dir)
	if not canonical.is_empty():
		candidates.append(canonical)
	for p: String in img_packs(char_dir):
		var pp := _extra_pack_path(p, char_dir)
		if not pp.is_empty() and not candidates.has(pp):
			candidates.append(pp)
	if candidates.is_empty():
		return []
	var fkey := "imgf|%s|%s" % [str(candidates), name]
	if use_cache and _frames_cache.has(fkey):
		_note_source(char_dir, str(_frames_hit.get(fkey, "")))
		return _frames_cache[fkey]
	var frames: Array = []
	for cand: String in candidates:
		frames = _decode_img_at(cand, name)
		if not frames.is_empty():
			_frames_hit[fkey] = cand
			_note_source(char_dir, cand)
			break
	if use_cache:
		_frames_cache[fkey] = frames
	return frames


## 类别级来源开关（config 的 `categories`；未列出的类别走 default_mode）。与 `skills` 逐技能开关并列。
## 条目可写字符串（全局，如 `"skill_icon": "runtime"`）或对象（按角色，如
## `"skill_icon": {"GhostKnight_male": "runtime"}`；未列出的角色走 default_mode）。
static func category_mode(name: String, char_dir: String = "", default_mode: String = "baked") -> String:
	var cats: Variant = config().get("categories", {})
	if cats is Dictionary and (cats as Dictionary).has(name):
		var v: Variant = (cats as Dictionary)[name]
		if v is Dictionary:
			if not char_dir.is_empty() and (v as Dictionary).has(char_dir):
				return str((v as Dictionary)[char_dir])
			return default_mode
		return str(v)
	return default_mode


# ============================================================================
# SoundPacks
# ============================================================================

## category: "char"（喊声）/ "effect"（技能音）/ "weapon"（武器命中）。
## 内部名形如 `sounds/char/swordman/effect/gorecross_atk3.ogg`，按文件名后缀查找。
## ⚠️ 音效包的**角色码是第三套命名**（≠ PVF 码）：女枪只有基础码包 `sounds_char_gunner_weapon.npk`
## （客户端**没有** `sounds_char_gunner_f_weapon.npk`，2026-10-03 冒烟门禁实测）→ `weapon` 类在角色码包
## 未命中时**再试基础职业码包**（`base_job_dir`）。这是同一来源内的**查找顺序**，不是跨来源回退：
## 女鬼两个包都在（`swordman_f_weapon` 命中即返回），男鬼角色码本来就是基础码（无变化）。
## quiet=true 时不打 warning（供 sound_stream_any 逐包试探用）。
static func sound_stream(char_code: String, category: String, file_name: String, char_dir: String = "",
		quiet: bool = false) -> AudioStream:
	var suffix := "_%s.npk" % category if category != "char" else ".npk"
	var codes: Array = [char_code]
	if category == "weapon":
		var base := base_job_dir(char_dir)
		if not base.is_empty() and base != char_code:
			codes.append(base)
	var key := "%s|%s|%s|%s" % [char_code, category, file_name, char_dir]
	if _stream_cache.has(key):
		_note_source(char_dir, str(_stream_hit.get(key, "")))
		return _stream_cache[key]
	var stream: AudioStream = null
	for code: String in codes:
		var npk_path := _resolve_npk(char_dir, "sounds_char_%s%s" % [code, suffix], "SoundPacks")
		var reader := npk(npk_path)
		if reader == null:
			continue
		var name := reader.find_by_suffix("/" + file_name)
		if name.is_empty():
			name = reader.find_by_suffix(file_name)
		if name.is_empty():
			continue
		var bytes := reader.read_bytes(name)
		if bytes.is_empty():
			continue
		stream = AudioStreamOggVorbis.load_from_buffer(bytes)
		if stream != null:
			_stream_hit[key] = npk_path
			_note_source(char_dir, npk_path)
			break
	if stream == null and not quiet:
		push_warning("运行时音效直读失败：sounds_char_%s%s / %s" % [char_code, suffix, file_name])
	_stream_cache[key] = stream
	return stream


## 只知道 ogg 文件名、不确定归属哪个包时用：按 weapon → effect → char 依次找。
## ⚠️ 这是**查找顺序**不是回退链——只有全部包都没有才算失败（单一事实源：音效只认 SoundPacks NPK）。
static func sound_stream_any(char_code: String, file_name: String, char_dir: String = "") -> AudioStream:
	var cats: Array = ["weapon", "effect", "char"]
	for i in cats.size():
		var s := sound_stream(char_code, str(cats[i]), file_name, char_dir, i < cats.size() - 1)
		if s != null:
			return s
	return null


## 通用音效包 `sounds_effect.npk`（走路/跑步/跳跃/落地等**共用音**，非角色专属）。char_dir 供 project 源定位副本。
static func common_sound_stream(file_name: String, char_dir: String = "", quiet: bool = false) -> AudioStream:
	var npk_path := _resolve_npk(char_dir, "sounds_effect.npk", "SoundPacks")
	var key := npk_path + "|" + file_name
	if _stream_cache.has(key):
		_note_source(char_dir, str(_stream_hit.get(key, "")))
		return _stream_cache[key]
	var stream: AudioStream = null
	var reader := npk(npk_path)
	if reader != null:
		var name := reader.find_by_suffix("/" + file_name)
		if name.is_empty():
			name = reader.find_by_suffix(file_name)
		if not name.is_empty():
			var bytes := reader.read_bytes(name)
			if not bytes.is_empty():
				stream = AudioStreamOggVorbis.load_from_buffer(bytes)
				if stream != null:
					_stream_hit[key] = npk_path
					_note_source(char_dir, npk_path)
	if stream == null and not quiet:
		push_warning("通用音效直读失败：%s / %s" % [npk_path.get_file(), file_name])
	_stream_cache[key] = stream
	return stream


## 清空全部缓存（调试/换角色时用）。
static func clear_cache() -> void:
	_npk_cache.clear()
	_frames_cache.clear()
	_tex_cache.clear()
	_stream_cache.clear()
	_dir_lower_cache.clear()
	_frames_hit.clear()
	_stream_hit.clear()
	_canvas_cache.clear()


## 缓存占用报告（调试用；字节数为估算：解码帧按 RGBA8 W×H×4 累加，不含引擎对象开销）。
static func cache_stats() -> Dictionary:
	var npk_entries := 0
	for r: Variant in _npk_cache.values():
		if r is DnfNpkReader:
			npk_entries += (r as DnfNpkReader).count
	var frames_n := 0
	var frames_bytes := 0
	for arr: Variant in _frames_cache.values():
		if not (arr is Array):
			continue
		frames_n += (arr as Array).size()
		for fr: Variant in (arr as Array):
			var im: Variant = (fr as Dictionary).get("image") if fr is Dictionary else null
			if im is Image:
				frames_bytes += (im as Image).get_width() * (im as Image).get_height() * 4
	return {
		"npk_readers": _npk_cache.size(),
		"npk_entries": npk_entries,
		"frames_cache": _frames_cache.size(),
		"frames": frames_n,
		"frames_mb": snappedf(frames_bytes / 1048576.0, 0.1),
		"tex_cache": _tex_cache.size(),
		"streams": _stream_cache.size(),
	}


## 缓存占用报告的可读字符串（游戏内 F10 打印）。
static func cache_stats_text() -> String:
	var s := cache_stats()
	return "DnfRuntimeAssets 缓存：NPK读取器 %d（条目 %d）｜解码帧缓存 %d 组/%d 帧 ≈ %s MB｜纹理 %d｜音频流 %d" % [
		int(s["npk_readers"]), int(s["npk_entries"]), int(s["frames_cache"]), int(s["frames"]),
		str(s["frames_mb"]), int(s["tex_cache"]), int(s["streams"])]
