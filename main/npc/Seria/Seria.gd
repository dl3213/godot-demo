class_name Seria
extends Node2D

## 赛利亚 NPC
## 赛利亚房间的 NPC，使用 seriao_png 12 帧序列作为待机动画
## AnimatedSprite2D 已在 .tscn 中预制，编辑器预览可见

@onready var _anim: AnimatedSprite2D = $AnimatedSprite2D

## 头顶名字显示（场景静态 NameTag Label）
const DISPLAY_NAME := "赛利亚"


func _ready() -> void:
	_anim.play("idle")
	var tag := get_node_or_null("NameTag") as Label
	if tag:
		tag.text = DISPLAY_NAME
