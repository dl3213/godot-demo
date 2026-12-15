extends Node
## 存档读写单例 —— **autoload（2026-10-03 收口）**。
##
## 旧实现是 `class_name SaveManager` + `static var instance` + `static func _initialize()`，
## 由调用方（`BasePlayerCharacter._setup`）"谁用谁懒初始化" → 没人先调用它 `instance` 就是 null，
## 每个使用点都得写 `if instance:` 兜底。现改为标准 autoload：引擎启动即存在，直接用 `SaveManager.xxx()`。

const SAVE_PATH: String = "user://savedata.tres"
const TOWN_SAVE_PATH := "user://character_towns.json"
const CHARACTER_SAVE_PATH := "user://current_character.json"
const TownArrival := preload("res://common/TownArrival.gd")
const TownAreaConfigs := preload("res://common/TownAreaConfigs.gd")

var _character_towns: Dictionary = {}
var _town_rooms: Dictionary = {}
var _town_save_path := TOWN_SAVE_PATH
var _town_persistence_enabled := true
var _character_save_path := CHARACTER_SAVE_PATH
var _character_persistence_enabled := false
var _last_character_id := ""


func _ready() -> void:
	# 工具冒烟不能覆盖玩家真实进度；专用持久化测试可显式指定.tmp文件。
	_town_persistence_enabled = not OS.get_cmdline_args().has("--script")
	if _town_persistence_enabled:
		load_character_towns()
		load_current_character()


func _valid_character(cid: String) -> bool:
	for entry: Dictionary in ConfigStore.read_dict("res://main/scene/CharacterSelectScene/selectable_characters.json").get("characters", []):
		if str(entry.get("id", "")) == cid and bool(entry.get("available", false)):
			return PlayerFactory.world_assets_ready(cid) and (not str(entry.get("target_scene", "")).is_empty() or not str(entry.get("scene", "")).is_empty())
	return false


func load_current_character(path: String = CHARACTER_SAVE_PATH) -> void:
	_character_save_path = path
	_character_persistence_enabled = true
	var data := ConfigStore.read_dict_optional(path)
	var cid: Variant = data.get("character_id", "")
	_last_character_id = cid if cid is String and _valid_character(cid) else ""
	if not _last_character_id.is_empty():
		get_tree().root.get_node("Global").current_character_id = _last_character_id


func remember_current_character(cid: String) -> void:
	if not _character_persistence_enabled or cid == _last_character_id or not _valid_character(cid):
		return
	_last_character_id = cid
	_save_current_character()


func _save_current_character() -> void:
	if _character_persistence_enabled and not _last_character_id.is_empty():
		ConfigStore.write_json(_character_save_path, {"version":1, "character_id":_last_character_id})


func load_character_towns(path: String = TOWN_SAVE_PATH) -> void:
	_town_save_path = path
	_town_persistence_enabled = true
	var data := ConfigStore.read_dict_optional(path)
	var characters: Variant = data.get("characters", {})
	_character_towns = characters.duplicate(true) if characters is Dictionary else {}


## 从城镇配置中的原生房间区识别可恢复的主城，不维护第二套城镇/房间编号表。
func _load_town_rooms() -> void:
	if not _town_rooms.is_empty():
		return
	for cfg: Dictionary in TownAreaConfigs.load_all().values():
		for area: Dictionary in cfg.get("areas", []):
			var ref := str(area.get("map_ref", "")).get_file().to_lower().trim_prefix("(r)")
			if area.get("flag", "") == "gate" or ref.begins_with("gate"):
				_town_rooms[int(cfg["scene_town"])] = {"town":int(cfg["scene_town"]), "area":int(area["id"])}


func get_character_town(cid: String) -> int:
	_load_town_rooms()
	var value: Variant = _character_towns.get(cid, 1)
	var town := int(value) if value is int or value is float else 1
	return town if _town_rooms.has(town) else 1


func get_character_room(cid: String) -> Dictionary:
	var town := get_character_town(cid)
	return (_town_rooms.get(town, {"town":1, "area":1}) as Dictionary).duplicate()


func remember_character_scene(scene: Node, cid: String) -> void:
	if cid.is_empty() or scene == null or scene.get("initial_room") == true:
		return
	var location := TownArrival.describe(scene)
	_load_town_rooms()
	# 副本/公会/没有独立房间的入口区保留此前主城；初始房间不能写默认城覆盖旧记录。
	if location.is_empty() or not _town_rooms.has(location.town):
		return
	if _character_towns.get(cid, -1) == location.town:
		return
	_character_towns[cid] = location.town
	_save_character_towns()


func _save_character_towns() -> void:
	if _town_persistence_enabled and not _character_towns.is_empty():
		ConfigStore.write_json(_town_save_path, {"version":1, "characters":_character_towns})


func _exit_tree() -> void:
	_save_character_towns()
	_save_current_character()


func save(data: SaveData) -> void:
	var err := ResourceSaver.save(data, SAVE_PATH)
	if err != OK:
		push_error("SaveManager: 保存失败, error = ", err)
		return
	log.info("SaveManager: 保存成功 -> ", SAVE_PATH)


func load_save() -> SaveData:
	if not has_save():
		log.info("SaveManager: 没有存档可加载")
		return null

	var data: SaveData = ResourceLoader.load(SAVE_PATH, "", ResourceLoader.CACHE_MODE_REUSE)
	if data == null:
		push_error("SaveManager: 加载存档失败 -> ", SAVE_PATH)
		return null

	log.info("SaveManager: 加载存档成功, version = ", data.version)
	return data


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func delete_save() -> void:
	if not has_save():
		log.info("SaveManager: 没有存档可删除")
		return

	var err := DirAccess.remove_absolute(SAVE_PATH)
	if err != OK:
		push_error("SaveManager: 删除存档失败, error = ", err)
		return

	log.info("SaveManager: 存档已删除 -> ", SAVE_PATH)
