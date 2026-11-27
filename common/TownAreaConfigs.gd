extends RefCounted
## 城镇区配置定位：数据就近放在各城镇场景目录（res://main/scene/{Package}/{package}_areas.json）。
## 按目录扫描而不是硬编码城镇表；TownScenes / TownArrival / SaveManager 共用同一份解析结果。

const SCENE_ROOT := "res://main/scene/"

static var _configs: Dictionary = {}
static var _paths: Dictionary = {}


## key = 场景目录名小写（如 "hendonmyre"）；value = 已解析配置
static func load_all() -> Dictionary:
	if _configs.is_empty():
		_scan()
	return _configs


## 场景目录（大小写不敏感）→ 配置文件 res:// 路径；缺失返回 ""
static func path_for_package(package: String) -> String:
	if _paths.is_empty():
		_scan()
	return str(_paths.get(package.to_lower(), ""))


## 场景目录 → 配置字典；缺失返回空字典
static func for_package(package: String) -> Dictionary:
	if _configs.is_empty():
		_scan()
	return _configs.get(package.to_lower(), {})


static func clear_cache() -> void:
	_configs.clear()
	_paths.clear()


static func _scan() -> void:
	_configs.clear()
	_paths.clear()
	for directory: String in DirAccess.get_directories_at(SCENE_ROOT):
		var folder := SCENE_ROOT + directory
		for file: String in DirAccess.get_files_at(folder):
			if not file.ends_with("_areas.json"):
				continue
			var path := folder + "/" + file
			_configs[directory.to_lower()] = ConfigStore.read_dict(path)
			_paths[directory.to_lower()] = path
