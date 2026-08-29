extends Node

func _ready() -> void:
	log.info("GameWindow 初始化完成")

func default():
	size(1119, 600)

func size(width, height):
	DisplayServer.window_set_size(Vector2i(width, height))
	pass
