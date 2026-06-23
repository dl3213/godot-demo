class_name FloatingText extends CanvasLayer

# 鈹€鈹€ 鏁板瓧绾圭悊 (DNF 瑙ｅ寘) 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
const DIGIT_TEX: Dictionary = {
	0: preload("res://assets/static/dnf/ui/digital_number/0000.png"),
	1: preload("res://assets/static/dnf/ui/digital_number/0001.png"),
	2: preload("res://assets/static/dnf/ui/digital_number/0002.png"),
	3: preload("res://assets/static/dnf/ui/digital_number/0003.png"),
	4: preload("res://assets/static/dnf/ui/digital_number/0004.png"),
	5: preload("res://assets/static/dnf/ui/digital_number/0005.png"),
	6: preload("res://assets/static/dnf/ui/digital_number/0006.png"),
	7: preload("res://assets/static/dnf/ui/digital_number/0007.png"),
	8: preload("res://assets/static/dnf/ui/digital_number/0008.png"),
	9: preload("res://assets/static/dnf/ui/digital_number/0009.png"),
}

# 鈹€鈹€ 棰滆壊閰嶇疆 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
const COLOR_NORMAL: Color = Color.WHITE
const COLOR_CRITICAL: Color = Color(1.0, 0.2, 0.1)

# 鈹€鈹€ Tween 鍙傛暟 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
const FLOAT_DISTANCE: float = -80.0  # 涓婇鍍忕礌
const DURATION: float = 0.5          # 鍔ㄧ敾鏃堕暱(绉?


## 在 world_pos 对应的屏幕位置弹出数字
## parent：FloatingText 的父节点（通常为当前场景根节点）
static func show_at(world_pos: Vector2, amount: int, is_critical: bool, parent: Node) -> void:
	var inst := FloatingText.new()
	parent.add_child(inst)
	inst._setup(world_pos, amount, is_critical)


func _setup(world_pos: Vector2, amount: int, is_critical: bool) -> void:
	layer = 128  # 楂樺眰绾х‘淇濇樉绀哄湪鏈€鍓嶉潰

	# 鈹€鈹€ 鏍?Control锛堢敤浜庡畾浣嶅拰娓愬彉锛?鈹€鈹€
	var ctrl := Control.new()
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ctrl)

	# 鈹€鈹€ 涓栫晫鍧愭爣 鈫?灞忓箷鍧愭爣 鈹€鈹€
	var camera := get_viewport().get_camera_2d()
	if camera:
		var screen_center := get_viewport().get_visible_rect().size / 2.0
		var screen_pos := (world_pos - camera.global_position) * camera.zoom + screen_center
		ctrl.position =screen_pos
	else:
		ctrl.position = world_pos

	# 鈹€鈹€ HBoxContainer 鎺掑垪鏁板瓧绾圭悊 鈹€鈹€
	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.add_child(hbox)

	var color: Color = COLOR_CRITICAL if is_critical else COLOR_NORMAL
	var digits := _split_digits(amount)
	for d in digits:
		var tex_rect := TextureRect.new()
		tex_rect.texture = DIGIT_TEX[d]
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP
		tex_rect.modulate = color
		tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hbox.add_child(tex_rect)

	# 鈹€鈹€ Tween 鍔ㄧ敾锛氫笂椋?+ 娓愰殣 鈹€鈹€
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(ctrl, "position:y", ctrl.position.y + FLOAT_DISTANCE, DURATION) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(ctrl, "modulate:a", 0.0, DURATION) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.finished.connect(queue_free)


## 灏嗘暣鏁版媶鍒嗕负涓綅鏁板瓧鏁扮粍锛屼緥濡?123 鈫?[1, 2, 3]
static func _split_digits(amount: int) -> Array[int]:
	if amount <= 0:
		return [0]
	var digits: Array[int] = []
	var n := amount
	while n > 0:
		digits.push_front(n % 10)
		n /= 10
	return digits
