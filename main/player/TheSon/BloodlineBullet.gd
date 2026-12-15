extends "res://main/combat/Bullet.gd"
## 太子双枪的像素曳光。位移、命中去重、判定矩形和回收均沿用公共子弹。


func _ready() -> void:
	super()
	z_index = 300
	# 避免引擎另画一层不受 F3 控制的形状。
	for shape: CollisionShape2D in _box_shapes:
		shape.visible = false


func _draw() -> void:
	var actor := shooter as BasePlayerCharacter
	if OS.is_debug_build() and is_instance_valid(actor) and actor.box_painter.is_visible_in_tree():
		super()
	# 颜色取自 V2 的黄白闪光，尾迹只参与显示。
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(_facing_sign, 1.0))
	draw_rect(Rect2(-18, -1, 12, 2), Color("ff633780"))
	draw_rect(Rect2(-11, -1, 9, 2), Color("ff9821"))
	draw_rect(Rect2(-6, -2, 11, 4), Color("633029"))
	draw_rect(Rect2(-5, -2, 9, 3), Color("ffcf18"))
	draw_rect(Rect2(-3, -1, 9, 2), Color("fffde4"))
