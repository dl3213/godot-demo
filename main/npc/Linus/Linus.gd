class_name LinusNPC
extends Node2D

@onready var _anim: AnimatedSprite2D = $AnimatedSprite2D

## 头顶名字显示（场景静态 NameTag Label）
const DISPLAY_NAME := "铁匠 林纳斯"

func _ready() -> void:
	_anim.play("idle")
	var tag := get_node_or_null("NameTag") as Label
	if tag:
		tag.text = DISPLAY_NAME
