@tool
class_name EnemyHitboxDebug
extends Node2D
## 敌人判定区可视化（自绘，仿 main/player/HitboxDebug.gd）
##
## 把父节点（敌人）下的 HurtBox / HitBox / DetectionArea 形状画出来：
##   HurtBox       受击区（玩家攻击可命中）
##   HitBox        攻击区（命中玩家）
##   DetectionArea 索敌区
##
## 与引擎「可见碰撞形状」调试绘制的区别：
##   本节点是普通 CanvasItem，**参与 z_index 绘制排序** → 场景里把它设为 -1
##   即可显示在敌人素材（AnimatedSprite2D z=0）之下。
##   引擎 overlay 不受 z_index 控制（2026-10-07 起临时开启：common/Global.gd 的 SHOW_COLLISION_SHAPES=true，会盖在素材之上；发布前改回）。
##
## @tool：编辑器里也显示，便于摆位。

## 显示开关（关闭则完全不绘制）
@export var enabled: bool = true:
	set(v):
		enabled = v
		queue_redraw()
@export var hurt_color: Color = Color(1.0, 0.35, 0.35, 0.5)
@export var hit_color: Color = Color(0.35, 1.0, 0.45, 0.5)
@export var detect_color: Color = Color(1.0, 0.9, 0.25, 0.25)
@export var outline_width: float = 1.5


func _ready() -> void:
	queue_redraw()


func _process(_delta: float) -> void:
	if enabled:
		queue_redraw()  # HitBox 位置随朝向翻转变化 → 每帧重绘


func _draw() -> void:
	if not enabled:
		return
	_draw_area("HurtBox", hurt_color)
	_draw_area("HitBox", hit_color)
	_draw_area("DetectionArea", detect_color)


## 画某个 Area2D 下所有 CollisionShape2D（矩形/圆），坐标换算到本节点（与敌人同原点）
func _draw_area(node_name: String, color: Color) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var area := parent.get_node_or_null(node_name) as Area2D
	if area == null or not area.visible:
		return
	for child in area.get_children():
		var cs := child as CollisionShape2D
		if cs == null or cs.shape == null:
			continue
		if not Engine.is_editor_hint() and cs.disabled:
			continue
		var center: Vector2 = area.position + cs.position
		var outline := Color(color.r, color.g, color.b, 1.0)
		var sh: Shape2D = cs.shape
		if sh is RectangleShape2D:
			var size: Vector2 = (sh as RectangleShape2D).size
			var rect := Rect2(center - size * 0.5, size)
			draw_rect(rect, color, true)
			draw_rect(rect, outline, false, outline_width)
		elif sh is CircleShape2D:
			var radius: float = (sh as CircleShape2D).radius
			draw_circle(center, radius, color)
			draw_arc(center, radius, 0.0, TAU, 64, outline, outline_width)
