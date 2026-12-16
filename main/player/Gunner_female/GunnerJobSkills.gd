extends RefCounted
## 女枪转职。由原生身体段驱动离体技能，出生时固定朝向、判定与伤害快照。
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Buffs := preload("res://main/player/SkillBuffs.gd")
const AMMO := ["freezebullet", "armorbullet", "flamebullet"]
var player: BasePlayerCharacter
var definitions: Dictionary
var buffs: Buffs
var objects: Array[AttackObject] = []
var pending: Array[AttackObject] = []
var machines: Array[AttackObject] = []
# G-1 的一级持续时间独立于单次射击动作。改装替换已有机体，换职与死亡清空。
const CORONA := "skill/atgunner/g1.skl"
const MODS := ["skill/atgunner/g0.skl", "skill/atgunner/g2.skl", "skill/atgunner/g3.skl"]
var g_time_ms: float:
	get:
		return buffs.remaining_ms("g1")
var _g_cycle: Array = []
var _g_form := ""
var g_units: Array[AttackObject] = []
var warned: Dictionary = {}
var rounds := 0
var ammo := ""
var original_alpha := 1.0
var stage := ""
var cast_key := ""

func _init(actor: BasePlayerCharacter, data: Dictionary) -> void:
	player = actor
	definitions = data
	buffs = Buffs.new(actor)
	buffs.removed.connect(_removed)
	actor.tree_exiting.connect(clear)

func supports(key: String) -> bool:
	return definitions.has(key) and player._get_skills_json().get(key, {}).has("native_job")

func can_activate(key: String) -> bool:
	return key not in MODS or g_time_ms > 0.0

func select(skill: SkillData) -> Array:
	var queue: Array = skill.animation_names.duplicate()
	var repeat: Dictionary = definitions[skill.skill_id].get("repeat", {})
	if not repeat.is_empty():
		var part := queue.slice(int(repeat.first), int(repeat.last) + 1)
		for i in range(1, int(repeat.count)):
			for j in part.size():
				queue.insert(int(repeat.first) + j, part[j])
	if skill.skill_id == "skill/atgunner/turningshoot.skl":
		player.playable.facing_right = not player.playable.facing_right
		player.animated_sprite.flip_h = not player.playable.facing_right
	return queue

func _target(facing: float) -> Vector2:
	var origin := player.global_position
	var best := 780.0
	var dest := origin + Vector2(180.0 * facing, 0.0)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not is_instance_valid(mob) or mob.is_queued_for_deletion() or mob._dead or not is_instance_valid(mob.hurt_box):
			continue
		var pos := mob.global_position - Vector2.DOWN * 47.0
		var dx := (pos.x - origin.x) * facing
		if dx >= 0.0 and dx < best and absf(pos.y - origin.y) < 55.0 and mob.hurt_box.monitorable:
			dest = pos
			best = dx
	return dest

func _discard(obj: AttackObject) -> void:
	obj.stop()
	if not obj.is_queued_for_deletion():
		obj.queue_free()

func _stop_all(group: Array[AttackObject]) -> void:
	for obj: AttackObject in group:
		if is_instance_valid(obj) and not obj.finished:
			_discard(obj)
	group.clear()

func start_stage(key: String, anim: String) -> void:
	cast_key = key
	stage = anim
	var data: Dictionary = definitions[key]
	var slug := key.get_file().get_basename()
	if data.get("missing_cast_voice", false) and not warned.has(key):
		warned[key] = true
		push_warning("女枪未定位到独立施放人声，仅播放已核对的事件 " + key)
	var g_series := slug in ["g1", "g2", "g3", "g0"]
	if g_series and anim == str(player._get_skills_json()[key].animation[0]):
		_stop_all(g_units)
		_g_form = slug
		_g_cycle = data.objects.get(anim, []) if slug in ["g1", "g3"] else []
		if key == CORONA:
			buffs.apply("g1", float(data.level_one[1]), 1.0, 0.0, CORONA)
	if slug == "robotsexplosion" and anim.ends_with("_command2"):
		# 工程映射：已部署机械的定时爆炸提前到引爆指令帧。
		for obj: AttackObject in machines:
			if is_instance_valid(obj) and not obj.finished:
				if obj.definition.get("detonation", false):
					if obj.age_ms < obj.delay_ms:
						obj.update_at(obj.delay_ms)
				elif not obj.definition.get("machine_shot", false) or obj.age_ms < obj.delay_ms:
					_discard(obj)
		machines.clear()
	_deploy(data.objects.get(anim, []), g_series)

