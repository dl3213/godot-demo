extends Node2D
## 原生独立对象的攻击时间轴。六元组来自PVF，沿项目既有地面判定带投影。
const Geometry := preload("res://main/player/BoxGeometry.gd")
var player: BasePlayerCharacter
var source: Dictionary
var frames: Array = []
var hit_box: HitBox
var age_ms: float = 0.0
var life_ms: float = 0.0
var facing: float = 1.0
var origin: Vector2
var frame_index: int = -1
var finished: bool = false
var ring: bool = false
var pulse: int = -1
var renderer: Node2D
var attack_start_ms: float = 0.0
var _shapes: Array[CollisionShape2D] = []

func setup(owner_player: BasePlayerCharacter, definition: Dictionary, point: Vector2, direction: float) -> void:
	player = owner_player
	source = definition
	origin = point
	facing = direction
	frames = definition.frames.duplicate(true)
	for frame: Dictionary in frames:
		if not frame.get("attack_box",[]).is_empty(): break
		attack_start_ms += float(frame.delay)
	ring = definition.has("control")
	if ring:
		# 原10000ms是程序控制hold，原件保留；播放副本按SKL旋转时长控制。
		for i in frames.size():
			if i in range(5,13): frames[i].delay = float(definition.control.rotation_ms)/8.0
			elif i == 13: frames[i].delay = 1.0
	for frame: Dictionary in frames: life_ms += float(frame.delay)
	top_level = true
	global_position = origin
	hit_box = HitBox.new()
	hit_box.name = "HitArea"
	hit_box.collision_layer = CombatLayers.PLAYER_ATTACK
	hit_box.collision_mask = CombatLayers.ENEMY_HURT
	hit_box.segment_ledger = true
	hit_box.guard_current_shapes = true
	hit_box.damage = player.stats.attack if player.stats else 10.0
	var attacks: Array = definition.get("attacks", [])
	if not attacks.is_empty():
		hit_box.feedback_snapshot = HitFeedback.for_player(player, "", str(attacks[0].source), true)
	hit_box.hit_resolved.connect(_landed)
	add_child(hit_box)
	z_index = 3500
	update_at(0.0)

func update_at(time_ms: float) -> void:
	age_ms = time_ms
	finished = age_ms >= life_ms
	var time := age_ms
	var index := -1
	if not finished:
		for i in frames.size():
			time -= float(frames[i].delay)
			if time < 0.0:
				index = i
				break
	frame_index = index
	var velocity: Array = source.get("motion", {}).get("velocity", [0,0])
	global_position = origin+Vector2(float(velocity[0])*facing,float(velocity[1]))*age_ms*0.001
	var rects: Array[Rect2] = []
	if index >= 0: rects.assign(Geometry.ani_rects(frames[index].get("attack_box", [])))
	while _shapes.size() < rects.size():
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		hit_box.add_child(shape)
		_shapes.append(shape)
	for i in _shapes.size():
		var shape := _shapes[i]
		shape.disabled = i >= rects.size()
		if not shape.disabled:
			var rect := Geometry.place(rects[i],facing,Vector2.ZERO)
			shape.position = rect.get_center()
			shape.shape.size = rect.size
	var segment := "object"
	if ring and index >= 5 and index <= 14:
		var start := attack_start_ms
		var count: int = int(source.control.hit_count)
		pulse = mini(count-1,int(maxf(0.0,age_ms-start)*count/float(source.control.rotation_ms)))
		segment = "final" if index >= 14 else "ring:%d" % pulse
	hit_box.set_attack_segment(not rects.is_empty(),segment)
	if ring and index >= 14 and source.get("attacks", []).size() > 1:
		hit_box.feedback_snapshot = HitFeedback.for_player(player, "", str(source.attacks[1].source), true)
	visible = is_instance_valid(player) and player.box_painter != null and player.box_painter.is_visible_in_tree() and player.box_painter.enabled and player.box_painter.show_attack_boxes
	queue_redraw()
	hit_box.sample_attack_segment()
	if is_instance_valid(renderer): renderer.call("update_at",age_ms)

func advance(delta: float) -> void:
	# 逐原ANI边界/多段脉冲消费，低帧率也不跳过短攻击帧。
	var end := age_ms+maxf(delta,0.0)*1000.0
	while age_ms < end and not finished:
		var next := 0.0
		for frame: Dictionary in frames:
			next += float(frame.delay)
			if next > age_ms+0.00001: break
		if ring:
			var interval := float(source.control.rotation_ms)/float(source.control.hit_count)
			if age_ms >= attack_start_ms and age_ms < attack_start_ms+float(source.control.rotation_ms):
				var step: float = attack_start_ms+(floorf((age_ms-attack_start_ms)/interval)+1.0)*interval
				if step > age_ms+0.00001: next = minf(next,step)
		update_at(minf(end,maxf(age_ms+0.00001,next)))

func stop() -> void:
	finished = true
	hit_box.set_attack_segment(false,"")
	for shape: CollisionShape2D in _shapes: shape.disabled = true
	if is_instance_valid(renderer): renderer.call("stop")
	queue_redraw()

func _landed(target: Node, damage: float, feedback: Dictionary) -> void:
	if is_instance_valid(player): player._on_attack_landed(target,damage,feedback)

func _draw() -> void:
	for shape: CollisionShape2D in _shapes:
		if not shape.disabled:
			var rect := Rect2(shape.position-shape.shape.size*0.5,shape.shape.size)
			draw_rect(rect,Color(0.1,1.0,0.2,0.22),true)
			draw_rect(rect,Color(0.1,1.0,0.2,0.95),false,1.5)
