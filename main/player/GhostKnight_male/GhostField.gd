extends "res://main/player/SkillControllerBase.gd"
## 一招一份世界时钟。阵体按脚底椭圆选敌，使用原 OBJ 的 ATK 反馈，不借用角色当前的刀盒。
## 原生场地对象没有逐帧刀盒。投影、寻敌路线、附身点和异常抗性折算为工程映射。

var data: Dictionary
var origin: Vector2
var direction: float
var duration_ms: float
var _next_pulse: float
var _next_ice: float
var _ice_left: int
var _power: float
var _tp: int
var _visual: Node2D
var _children: Array[Dictionary] = []

func _init(actor: BasePlayerCharacter, id: String, source: Dictionary) -> void:
	super._init(actor)
	key = id
	data = source

func summon() -> void:
	clear_field()
	active = true
	elapsed_ms = 0.0
	direction = player._facing_sign()
	origin = player.global_position + Vector2(direction * float(data.forward), 47.0)
	_power = player.stats.attack
	_tp = clampi(int(player.config.get("passive_levels", {}).get(data.get("tp", ""), 0)), 0, int(data.get("tp_max", 0)))
	duration_ms = float(data.duration_ms)
	if data.kind == "saya":
		duration_ms *= 1.0 + _tp * float(data.tp_value) * 0.01
	_next_pulse = float(data.interval_ms) if data.kind == "epidemicrasa" else 0.0
	_next_ice = 0.0
	_ice_left = int(data.get("count", 0))
	var layers: Array = data.appear.duplicate()
	for track: Dictionary in data.ghost:
		var part := track.duplicate()
		part.lifetime_ms = duration_ms + float(data.fade_ms)
		part.alpha_curve = [[0, 0], [data.appear_ms, 190], [duration_ms, 190], [part.lifetime_ms, 0]]
		layers.append(part)
	for track: Dictionary in data.stay:
		var part := track.duplicate()
		part.start_ms += float(data.appear_ms)
		part.lifetime_ms = duration_ms - float(part.start_ms)
		layers.append(part)
	for track: Dictionary in data.fade:
		var part := track.duplicate()
		part.start_ms += duration_ms
		layers.append(part)
	_visual = spawn_skill_object(layers, origin, direction)
	if data.has("sound"):
		player._emit_skill_audio_id(data.sound)
	tick(0.0)

func _alive(actor: BaseEnemy) -> bool:
	return is_instance_valid(actor) and actor.is_inside_tree() and not actor.is_queued_for_deletion() \
		and actor.stats != null and actor.stats.hp > 0.0 and is_instance_valid(actor.hurt_box)

func _targets() -> Array[BaseEnemy]:
	var result: Array[BaseEnemy] = []
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var actor := node as BaseEnemy
		if _alive(actor) and projected_distance(actor.global_position, origin) <= float(data.radius):
			result.append(actor)
	return result

static func projected_distance(a: Vector2, b: Vector2) -> float:
	return ((a - b) / Vector2(1.0, 0.28)).length()

func tick(delta: float) -> void:
	if not active:
		return
	var stop := elapsed_ms + delta * 1000.0
	# 大帧按事件顺序补齐，防止帧率改变结晶总数或把消失时刻也算一击。
	while true:
		var at := minf(_next_pulse, _next_ice) if _ice_left > 0 else _next_pulse
		if at >= duration_ms or at > stop + 0.00001:
			break
		elapsed_ms = at
		var targets := _targets()
		if at == _next_pulse:
			_next_pulse += float(data.interval_ms)
			if data.kind == "epidemicrasa":
				_spawn_ghost(targets)
			else:
				for actor: BaseEnemy in targets:
					if data.kind == "bremen":
						_weaken(actor)
					else:
						_hit(actor, false)
		if _ice_left > 0 and at == _next_ice:
			_next_ice += float(data.ice_interval_ms)
			_spawn_ice(targets)
			_ice_left -= 1
	elapsed_ms = stop
	for i in range(_children.size() - 1, -1, -1):
		if i >= _children.size():
			continue
		var item := _children[i]
		if item.has("ice"):
			_tick_ice(item)
		else:
			_tick_ghost(item)
		if item.done:
			_remove(i)
	active = elapsed_ms < duration_ms or not _children.is_empty()

func _weaken(actor: BaseEnemy) -> void:
	var scale := 1.0 + _tp * float(data.tp_value) * 0.01
	# 保留减防原值，当前伤害系统不结算护甲。短租约在离阵后自动失效。
	for kind: String in ["resistance", "magic_def", "physical_def"]:
		if kind == "physical_def" and _tp == 0:
			continue
		var power := float(data[kind]) * (1.0 if kind == "resistance" else scale)
		actor.ailments.apply("bremen_" + kind, 1, int(data.interval_ms) + 20, power, player, null)

