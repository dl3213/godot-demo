class_name SaveIndicator extends CanvasLayer

# ── 配置 ──────────────────────────────────────────────────
const SAVE_TEXT: String = "已保存"
const FADE_DURATION: float = 0.3
const DISPLAY_DURATION: float = 1.5
const LAYER: int = 128
const FONT_SIZE: int = 28

var _label: Label
var _timer: Timer


## 在屏幕中央偏上位置显示 "已保存" 提示
## 动画：淡入 → 停留 1.5s → 淡出 → 自动销毁
static func show_save(parent: Node) -> void:
	var inst := SaveIndicator.new()
	parent.add_child(inst)


func _enter_tree() -> void:
	layer = LAYER

	_label = Label.new()
	_label.text = SAVE_TEXT
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("shadow_outline_size", 2)
	add_child(_label)

	_timer = Timer.new()
	_timer.one_shot = true
	add_child(_timer)


func _ready() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	_label.size = Vector2(viewport_size.x, 50)
	_label.position = Vector2(0, viewport_size.y * 0.15)
	_label.modulate = Color(1, 1, 1, 0)

	var tween := create_tween()
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(_label, "modulate:a", 1.0, FADE_DURATION)

	_timer.start(DISPLAY_DURATION)
	_timer.timeout.connect(_hide)


func _hide() -> void:
	var tween := create_tween()
	tween.set_ease(Tween.EASE_IN)
	tween.tween_property(_label, "modulate:a", 0.0, FADE_DURATION)
	tween.finished.connect(queue_free)
