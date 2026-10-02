class_name EquipIconLoader extends RefCounted
## 装备图标图集加载工具：解析 {角色目录}/icon_atlas.json（manifest v3），
## 按 icon_frame 从 icon_atlas.png 裁 AtlasTexture。懒加载 + 按角色目录缓存。

# 缓存：{ base_dir: { frames: Array, atlas: Texture2D } }
static var _cache: Dictionary = {}


## 获取某角色目录的图标帧索引表 + 图集贴图。
## base_dir 形如 "res://main/player/GhostKnight_male/"
## 返回 { frames: Array[Dictionary], atlas: Texture2D }；manifest 缺失/解析失败返回 {}
static func get_icon_set(base_dir: String) -> Dictionary:
	if _cache.has(base_dir):
		return _cache[base_dir]
	var manifest_path := base_dir.path_join("icon_atlas.json")
	var atlas_path := base_dir.path_join("icon_atlas.png")
	if not FileAccess.file_exists(manifest_path):
		return {}
	var file := FileAccess.open(manifest_path, FileAccess.READ)
	if file == null:
		return {}
	var manifest: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (manifest is Dictionary):
		return {}
	var result := {
		"frames": manifest.get("frames", []),
		"atlas": load(atlas_path) as Texture2D,
	}
	_cache[base_dir] = result
	return result


## 按 icon_frame 裁出 AtlasTexture；帧缺失/越界/图集缺失返回 null（调用方兜底）。
static func make_icon(base_dir: String, icon_frame: Variant) -> AtlasTexture:
	var icon_set := get_icon_set(base_dir)
	if icon_set.is_empty():
		return null
	var frames: Array = icon_set.get("frames", [])
	var frame_idx := -1
	if icon_frame is int:
		frame_idx = icon_frame
	elif icon_frame is float and is_equal_approx(icon_frame, round(icon_frame)):
		frame_idx = int(icon_frame)  # Godot JSON 把整数字面量解析为 float，归一为 int 下标
	if frame_idx < 0 or frame_idx >= frames.size():
		return null
	var fr: Dictionary = frames[frame_idx]
	var atlas: Texture2D = icon_set.get("atlas")
	if atlas == null:
		return null
	var tex := AtlasTexture.new()
	tex.atlas = atlas
	tex.region = Rect2(fr.get("ax", 0), fr.get("ay", 0), fr.get("w", 28), fr.get("h", 28))
	return tex


## base_dir（res://main/player/{char}/）→ 角色目录名（供 runtime 定位项目内 NPK / 配置查表）。
static func char_dir_of(base_dir: String) -> String:
	return base_dir.trim_suffix("/").get_file()


## runtime 版：用条目里的 `icon_img` + `icon_index` 直读客户端 NPK（2026-10-03，来源 = `.equ` 的 `[icon]`）。
## 读不到返回 null —— **不回落 baked**（单一事实源）。
static func make_icon_runtime(char_dir: String, item: Dictionary) -> Texture2D:
	var img := str(item.get("icon_img", ""))
	if img.is_empty():
		return null
	return DnfRuntimeAssets.img_frame_texture(img, int(item.get("icon_index", -1)), char_dir)


## 按配置选来源（单一事实源）：`categories.equip_icon` = runtime → 直读 NPK；否则裁烘焙图集。
static func make_icon_auto(base_dir: String, item: Dictionary) -> Texture2D:
	var cdir := char_dir_of(base_dir)
	if DnfRuntimeAssets.category_mode("equip_icon", cdir) == "runtime":
		return make_icon_runtime(cdir, item)
	return make_icon(base_dir, item.get("icon_frame"))
