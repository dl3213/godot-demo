@tool
extends SceneTree
## 运行时素材**冒烟门禁**（headless，不依赖归档的烘焙产物）。
##
## 与 `verify_skill_assets.gd` 的分工：
##   · verify_* ＝**逐像素等价**（baked ↔ runtime），需要先还原归档的烘焙产物；
##   · 本工具   ＝**能不能解出来**，只读客户端 NPK/SoundPacks，随时可跑。
## 用途：防「素材移出后漏改某条支路」这类回归 —— 2026-10-03 女枪子弹那条支路就是靠实机报错才发现的。
##
## 覆盖（逐角色，按 `config/skill_asset_source.json` 的开关**只查 enabled 的项**）：
##   skill_icon（图标）｜skills（特效动画，含 segment_effects_by_weapon）｜body_frame（身体帧）
##   equip_layer（装备/时装/武器/转职层）｜equip_icon（装备图标）｜bullet_atlas（女枪子弹/弹壳）｜player_audio（音效）
##
## 命名规则**不在此复制**：全部走 `common/DnfRuntimeAssets.gd` 的静态入口（equip_layer_img / body_img_path /
## bullet_img_candidates / sound_char_code / base_job_dir…），保证「门禁通过」＝「运行时这条路一致」。
##
## 用法（cwd=项目根）：
##   Godot --headless --path . --script tools/dnf/smoke_runtime_assets.gd            # 三角色全扫
##   Godot --headless --path . --script tools/dnf/smoke_runtime_assets.gd -- Gunner_female
##   Godot --headless --path . --script tools/dnf/smoke_runtime_assets.gd -- --sources  # 额外列出**命中的 NPK 包**
##     （= 该角色 runtime 真正读到的包清单；用于把包复制进 `main/player/{char}/npk/` 切 `npk_source=project`）
## 退出码：0=全部命中；1=有缺项（缺帧/缺图标/缺音/缺包）。

const PLAYER_ROOT := "res://main/player/"
const CHARS := ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]
const DNF_AUDIO_MAP := "res://config/dnf_audio_map.json"
const BASE_PC_SCRIPT := "res://main/player/BasePlayerCharacter.gd"

## 已知「0 帧但非缺陷」的层（遮罩层等）：键 = "<char>/<part>/<layer>"。
const KNOWN_EMPTY_LAYERS := {
	"GhostKnight_female/weapon/x": "遮罩层（x 层），本身无实帧——2026-10-03 记录，非缺陷",
}

## 已知「拿不到图标」的库条目：图标 IMG 指向别的角色/别的包（本客户端没有该包），
## 属**数据/来源缺口**，不是本轮 runtime 回归 → 只告警。键 = "<char>/<part>/<id>"。
const KNOWN_MISSING_ICONS := {
	"GhostKnight_female/skin/sg_body3009": "icon_img=character/atswordman/…（本客户端无 atswordman 包）",
	"GhostKnight_female/skin/sg_body3013": "icon_img=character/shizuku/…（别的角色包）",
	"Gunner_female/skin/gg_body3112": "icon_img=character/shizuku/skin2/…（别的角色包）",
}

var _fail := 0
var _warn := 0
var _known_native_missing := 0
var _audio_events: Dictionary = {}