func _deploy(specs: Array, g_series: bool) -> void:
	var facing := player._facing_sign()
	var target := _target(facing)
	for spec: Dictionary in specs:
		var origin := target if spec.get("target", false) else player.global_position
		var point := origin + Vector2(float(spec.offset_x) * facing, -float(spec.offset_z))
		var obj := AttackObject.new()
		player.add_child(obj)
		objects.append(obj)
		if g_series:
			g_units.append(obj)
		if spec.get("machine", false) or spec.get("detonation", false) or spec.get("machine_shot", false):
			machines.append(obj)
		if float(spec.start_ms) > 0.0 and not g_series and player.growtype_index != 3:
			pending.append(obj)
		obj.setup(player, spec, point, facing, float(spec.start_ms))

func tick(delta: float) -> void:
	buffs.tick(delta)
	for group: Array in [objects, pending, machines, g_units]:
		for i in range(group.size() - 1, -1, -1):
			if not is_instance_valid(group[i]) or group[i].finished:
				group.remove_at(i)
	# G-1 和 G-3 各轮结束后重新寻敌，按原启动时长存续。只保留一轮对象，避免一次生成整段弹幕。
	if not _g_cycle.is_empty():
		if g_units.is_empty():
			_deploy(_g_cycle, true)
		if _g_form == "g1":
			for unit in g_units:
				if unit.definition.get("target", false):
					continue
				if unit.age_ms < unit.delay_ms or not unit.definition.has("motion_velocity"):
					unit.origin = player.global_position + Vector2(float(unit.definition.offset_x)*unit.facing, -float(unit.definition.offset_z))
					unit.global_position = unit.origin
	if stage.is_empty() or not player._body_can_advance():
		return
	if stage.ends_with("_airraid") or stage.ends_with("_airraidex"):
		player.playable.move_native_step(Vector2(player._facing_sign() * 440.0 * delta, 0))
	elif stage.contains("_walkshoot_"):
		player.playable.move_native_step(Input.get_vector("left","right","up","down") * 115.0 * delta)

func complete() -> void:
	var data: Dictionary = definitions[cast_key]
	var slug: String = data.get("buff", "")
	var level: Array = data.level_one
	if slug in AMMO:
		if not ammo.is_empty():
			buffs.remove(ammo)
		ammo = slug
		rounds = int(level[0])
		buffs.apply(slug, 0.0, 1.0, 0.0, cast_key, true)
	elif not slug.is_empty():
		# 项目没有独立的重火器/机器人属性，按一级数据投影到当前转职攻击倍率。
		var rate := 1.0
		match slug:
			"atovercharge": rate += float(level[2]) / 100.0
			"subweaponstuckdown": rate += float(level[3]) / 1000.0
			"robotics": rate += float(level[4]) / 1000.0
			"revolvercriticaldamageup": rate += float(level[1]) / 100.0
		buffs.apply(slug, float(level[0]), rate, 0.0, cast_key)
		if slug == "camouflage":
			original_alpha = player.modulate.a
			player.modulate.a = original_alpha * 0.45
	finish(false)

func apply_ammo(bullet: Node) -> void:
	if rounds <= 0 or ammo.is_empty():
		return
	var level: Array = definitions["skill/atgunner/" + ammo + ".skl"].level_one
	# 普通弹在发射瞬间消耗装填，弹体仍沿用当前枪种的原生命中反馈。
	bullet.set("damage", float(bullet.get("damage")) * (1.0 + float(level[-1]) / 100.0))
	rounds -= 1
	if rounds == 0:
		buffs.remove(ammo)

func _removed(slug: String) -> void:
	if slug == "g1":
		_g_cycle = []
		if _g_form != "g0":
			_stop_all(g_units)
	if slug == "camouflage":
		player.modulate.a = original_alpha
	if slug == ammo:
		ammo = ""
		rounds = 0

func finish(interrupted: bool) -> void:
	if interrupted:
		if cast_key == "skill/atgunner/g0.skl":
			_stop_all(g_units)
		for obj: AttackObject in pending:
			if is_instance_valid(obj) and not obj.finished and obj.age_ms < obj.delay_ms:
				_discard(obj)
	pending.clear()
	stage = ""
	cast_key = ""

func clear() -> void:
	finish(true)
	buffs.clear()
	_g_cycle = []
	_g_form = ""
	_stop_all(objects)
	machines.clear()
	g_units.clear()
