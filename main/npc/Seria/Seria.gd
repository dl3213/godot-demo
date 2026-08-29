class_name Seria
extends Node2D

## 赛利亚 NPC
## 赛利亚房间的 NPC，使用 seriao_png 12 帧序列作为待机动画
## AnimatedSprite2D 已在 .tscn 中预制，编辑器预览可见

@onready var _anim: AnimatedSprite2D = $AnimatedSprite2D


func _ready() -> void:
	_anim.play("idle")
