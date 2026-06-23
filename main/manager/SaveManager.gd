class_name SaveManager

const SAVE_PATH: String = "user://savedata.tres"

static var instance: SaveManager = null


static func _initialize() -> void:
	log.info("SaveManager 初始化完成")
	instance = SaveManager.new()


## 保存游戏数据到 user://savedata.tres
func save(data: SaveData) -> void:
	var err := ResourceSaver.save(data, SAVE_PATH)
	if err != OK:
		push_error("SaveManager: 保存失败, error = ", err)
		return
	log.info("SaveManager: 保存成功 -> ", SAVE_PATH)


## 从 user://savedata.tres 加载存档，返回 SaveData 或 null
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


## 检查存档文件是否存在
func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


## 删除存档文件
func delete_save() -> void:
	if not has_save():
		log.info("SaveManager: 没有存档可删除")
		return

	var err := DirAccess.remove_absolute(SAVE_PATH)
	if err != OK:
		push_error("SaveManager: 删除存档失败, error = ", err)
		return

	log.info("SaveManager: 存档已删除 -> ", SAVE_PATH)
