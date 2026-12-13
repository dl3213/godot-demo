extends "res://main/player/SkillControllerBase.gd"
## 天雷·降魔杵 24370/243，云团和落杵独立于身体动作。坐标沿用目标脚底，飞行高度在画面Y投影。
const SKILL := "skill/swordman/swordman_vajra.skl"
enum Mode { NONE, OPEN, FOLLOW, MOVE, RAIN, END }
var mode := Mode.NONE
var data: Dictionary
var _thunder: RefCounted
var _cloud: Node2D
var _base: Vector2
var _from: Vector2
var _to: Vector2
var _stage_time := 0.0
var _clock := 0.0
var _seek := 0.0
var _shoot := 0.0
var _stock := 0
var _power := 0.0
var _facing := 1.0
var _shards: Array[Dictionary] = []

func _init(actor: BasePlayerCharacter, source: Dictionary, thunder: RefCounted) -> void:
	super._init(actor)
	data = source
	_thunder = thunder

func _sky() -> Vector2:
	return _base + Vector2.UP * float(data.height)

func _swap(tracks: Array, duration: float = 0) -> void:
	if is_instance_valid(_cloud):
		_cloud.queue_free()
	var layers := tracks.duplicate(true)
	if duration > 0:
		for layer: Dictionary in layers:
			layer.loop = true
			layer.lifetime_ms = duration
	_cloud = spawn_skill_object(layers, _sky(), _facing)
	if is_instance_valid(_cloud):
		_cloud.set_process(false)

func summon() -> void:
	mode = Mode.OPEN
	_base = player.global_position + Vector2(0, 47)
	_power = player.stats.attack
	_facing = player._facing_sign()
	_stock = int(data.row[9])
	_clock = 0.0
	_stage_time = 0.0
	_swap(data.spawn)

func finish_cloud(manual: bool) -> void:
	if mode != Mode.FOLLOW:
		return
	mode = Mode.MOVE
	_stage_time = 0.0
	_from = _base
	_facing = player._facing_sign()
	_to = player.global_position + Vector2(float(data.forward) * _facing if manual else 0.0, 47)
	_stock += int(data.row[11])

func _nearest() -> BaseEnemy:
	var best: BaseEnemy
	var distance := float(data.row[10])
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var target := node as BaseEnemy
		if target == null or target.stats.hp <= 0 or target.is_queued_for_deletion():
			continue
		var dist := _base.distance_to(target.global_position)
		if dist <= distance:
			distance = dist
			best = target
	return best

func _follow() -> void:
	while _seek <= _clock:
		var diff := player.global_position + Vector2(0, 47) - _base
		_base.x = move_toward(_base.x, _base.x + diff.x, floorf(absf(diff.x) / 80.0) + 1.0)
		_base.y = move_toward(_base.y, _base.y + diff.y, floorf(absf(diff.y) / 80.0) + 1.0)
		_seek += float(data.seek_ms)
	if _clock >= float(data.row[7]):
		finish_cloud(false)
		return
	if _clock < _shoot or _stock <= 0:
		return
	var target := _nearest()
	_shoot += float(data.row[8])
	if target == null:
		return
	spawn_skill_object(data.flashes.pick_random(), _sky(), _facing)
	var count := mini(_stock, int(data.volley))
	for i in count:
		_throw(target.global_position, i * float(data.shot_ms), false)
	_stock -= count
	# 源事件2以200ms连发三次，结束后事件1在原间隔上增加1000ms。
	_shoot += (count - 1) * float(data.shot_ms) + 1000.0

func _bonus(hurt: HurtBox, _snapshot: Dictionary) -> float:
	var actor := hurt.get_parent() as BaseEnemy
	return 1.5 if actor != null and actor.ailments.active.has("lightning") else 1.0

func _attack(source: Dictionary, point: Vector2, column: int, delay: float) -> Node2D:
	var cfg := source.duplicate()
	cfg.fixed_damage = _power * float(data.row[column]) / 100.0
	cfg.target_multiplier = _bonus
	cfg.attack_origin_y = -47
	return _thunder.call("_launch", cfg, point, _facing, data.row.slice(3, 7), delay)

