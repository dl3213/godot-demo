extends "res://tools/dnf/Kof97Smoke.gd"
## 各角色从检视器进入训练场，在零能量下逐一按键并检查实际命中与收招。
const Trial := preload("res://main/player/Kof97/Kof97Trial.gd")
const COUNTS := {9: 9, 12: 10, 16: 11, 22: 9, 28: 12, 29: 9, 30: 7}
var pending_sound: String = ""
var impact_count: int = 0


func _on_sfx(stream: AudioStream, _volume: float, _pan: float) -> void:
	var path := stream.resource_path
	_check(not path.begins_with("res://main/enemy/sound/hit/"), "不混入通用斩击音 " + path)
	if not pending_sound.is_empty() and path == pending_sound:
		pending_sound = ""
		impact_count += 1


func _expect_impact(_amount: float, _push: Vector2, trial: Trial) -> void:
	# 受击通知先于 hit_resolved，按本击快照核对随后的实际播放文件。
	var info := trial.dummy.hurt_box.current_hit_feedback
	var sound: Dictionary = trial.actor.assets.sounds.get(str(int(info.get("impact_sfx_id", -1))), {})
	_check(not sound.is_empty() and pending_sound.is_empty(), "命中音索引及上一击派发")
	pending_sound = "res://assets/kof97/_shared/audio/" + str(sound.get("file", ""))


func _check(ok: bool, label: String) -> void:
	if not ok:
		fail += 1
		push_error("ROSTER " + label)


func _run() -> void:
	root.get_node("EventBus").sfx_play_stream.connect(_on_sfx)
	var preview := (load("res://main/player/Kof97/Kof97Preview.tscn") as PackedScene).instantiate()
	root.get_node("SceneManager").call("goto", preview, "kof97_preview")
	for number: int in COUNTS:
		current_scene.call("restore_action", number, 81)
		current_scene.get_node("%Trial").emit_signal("pressed")
		await _ticks(2)
		var trial := current_scene as Trial
		var actor := trial.actor
		_check(actor.error.is_empty() and actor.assets.set_id == number, "%d 加载 %s" % [number, actor.error])
		if not actor.error.is_empty():
			quit(1)
			return
		_check(actor.skills.entries.size() == COUNTS[number], "%d 招式数量" % number)
		trial.dummy.hurt_box.damage_received.connect(_expect_impact.bind(trial))
		actor.energy = 0
		var start := actor.position
		Input.action_press("down")
		await _tap("jump")
		Input.action_release("down")
		_check(actor.is_backstepping and actor.position.x < start.x and actor.height > 0, "%d 零能量后跳" % number)
		await _ticks(fps)
		_check(actor.state == "idle" and actor.position.y == start.y and actor.height == 0, "%d 后跳落地" % number)
		await _combo(trial)
		var icons: Dictionary = {}
		var supers: Array[String] = []
		for entry: Dictionary in actor.skills.entries:
			var icon := actor.skills.load_icon(entry)
			if icon != null and icon.get_size() == Vector2(32,32):
				icons[icon.resource_path] = true
			if entry.has("power_cost"):
				supers.append(entry.action)
				_check(int(entry.power_cost) == 0, "零能量 " + str(entry.name))
			await _cast(trial, entry)
		_check(supers == ["kof_wave", "kof_pillar"], "%d J、L" % number)
		_check(icons.size() == COUNTS[number] and actor.skills.missing.is_empty(), "%d 素材 %s" % [number, actor.skills.missing])
		trial._inspect()
		await _ticks(2)
		_check(current_scene.get("assets").set_id == number and int(current_scene.get("act").act) == 81, "返回原角色和动作")
	await _finish("ROSTER")


func _combo(trial: Trial) -> void:
	trial._reset()
	impact_count = 0
	var actor := trial.actor
	await _tap("attack")
	for i in range(3):
		_check(actor.combo_step == i + 1, "%d 普攻第 %d 段" % [actor.assets.set_id, i + 1])
		if i < 2:
			await _tap("attack")
		for tick in range(2 * fps):
			if actor.combo_step != i + 1 or actor.state == "idle":
				break
			await _ticks(1)
	print("ROSTER ", actor.assets.set_id, " 普攻 hits=", trial.hit_count)
	_check(actor.state == "idle" and trial.total_damage > 0, "%d 普攻结算" % actor.assets.set_id)
	_check(impact_count == trial.hit_count, "%d 普攻命中音逐段一致" % actor.assets.set_id)


func _cast(trial: Trial, entry: Dictionary) -> void:
	var actor := trial.actor
	trial._reset()
	impact_count = 0
	actor.energy = 0
	if entry.get("air", false):
		if actor.assets.set_id == 28:
			actor.position.x = trial.dummy.position.x + 120
		await _tap("jump")
	var label := "%d %s" % [actor.assets.set_id, entry.name]
	await _tap(entry.action)
	_check(actor.skill_id == int(entry.act), "施放 " + label)
	for i in range(8 * fps):
		if actor.state == "idle":
			break
		await _ticks(1)
	print("ROSTER ", label, " hits=", trial.hit_count, " damage=", trial.total_damage)
	var attack: bool = not entry.get("strikes", [entry.act]).is_empty() or entry.get("grab", {}).get("burst_damage", 0) > 0
	_check((trial.total_damage > 0) == attack, "伤害 " + label)
	_check(impact_count == trial.hit_count, "命中音段数 " + label)
	if actor.assets.set_id == 16 and entry.action == "kof_pillar":
		_check(trial.hit_count == 3, "水鸟之舞三扇分别命中")
	if entry.get("grab", {}).has("anchors"):
		_check(trial.total_damage == float(entry.grab.burst_damage), "投技只结算一次 " + label)
	_check(actor.state == "idle" and not actor.grab.active and actor.skill_id < 0, "收招 " + label)
