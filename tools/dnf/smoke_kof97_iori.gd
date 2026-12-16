extends "res://tools/dnf/Kof97Smoke.gd"
## 从检视器选择普通版八神庵，使用训练场真实输入、帧时钟与伤害回调。
const Trial := preload("res://main/player/Kof97/Kof97Trial.gd")
const Character := preload("res://main/player/Kof97/Kof97Character.gd")
var trial: Trial
var actor: Character
var hits: Array[int] = []


func _check(ok: bool, label: String) -> void:
	if not ok:
		fail += 1
		push_error("IORI %s hits=%s" % [label, hits])


func _hit(_victim: Node, _damage: float, feedback: Dictionary) -> void:
	hits.append(int(feedback.act))


func _reset() -> void:
	trial._reset()
	hits.clear()
	actor.energy = 0


func _run() -> void:
	var preview := (load("res://main/player/Kof97/Kof97Preview.tscn") as PackedScene).instantiate()
	root.get_node("SceneManager").call("goto", preview, "kof97_preview")
	preview.call("restore_action", 27, 153)
	preview.get_node("%Trial").emit_signal("pressed")
	await _ticks(2)
	trial = current_scene as Trial
	actor = trial.actor
	_check(actor.error.is_empty() and actor.skills.missing.is_empty() and actor.assets.set_id == 27, "普通版图集和对象")
	_check(actor.skills.entries.size() == 12, "十二招")
	if fail:
		quit(1)
		return
	actor.combat.hit.hit_resolved.connect(_hit)
	actor.special.hit.hit_resolved.connect(_hit)
	Input.action_press("down")
	await _tap("jump")
	Input.action_release("down")
	_check(actor.is_backstepping and actor.height > 0, "八神庵后跳")
	_reset()
	_check(not actor.is_backstepping and actor.height == 0, "后跳中复位")
	await _cast("attack", [81,91,86], 160, [81,91])
	await _cast("skill_q", [155], 90)
	await _cast("skill_w", [141], 55)
	await _cast("skill_w", [141,145,150], 225, [141,145])
	await _cast("skill_e", [], 0)
	await _cast("skill_r", [128,130], 145)
	await _cast("skill_f", [137,138,140], 180)
	await _cast("skill_g", [179,180], 115, [179])
	await _cast("kof_kick", [181,181], 130)
	await _cast("kof_throw", [185], 125)
	await _cast("kof_seoi", [187], 125)
	await _cast("kof_wave", [162,165,165,165,165,165,166], 390)
	await _cast("kof_pillar", [198,200], 335)
	await _air()
	await _distance()
	trial._inspect()
	await _ticks(2)
	_check(current_scene.get("assets").set_id == 27 and int(current_scene.get("act").act) == 153, "返回检视器保留动作")
	await _finish("IORI")


func _cast(action: String, expected: Array, damage: int, repeat: Array = []) -> void:
	_reset()
	await _tap(action)
	if action == "skill_e":
		_check(actor.grab.active, "屑风抓取")
	for number: int in repeat:
		for i in range(fps):
			if actor.act_id == number:
				break
			await _ticks(1)
		_check(actor.act_id == number, "连按时机 " + str(number))
		await _tap(action)
	for i in range(6 * fps):
		if actor.state == "idle":
			break
		await _ticks(1)
	print("IORI ", action, " ", hits, " damage=", trial.total_damage, " energy=", actor.energy)
	_check(hits == expected and trial.total_damage == damage, action)
	_check(actor.state == "idle" and not actor.grab.active and actor.skill_id == -1, "正常收招 " + action)
	var energy := 0 if action in ["kof_wave", "kof_pillar"] else 10 * expected.size()
	_check(actor.energy == energy, "能量 " + action)


func _air() -> void:
	for side: int in [-1, 1]:
		_reset()
		actor.position.x = trial.dummy.position.x + side * 120
		await _tap("jump")
		await _tap("kof_kick")
		_check(actor.act_id == 183 and actor.height > 0, "空中百合折")
		await _ticks(fps)
		_check(trial.total_damage == (90 if side == 1 else 0) and actor.state == "idle", "百合折只打背后")


func _distance() -> void:
	_reset()
	actor.position.x = trial.dummy.position.x + 260
	await _tap("down")
	await _tap("left")
	await _tap("skill_z")
	_check(actor.skill_id == 153 and not actor.playable.facing_right, "面左手搓暗拂")
	await _ticks(fps)
	_check(hits == [155], "暗拂移动后命中")
	_reset()
	actor.position.x = trial.dummy.position.x - 310
	await _tap("kof_pillar")
	await _ticks(3 * fps)
	_check(hits == [198,200], "远距离八酒杯")
	_reset()
	actor.position.x = trial.dummy.position.x - 300
	await _tap("kof_wave")
	await _ticks(5 * fps)
	_check(hits == [162,165,165,165,165,165,166], "八稚女冲刺后半段命中并追击")
	_reset()
	actor.position.y -= 45
	await _tap("kof_wave")
	await _ticks(fps * 2)
	_check(hits.is_empty() and actor.state == "idle", "八稚女错开纵深不追击")
	_reset()
	actor.position.x -= 220
	await _tap("skill_e")
	_check(actor.state == "idle", "远处不能屑风")
	await _tap("skill_q")
	await _ticks(ceili(fps * 0.3))
	actor.combat.hurt.damage_received.emit(1.0, Vector2.ZERO)
	await _ticks(fps)
	_check(hits.is_empty() and actor._flight.is_empty() and actor.skills.get_child_count() == 0, "受击清除飞行火焰")
