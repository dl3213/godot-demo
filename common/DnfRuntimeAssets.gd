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
## NPK 查找顺序：① 项目内副本 `res://main/player/{char_dir}/npk/{file}`（自包含，随包分发）
##               ② 客户端原目录 `{client_root}/ImagePacks2|SoundPacks/{file}`（本地兜底）

const CONFIG_PATH := "res://config/skill_asset_source.json"
const DEFAULT_CLIENT_ROOT := "C:/Workspace/game/86幻境/86幻境客户端"

static var _cfg: Dictionary = {}
static var _cfg_loaded: bool = false
static var _force_mode: String = ""       # ""=按配置；"runtime"/"baked"=强制覆盖已列出的技能

static var _npk_cache: Dictionary = {}     # npk 绝对路径 -> DnfNpkReader
static var _frames_cache: Dictionary = {}  # npk|img名 -> Array（DnfImgDecoder 帧表）
static var _tex_cache: Dictionary = {}     # npk|img名|帧号 -> Texture2D
static var _stream_cache: Dictionary = {}  # npk|ogg名 -> AudioStream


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


## 该技能用哪种素材来源。未在配置 `skills` 里列出 → 一律 default（不参与 F9 切换）。
static func mode_for(skill_key: String, slug: String = "") -> String:
	var cfg := config()
	var listed: Dictionary = cfg.get("skills", {})
	var m := ""
	if listed.has(skill_key):
		m = str(listed[skill_key])
	elif not slug.is_empty() and listed.has(slug):
		m = str(listed[slug])
	if m.is_empty():
		return str(cfg.get("default", "baked"))
	if not _force_mode.is_empty():
		return _force_mode
	return m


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


## 解析 NPK 实际路径：优先项目内副本，其次客户端原目录。
static func _resolve_npk(char_dir: String, file_name: String, client_subdir: String) -> String:
	if not char_dir.is_empty():
		var local := "res://main/player/%s/npk/%s" % [char_dir, file_name]
		if FileAccess.file_exists(local):
			return local
	return "%s/%s/%s" % [client_root(), client_subdir, file_name]


## 技能特效某条动画（= 一个 IMG）的帧表。缺失/解码失败返回空数组。
static func img_frames(char_code: String, slug: String, anim_name: String, char_dir: String = "") -> Array:
	var npk_file := "sprite_character_%s_effect_%s.NPK" % [char_code, slug]
	var npk_path := _resolve_npk(char_dir, npk_file, "ImagePacks2")
	var img_name := "sprite/character/%s/effect/%s/%s.img" % [char_code, slug, anim_name]
	var key := npk_path + "|" + img_name
	if _frames_cache.has(key):
		return _frames_cache[key]
	var reader := npk(npk_path)
	var out: Array = []
	if reader != null:
		var name := img_name if reader.has(img_name) else reader.find_by_suffix("/" + anim_name + ".img")
		if not name.is_empty():
			var data := reader.read_bytes(name)
			if not data.is_empty():
				out = DnfImgDecoder.decode(data).get("frames", [])
	if out.is_empty():
		push_warning("运行时直读失败：%s / %s" % [npk_path.get_file(), img_name])
	_frames_cache[key] = out
	return out


static func frame_texture(char_code: String, slug: String, anim_name: String, frame_index: int, char_dir: String = "") -> Texture2D:
	var key := "%s|%s|%s|%s|%d" % [char_dir, char_code, slug, anim_name, frame_index]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var frames := img_frames(char_code, slug, anim_name, char_dir)
	var tex: Texture2D = null
	if frame_index >= 0 and frame_index < frames.size():
		var img: Variant = (frames[frame_index] as Dictionary).get("image")
		if img is Image:
			tex = ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


# ============================================================================
# SoundPacks
# ============================================================================

## category: "char"（喊声）/ "effect"（技能音）/ "weapon"（武器命中）。
## 内部名形如 `sounds/char/swordman/effect/gorecross_atk3.ogg`，按文件名后缀查找。
static func sound_stream(char_code: String, category: String, file_name: String, char_dir: String = "") -> AudioStream:
	var suffix := "_%s.npk" % category if category != "char" else ".npk"
	var npk_file := "sounds_char_%s%s" % [char_code, suffix]
	var npk_path := _resolve_npk(char_dir, npk_file, "SoundPacks")
	var key := npk_path + "|" + file_name
	if _stream_cache.has(key):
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
	if stream == null:
		push_warning("运行时音效直读失败：%s / %s" % [npk_path.get_file(), file_name])
	_stream_cache[key] = stream
	return stream


## 清空全部缓存（调试/换角色时用）。
static func clear_cache() -> void:
	_npk_cache.clear()
	_frames_cache.clear()
	_tex_cache.clear()
	_stream_cache.clear()
