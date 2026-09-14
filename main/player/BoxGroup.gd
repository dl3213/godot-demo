@tool
class_name BoxGroup
extends Node2D

## 一组碰撞箱的绘制载体（BoxPainter 的子节点）。
## BoxPainter 每帧把算好的「矩形 + 配色」推给本节点，本节点只负责画——这样每组的绘制
## 都发生在**自己的节点下**：
##   · 能单独挪位置/缩放（子节点变换独立）
##   · 能单独 `visible=false` 隐藏（CanvasItem 不可见即不画）
##   · 节点顺序 = 绘制顺序（在场景树里拖动即可调层级）
##
## 约定名（BoxPainter 按名查找，缺哪个就不画哪组）：
##   AttackBoxes = 身体攻击盒 / WeaponBoxes = 武器盒 / DamageBoxes = 受击盒
## 注：`draw_rect()` 只能在节点自己的 `_draw()` 里调用，故本脚本是必需的"画布"。

## 当前要画的矩形；每项 = {rect: Rect2, fill: Color, outline: Color, width: float}
var items: Array = []


## 推送本帧要画的内容并重绘（由 BoxPainter 调用）
func set_items(list: Array) -> void:
	items = list
	queue_redraw()


## 清空（本组不画）。内容本来就空时不重绘。
func clear_items() -> void:
	if items.is_empty():
		return
	items = []
	queue_redraw()


func _draw() -> void:
	for it: Variant in items:
		if not (it is Dictionary):
			continue
		var d := it as Dictionary
		var r: Rect2 = d.get("rect", Rect2())
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		draw_rect(r, d.get("fill", Color(1, 1, 1, 0.3)), true)
		var w := float(d.get("width", 1.5))
		if w > 0.0:
			draw_rect(r, d.get("outline", Color(1, 1, 1, 1.0)), false, w)
