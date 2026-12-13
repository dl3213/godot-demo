extends "res://main/player/SkillControllerBase.gd"
## 冰火波动剑共用身体动作，独立对象出生后锁定位置与方向。离体阶段不占用角色动作。
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Freeze := preload("res://main/player/GhostKnight_male/GhostField.gd")
const PREFIX := "skill/swordman/"
const ICE := PREFIX + "icewave.skl"
const FIRE := PREFIX + "firewave.skl"
const ICE_EX := PREFIX + "icewaveex.skl"
const FIRE_EX := PREFIX + "firewaveex.skl"
var data: Dictionary = {}
var objects: Array[Attack] = []
var _freeze: Freeze

func _init(actor: BasePlayerCharacter, skills: Dictionary) -> void:
	super._init(actor)
	# 冰冻状态沿用同一组公共冰晶动画和受击高度适配，独立于冰霜之萨亚的阵体。
	_freeze = Freeze.new(actor, "", {"freeze": skills[PREFIX + "saya.skl"].field.freeze})
	_freeze.direction = 1.0
	for id: String in [ICE, FIRE, ICE_EX, FIRE_EX]:
		data[id] = skills[id].element

func send(id: String) -> void:
	var source: Dictionary = data[id]
	var facing := player._facing_sign()
	var point := player.global_position + Vector2(0, 47)
	var row: Array = source.row
	player._emit_skill_audio_id("ICEWAVE_CREATE" if id in [ICE, ICE_EX] else "FIREWAVE_CREATE")
	var passives: Dictionary = player.config.get("passive_levels", {})
	match id:
		ICE:
			var tp := clampi(int(passives.get("icewaveexp", 0)), 0, int(source.tp_max))
			var count := int(row[1]) + tp * int(source.tp[0])
			var power := float(row[3]) * (1.0 + 0.01 * tp * float(source.tp[1]))
			# 道场小冰柱沿一条线推进。首柱位置、间距和速度是工程映射。
			var spacing := float(source.static[1]) / float(row[1])
			for i in count:
				var pillar: Dictionary = source.columns.pick_random().duplicate(true)
				pillar.size_rate = float(row[2]) / 100.0
				pillar.life_ms = 480.0
				if i == 0:
					pillar.frames[0].sounds = ["ICEWAVE_RISE"]
				_spawn(pillar, point + Vector2(facing * (60 + i * spacing), 0), i * 90.0, power, id)
		ICE_EX:
			# WaveSword 子状态100，两路 24328/125 各自递推，第一对共用原点。末段只在各自到期时发生。
			for side: int in [-1, 1]:
				for i in int(row[1]):
					var roll := randi_range(0, 7)
					var variant := 1 if roll <= 2 else (0 if roll == 7 else roll - 1)
					var pillar: Dictionary = source.column.duplicate(true)
					pillar.tracks = source.layers[variant].duplicate(true)
					pillar.life_ms = source.duration
					for track: Dictionary in pillar.tracks:
						# 主冰柱成型后保持，电光层循环至碎裂。
						if track == pillar.tracks.front():
							track.frames.back().delay += float(source.duration)
						else:
							track.lifetime_ms = source.duration
					var offset := Vector2(facing * float(source.advance_px) * (i + 1), 1 + side * i * float(source.depth_px))
					var wait := float(i * int(source.step_ms))
					_spawn(pillar, point + offset, wait, row[3], id)
					var shatter: Dictionary = source.shatter.duplicate(true)
					shatter.life_ms = 701.0
					if side == -1 and i == 0:
						shatter.frames[0].sounds = ["ICEWAVE_PARTICLE"]
					_spawn(shatter, point + offset - Vector2(0, source.height), wait + float(source.duration), row[7], "")
		FIRE:
			var tp := clampi(int(passives.get("firewaveexp", 0)), 0, int(source.tp_max))
			var flame: Dictionary = source.flame.duplicate(true)
			# flame.act 三次 RESET，249951 本身无攻击，不能再附加旧版子爆炸伤害。
			flame.life_ms = 1280.0
			flame.attacks[0].knockback = Vector2(facing * 160, -20)
			_spawn(flame, point, 0, float(row[0]) * (1.0 + 0.01 * tp * float(source.tp[0])), "")
		FIRE_EX:
			# 道场火球落地中心约身前300px。分层位置为工程映射，持续及命中间隔取地下城表。
			var center := point + Vector2(facing * 300.0, 0)
			var front: Dictionary = source.front.duplicate(true)
			front.life_ms = 700.0
			_spawn(front, point, 0, row[0], "")
			_spawn(source.zone, center, source.static[0], row[2], id)
			var last: Dictionary = source.last.duplicate(true)
			last.frames[0].sounds = ["B_FIRE_EXPLOSION"]
			_spawn(last, center, float(source.static[0]) + float(source.static[1]), row[1], id)

func _spawn(definition: Dictionary, point: Vector2, wait: float, damage: float, status: String) -> void:
	var obj := Attack.new()
	player.add_child(obj)
	obj.set_process(false)
	objects.append(obj)
	if status != "":
		obj.struck.connect(_apply_status.bind(status))
	var layer := definition.duplicate()
	layer.fixed_damage = damage
	layer.attack_origin_y = -47
	obj.setup(player, layer, point, player._facing_sign(), wait)

func _apply_status(hurt: Node, id: String) -> void:
	var target := hurt.get_parent() as BaseEnemy
	if target == null or target.stats.hp <= 0:
		return
	var src: Dictionary = data[id]
	var row: Array = src.row
	if id == FIRE_EX:
		if randf() * 1000.0 >= float(row[3]):
			return
		var effect := spawn_skill_object(src.burn, target.global_position)
		if is_instance_valid(effect):
			effect.reparent(target, false)
			effect.top_level = false
			effect.position = Vector2.ZERO
		# 工程映射：按原表持续时间刷新单目标灼伤，周围溅射尚未校准。
		target.ailments.apply("burn", row[4], row[5], row[6], player, effect, row[9])
		return
	if id == ICE_EX and not target.is_in_group("training_targets") and not target.ailments.active.has("hold"):
		target.ailments.apply("hold", 1, src.hold_ms, 0.0, player, null)
	if randf() * 1000.0 < float(row[4]):
		_freeze.freeze_target(target, int(row[5]), int(row[6]))

func tick(delta: float) -> void:
	for i in range(objects.size() - 1, -1, -1):
		if i >= objects.size():
			continue
		var obj := objects[i]
		if is_instance_valid(obj) and not obj.finished:
			obj.advance(delta)
		if i < objects.size() and (not is_instance_valid(obj) or obj.finished):
			objects.remove_at(i)

func clear() -> void:
	for obj: Attack in objects:
		if is_instance_valid(obj):
			obj.stop()
			obj.queue_free()
	objects.clear()
