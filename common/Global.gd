extends Node

var current_character_id: String = "":
	set(value):
		current_character_id = value
		# 选角和所有城镇换角统一经过这里；退出时另由 SaveManager 兜底落盘。
		if is_inside_tree():
			var saves := get_tree().root.get_node_or_null("SaveManager")
			if saves != null:
				saves.remember_current_character(value)
var serias_bgm_index: int = -1  # 赛利亚房间上次退出时的 BGM 索引
var player_spawn_override: Vector2 = Vector2(-1, -1)  # 覆盖玩家出生点（用于跨场景返回）

static var configFilePath = "res://config/config.json"
var config = null

## 运行时是否绘制引擎碰撞形状调试图层（overlay）
## ⚠️ 该 overlay 由引擎直接画在视口最上层、**不受节点 z_index 控制**，会盖在敌人/角色素材之上；
##    编辑器 Debug 菜单勾选「可见碰撞形状」会把状态带到运行实例，故在 autoload 统一设值。
##    （放 autoload 而非 main.gd：F6 单场景运行不经过 main.gd，autoload 则 F5/F6 必经）
##    2026-10-07 按用户要求开启（查看门口触发区等无自绘的碰撞箱）；发布前需改回 false。
##    ⚠️ 为什么开关在代码而不在项目设置：project.godot 的 [debug] visible_collision_shapes
##    是死键（引擎 4.7 未注册、实测无效）；运行时入口只有本覆写与编辑器 Debug 菜单
##    （--debug-collisions，会被本覆写覆盖）→ 定稿=代码配置为唯一权威。
const SHOW_COLLISION_SHAPES := true

func _ready() -> void:
	log.info("Global 初始化完成")
	config = read_json(configFilePath)
	get_tree().debug_collisions_hint = SHOW_COLLISION_SHAPES

## JSON 读写统一走 `ConfigStore`（单一入口：BOM 剥离/错误上报口径一致）。
## ⚠️ 旧实现是无条件 `print("文件已保存")`（噪音），改为写成功时走日志。
func write_json(file_path: String, data: Dictionary) -> bool:
	var ok := ConfigStore.write_json(file_path, data)
	if ok:
		log.info("配置已保存: {}", file_path)
	return ok


func read_json(file_path: String) -> Dictionary:
	return ConfigStore.read_dict(file_path)


func configSave(data: Dictionary):
	write_json(configFilePath, data)
	pass

func systemQuit(): 
	get_tree().quit()
