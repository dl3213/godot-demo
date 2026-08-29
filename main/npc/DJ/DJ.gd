class_name DJNPC
extends Node2D

@onready var _anim: AnimatedSprite2D = $AnimatedSprite2D

func _ready() -> void:
	_anim.play("idle")
