class_name GoblinStone extends HitBox
## 投掷哥布林的石头（敌人攻击层 8 → 玩家受击层 32；直线飞行，命中/超时销毁）
## 视觉复用洛兰石头装饰素材（0.28 缩放 ≈ 12×14）

const STONE_TEX := "res://main/scene/Lorien/assets/map/stone.png"
const LIFETIME := 2.5

var velocity: Vector2 = Vector2.ZERO
var _life: float = LIFETIME


func _ready() -> void:
	super._ready()
	collision_layer = 8    # 敌人攻击层
	collision_mask = 32    # 玩家受击层
	monitoring = true
	monitorable = true
	z_index = 200

	var spr := Sprite2D.new()
	spr.name = "Visual"
	spr.texture = load(STONE_TEX)
	spr.scale = Vector2(0.28, 0.28)
	add_child(spr)

	var cs := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = 6.0
	cs.shape = shape
	add_child(cs)

	# 玩家 HurtBox（Area2D layer=32）与我方 mask 匹配 → 双侧感知
	area_entered.connect(_on_area_entered)


func _process(delta: float) -> void:
	position += velocity * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()


func _on_area_entered(area: Area2D) -> void:
	if area is HurtBox:
		if HitBox.LOG_HITS:
			print("[碰撞] 攻击方 %s  →  受击方 %s" % [HitBox.describe(self), HitBox.describe(area)])
		queue_free()
