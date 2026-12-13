extends "res://main/player/SkillControllerBase.gd"
## 杀意波动、挫折意志和雷神之息各自计时。阵体脉动相位及纵深投影是工程映射。
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Field := preload("res://main/player/GhostKnight_male/GhostField.gd")
const DOT := "skill/swordman/dotarea.skl"
const MIND := "skill/swordman/mindflash.skl"
const PULSE_MS := 500.0
var buffs: RefCounted
var data: Dictionary
var stacks := 0
var _sound := -1
var _pulse_ms := 0.0
var _bolt_ms := 0.0
var _bolt: Attack

func _init(actor: BasePlayerCharacter, skills: Dictionary) -> void:
	super._init(actor)
	data = skills.get(DOT, {}).get("aura", {})
	buffs = actor.get("_buffs")
	buffs.connect("removed", _removed)
	actor.tree_exiting.connect(clear)
	actor.died.connect(clear)
	if data.is_empty():
		push_warning("缺少杀意波动及阿修罗被动数据")

func _level(slug: String, limit: int) -> int:
	return clampi(int(player.config.get("passive_levels", {}).get(slug, 0)), 0, limit)

func ready_for_blast() -> bool:
	return buffs.has("dotarea") and buffs.has("mindflash")

func toggle() -> void:
	if buffs.has("dotarea"):
		buffs.call("remove", "dotarea")
	elif not data.is_empty():
		buffs.call("apply", "dotarea", 0.0, 1.0, 0.0, DOT, true)
		_sound = Attack.play_loop(player, "KILL_WAVE_LOOP")
		_pulse_ms = 0.0
		_pulse()

func _removed(id: String) -> void:
	if id == "dotarea" and _sound >= 0:
		var manager := player._audio_manager()
		if is_instance_valid(manager):
			manager.stop_scoped_sfx(_sound)
		_sound = -1
	elif id == "mindflash":
		stacks = 0

func clear() -> void:
	_bolt_ms = 0.0
	if is_instance_valid(_bolt):
		_bolt.stop()
		_bolt.queue_free()
	_bolt = null
	for id: String in ["dotarea", "mindflash", "mindflash_mp"]:
		buffs.call("remove", id)

func on_damaged() -> void:
	if player.growtype_index != 4 or data.is_empty():
		return
	var level := _level("mindflash", data.mind.size())
	if level == 0:
		return
	var row: Array = data.mind[level - 1]
	var previous := stacks
	if previous >= int(data.stacks):
		buffs.call("apply", "mindflash_mp", row[3])
	buffs.call("apply", "mindflash", row[1], 1.0, 0.0, MIND)
	stacks = mini(int(data.stacks), previous + 1)
	var effect := spawn_skill_object(data.head, player.global_position, player._facing_sign())
	if is_instance_valid(effect):
		effect.top_level = false
		effect.position = player.buff_head_position()

func apply_attrs(attrs: Dictionary) -> void:
	if data.is_empty() or player.growtype_index != 4:
		return
	if buffs.has("dotarea"):
		for i in 2:
			var stat: String = ["physical critical hit", "magical critical hit"][i]
			attrs[stat] = float(attrs.get(stat, 0.0)) + float(data.row[2 + i])
	var level := _level("mindflash", data.mind.size())
	if stacks > 0 and level > 0:
		attrs["magical attack"] = float(attrs.get("magical attack", 0.0)) + stacks * float(data.mind[level - 1][0])

func tick(delta: float) -> void:
	if player.growtype_index != 4 or data.is_empty() or player.stats.hp <= 0:
		return
	if buffs.has("mindflash_mp"):
		var level := _level("mindflash", data.mind.size())
		if level > 0 and player.stats.mp < player.stats.mp_max:
			var old: float = player.stats.mp
			player.stats.mp = minf(player.stats.mp_max, old + delta * float(data.mind[level - 1][2]) * 0.05)
			if int(old) != int(player.stats.mp):
				player.mp_changed.emit(old, player.stats.mp, player.stats.mp_max)
	if buffs.has("dotarea"):
		_pulse_ms += delta * 1000.0
		while _pulse_ms >= PULSE_MS:
			_pulse_ms -= PULSE_MS
			_pulse()
	var learned := _level("forceofthunderer", data.thunder.size())
	if learned <= 0:
		_bolt_ms = 0.0
		return
	_bolt_ms += delta * 1000.0
	if _bolt_ms >= float(data.clock[0]):
		_bolt_ms = fmod(_bolt_ms, float(data.clock[0]))
		_strike(data.thunder[learned - 1])

func _pulse() -> void:
	var foot := player.global_position + Vector2(0, 47)
	var ring := spawn_skill_object(data.pulse, foot)
	if ring != null:
		ring.top_level = false
		ring.position = Vector2(0, 47)
	var tp := _level("dotareaex", int(data.tp_max))
	var power := float(data.row[0]) * 0.1 * (1.0 + tp * float(data.tp[0]) / 100.0)
	for node in player.get_tree().get_nodes_in_group("enemy"):
		var enemy := node as BaseEnemy
		if enemy == null or enemy.stats.hp <= 0.0 or enemy.is_queued_for_deletion():
			continue
		var distance := Field.projected_distance(foot, enemy.global_position)
		if distance <= float(data.row[4]) + tp * float(data.tp[1]):
			enemy.ailments.apply("dotarea", 1, int(PULSE_MS + 100), float(data.row[5]) + tp * float(data.tp[2]), player, null)
		if distance <= float(data.row[1]):
			_attach_status(enemy.hurt_box, data.damage, "dotarea")
			enemy._apply_health_damage(power * PULSE_MS / 1000.0, player)

func _strike(row: Array) -> void:
	var foot := player.global_position + Vector2(0, 47)
	var nearest: BaseEnemy
	var best := INF
	for node in player.get_tree().get_nodes_in_group("enemy"):
		var enemy := node as BaseEnemy
		if enemy == null or enemy.stats.hp <= 0.0 or enemy.is_queued_for_deletion():
			continue
		var distance := foot.distance_squared_to(enemy.global_position)
		if distance < best:
			best = distance
			nearest = enemy
	if nearest == null:
		return
	var bolt := Attack.new()
	player.add_child(bolt)
	_bolt = bolt
	var source: Dictionary = data.bolt.duplicate(true)
	source.fixed_damage = float(row[0])
	source.size_rate = float(data.clock[3]) / 100.0
	var dir := 1.0 if nearest.global_position.x >= foot.x else -1.0
	source.attacks[0].knockback = Vector2(10 * dir, -2)
	bolt.struck.connect(_shock.bind(row))
	bolt.setup(player, source, nearest.global_position + Vector2.DOWN, dir)

func _shock(target: Node, row: Array) -> void:
	var hurt := target as HurtBox
	if hurt == null or randf() * 100.0 >= float(row[1]):
		return
	var enemy := hurt.get_parent() as BaseEnemy
	if enemy != null and enemy.stats.hp > 0.0:
		var visual := _attach_status(hurt, data.shock, "lightning")
		enemy.ailments.apply("lightning", int(data.clock[1]), int(data.clock[2]), float(row[2]) * 0.18, player, visual)
