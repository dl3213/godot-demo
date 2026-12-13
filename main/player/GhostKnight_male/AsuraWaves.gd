extends "res://main/player/SkillControllerBase.gd"
## 波动爆发、邪光斩、鬼印珠的原始对象。按攻击盒确认命中后才能击退，固定沙包只承伤。
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const BLAST := "skill/swordman/releasewave.skl"
const SWORD := "skill/swordman/grandwave.skl"
var blast: Dictionary
var sword: Dictionary
var orb: Dictionary
var charge_fx: Array
var _charging: Node2D
var _moving: Array[Attack] = []
var _push: Array[Dictionary] = []
var _charge_ms := 0.0
var _charged := false
var _sent := false
var _hold := ""
var _released := false

func _init(actor: BasePlayerCharacter, skills: Dictionary) -> void:
	super._init(actor)
	blast = skills[BLAST].burst.duplicate(true)
	blast.tracks = skills[BLAST].animations.basic_throw1
	sword = skills[SWORD].projectile
	orb = skills["skill/swordman/reflectguard.skl"].orb
	charge_fx = skills[SWORD].animations.wave
	player.tree_exiting.connect(clear)

func _level(slug: String, limit: int) -> int:
	return clampi(int(player.config.get("passive_levels", {}).get(slug, 0)), 0, limit)

func _spawn(source: Dictionary, point: Vector2, delay_ms: float, push: Vector2) -> Attack:
	var object := Attack.new()
	player.add_child(object)
	object.set_process(false)
	_moving.append(object)
	source.attacks[0].knockback = push
	if source.has("burst_push"):
		object.struck.connect(_push_target.bind(push.x))
	if source.has("orb_count"):
		object.struck.connect(_orb_touch.bind(object))
	if source.has("range_px"):
		source.path_origin = point
		source.distance_px = 0.0
		source.slow_until = 0.0
		object.struck.connect(_touch.bind(object))
	object.setup(player, source, point, player._facing_sign(), delay_ms)
	return object

func burst() -> void:
	var source := blast.duplicate(true)
	var tp := _level("releasewaveex", int(source.tp_max))
	source.fixed_damage *= 1.0 + float(source.tp) * tp / 100.0
	source.burst_push = true
	# 约175ms已打中，五帧攻击均由对象判定。后续光层多90ms，独立播放完整尾帧。
	player._emit_skill_audio_id("SM_WAVE")
	spawn_skill_object(source.tracks, player.global_position + Vector2(0, 47), player._facing_sign())
	source.erase("tracks")
	_spawn(source, player.global_position + Vector2(0, 47), 85.0, Vector2(200 * player._facing_sign(), -80))

func _push_target(hurt: Node, amount: float) -> void:
	var actor := hurt.get_parent() as BaseEnemy
	if actor == null or actor.is_in_group("training_targets") or actor.stats.hp <= 0:
		return
	# 工程映射：原 ATK 水平推力400，沿朝向移动200像素。只施加相对位移，保留怪物自己的AI状态。
	_push.append({"actor": weakref(actor), "amount": amount, "age": 0.0})

func prepare(action: String) -> void:
	_hold = action
	_released = false
	_charge_ms = 0.0
	_charged = false
	_sent = false
	if _level("grandwavecharge", 1) > 0:
		_charging = spawn_skill_object(charge_fx.slice(0, 2), player.global_position + Vector2(0, 47), player._facing_sign())

func release_cast() -> void:
	_released = true

## 返回真时角色可播放出刀帧。修罗邪光斩满蓄力时只加一次印。
func cast_tick(delta: float, add_seal: Callable) -> bool:
	if _sent:
		return true
	_charge_ms += delta * 1000.0
	var learned := _level("grandwavecharge", 1) > 0
	if learned and not _charged and _charge_ms >= float(sword.charge[0]):
		_charged = true
		end_charge()
		_charging = spawn_skill_object(charge_fx.slice(2), player.global_position + Vector2(0, 47), player._facing_sign())
	if _charge_ms < 165.0 or (learned and not _released and Input.is_action_pressed(_hold) and _charge_ms < 3000.0):
		return false
	_sent = true
	end_charge()
	player._emit_skill_audio_id("SM_SURA_JINGONG" if _charged else "SM_JINGONG")
	if _charged:
		add_seal.call()
	var source: Dictionary = (sword.charged if _charged else sword.normal).duplicate(true)
	var factor := float(sword.charge[2]) / 100.0 if _charged else 1.0
	var tp := _level("grandwaveex", int(sword.tp_max))
	source.fixed_damage = (float(sword.row[1]) + (float(sword.extra) if _charged else 0.0)) * (1.0 + tp * float(sword.tp) / 100.0)
	# 地下城射程列显示系数0.3。道场近身剑气碰撞时明显减速，首击后的短暂停留为工程曲线。
	source.range_px = float(sword.row[0]) * 0.3 * factor
	source.travel_speed = 440.0 * factor
	source.hit_interval_ms = float(sword.interval_ms)
	# 道场满蓄力剑气覆盖约一个半普通轨高，视觉和原生三块判定同比例放大。
	source.size_rate = factor
	source.life_ms = 2000.0
	var dir := player._facing_sign()
	var point := player.global_position + Vector2(dir * 105.0, 47.0)
	# 对象循环帧的三组攻击盒在整个动画内相同，延长保持帧，图层仍按原速循环。
	source.frames = [source.frames[0]]
	source.frames[0].delay = source.life_ms
	_spawn(source, point, 0.0, Vector2(dir * 150, -40))
	return true

