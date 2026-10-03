extends Node
## 存档读写单例 —— **autoload（2026-10-03 收口）**。
##
## 旧实现是 `class_name SaveManager` + `static var instance` + `static func _initialize()`，
## 由调用方（`BasePlayerCharacter._setup`）"谁用谁懒初始化" → 没人先调用它 `instance` 就是 null，
## 每个使用点都得写 `if instance:` 兜底。现改为标准 autoload：引擎启动即存在，直接用 `SaveManager.xxx()`。

const SAVE_PATH: String = "user://savedata.tres"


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
