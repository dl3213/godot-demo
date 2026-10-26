@tool
class_name CharacterDebug
extends Label

## 角色调试节点（挂在 BasePlayerCharacter 下，跟随角色移动）
## 显示：坐标 + 当前状态机状态。按 F3 切换显示/隐藏。
## @tool：编辑器打开角色场景时也实时刷新。测试用，正式版可移除。

const TOGGLE_KEY := KEY_F3
## 仅动态创建（非场景内嵌）时的默认面板偏移/尺寸；场景里已摆放的 DebugInfo 保留其值
const DEFAULT_OFFSET := Vector2(-60, -140)
const DEFAULT_SIZE := Vector2(300, 70)

## 动态左右翻转（2026-10-05）：角色在屏幕偏左→面板显示在角色右侧；偏右→显示在左侧，
## 避免贴屏幕边缘被裁。面板宽 255（=300-45），左右两套 offset 只差符号。
const PANEL_W := 255.0
const PANEL_GAP := 45.0        # 面板内缘离角色中轴的距离
const PANEL_TOP := -30.0
const PANEL_H := 60.0

var _flipped_right := false    # 当前是否显示在右侧（缓存，避免每帧重写 offset）
var _side_applied := false     # 是否已首次应用过左右布局（首帧强制应用一次）


func _ready() -> void:
	name = "DebugInfo"
	z_index = 200
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 位置/尺寸完全由场景或创建方决定，这里不修改（避免覆盖编辑器里摆好的值）
	horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vertical_alignment = VERTICAL_ALIGNMENT_TOP
	add_theme_font_size_override("font_size", 12)
	add_theme_color_override("font_color", Color(1, 1, 0))
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	add_theme_constant_override("outline_size", 3)
	text = "DEBUG  [F3]"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TOGGLE_KEY:
		visible = not visible
		var ch := get_parent() as BasePlayerCharacter
		if ch != null and ch.box_painter != null:
			ch.box_painter.visible = visible  # 仅Canvas显示，不改变攻击许可/形状或命中。


func _process(_delta: float) -> void:
	var ch := get_parent() as BasePlayerCharacter
	if ch == null:
		return
	if visible:
		text = _build_text(ch)
		_update_side(ch)


## 动态左右翻转：按角色在**屏幕**上的水平位置决定面板在角色左还是右。
## 屏幕偏左（x < 视口半宽）→ 面板放右侧；屏幕偏右 → 面板放左侧。
## 在编辑器（is_editor_hint）下不 flip，保留场景里摆的位置。
func _update_side(ch: BasePlayerCharacter) -> void:
	if Engine.is_editor_hint():
		return
	var vp := get_viewport()
	if vp == null:
		return
	var screen_x: float = ch.get_global_transform_with_canvas().origin.x
	var half_w: float = vp.get_visible_rect().size.x * 0.5
	var want_right: bool = screen_x < half_w
	if _side_applied and want_right == _flipped_right:
		return
	_side_applied = true
	_flipped_right = want_right
	if want_right:
		# 面板在角色右侧：文字左对齐（从内缘 +PANEL_GAP 起排，贴角色）
		offset_left = PANEL_GAP
		offset_right = PANEL_GAP + PANEL_W
		horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		# 面板在角色左侧：文字右对齐（贴到内缘 -PANEL_GAP，贴角色）——
		# ⚠️ 若仍用 LEFT，文字会从最左侧 -300 起排、离角色 255px，两侧视觉不对称
		offset_left = -(PANEL_GAP + PANEL_W)
		offset_right = -PANEL_GAP
		horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	offset_top = PANEL_TOP
	offset_bottom = PANEL_TOP + PANEL_H


## 状态枚举值 → 可读名称（与 BasePlayerCharacter._state_name 同源）
func _state_name_of(state: int) -> String:
	var keys := BasePlayerCharacter.State.keys()
	return keys[state] if state >= 0 and state < keys.size() else "UNKNOWN"


func _build_text(ch: BasePlayerCharacter) -> String:
	var lines: Array[String] = []
	lines.append("POS  g(%d, %d)  l(%d, %d)" % [
		int(ch.global_position.x), int(ch.global_position.y),
		int(ch.position.x), int(ch.position.y),
	])
	# 状态名：技能播放中状态是通用的 SkillActive（动画由技能数据动态决定，
	# 无法静态枚举）→ 直接显示技能动画名，与 ANIM 行一致
	var state_text := _state_name_of(int(ch.current_state))
	if int(ch.current_state) == int(BasePlayerCharacter.State.SkillActive) and is_instance_valid(ch.current_skill_data):
		state_text = str(ch.current_skill_data.animation_name)
	lines.append("STATE  %s" % state_text)
	# 实际播放的动画名（状态名≠动画名：如 Attack3 状态播 Attack1 动画）
	var anim_name: String = ch.animated_sprite.animation if is_instance_valid(ch.animated_sprite) else "-"
	lines.append("ANIM   %s  f%d" % [anim_name, ch.animated_sprite.frame if is_instance_valid(ch.animated_sprite) else -1])
	return "\n".join(lines)