func _touch(_hurt: Node, wave: Attack) -> void:
	if wave.definition.slow_until <= 0.0:
		wave.definition.slow_until = wave.age_ms + 600.0

func tick(delta: float) -> void:
	for i in range(_moving.size() - 1, -1, -1):
		var obj := _moving[i]
		if is_instance_valid(obj) and not obj.finished:
			if obj.definition.has("orb_count"):
				_move_orb(obj, delta)
			elif obj.definition.has("range_px"):
				_move(obj, delta)
			else:
				obj.advance(delta)
		if not is_instance_valid(obj) or obj.finished:
			_moving.remove_at(i)
	for i in range(_push.size() - 1, -1, -1):
		var record: Dictionary = _push[i]
		var enemy: BaseEnemy = record.actor.get_ref()
		var previous := float(record.age)
		record.age = minf(1.0, previous + delta / 0.2)
		if is_instance_valid(enemy) and enemy.stats.hp > 0.0:
			enemy.global_position.x += float(record.amount) * (pow(1.0 - previous, 2) - pow(1.0 - float(record.age), 2))
		if record.age >= 1.0 or not is_instance_valid(enemy):
			_push.remove_at(i)

func _move(obj: Attack, delta: float) -> void:
	var source := obj.definition
	var end_time := obj.age_ms + delta * 1000.0
	while not obj.finished and obj.age_ms < end_time:
		var ms := minf(12.0, end_time - obj.age_ms)
		var speed := float(source.travel_speed) * (0.2 if obj.age_ms < float(source.slow_until) else 1.0)
		source.distance_px += ms * speed * 0.001
		obj.origin = source.path_origin + Vector2(obj.facing * float(source.distance_px), 0)
		obj.update_at(obj.age_ms + ms)
		if float(source.distance_px) >= float(source.range_px):
			_retire(obj)

func send_orb(count: int) -> void:
	var source: Dictionary = orb.flight.duplicate(true)
	var row: Array = orb.row
	var tp := _level("reflectguardex", int(orb.tp_max))
	source.orb_count = int(orb.static[2]) + count * int(row[5]) + tp * int(orb.tp)
	source.size_rate = (float(row[2]) + count * float(row[6])) / 1000.0
	source.damage_multipliers = [(float(row[1]) + count * float(row[3])) / 100.0]
	source.bomb_multiplier = (float(row[7]) + count * float(row[8])) / 100.0
	source.deadline = float(row[0]) + count * float(row[4])
	source.life_ms = source.deadline + 1.0
	source.frames = [source.frames[0]]
	source.frames[0].delay = source.life_ms
	source.attack_origin_y = 10.0
	source.first_hit = -1.0
	source.hit_reset_ms = []
	source.speed = float(orb.static[0])
	var dir := player._facing_sign()
	player._emit_skill_audio_id("GHOST_BALL")
	_spawn(source, player.global_position + Vector2(105.0 * dir, -10.0), 0, Vector2(dir * 50, -10))

func _orb_touch(hurt: Node, obj: Attack) -> void:
	var source := obj.definition
	var interval := float(orb.static[1])
	if float(source.first_hit) < 0.0:
		# 多段计时从首次接触开始，空飞不消耗次数。达到上限后消失并独立爆炸。
		source.first_hit = obj.age_ms
		source.deadline = minf(source.deadline, obj.age_ms + int(source.orb_count) * interval)
		for i in range(1, int(source.orb_count)):
			source.hit_reset_ms.append(obj.age_ms + interval * i)
		# 工程映射：触碰后珠体和移动目标同步减速，固定沙包不改位移。
		source.speed *= 0.12
	var target := hurt.get_parent() as BaseEnemy
	if target != null and target.stats.hp > 0.0 and not target.is_in_group("training_targets"):
		target.ailments.apply("orb_slow_pct", 1, int(interval + 50), 88.0, player, null)

func _move_orb(obj: Attack, delta: float) -> void:
	var source := obj.definition
	var limit := obj.age_ms + delta * 1000.0
	while not obj.finished and obj.age_ms < limit:
		var next := minf(minf(obj.age_ms + 10.0, limit), source.deadline)
		obj.origin.x += (next - obj.age_ms) * 0.001 * float(source.speed) * obj.facing
		obj.update_at(next)
		if next >= float(source.deadline):
			_retire(obj)
			var bomb: Dictionary = orb.explosion.duplicate(true)
			bomb.size_rate = source.size_rate
			bomb.damage_multipliers = [source.bomb_multiplier]
			bomb.attack_origin_y = 10.0
			var blast := _spawn(bomb, obj.origin, 0.0, Vector2(100 * obj.facing, -40))
			blast.advance((limit - next) / 1000.0)
			return

func end_charge() -> void:
	if is_instance_valid(_charging) and not _charging.is_queued_for_deletion():
		_charging.call("retire")
	_charging = null

func _retire(obj: Attack) -> void:
	obj.stop()
	obj.hide()
	obj.queue_free()

func clear() -> void:
	end_charge()
	for obj in _moving:
		if is_instance_valid(obj):
			_retire(obj)
	_moving.clear()
	_push.clear()