func _hit(actor: BaseEnemy, ice: bool) -> void:
	if not _alive(actor):
		return
	var hit := HitBox.new()
	hit.collision_layer = 0
	hit.collision_mask = 0
	player.add_child(hit)
	hit.damage = _power * float(data.ice_multiplier if ice else data.multiplier)
	hit.knockback = Vector2.ZERO if ice else Vector2(direction * 15.0, -2.0)
	hit.feedback_snapshot = HitFeedback.for_player(player, "", data.ice_atk if ice else data.atk, true)
	hit.feedback_snapshot.skill_key = key
	hit.feedback_snapshot.facing = direction
	hit.hit_resolved.connect(_resolved.bind(actor, ice))
	actor.hurt_box.receive_hit(hit, true)
	hit.queue_free()

func _resolved(_target: Node, _damage: float, feedback: Dictionary, actor: BaseEnemy, ice: bool) -> void:
	if not str(feedback.get("hit_audio", "")).is_empty():
		player._emit_skill_audio_id(feedback.hit_audio)
	if ice or not _alive(actor) or not _roll(actor, data.chance):
		return
	freeze_target(actor, data.level, data.freeze_ms)

func freeze_target(actor: BaseEnemy, level: int, duration: int) -> void:
	# 冰晶形成、维持、破裂共用同一个目标锚点。解冻后碎冰独立播完。
	var layers: Array = []
	# 0～3 与 4～7 裁剪范围逐帧相同，分别是背面和正面；8～17 只是扫光。
	for i in 3:
		for track: Dictionary in data.freeze[i]:
			var part := track.duplicate(true)
			if i < 2:
				part.layer = 9999 if i == 0 else 10000
				part.frames.back().delay += duration - 200
			else:
				part.lifetime_ms = duration
			layers.append(part)
	var sprite := _follow(actor, layers, Vector2.ZERO)
	# 工程映射：以目标实际受击高度缩放，保留脚底锚点。
	var scale_factor := 1.0
	for shape: Node in actor.hurt_box.get_children():
		if shape is CollisionShape2D and not shape.disabled and shape.shape != null:
			var bounds: Rect2 = (actor.global_transform.affine_inverse() * shape.global_transform) * shape.shape.get_rect()
			scale_factor = clampf(-bounds.position.y / 130.0, 0.6, 1.6)
			break
	if is_instance_valid(sprite):
		sprite.scale = Vector2.ONE * scale_factor
	actor.ailments.apply("freeze", level, duration, 0.0, player, sprite)
	actor.ailments.active.freeze.scale_factor = scale_factor
	var thaw := _thaw.bind(actor)
	if not actor.ailments.thawed.is_connected(thaw):
		actor.ailments.thawed.connect(thaw, CONNECT_ONE_SHOT)

func _thaw(state: Dictionary, actor: BaseEnemy) -> void:
	if _alive(actor) and is_instance_valid(player) and player.is_inside_tree() and is_instance_valid(state.source) and state.source == player:
		var pieces := spawn_skill_object(data.freeze[3], actor.global_position)
		if is_instance_valid(pieces):
			pieces.scale = Vector2.ONE * float(state.get("scale_factor", 1.0))

func _roll(actor: BaseEnemy, permil: float) -> bool:
	var bonus := float(actor.ailments.active.get("bremen_resistance", {}).get("power", 0.0))
	return randf() * 1000.0 < permil + bonus * 10.0

func _follow(actor: BaseEnemy, tracks: Array, offset: Vector2) -> Node2D:
	var fx := spawn_skill_object(tracks, actor.global_position, direction)
	if is_instance_valid(fx):
		fx.reparent(actor, false)
		fx.top_level = false
		fx.position = offset
	return fx

func _timed(tracks: Array, ms: float) -> Array:
	var layers: Array = []
	for track: Dictionary in tracks:
		if float(track.start_ms) < ms:
			var part := track.duplicate()
			part.lifetime_ms = ms - float(track.start_ms)
			layers.append(part)
	return layers

func _spawn_ice(targets: Array[BaseEnemy]) -> void:
	var victim: BaseEnemy = null
	if not targets.is_empty():
		victim = targets[_ice_left % targets.size()]
	# 工程映射：以阵内目标附近为凝结点，空阵在阵心周围凝结，未锁定时不送达伤害。
	var anchor := victim.global_position if _alive(victim) else origin
	var point := anchor + Vector2(randf_range(-85.0, 85.0), randf_range(-16.0, 16.0) - 60.0)
	_children.append({"ice": true, "target": victim, "born": elapsed_ms, "point": point, "phase": 0,
		"sprite": spawn_skill_object(_timed(data.ready, 300.0), point, direction), "done": false})

func _replace(item: Dictionary, layers: Array, point: Vector2) -> void:
	if is_instance_valid(item.sprite):
		item.sprite.retire()
	item.phase += 1
	item.sprite = spawn_skill_object(layers, point, direction)

