extends "res://main/player/SkillControllerBase.gd"
## 共享对象24370的阿修罗子类。普通时钟独立于出手动作与转身，手动终结不重复支付或加印。
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const NET := "skill/swordman/swordman_indaramang.skl"
var net: Dictionary
var _shock: Array
var _targets: Array[Dictionary] = []
var _age := 0.0
var _next := 0.0
var _facing := 1.0
var _power := 0.0
var _attacks: Array[Attack] = []

func _init(actor: BasePlayerCharacter, skills: Dictionary, lightning: Array) -> void:
	super._init(actor)
	net = skills[NET].thunder
	_shock = lightning

func _alive(target: BaseEnemy) -> bool:
	return is_instance_valid(target) and not target.is_queued_for_deletion() and target.stats.hp > 0 and target.is_inside_tree()

func _height(target: BaseEnemy) -> float:
	# 工程映射：取第一块启用的身体盒高度近似 sq_GetObjectHeight。
	for shape: Node in target.hurt_box.get_children():
		if shape is CollisionShape2D and not shape.disabled and shape.shape != null:
			var bounds: Rect2 = (target.global_transform.affine_inverse() * shape.global_transform) * shape.shape.get_rect()
			return maxf(1.0, bounds.size.y)
	return 90.0

func _electrify(hurt: Node, values: Array) -> void:
	var target := hurt.get_parent() as BaseEnemy
	if not _alive(target) or randf() * 100.0 >= float(values[0]):
		return
	var visual := _attach_status(target.hurt_box, _shock, "lightning")
	target.ailments.apply("lightning", int(values[1]), int(values[2]), float(values[3]), player, visual)

func _launch(source: Dictionary, point: Vector2, facing: float, lightning: Array, delay: float = 0.0) -> Attack:
	var obj := Attack.new()
	player.add_child(obj)
	obj.set_process(false)
	_attacks.append(obj)
	obj.struck.connect(_electrify.bind(lightning))
	obj.setup(player, source, point, facing, delay)
	return obj

func net_active() -> bool:
	return not _targets.is_empty()

func cast_net() -> void:
	_age = 0.0
	_next = float(net.row[2])
	_power = player.stats.attack
	_facing = player._facing_sign()
	var point := player.global_position + Vector2(_facing * float(net.forward), 47)
	spawn_skill_object(net.area, point, _facing)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var target := node as BaseEnemy
		if not _alive(target):
			continue
		var distance := (target.global_position - point).abs()
		# 源筛选 XYZ=300/90/50。项目中敌人根落在脚底，浮空高度暂以战斗地面投影处理。
		if distance.x > float(net.reach[0]) or distance.y > float(net.reach[1]):
			continue
		var height := _height(target)
		var start: Array = net.opening.duplicate(true)
		var wave: Array = net.ring.duplicate(true)
		for track: Dictionary in net.ball:
			var part := track.duplicate()
			part.start_ms += 240
			start.append(part)
		for track: Dictionary in start + wave:
			if track in wave or track.start_ms >= 240:
				track.lifetime_ms = float(net.row[1]) - float(track.start_ms)
				track.loop = true
		var ball := _attach_status(target.hurt_box, start, "lightning")
		var ring := _attach_status(target.hurt_box, wave, "hold")
		if is_instance_valid(ball):
			ball.position.y = -height * 0.5
			ball.scale = Vector2.ONE * height / float(net.ball_height)
		if is_instance_valid(ring):
			ring.scale = Vector2.ONE * height / float(net.ball_height)
		_targets.append({"target": weakref(target), "ball": ball, "ring": ring, "height": height})

func _pulse(target: BaseEnemy) -> void:
	# 原生时间事件0直接发命中包，范围只在投放时筛一次。
	var hit := HitBox.new()
	hit.collision_layer = 0
	hit.collision_mask = 0
	player.add_child(hit)
	hit.damage = _power * float(net.row[0]) / 100.0
	hit.knockback = Vector2.ZERO
	hit.feedback_snapshot = HitFeedback.for_player(player, "", net.attack, true)
	hit.feedback_snapshot.skill_key = NET
	hit.feedback_snapshot.facing = _facing
	hit.hit_resolved.connect(func(hurt: Node, _damage: float, _snap: Dictionary) -> void:
		_electrify(hurt, net.row.slice(4, 8)))
	target.hurt_box.receive_hit(hit, true)
	hit.queue_free()

func _release(item: Dictionary) -> void:
	for fx: Variant in [item.ball, item.ring]:
		if is_instance_valid(fx):
			fx.queue_free()

func detonate(excess: float = 0.0) -> void:
	var pending := _targets
	_targets = []
	for item: Dictionary in pending:
		var target := item.target.get_ref() as BaseEnemy
		_release(item)
		if not _alive(target):
			continue
		var blast: Dictionary = net.last.duplicate(true)
		blast.size_rate = float(item.height) / float(net.exp_height)
		blast.fixed_damage = _power * float(net.row[3]) / 100.0
		blast.attack_origin_y = 0.0
		var point := target.global_position - Vector2(0, float(item.height) * 0.5)
		var obj := _launch(blast, point, _facing, net.row.slice(4, 8))
		if excess > 0.0:
			obj.advance(excess * 0.001)

func tick(delta: float) -> void:
	if not _attacks.is_empty():
		for obj: Attack in _attacks.duplicate():
			if is_instance_valid(obj) and not obj.finished:
				obj.advance(delta)
			if not is_instance_valid(obj) or obj.finished:
				_attacks.erase(obj)
	if _targets.is_empty():
		return
	_age += delta * 1000.0
	for i in range(_targets.size() - 1, -1, -1):
		if not _alive(_targets[i].target.get_ref()):
			_release(_targets[i])
			_targets.remove_at(i)
	# 同一毫秒先结算事件0，再由事件1令对象转入10号终结状态。
	while _next <= _age + 0.00001 and _next <= float(net.row[1]):
		_next += float(net.row[2])
		for item: Dictionary in _targets:
			var target := item.target.get_ref() as BaseEnemy
			if _alive(target):
				_pulse(target)
	if _age + 0.00001 >= float(net.row[1]):
		detonate(_age - float(net.row[1]))

func clear() -> void:
	for item: Dictionary in _targets:
		_release(item)
	_targets.clear()
	for obj: Attack in _attacks:
		if is_instance_valid(obj):
			obj.stop()
			obj.queue_free()
	_attacks.clear()
