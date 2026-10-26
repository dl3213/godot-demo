class_name Bullet extends HitBox
## 枪手子弹：直线飞行的攻击判定（复用 HitBox 伤害公式），命中/超射程自动销毁。
## 判定盒优先用 .ani ATTACK_BOX（manifest boxes 字段，多盒/帧联动）；无盒数据时 fallback 圆形。
## 视觉用 AnimatedSprite2D（SpriteFrames 由发射方从 bullet atlas manifest 加载后注入）。

@export var speed: float = 700.0        # 飞行速度 px/s
@export var max_range: float = 900.0    # 最大射程 px
@export var visual_scale: float = 1.6   # 视觉缩放（素材原分辨率偏小）
@export var hit_radius: float = 8.0     # 圆形判定半径（无盒数据时 fallback）

var direction: Vector2 = Vector2.RIGHT
var shooter: Node2D = null
var _frames: SpriteFrames = null
var _anim_name: String = ""
var _traveled: float = 0.0
var _sprite: AnimatedSprite2D = null

## 判定盒数据：每帧盒列表 [[{x,y,w,h},...], ...]（.ani ATTACK_BOX，面向左画法坐标）
var _boxes: Array = []
var _box_shapes: Array[CollisionShape2D] = []
var _using_boxes: bool = false
var _facing_sign: float = 1.0

## 调试：绘制判定盒/圆与中心十字
const DEBUG_DRAW := true


## 初始化（由发射方调用）：frames 为子弹动画（bullet atlas manifest 加载），anim 为素材名，
## boxes 为该素材每帧攻击判定盒（可为空 → 圆形 fallback）
func setup(p_shooter: Node2D, p_direction: Vector2, p_speed: float, p_range: float, p_scale: float, p_radius: float, p_frames: SpriteFrames, p_anim: String, p_boxes: Array = []) -> void:
	shooter = p_shooter
	direction = p_direction.normalized()
	speed = p_speed
	max_range = p_range
	visual_scale = p_scale
	hit_radius = p_radius
	_frames = p_frames
	_anim_name = p_anim
	_boxes = p_boxes
	_facing_sign = 1.0 if direction.x >= 0.0 else -1.0


func _ready() -> void:
	super()  # HitBox: body_entered -> _on_body_entered（伤害判定）
	segment_ledger = true
	set_attack_segment(true, "bullet")
	hit_resolved.connect(_on_resolved_contact)
	collision_layer = CombatLayers.PLAYER_ATTACK   # 玩家攻击层（与 AttackHitBox 一致）
	collision_mask = CombatLayers.ENEMY_HURT   # 敌人受击层
	monitoring = true
	# 敌人伤害由 HurtBox.area_entered 侧结算（damage_received），子弹侧监听 area_entered
	# 感知命中（敌人 HurtBox layer=64 与子弹 mask=64 匹配）→ 通知发射方 + 销毁
	area_entered.connect(_on_area_entered)

	# 视觉
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Visual"
	_sprite.centered = true
	_sprite.z_index = 300
	_sprite.scale = Vector2.ONE * visual_scale
	if _frames and _anim_name != "":
		_sprite.sprite_frames = _frames
		_sprite.play(_anim_name)
		# 左向飞行时镜像子弹
		if direction.x < 0.0:
			_sprite.flip_h = true
	add_child(_sprite)

	# 判定：优先 .ani ATTACK_BOX 矩形盒（帧联动），无数据 fallback 圆形
	if not _boxes.is_empty():
		_using_boxes = true
		var max_boxes := 0
		for fb: Variant in _boxes:
			max_boxes = maxi(max_boxes, (fb as Array).size())
		for i in max_boxes:
			var col := CollisionShape2D.new()
			col.name = "Box%d" % i
			var shape := RectangleShape2D.new()
			col.shape = shape
			add_child(col)
			_box_shapes.append(col)
		_update_box_frame(0)
		if not _sprite.frame_changed.is_connected(_on_sprite_frame_changed):
			_sprite.frame_changed.connect(_on_sprite_frame_changed)
	else:
		var col := CollisionShape2D.new()
		var shape := CircleShape2D.new()
		shape.radius = hit_radius
		col.shape = shape
		add_child(col)
	log.info("Bullet ready: anim={} dir={} speed={} pos={} damage={} boxes={}", _anim_name, direction, speed, global_position, damage, _using_boxes)


