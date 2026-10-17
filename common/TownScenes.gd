extends RefCounted
## 城镇场景构造：原生房间区统一实例化唯一SharedSeriasRoom，城镇上下文独立传入。
const ROOM_PATH := "res://main/scene/SeriasRoom/SharedSeriasRoom.tscn"
static var _configs: Dictionary = {}
static var _packages: Dictionary = {}


static func _load_configs() -> void:
	if not _configs.is_empty():
		return
	for file: String in DirAccess.get_files_at("res://config"):
		if not file.ends_with("_areas.json"):
			continue
		var key := file.trim_suffix("_areas.json")
		_configs[key] = ConfigStore.read_dict("res://config/"+file)
	for directory: String in DirAccess.get_directories_at("res://main/scene"):
		_packages[directory.to_lower()] = directory


static func context(path: String, town: int = -1, area: int = -1) -> Dictionary:
	_load_configs()
	var cfg: Dictionary = _configs.get(path.get_base_dir().get_file().to_lower(),{})
	if town >= 0:
		for candidate: Dictionary in _configs.values():
			if int(candidate.get("scene_town",-1)) == town:
				cfg = candidate
	if cfg.is_empty():
		return {}
	if area < 0:
		var file := path.get_file().get_basename()
		area = file.get_slice("_area",1).to_int() if "_area" in file else 0
	return {"town":int(cfg["scene_town"]),"area":area,"config":cfg}


static func is_room(town: int, area: int) -> bool:
	var info := context("",town,area)
	for row: Dictionary in info.get("config",{}).get("areas",[]):
		if int(row["id"]) == area:
			var file := str(row.get("map_ref","")).get_file().to_lower().trim_prefix("(r)")
			return row.get("flag","") == "gate" or file.begins_with("gate")
	return false


static func path_for(town: int, area: int) -> String:
	if is_room(town,area):
		return ROOM_PATH
	for key: String in _configs:
		if int(_configs[key].get("scene_town",-1)) == town:
			var package := str(_packages.get(key,""))
			return "res://main/scene/%s/%s%s.tscn" % [package,package,"" if area == 0 else "_area%d" % area]
	return ""


static func instantiate(path: String, town: int = -1, area: int = -1, initial: bool = false) -> Node2D:
	var info := context(path,town,area)
	var room := initial or path == ROOM_PATH or (not info.is_empty() and is_room(info.town,info.area))
	if room and info.is_empty() and not initial:
		push_error("TownScenes: 房间缺少明确town/area上下文")
		return null
	var source := ROOM_PATH if room else path
	var packed := ResourceLoader.load(source,"PackedScene",ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate() as Node2D
	if room:
		node.set("town_id",int(info.get("town",1)))
		node.set("area_id",int(info.get("area",1)))
		node.set("initial_room",initial)
	return node
