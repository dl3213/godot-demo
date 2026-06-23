extends AnimatedSprite2D

## 自定义信号：当动画名称改变时发出
signal animation_changed(anim_name: String)

func play(anim_name: String = "", custom_speed: float = 1.0, from_end: bool = false) -> void:
	var prev: String = animation
	super.play(anim_name, custom_speed, from_end)
	if animation != prev:
		animation_changed.emit(animation)
