extends SceneTree
## 兼容旧命令入口。也可直接在 Godot 中打开 Kof97Preview.tscn 按 F6。
const PREVIEW := preload("res://main/player/Kof97/Kof97Preview.tscn")


func _initialize() -> void:
	call_deferred("_open")


func _open() -> void:
	var manager := root.get_node_or_null("SceneManager")
	if manager == null:
		push_error("未找到 SceneManager，请在项目目录运行。")
		quit(1)
		return
	manager.call("goto", PREVIEW.instantiate(), "kof97_preview")