func _tick_ice(item: Dictionary) -> void:
	var age := elapsed_ms - float(item.born)
	var point: Vector2 = item.point
	if age >= 300.0 and item.phase == 0:
		_replace(item, _timed(data.start, data.start_ms), point)
	var flight := age - 300.0 - float(data.start_ms)
	if flight < 0.0:
		return
	if item.phase == 1:
		_replace(item, _timed(data.fly, 240.0), point)
	var actor: BaseEnemy = item.target if is_instance_valid(item.target) else null
	if not _alive(actor) or projected_distance(actor.global_position, point + Vector2(0, 60)) > float(data.seek_radius):
		actor = null
	if actor != null:
		point = point.lerp(actor.global_position + Vector2(0, -60), clampf(flight / 240.0, 0, 1))
	if is_instance_valid(item.sprite):
		item.sprite.global_position = point
	if flight >= 240.0:
		item.done = true
		spawn_skill_object(data.end, point, direction)
		if actor != null:
			_hit(actor, true)

const Probe := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")

func _spawn_ghost(targets: Array[BaseEnemy]) -> void:
	if _children.size() >= int(data.max_ghosts):
		return
	var best := int(data.per_target) + _tp * int(data.tp_value)
	var victim: BaseEnemy
	for actor: BaseEnemy in targets:
		var count := 0
		for other: Dictionary in _children:
			if is_instance_valid(other.target) and other.target == actor:
				count += 1
		if count < best:
			victim = actor
			best = count
	if victim == null:
		return
	var point := victim.global_position + Vector2(direction * (best * 20 - 40), 0)
	_children.append({"target": victim, "born": elapsed_ms, "point": point, "phase": 0,
		"sprite": spawn_skill_object(data.startup, point, direction), "done": false,
		"slot": best, "probe": null, "contact": false})

func _tick_ghost(item: Dictionary) -> void:
	if not is_instance_valid(item.target) or not _alive(item.target):
		item.done = true
		return
	var victim: BaseEnemy = item.target
	var age := elapsed_ms - float(item.born)
	if item.phase < 2 and (elapsed_ms >= duration_ms or projected_distance(victim.global_position, origin) > float(data.radius)):
		item.done = true
		return
	if item.phase == 0 and age >= float(data.startup_ms):
		_replace(item, _timed(data.walk, 3000.0), item.point)
		var probe := Probe.new()
		player.add_child(probe)
		item.probe = probe
		probe.contact.connect(_contact.bind(item))
		# 行走点在脚下，沿用独立贴地对象的 -47 判定补偿。
		probe.setup(player, {"contact_only": true, "frames": data.contact, "attack_origin_y": -47,
			"attacks": [{"source": data.atk}], "hit_interval_ms": 100}, item.point, direction)
	if item.phase == 1:
		var progress := clampf((age - float(data.startup_ms)) / 400.0, 0.0, 1.0)
		var point := Vector2(item.point).lerp(victim.global_position, progress)
		if is_instance_valid(item.sprite):
			item.sprite.global_position = point
		if is_instance_valid(item.probe):
			item.probe.origin = point
		if item.contact:
			_stop_probe(item)
			_replace(item, data.grab, victim.global_position)
			item.born = elapsed_ms
			_afflict(victim)
		elif age >= float(data.startup_ms) + 600.0:
			item.done = true
		return
	if item.phase >= 2:
		var offset := Vector2((int(item.slot) - 1) * 18, -20 - int(item.slot) * 16)
		if item.phase == 2 and age >= float(data.grab_ms):
			_replace(item, _timed(data.attached, float(data.attach_ms) - float(data.grab_ms)), victim.global_position + offset)
		if is_instance_valid(item.sprite):
			item.sprite.global_position = victim.global_position + offset
		item.done = age >= float(data.attach_ms)

func _contact(hurt: Node, item: Dictionary) -> void:
	if is_instance_valid(item.target) and hurt == item.target.hurt_box:
		item.contact = true

func _afflict(actor: BaseEnemy) -> void:
	for stat: String in ["slow_pct", "physical_def", "recovery"]:
		actor.ailments.apply("rasa_" + stat, 1, data.attach_ms, data[stat], player, null)
	# 工程映射：同一目标优先附加未生效的异常，已集齐则随机刷新一种。
	var pool: Array = data.ailments.filter(func(a: Dictionary) -> bool: return not actor.ailments.active.has(a.kind))
	var ailment: Dictionary = (data.ailments if pool.is_empty() else pool).pick_random()
	if _roll(actor, ailment.chance):
		var kind := str(ailment.kind)
		var fx := _attach_status(actor.hurt_box, ailment.tracks, kind)
		actor.ailments.apply(kind, ailment.level, ailment.ms, ailment.power, player, fx, 0 if kind == "blind" else 500)

func _stop_probe(item: Dictionary) -> void:
	if is_instance_valid(item.get("probe")):
		item.probe.stop()
		item.probe.queue_free()
		item.probe = null

func _remove(i: int) -> void:
	var item: Dictionary = _children.pop_at(i)
	_stop_probe(item)
	if is_instance_valid(item.sprite):
		item.sprite.retire()

func clear_field() -> void:
	active = false
	if is_instance_valid(_visual):
		_visual.retire()
	_visual = null
	while not _children.is_empty():
		_remove(_children.size() - 1)
