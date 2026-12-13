extends "res://main/player/SkillControllerBase.gd"
## 邪光波动阵。起手与扩散沿用原 ANI 的逐帧盒，拘束阶段按目标独立计时。
const SKILL := "skill/swordman/shockwavearea.skl"
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Field := preload("res://main/player/GhostKnight_male/GhostField.gd")

var data: Dictionary
var _traps: Array[Dictionary] = []
var _attacks: Array[Attack] = []

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	super._init(actor)
	data = source

func slam() -> void:
	var facing := player._facing_sign()
	var origin := player.global_position + Vector2(0, 47)
	# 手部与武器的攻击由相同的原始身体帧接管，避免第一帧与普通身体攻击重复结算。
	var strike: Dictionary = data.smash.duplicate(true)
	strike.damage_multipliers = [float(data.row[0]) * 0.01]
	_spawn(strike, origin, facing)
	var center := origin + Vector2(150 * facing, 0)
	var ring := spawn_skill_object(data.area, center, facing)
	if is_instance_valid(ring):
		ring.scale = Vector2.ONE * float(data.row[4]) / 400.0
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var target := node as BaseEnemy
		if target == null or target.stats.hp <= 0.0 or target.is_queued_for_deletion():
			continue
		# 工程映射：按落点投影椭圆选敌。球跟目标，地面圈固定，离开施法动作也不中断。
		if Field.projected_distance(target.global_position, center) > float(data.row[4]) * 0.5:
			continue
		var visual := _attach_status(target.hurt_box, data.hold, "hold")
		var trap := {"actor": weakref(target), "visual": visual, "elapsed": 0.0, "sent": 0,
			"facing": facing, "power": player.stats.attack}
		if not target.is_in_group("training_targets"):
			target.ailments.apply("hold", 1, data.static[1], 0.0, player, null)
		_traps.append(trap)

func _spawn(source: Dictionary, point: Vector2, facing: float) -> Attack:
	var obj := Attack.new()
	player.add_child(obj)
	obj.set_process(false)
	_attacks.append(obj)
	source.attack_origin_y = -47
	obj.setup(player, source, point, facing)
	return obj

func _pulse(trap: Dictionary, target: BaseEnemy) -> void:
	# Hold1/2 均无攻击盒。仅对已束缚者结算，周围的其它目标只吃扩散盒。
	var hit := HitBox.new()
	hit.collision_layer = 0
	hit.collision_mask = 0
	player.add_child(hit)
	hit.damage = float(trap.power) * float(data.row[1]) * 0.01
	hit.knockback = Vector2.ZERO
	hit.feedback_snapshot = HitFeedback.for_player(player, "", data.attack, true)
	hit.feedback_snapshot.skill_key = SKILL
	hit.feedback_snapshot.facing = trap.facing
	target.hurt_box.receive_hit(hit, true)
	hit.queue_free()

func _explode(trap: Dictionary, target: BaseEnemy, excess: float) -> void:
	var source: Dictionary = data.last.duplicate(true)
	source.fixed_damage = data.row[3]
	source.attacks[0].knockback = Vector2(float(trap.facing) * 200, -200)
	var ratio := float(trap.power) * float(data.row[2]) * 0.01 / float(source.fixed_damage)
	source.target_multiplier = _ratio.bind(target.hurt_box.get_instance_id(), ratio)
	var obj := _spawn(source, target.global_position, trap.facing)
	if excess > 0.0:
		obj.advance(excess / 1000.0)

func _ratio(hurt: HurtBox, _snapshot: Dictionary, primary: int, ratio: float) -> float:
	return ratio if hurt.get_instance_id() == primary else 1.0

func tick(delta: float) -> void:
	if _attacks.is_empty() and _traps.is_empty():
		return
	for obj: Attack in _attacks.duplicate():
		if is_instance_valid(obj) and not obj.finished:
			obj.advance(delta)
		if not is_instance_valid(obj) or obj.finished:
			_attacks.erase(obj)
	var duration := float(data.static[1])
	var count := int(data.static[2])
	var sounded := false
	for trap: Dictionary in _traps.duplicate():
		var target := trap.actor.get_ref() as BaseEnemy
		trap.elapsed += delta * 1000.0
		if is_instance_valid(target) and target.stats.hp > 0 and not target.is_queued_for_deletion():
			while trap.sent < count and trap.elapsed + 0.00001 >= (int(trap.sent) + 1) * duration / (count + 1):
				_pulse(trap, target)
				trap.sent += 1
				if not is_instance_valid(target) or target.stats.hp <= 0 or target.is_queued_for_deletion():
					break
			if is_instance_valid(target) and target.stats.hp > 0 and not target.is_queued_for_deletion():
				if trap.elapsed + 0.00001 < duration:
					continue
				if not sounded:
					player._emit_skill_audio_id("JAKYEOL_FLASH")
					sounded = true
				_explode(trap, target, trap.elapsed - duration)
		_release(trap)
		_traps.erase(trap)

func _release(trap: Dictionary) -> void:
	if is_instance_valid(trap.visual):
		trap.visual.queue_free()

func clear() -> void:
	for trap: Dictionary in _traps:
		_release(trap)
	_traps.clear()
	for obj: Attack in _attacks:
		if is_instance_valid(obj):
			obj.stop()
			obj.queue_free()
	_attacks.clear()