func _throw(point: Vector2, delay: float, rain: bool) -> void:
	var start := point + Vector2.UP * float(data.height) if rain else _sky()
	var shard: Dictionary = data.shards.pick_random().duplicate(true)
	var flight := 80.0 if rain else float(shard.frames[0].delay)
	var wait := 1300.0 if rain else 1000.0
	var motion := (point - start) * 1000.0 / flight
	shard.motion_velocity = [motion.x * _facing, motion.y]
	shard.motion_ms = flight
	shard.frames[1].delay = wait
	shard.tracks[0].frames[1].delay = wait
	var obj := _attack(shard, start, 0, delay)
	# 只旋转飞行贴图，落地方向保持与原 ANI 一致。落地标记在第一帧结束。
	if is_instance_valid(obj.renderer):
		obj.renderer.rotation = -atan2(motion.x, motion.y)
	_shards.append({"ref": weakref(obj), "at": point, "time": _clock + delay + flight, "landed": false})
	_attack(data.crack, point, 12 if rain else 0, delay + float(shard.frames[0].delay) + wait)

func _ground() -> void:
	for i in range(_shards.size() - 1, -1, -1):
		var item := _shards[i]
		var obj := item.ref.get_ref() as Node2D
		if not is_instance_valid(obj) or obj.is_queued_for_deletion():
			if is_instance_valid(item.get("effect")):
				item.effect.queue_free()
			_shards.remove_at(i)
		elif not item.landed and _clock >= float(item.time):
			item.landed = true
			CombatCamera.request(player, "vajra_drop")
			item.effect = spawn_skill_object(data.drop, item.at, _facing)
			if is_instance_valid(obj.renderer):
				obj.renderer.rotation = 0.0

func tick(delta: float) -> void:
	if mode == Mode.NONE and _shards.is_empty():
		return
	var step := delta * 1000.0
	_clock += step
	_stage_time += step
	_ground()
	if is_instance_valid(_cloud):
		_cloud.call("update_at", float(_cloud.get("elapsed_ms")) + step)
	match mode:
		Mode.OPEN:
			if _stage_time >= 1120.0:
				mode = Mode.FOLLOW
				_stage_time -= 1120.0
				_seek = _clock
				_shoot = _clock
				_swap(data.follow, float(data.row[7]) + 6000.0)
				_follow()
		Mode.FOLLOW:
			_follow()
		Mode.MOVE:
			_base = _from.lerp(_to, minf(1.0, _stage_time / float(data.move_ms)))
			if _stage_time >= float(data.move_ms):
				mode = Mode.RAIN
				_shoot = _clock
		Mode.RAIN:
			while _stock > 0 and _clock + 0.00001 >= _shoot:
				_throw(_base + Vector2(randi_range(-80, 80), randi_range(-35, 35)), 0.0, true)
				_stock -= 1
				_shoot += float(data.storm_ms)
			if _stock == 0:
				mode = Mode.END
				_stage_time = 0.0
				player._emit_skill_audio_id("VAJRA_CHANGE")
				_swap(data.leave)
				_attack(data.lance, _base + Vector2.DOWN, 1, 0.0)
				_attack(data.blast, _base + Vector2.DOWN * 2.0, 2, 0.0)
		Mode.END:
			if _stage_time >= 1440.0 and _stage_time - step < 1440.0:
				CombatCamera.request(player, "vajra_change")
			if _stage_time >= 2480.0:
				mode = Mode.NONE
	if is_instance_valid(_cloud):
		_cloud.global_position = _sky()

func clear() -> void:
	if is_instance_valid(_cloud):
		_cloud.queue_free()
	_cloud = null
	for item: Dictionary in _shards:
		if is_instance_valid(item.get("effect")):
			item.effect.queue_free()
	_shards.clear()
	mode = Mode.NONE