## 当前神迹原包的帧数也只有5/8，原ANI引用越界；记录源缺，不能补近似帧。
const KNOWN_MISSING_NATIVE_FRAMES := {
	"GhostKnight_male|sprite/character/swordman/effect/rage/cast.img|5": "当前源rage/cast.img仅5帧，源ANI索引5越界",
	"GhostKnight_male|sprite/character/swordman/effect/rage/attack01.img|8": "当前源rage/attack01.img仅8帧，源ANI索引8越界",
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var sources_mode := false
	var char_args: Array = []
	for a: Variant in args:
		var s := String(a)
		if s == "--sources":
			sources_mode = true
		else:
			char_args.append(s)
	var chars: Array = char_args if not char_args.is_empty() else CHARS
	if sources_mode:
		DnfRuntimeAssets.sources_begin()
	print("=== 运行时素材冒烟门禁（不依赖归档）| npk_source=%s ===" % DnfRuntimeAssets.npk_source())
	if DnfRuntimeAssets.npk_source() == "client":
		print("client_root=%s（存在=%s）" % [
			DnfRuntimeAssets.client_root(), str(DirAccess.dir_exists_absolute(DnfRuntimeAssets.client_root()))])
	for ch: String in chars:
		print("\n--- %s ---" % ch)
		_smoke_icons(ch)
		_smoke_skills(ch)
		_smoke_body(ch)
		_smoke_equip_layers(ch)
		_smoke_equip_icons(ch)
		_smoke_bullets(ch)
		_smoke_audio(ch)
	_smoke_enemy_frames()
	print("\n--- 汇总 ---")
	print("未声明缺项 %d｜清单已声明的原生资源缺项 %d｜其他已知例外 %d" % [_fail, _known_native_missing, _warn])
	if sources_mode:
		_print_sources(chars)
	if _known_native_missing > 0:
		print("结果：%s（另有已声明缺项，素材不完整；未使用其他客户端替代）" % ("PASS 无新增缺项" if _fail == 0 else "FAIL"))
	else:
		print("结果：%s" % ("PASS（全部命中）" if _fail == 0 else "FAIL"))
	quit(1 if _fail > 0 else 0)


## 打印本次运行**命中的 NPK 实际路径**（按角色分组）→ 复制这些包进 `main/player/{char}/npk/` 即可切 `project`。
func _print_sources(chars: Array) -> void:
	var by_char: Dictionary = {}
	for e: String in DnfRuntimeAssets.sources_list():
		var parts := e.split("|", true, 1)
		if parts.size() != 2:
			continue
		if not by_char.has(parts[0]):
			by_char[parts[0]] = []
		(by_char[parts[0]] as Array).append(parts[1])
	print("\n=== 命中来源（%s）===" % DnfRuntimeAssets.npk_source())
	for ch: String in chars:
		var list: Array = by_char.get(ch, [])
		var total := 0
		print("[%s] %d 个包：" % [ch, list.size()])
		for p: String in list:
			var f := FileAccess.open(p, FileAccess.READ)
			var size := f.get_length() if f != null else 0
			if f != null:
				f.close()
			total += size
			print("  %s  (%d B)" % [p, size])
		print("  合计 ≈ %.1f MB" % (total / 1048576.0))


# ============================================================================
# 技能图标
# ============================================================================

func _smoke_icons(ch: String) -> void:
	if DnfRuntimeAssets.category_mode("skill_icon", ch) != "runtime":
		return
	var d := _read_json("%s%s/%s_skills.json" % [PLAYER_ROOT, ch, ch])
	var n := 0
	var miss := 0
	for k: String in d.keys():
		var sk: Variant = d[k]
		if not (sk is Dictionary):
			continue
		var img := str((sk as Dictionary).get("icon_img", ""))
		if img.is_empty():
			continue
		n += 1
		var idx := int((sk as Dictionary).get("icon_index", -1))
		if DnfRuntimeAssets.img_frame_texture(img, idx, ch) == null:
			miss += 1
			_fail += 1
			print("  缺图标 %s %s #%d %s" % [ch, k, idx, img])
	print("  技能图标    %d/%d" % [n - miss, n])


# ============================================================================
# 技能特效（config `skills` 里对该角色 source=runtime 的条目）
# ============================================================================

func _smoke_skills(ch: String) -> void:
	var listed: Variant = DnfRuntimeAssets.config().get("skills", {})
	if not (listed is Dictionary):
		return
	var code := DnfRuntimeAssets.base_job_dir(ch)
	var skills_json := _read_json("%s%s/%s_skills.json" % [PLAYER_ROOT, ch, ch])
	var anim_n := 0
	var anim_miss := 0
	for slug: String in (listed as Dictionary).keys():
		var v: Variant = (listed as Dictionary)[slug]
		var src := str((v as Dictionary).get("source", "")) if v is Dictionary else str(v)
		if src != "runtime":
			continue
		if v is Dictionary and (v as Dictionary).has("chars") \
				and not ((v as Dictionary)["chars"] as Array).has(ch):
			continue
		var entry := _skill_entry(skills_json, slug)
		if entry.is_empty():
			continue  # 该角色没有这个技能（同名 slug 限定在别的角色）
		var extras: Array = DnfRuntimeAssets.extra_npk("", slug)
		var anims := _effect_anims(entry)
		if not str(entry.get("effect", {}).get("native_timeline", "")).is_empty():
			continue # 原生时间轴由下面逐帧检查，不能把旧anims=[]打印成“特效OK 动画0”。
		var bad: Array = []
		for anim: String in anims:
			anim_n += 1
			if DnfRuntimeAssets.img_frames(code, slug, anim, ch, extras).is_empty():
				anim_miss += 1
				_fail += 1
				bad.append(anim)
		var flag := "OK" if bad.is_empty() else "FAIL"
		print("  特效 %-4s %-16s 动画 %d%s" % [flag, slug, anims.size(),
			("" if bad.is_empty() else ("｜缺：" + ", ".join(bad)))])
	if anim_n > 0:
		print("  特效合计    动画 %d/%d" % [anim_n - anim_miss, anim_n])
	_smoke_native_skills(ch, skills_json)


## 递归覆盖animations、weapons/phases、object_tracks、attack_objects和独立对象配置。
## 按IMG归并后逐个解码，不让大图集在缓存驱逐后被逐帧反复解码。
func _collect_native_references(value: Variant, origin: String, images: Dictionary, audio: Dictionary) -> void:
	if value is Dictionary:
		if value.has("img") and value.has("index"):
			var img: String = str(value.img).to_lower().replace("\\", "/")
			if not img.is_empty():
				if not img.begins_with("sprite/"): img = "sprite/" + img
				if not images.has(img): images[img] = {"indices": {}, "origin": origin}
				images[img].indices[int(value.index)] = true
		if value.has("id") and (value.has("frame") or value.has("time_ms")):
			audio[str(value.id)] = origin
		for name: String in value:
			var child: Variant = value[name]
			if name == "sounds" and child is Array:
				for id: Variant in child:
					if id is String and not id.is_empty(): audio[str(id)] = origin
			elif name == "hit wav" and child is String and not child.is_empty():
				audio[str(child)] = origin
			_collect_native_references(child, origin + "/" + name, images, audio)
	elif value is Array:
		for child: Variant in value:
			_collect_native_references(child, origin, images, audio)


func _known_native_images(ch: String) -> Dictionary:
	var known: Dictionary = {}
	for path: String in ["%s%s/native_swordsoul_effects.manifest.json" % [PLAYER_ROOT, ch],
			"%s%s/npk/86幻境技能特效来源.manifest.json" % [PLAYER_ROOT, ch]]:
		var manifest: Dictionary = _read_json(path)
		for entry: Variant in manifest.get("npk_unresolved", []):
			if entry is Dictionary and not str(entry.get("img", "")).is_empty():
				known[str(entry.img).to_lower()] = path
		for img: Variant in manifest.get("missing_source_imgs", []):
			var name: String = str(img.get("img", "")) if img is Dictionary else str(img)
			if not name.is_empty(): known[name.to_lower()] = path
	return known


func _native_missing(ch: String, img: String, indices: Array, reason: String, origin: String, known: Dictionary) -> void:
	var declared: bool = known.has(img)
	if not declared and not indices.is_empty():
		declared = true
		for index: int in indices:
			if not KNOWN_MISSING_NATIVE_FRAMES.has("%s|%s|%d" % [ch, img, index]): declared = false
	if declared: _known_native_missing += 1
	else: _fail += 1
	print("  %s 原生资源缺项 %s %s #%s（%s；引用 %s）" % ["KNOWN_MISSING" if declared else "FAIL", ch, img, str(indices), reason, origin])


func _smoke_native_skills(ch: String, skills_json: Dictionary) -> void:
	var paths: Dictionary = {}
	for entry: Variant in skills_json.values():
		if entry is Dictionary:
			var path: String = str(entry.get("effect", {}).get("native_timeline", ""))
			if not path.is_empty(): paths[path] = true
	var images: Dictionary = {}
	var audio: Dictionary = {}
	var skill_count: int = 0
	for path: String in paths:
		var timeline: Dictionary = _read_json(path)
		if timeline.is_empty():
			_fail += 1
			print("  FAIL 原生时间轴不存在/无效 ", path)
			continue
		var skills: Dictionary = timeline.get("skills", {})
		skill_count += skills.size()
		_collect_native_references(skills, path + "/skills", images, audio)
	for filename: String in ["native_soulbender_objects.json", "native_frenzy_normal.json", "native_wavemark.json"]:
		var independent_path := "%s%s/%s" % [PLAYER_ROOT, ch, filename]
		if FileAccess.file_exists(independent_path):
			_collect_native_references(_read_json(independent_path), independent_path, images, audio)
	if paths.is_empty(): return
	var known: Dictionary = _known_native_images(ch)
	var referenced: int = 0
	var decoded: int = 0
	var empty_frames: int = 0
	var fail_before: int = _fail
	var known_before: int = _known_native_missing
	for img: String in images:
		var indices: Array = images[img].indices.keys()
		indices.sort()
		referenced += indices.size()
		var source: Array = DnfRuntimeAssets.img_frames_by_path(img, ch, false)
		if source.is_empty():
			_native_missing(ch, img, indices, "IMG未找到/不能解码", images[img].origin, known)
			continue
		var bad_indices: Array = []
		var bad_decode: Array = []
		for index: int in indices:
			if index < 0 or index >= source.size():
				bad_indices.append(index)
				continue
			var frame: Dictionary = source[index]
			if frame.get("image") != null:
				decoded += 1
			elif int(frame.get("width", 0)) == 0 or int(frame.get("height", 0)) == 0:
				empty_frames += 1 # 原生零尺寸帧不是缺图，需保留其时长。
			else:
				bad_decode.append(index)
		if not bad_indices.is_empty(): _native_missing(ch, img, bad_indices, "帧索引越界，IMG实际%d帧" % source.size(), images[img].origin, known)
		if not bad_decode.is_empty(): _native_missing(ch, img, bad_decode, "非空尺寸帧未解码", images[img].origin, known)
	_smoke_native_audio(ch, audio)
	print("  原生特效    技能%d｜IMG%d｜引用帧%d｜解码%d｜原生空帧%d｜已声明缺项%d｜新增缺项%d" % [skill_count, images.size(), referenced, decoded, empty_frames, _known_native_missing - known_before, _fail - fail_before])


func _smoke_native_audio(ch: String, ids: Dictionary) -> void:
	if _audio_events.is_empty(): _audio_events = _read_json(DNF_AUDIO_MAP).get("events", {})
	var files: Dictionary = {}
	for id: String in ids:
		if not _audio_events.has(id):
			_fail += 1
			print("  FAIL 原生声音ID未解析 %s %s（%s）" % [ch, id, ids[id]])
			continue
		for event: Dictionary in _audio_events[id]:
			if bool(event.get("silent", false)): continue
			var file: String = str(event.get("file", ""))
			var pack: String = str(event.get("npk", ""))
			var source: String = str(event.get("source_root", ch))
			files[source + "|" + pack + "|" + file] = {"file": file, "pack": pack, "id": id, "source": source}
	var misses: int = 0
	for event: Dictionary in files.values():
		var valid: bool = DnfRuntimeAssets.packed_sound_stream(event.pack, event.file, event.source, true) != null if not str(event.pack).is_empty() else _audio_resolves(DnfRuntimeAssets.sound_char_code(ch), event.source, event.file)
		if not valid:
			misses += 1
			_fail += 1
			print("  FAIL 原生声音文件缺失 %s %s / %s（ID=%s）" % [ch, event.pack, event.file, event.id])
	print("  原生声音    ID%d｜OGG %d/%d" % [ids.size(), files.size() - misses, files.size()])


## slug → 技能条目（按 skill_id basename 匹配）。
func _skill_entry(skills_json: Dictionary, slug: String) -> Dictionary:
	for k: String in skills_json.keys():
		if k.get_file().get_basename() == slug:
			var v: Variant = skills_json[k]
			return v as Dictionary if v is Dictionary else {}
	return {}


## 该技能声明的全部特效动画名：`effect.anims` + `effect.segment_effects_by_weapon[*][*].anims`。
func _effect_anims(entry: Dictionary) -> Array:
	var out: Array = []
	var eff: Variant = entry.get("effect", {})
	if not (eff is Dictionary):
		return out
	for a: Variant in (eff as Dictionary).get("anims", []):
		var s := str(a)
		if not s.is_empty() and not out.has(s):
			out.append(s)
	var segs: Variant = (eff as Dictionary).get("segment_effects_by_weapon", {})
	if segs is Dictionary:
		for w: String in (segs as Dictionary).keys():
			for seg: Variant in (segs as Dictionary)[w]:
				if not (seg is Dictionary):
					continue
				for a2: Variant in (seg as Dictionary).get("anims", []):
					var s2 := str(a2)
					if not s2.is_empty() and not out.has(s2):
						out.append(s2)
	return out


# ============================================================================
# 身体帧
# ============================================================================

func _smoke_body(ch: String) -> void:
	if DnfRuntimeAssets.category_mode("body_frame", ch) != "runtime":
		return
	var img := DnfRuntimeAssets.body_img_path(ch)
	var frames := DnfRuntimeAssets.img_frames_by_path(img, ch)
	if frames.is_empty():
		_fail += 1
		print("  缺身体帧 %s（%s）" % [ch, img])
		return
	print("  身体帧      %d 帧（%s）" % [frames.size(), img])


# ============================================================================
# 装备/时装/武器/转职层 —— 只查**该角色实际佩戴**的那套（`{char}.json` 的 `config.equipment`），
# 因为运行时只加载佩戴集（equipment.json 是整个装备库，库里的其它条目要等玩家换上才加载）。
# ============================================================================

func _smoke_equip_layers(ch: String) -> void:
	if DnfRuntimeAssets.category_mode("equip_layer", ch) != "runtime":
		return
	var worn := _worn_items(ch)
	var pvf := DnfRuntimeAssets.base_job_dir(ch)
	var n := 0
	var miss := 0
	var skipped := 0
	var skipped_keys: Array = []
	var parts: Array = []
	for part: String in worn.keys():
		var item: Dictionary = worn[part]
		parts.append(part)
		var layers: Variant = item.get("layers", {})
		if not (layers is Dictionary):
			continue
		for layer: String in (layers as Dictionary).keys():
			var lc: Variant = (layers as Dictionary)[layer]
			var img := str((lc as Dictionary).get("img", "")) if lc is Dictionary else ""
			if img.is_empty() and (part in DnfRuntimeAssets.RUNTIME_EQUIP_PARTS or part == "growtype"):
				img = DnfRuntimeAssets.equip_layer_img(part, str(item.get("equ_path", "")),
					str(item.get("id", "")), layer, pvf)
			if img.is_empty():
				# 推不出 IMG → 运行时这条层也走 baked（已移出）→ 本门禁覆盖不到，列出来让人看见
				skipped += 1
				if skipped_keys.size() < 4:
					skipped_keys.append("%s/%s" % [part, layer])
				continue
			n += 1
			if DnfRuntimeAssets.img_frames_by_path(img, ch, false).is_empty():
				var key := "%s/%s/%s" % [ch, part, layer]
				if KNOWN_EMPTY_LAYERS.has(key):
					_warn += 1
					print("  WARN 已知空层 %s（%s）" % [key, KNOWN_EMPTY_LAYERS[key]])
				else:
					miss += 1
					_fail += 1
					print("  缺装备层 %s %s/%s（%s）" % [ch, part, layer, img])
	print("  佩戴层      %d/%d｜部位 %s%s" % [n - miss, n, ", ".join(parts),
		("" if skipped == 0 else "｜⚠️ 推不出 IMG 未覆盖 %d 层：%s" % [skipped, ", ".join(skipped_keys)])])


## 该角色佩戴集：`{char}.json` 的 `config.equipment`（part→item id）→ 到 equipment.json 库取完整条目。
## `skin=body` 是默认身体（走 body_frame，不在这条轨道）；空串 id = 不渲染。
func _worn_items(ch: String) -> Dictionary:
	var cj := _read_json("%s%s/%s.json" % [PLAYER_ROOT, ch, ch])
	var cfg: Variant = cj.get("config", {})
	var worn_ids: Variant = (cfg as Dictionary).get("equipment", {}) if cfg is Dictionary else {}
	var lib := _read_json("%s%s/equipment.json" % [PLAYER_ROOT, ch])
	var out: Dictionary = {}
	if not (worn_ids is Dictionary):
		return out
	for part: String in (worn_ids as Dictionary).keys():
		var id := str((worn_ids as Dictionary)[part])
		if id.is_empty():
			continue
		if part == "skin" and id == "body":
			continue
		var items: Variant = lib.get(part, {})
		if items is Dictionary and (items as Dictionary).has(id):
			out[part] = (items as Dictionary)[id]
	return out


# ============================================================================
# 装备图标
# ============================================================================

func _smoke_equip_icons(ch: String) -> void:
	if DnfRuntimeAssets.category_mode("equip_icon", ch) != "runtime":
		return
	var eq := _read_json("%s%s/equipment.json" % [PLAYER_ROOT, ch])
	var n := 0
	var miss := 0
	for part: String in eq.keys():
		var items: Variant = eq[part]
		if not (items is Dictionary):
			continue
		for id: String in (items as Dictionary).keys():
			var item: Variant = (items as Dictionary)[id]
			if not (item is Dictionary):
				continue
			var img := str((item as Dictionary).get("icon_img", ""))
			if img.is_empty():
				continue
			n += 1
			var idx := int((item as Dictionary).get("icon_index", -1))
			if DnfRuntimeAssets.img_frame_texture(img, idx, ch) == null:
				var key := "%s/%s/%s" % [ch, part, id]
				if KNOWN_MISSING_ICONS.has(key):
					_warn += 1
					print("  WARN 已知缺图标 %s（%s）" % [key, KNOWN_MISSING_ICONS[key]])
				else:
					miss += 1
					_fail += 1
					print("  缺装备图标 %s %s/%s #%d %s" % [ch, part, id, idx, img])
	print("  装备图标    %d/%d" % [n - miss, n])


# ============================================================================
# 女枪子弹/弹壳
# ============================================================================

func _smoke_bullets(ch: String) -> void:
	if DnfRuntimeAssets.category_mode("bullet_atlas", ch) != "runtime":
		return
	var anims := _bullet_anims()
	var miss := 0
	for anim: String in anims:
		var hit := ""
		for cand: String in DnfRuntimeAssets.bullet_img_candidates(ch, anim):
			if not DnfRuntimeAssets.img_frames_by_path(cand, ch).is_empty():
				hit = cand
				break
		if hit.is_empty():
			miss += 1
			_fail += 1
			print("  缺子弹素材 %s（候选 %s）" % [anim, str(DnfRuntimeAssets.bullet_img_candidates(ch, anim))])
	print("  子弹素材    %d/%d" % [anims.size() - miss, anims.size()])


## 普通弹素材来自PTL→OBJ→ANI导入配置；手炮无飞行IMG，不造子弹名。
func _bullet_anims() -> Array:
	var out: Array = ["automaticshell"]
	var config: Dictionary = ConfigStore.read_dict("res://main/player/Gunner_female/Gunner_female.json").get("native_normal_attack", {})
	for weapon: Dictionary in config.get("projectiles", {}).values():
		for direction: Dictionary in weapon.values():
			for frame: Dictionary in direction.tracks[0].frames:
				var img: String = str(frame.img)
				if not img.is_empty() and not out.has(img.get_file().get_basename()):
					out.append(img.get_file().get_basename())
	return out


# ============================================================================
# 音效（非技能音：走路/跑步/跳跃/落地/挥击/命中/喊声；技能音在 `skills` 段已随特效一起算）
# ============================================================================

func _smoke_audio(ch: String) -> void:
	if DnfRuntimeAssets.category_mode("player_audio", ch) != "runtime":
		return
	var code := DnfRuntimeAssets.sound_char_code(ch)
	# ① 技能音：读不到＝该技能静音 → 计失败
	var collected := _skill_ogg_names(ch)
	var names: Array = collected.get("names", [])
	var miss := 0
	for nm: String in names:
		if not _audio_resolves(code, ch, nm):
			miss += 1
			_fail += 1
			print("  缺技能音效 %s（%s）" % [nm, ch])
	print("  技能音效    %d/%d" % [names.size() - miss, names.size()])
	var weird: Array = collected.get("weird", [])
	if not weird.is_empty():
		_warn += 1
		print("  WARN 技能音效有 %d 处**取不到文件名**的形状（运行时同样取不到 → 该段静音，属数据形状问题）：%s" % [
			weird.size(), ", ".join(weird.slice(0, 3))])
	# ② 非技能音（走/跑/跳/落 + 按武器·状态分派的挥击/命中/喊声）：某些武器本客户端可能没素材 → 只告警
	var script_names := _script_ogg_names(ch)
	var warn_n := 0
	var examples: Array = []
	for nm2: String in script_names:
		if not _audio_resolves(code, ch, nm2):
			warn_n += 1
			if examples.size() < 6:
				examples.append(nm2)
	if warn_n > 0:
		_warn += 1
		print("  非技能音效  缺 %d/%d（仅告警，多为武器/状态组合未覆盖）例：%s" % [
			warn_n, script_names.size(), ", ".join(examples)])
	else:
		print("  非技能音效  %d/%d" % [script_names.size(), script_names.size()])


## 与运行时同序：weapon → effect → char（角色包）→ 通用包 `sounds_effect.npk`（走路/跑步/跳跃/落地）。
## 全用 quiet=true 探，避免一个名字刷 4 条 warning。
func _audio_resolves(code: String, ch: String, file_name: String) -> bool:
	# ATK的命中声可明确引用别职业声包（如CHASERP_HIT/TWINSWD_HIT_01）。
	# 与_emit_skill_audio_id一致先用事件声明的包，不能误报成“男鬼包里没有”。
	if _audio_events.is_empty(): _audio_events = _read_json(DNF_AUDIO_MAP).get("events", {})
	for candidates: Array in _audio_events.values():
		for event: Dictionary in candidates:
			if str(event.get("file", "")) == file_name and not str(event.get("npk", "")).is_empty():
				if DnfRuntimeAssets.packed_sound_stream(str(event.npk), file_name, str(event.get("source_root", ch)), true) != null: return true
	for cat: String in ["weapon", "effect", "char"]:
		if DnfRuntimeAssets.sound_stream(code, cat, file_name, ch, true) != null:
			return true
	return DnfRuntimeAssets.common_sound_stream(file_name, ch, true) != null


# ============================================================================
# 敌人帧（categories.enemy_frame）：常量从敌人脚本里读（单一来源），不在本工具里复制
# ============================================================================

func _smoke_enemy_frames() -> void:
	var goblin_scr: Variant = load("res://main/enemy/Goblin/Goblin.gd")
	var thrower_scr: Variant = load("res://main/enemy/Goblin/GoblinThrower.gd")
	if not (goblin_scr is GDScript) or not (thrower_scr is GDScript):
		return
	var gmap: Dictionary = (goblin_scr as GDScript).get_script_constant_map()
	var tmap: Dictionary = (thrower_scr as GDScript).get_script_constant_map()
	var key := str(gmap.get("ENEMY_KEY", "Goblin"))
	if DnfRuntimeAssets.category_mode("enemy_frame", key) != "runtime":
		return
	print("\n--- 敌人帧（enemy_frame=%s）---" % key)
	var n := 0
	var miss := 0
	# 哥布林本体
	var body_img := str(gmap.get("IMG_GOBLIN", ""))
	var texs: Array = DnfRuntimeAssets.img_canvas_textures(body_img, key)
	n += 1
	if texs.is_empty():
		miss += 1
		_fail += 1
	print("  %-4s Goblin        %s 帧=%d" % ["OK" if not texs.is_empty() else "FAIL", body_img, texs.size()])
	# 投掷哥布林（body + 部件合成）
	var tbody := str(tmap.get("IMG_THROWER_BODY", ""))
	var tparts: Array = tmap.get("IMG_THROWER_PARTS", [])
	var ctex: Array = DnfRuntimeAssets.compose_canvas_textures(tbody, tparts, key)
	n += 1
	if ctex.is_empty():
		miss += 1
		_fail += 1
	print("  %-4s GoblinThrower %s + %d 部件 帧=%d" % [
		"OK" if not ctex.is_empty() else "FAIL", tbody, tparts.size(), ctex.size()])
	print("  敌人帧合计  %d/%d" % [n - miss, n])


## 该角色**技能真正会请求**的 ogg：① 技能 JSON 的 sound/cast_sound/cast_voice/segment_sounds
## ② `atk[*]["hit wav"]`（DNF audio id）经 config/dnf_audio_map.json 映射的名字。
## ⚠️ 不做 dnf_audio_map 的**全表并集**——那是全职业共用的表，别的职业的名字本角色包里当然没有。
## 返回 `{names:[文件名], weird:[形状异常的条目（运行时取不到 → 该段静音）]}`。
func _skill_ogg_names(ch: String) -> Dictionary:
	var out: Array = []
	var weird: Array = []
	var d := _read_json("%s%s/%s_skills.json" % [PLAYER_ROOT, ch, ch])
	var amap := _read_json(DNF_AUDIO_MAP)
	var map_sounds: Variant = amap.get("sounds", {})
	for k: String in d.keys():
		var sk: Variant = d[k]
		if not (sk is Dictionary):
			continue
		for f: String in ["sound", "cast_sound", "cast_voice"]:
			# `sound`/`cast_sound` 运行时只认**字符串**；`cast_voice` 可为字符串或候选数组（随机取一）。
			_add_sound_field((sk as Dictionary).get(f), f, f == "cast_voice", out, weird)
		# `segment_sounds[seg]` 同 `cast_voice`：字符串 或 字符串数组（随机池）。
		var segs: Variant = (sk as Dictionary).get("segment_sounds", [])
		if segs is Array:
			for s2: Variant in (segs as Array):
				_add_sound_field(s2, "segment_sounds", true, out, weird)
		var atk: Variant = (sk as Dictionary).get("atk", {})
		if atk is Dictionary:
			for key: String in (atk as Dictionary).keys():
				var one: Variant = (atk as Dictionary)[key]
				if not (one is Dictionary):
					continue
				var hid := str((one as Dictionary).get("hit wav", ""))
				if hid.is_empty() or not (map_sounds is Dictionary) or not (map_sounds as Dictionary).has(hid):
					continue
				var arr: Variant = (map_sounds as Dictionary)[hid]
				if arr is Array:
					for v: Variant in arr:
						var s3 := str(v)
						if _is_ogg_name(s3) and not out.has(s3):
							out.append(s3)
	return {"names": out, "weird": weird}


## 收集一个音效字段的名字（**与运行时同规则**）。pool_ok=true 时接受候选数组（随机池）。
## 形状不对（运行时取不到名字 → 该段静音）的记进 weird，不当作"素材缺失"。
func _add_sound_field(v: Variant, field: String, pool_ok: bool, out: Array, weird: Array) -> void:
	if v == null:
		return
	if v is String:
		var s := str(v)
		if s.is_empty():
			return
		if _is_ogg_name(s):
			if not out.has(s):
				out.append(s)
		else:
			weird.append("%s=%s" % [field, s])
		return
	if v is Array:
		if not pool_ok:
			weird.append("%s=%s（运行时只认字符串）" % [field, str(v)])
			return
		for e: Variant in (v as Array):
			if e is String and _is_ogg_name(str(e)):
				if not out.has(str(e)):
					out.append(str(e))
			else:
				weird.append("%s=%s" % [field, str(e)])
		return
	weird.append("%s=%s" % [field, str(v)])


## 是否是一个真实的 ogg 文件名（用来把 PVF 原始形状 `{"value":…}` / 嵌套数组挡在外面）。
func _is_ogg_name(s: String) -> bool:
	if s.is_empty() or s.contains("[") or s.contains("{") or s.contains(" "):
		return false
	return s.ends_with(".ogg")


## 本职业脚本 + 基类里的 `.ogg` 字面量（挥击/命中/喊声按武器/状态分派 + 走路/跳跃/落地）。
## 这些名字依赖具体武器与状态组合，某些武器可能在本客户端没有素材 → 只告警。
func _script_ogg_names(ch: String) -> Array:
	var out: Array = []
	for path: String in [BASE_PC_SCRIPT, "%s%s/%s.gd" % [PLAYER_ROOT, ch, ch]]:
		for nm: String in _ogg_literals(path):
			if not out.has(nm):
				out.append(nm)
	return out


func _ogg_literals(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var text := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile("[A-Za-z0-9_\\-]+\\.ogg")
	for m: RegExMatch in re.search_all(text):
		var nm := m.get_string()
		if not out.has(nm):
			out.append(nm)
	return out


func _read_json(path: String) -> Dictionary:
	# 统一走 ConfigStore（BOM 剥离与解析错误口径一致；"文件不存在"仍静默——缺项由各门禁自己计数）
	return ConfigStore.read_dict_optional(path)
