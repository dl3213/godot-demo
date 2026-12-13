extends "res://main/player/SkillControllerBase.gd"
## 不动明王阵。道场中先举臂起阵，头顶聚珠，再沿椭圆绕行，收势时每珠原地爆炸。
## 半径、纵深、加速幅度与身体保持帧均为工程映射。攻击盒和爆炸帧来自原对象。
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const HEIGHT := 135.0
const RADIUS := 130.0
const DEPTH := 35.0
const STEP := 12.0
var data: Dictionary
var layers: Array
var center: Vector2
var field: Node2D
var gather: Node2D
var beads: Array[Attack] = []
var bombs: Array[Attack] = []
var _count := 0
var _facing := 1.0
var _time := 0.0
var _speed := 1.0
var _loop := -1
var _power := Vector2.ZERO
var _tail_ms := 0.0
var exploded := false

func _init(actor: BasePlayerCharacter, node: Dictionary) -> void:
	super._init(actor)
	data = node.spin
	layers = node.animations.wavespinareabomb
	actor.tree_exiting.connect(stop)

func start(count: int) -> void:
	stop()
	_count = count
	_facing = player._facing_sign()
	center = player.global_position + Vector2(0, 47)
	_time = 0.0
	_speed = 1.0
	exploded = false
	_tail_ms = 0.0
	var tp := clampi(int(player.config.get("passive_levels", {}).get("wavespinareaex", 0)), 0, int(data.tp_max))
	_power = Vector2(float(data.row[0]) * (1.0 + tp * float(data.tp[0]) / 100.0),
		float(data.row[1]) * (1.0 + tp * float(data.tp[1]) / 100.0))
	player._emit_skill_audio_id("SM_BOODONG_START")
	active = true

func accelerate() -> void:
	if _time >= float(data.cast_ms) and not exploded:
		_speed = minf(1.65, _speed + 0.08)

func tick(delta: float) -> bool:
	if not active:
		return true
	if Input.is_action_just_pressed("attack"):
		accelerate()
	var target := _time + delta * 1000.0 * _speed
	var begin := float(data.cast_ms)
	var duration := float(data.static[0])
	var turn := float(data.static[1])
	while active and _time < target:
		_time = minf(_time + STEP, target)
		var age := _time - begin
		if age < 0.0:
			continue
		if age < duration:
			if not is_instance_valid(field):
				field = spawn_skill_object(layers.slice(0, int(data.count)), center, _facing)
				field.set_process(false)
				gather = spawn_skill_object(layers.slice(int(data.count)), center + Vector2.UP * HEIGHT, _facing)
				gather.set_process(false)
				_loop = Attack.play_loop(player, "BOODONG_CIRCLE_LOOP")
			field.call("update_at", age)
			if is_instance_valid(gather) and not gather.is_queued_for_deletion():
				gather.call("update_at", age)
			if age >= turn:
				if beads.is_empty():
					_create_beads(duration - turn, turn)
				for i in beads.size():
					var bead := beads[i]
					bead.origin = _point(i, age - turn, turn)
					bead.update_at(age - turn)
		else:
			if not exploded:
				_explode()
			for blast: Variant in bombs:
				if is_instance_valid(blast) and not blast.finished:
					blast.update_at(age - duration)
			if age >= duration + _tail_ms:
				return true
	return not active

func _point(index: int, ms: float, turn: float) -> Vector2:
	var angle := TAU * (ms / turn + float(index) / _count)
	var radius := RADIUS * minf(ms / 220.0, 1.0)
	return center + Vector2(-sin(angle) * radius * _facing, cos(angle) * DEPTH - HEIGHT)

func _spawn(source: Dictionary, point: Vector2, damage: float, push: Vector2) -> Attack:
	var object := Attack.new()
	player.add_child(object)
	object.set_process(false)
	source.attack_origin_y = HEIGHT - 47.0
	source.fixed_damage = damage
	source.attacks[0].knockback = push
	object.setup(player, source, point, _facing)
	return object

func _create_beads(duration: float, turn: float) -> void:
	for i in _count:
		var source: Dictionary = data.bead.duplicate(true)
		# 单帧对象由角色状态持续驱动，原始盒在整段时间保持，绕行每圈单独登记命中。
		source.frames[0].delay = duration
		source.hit_interval_ms = turn
		# 热态叠层只在临近爆炸的最后一段播放。
		for track: Dictionary in source.tracks:
			if str(track.ani).ends_with("areahot.ani"):
				track.start_ms = duration - 500.0
			track.lifetime_ms = duration - float(track.start_ms)
		beads.append(_spawn(source, _point(i, 0.0, turn), _power.x, Vector2(0, -50)))

func _explode() -> void:
	exploded = true
	_stop_loop()
	player._emit_skill_audio_id("SM_BOODONG_EXLPOSION")
	player._emit_skill_audio_id("BOODONG_EXPLOSION")
	for i in beads.size():
		var bead := beads[i]
		var source: Dictionary = data.bombs[i % data.bombs.size()].duplicate(true)
		var dir := 1.0 if bead.origin.x >= center.x else -1.0
		bombs.append(_spawn(source, bead.origin, _power.y, Vector2(dir * 150, -60)))
		_tail_ms = maxf(_tail_ms, bombs.back().life_ms)
		bead.stop()
		bead.queue_free()
	beads.clear()
	_clear_visuals()

func _stop_loop() -> void:
	if _loop >= 0:
		var manager := player._audio_manager()
		if is_instance_valid(manager):
			manager.stop_scoped_sfx(_loop)
		_loop = -1

func _clear_visuals() -> void:
	for node: Variant in [field, gather]:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.call("retire")
	field = null
	gather = null

func stop() -> void:
	active = false
	_stop_loop()
	_clear_visuals()
	for object: Variant in beads + bombs:
		if is_instance_valid(object) and not object.is_queued_for_deletion():
			object.stop()
			object.queue_free()
	beads.clear()
	bombs.clear()