## 动画帧变化 → 同步判定盒（.ani ATTACK_BOX 帧级定义）
func _on_sprite_frame_changed() -> void:
	_update_box_frame(_sprite.frame)


## 更新当前帧判定盒：面向左坐标原样，面向右镜像（bx' = -(bx + bw)）
func _update_box_frame(frame_idx: int) -> void:
	if not _using_boxes:
		return
	var frame_boxes: Array = []
	if not _boxes.is_empty():
		frame_boxes = _boxes[mini(frame_idx, _boxes.size() - 1)]
	for i in _box_shapes.size():
		var col := _box_shapes[i]
		if i >= frame_boxes.size():
			col.disabled = true
			continue
		var b: Dictionary = frame_boxes[i]
		var bw := float(b.get("w", hit_radius * 2.0))
		var bh := float(b.get("h", hit_radius * 2.0))
		var bx := float(b.get("x", 0.0))
		var by := float(b.get("y", 0.0))
		if _facing_sign > 0.0:
			bx = -(bx + bw)  # 面向右镜像（DNF 子弹动画为面向左画法）
		col.disabled = false
		col.position = Vector2(bx + bw * 0.5, by + bh * 0.5)
		var shape := col.shape as RectangleShape2D
		if shape:
			shape.size = Vector2(bw, bh)


func _physics_process(delta: float) -> void:
	var step := direction * speed * delta
	position += step
	_traveled += step.length()
	if _traveled >= max_range:
		_despawn("射程")
	if DEBUG_DRAW:
		queue_redraw()


## 命中敌人 HurtBox（伤害由 HurtBox.damage_received 结算，这里只通知发射方 + 销毁）
func _on_area_entered(area: Area2D) -> void:
	if area is HurtBox:
		CombatLog.hit(self, area, "(位移 %d)" % int(_traveled))
		# Area两侧信号先后不固定；统一经受击侧账本，只有实际接受命中才回发一次。
		area.receive_hit(self)
		_despawn("命中")

func _on_resolved_contact(_target: Node, _amount: float, _feedback: Dictionary) -> void:
	# 受击侧可能比本弹Area信号先执行；首次真实结算即标记销毁，后续目标不再接旧事件。
	_despawn("已结算命中")


## 物理体直接命中（备用路径：body 层与 mask 匹配时，super 已结算伤害）
func _on_body_entered(body: Node) -> void:
	super(body)
	if body in _already_hit:
		_despawn("命中-body")


func _despawn(reason: String) -> void:
	if is_queued_for_deletion():
		return
	log.info("Bullet despawn({}): pos={} traveled={}", reason, global_position, _traveled)
	queue_free()


## 调试：判定盒/圆 + 中心十字
func _draw() -> void:
	if not DEBUG_DRAW:
		return
	if _using_boxes:
		for col in _box_shapes:
			if col.disabled:
				continue
			var shape := col.shape as RectangleShape2D
			if not shape:
				continue
			var rect := Rect2(col.position - shape.size * 0.5, shape.size)
			draw_rect(rect, Color(0, 1, 0, 0.25), true)
			draw_rect(rect, Color(0, 1, 0, 0.9), false, 1.0)
	else:
		draw_circle(Vector2.ZERO, hit_radius, Color(0, 1, 0, 0.25))
		draw_arc(Vector2.ZERO, hit_radius, 0.0, TAU, 24, Color(0, 1, 0, 0.9), 1.0)
	draw_line(Vector2(-8, 0), Vector2(8, 0), Color(0, 1, 0, 0.7), 1.0)
	draw_line(Vector2(0, -8), Vector2(0, 8), Color(0, 1, 0, 0.7), 1.0)
