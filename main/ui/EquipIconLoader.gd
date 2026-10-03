class_name EquipIconLoader extends RefCounted
## 装备/时装图标加载：条目 `icon_img` + `icon_index`（权威来源 = `.equ` 的 `[icon]`，
## 由 `dnf_tools equip-img-paths` 写入 equipment.json）→ NPK 直读裁帧。
## **单一事实源（2026-10-03 收口）**：只走 runtime；旧的 `icon_atlas.json` / `icon_atlas.png`
## 裁帧分支已删除（图集 png 本身更早已随素材移出项目）。
## 帧纹理的 IMG 级缓存由 `DnfRuntimeAssets` 负责，本类不再自建缓存。


## 装备图标（唯一入口）：base_dir = `res://main/player/{char}/`，item = equipment.json 的条目。
## 缺 `icon_img` / 帧号越界 / NPK 包缺失 → 返回 null（调用方按空槽占位）。
static func make_icon_auto(base_dir: String, item: Dictionary) -> Texture2D:
	return make_icon_runtime(char_dir_of(base_dir), item)


## base_dir（`res://main/player/{char}/`）→ 角色目录名（供 NPK 定位 / 配置查表）。
static func char_dir_of(base_dir: String) -> String:
	return base_dir.trim_suffix("/").get_file()


## 按条目 `icon_img` + `icon_index` 直读 NPK 帧纹理。
static func make_icon_runtime(char_dir: String, item: Dictionary) -> Texture2D:
	var img := str(item.get("icon_img", ""))
	if img.is_empty():
		return null
	return DnfRuntimeAssets.img_frame_texture(img, int(item.get("icon_index", -1)), char_dir)
