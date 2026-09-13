extends Node

var current_character_id: String = ""
var serias_bgm_index: int = -1  # 赛利亚房间上次退出时的 BGM 索引
var player_spawn_override: Vector2 = Vector2(-1, -1)  # 覆盖玩家出生点（用于跨场景返回）

static var configFilePath = "res://config/config.json"
var config = null

## 运行时是否绘制引擎碰撞形状调试图层（overlay）
## ⚠️ 该 overlay 由引擎直接画在视口最上层、**不受节点 z_index 控制**，会盖在敌人/角色素材之上；
##    编辑器 Debug 菜单勾选「可见碰撞形状」会把状态带到运行实例，故在 autoload 统一强制关闭。
##    （放 autoload 而非 main.gd：F6 单场景运行不经过 main.gd，autoload 则 F5/F6 必经）
const SHOW_COLLISION_SHAPES := false

func _ready() -> void:
	log.info("Global 初始化完成")
	config = read_json(configFilePath)
	get_tree().debug_collisions_hint = SHOW_COLLISION_SHAPES

func write_json(file_path: String, data: Dictionary) -> bool:
	var json_string = JSON.stringify(data, "\t")
	
	var file = FileAccess.open(file_path, FileAccess.WRITE)
	if file == null:
		var error = FileAccess.get_open_error()
		push_error("文件打开失败: %s, 错误码: %d" % [file_path, error])
		return false
	
	file.store_string(json_string)
	file.close()
	
	print("文件已保存: ", file_path)
	return true

func read_json(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		push_error("文件不存在: ", file_path)
		return {}
	
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		var error = FileAccess.get_open_error()
		push_error("文件打开失败: %s, 错误码: %d" % [file_path, error])
		return {}
	
	var content = file.get_as_text()
	file.close()
	
	var json = JSON.new()
	var parse_result = json.parse(content)
	
	if parse_result != OK:
		push_error("JSON解析失败: ", json.get_error_message())
		push_error("错误发生在第 %d 行: %s" % [json.get_error_line(), json.get_error_message()])
		return {}
	
	return json.get_data()


func configSave(data: Dictionary):
	write_json(configFilePath, data)
	pass

func systemQuit(): 
	get_tree().quit()
