extends "res://main/player/SkillControllerBase.gd"
## 吉格：241 仅负责起手。24349 负责协战，24370 的风暴和拖拽并行，均留在吉格所在处。
## 神迹新生道场实测为 OFF（协战）。ON 为直接终结，可由角色配置 zig_direct_finish 指定。

const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Grab := preload("res://main/player/SkillGrab.gd")
var data: Dictionary
var action := ""
var point := Vector2.ZERO
var facing := 1.0
var _unit: Attack
var _walk: Node2D
var _banner: Node2D
var _lights: Array[Dictionary] = []
var _captives: Array[Dictionary] = []
var _stones := 0
var _pursuit_ms := 0.0

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	super._init(actor)
	data = source
	actor.skill_used.connect(_assist)

func prepare() -> void:
	if data.is_empty():
		return
	for tracks: Array in [data.cutin, data.stay, data.move, data.states.summon.tracks]:
		player._native_effect_player.prepare_tracks(player, tracks)

func cutin() -> void:
	# 原插画 ANI 使用窗口左边缘为基准。工程映射到视口坐标，镜头推进不带走插画。
	var top := player.get_canvas_transform().affine_inverse() * Vector2.ZERO
	_banner = spawn_skill_object(data.cutin, top, 1.0)
	_banner.z_as_relative = false
	_banner.z_index = 4095

func summon() -> void:
	facing = player._facing_sign()
	point = player.global_position + Vector2(float(data.forward) * facing, 47.0)
	if player.config.get("zig_direct_finish", false):
		spawn_skill_object(data.floor, point, facing)
		_light(Color.WHITE, 0, 80, 300, 51)
		finish_at(point)
	else:
		_switch("summon")

func recast() -> bool:
	if data.is_empty():
		push_warning("吉格缺少原生对象数据，取消施放")
		return true
	if action.is_empty():
		return false
	if assisting():
		finish_at(current_point())
	return true

func assisting() -> bool:
	return action in ["stay", "move"] or action.is_valid_int()

func current_point() -> Vector2:
	return _unit.global_position if is_instance_valid(_unit) else point

func finish_at(at: Vector2) -> void:
	point = at
	_spawn("wind", point, facing)
	_switch("start")

func _spawn(name: String, at: Vector2, dir: float, main: bool = false) -> Attack:
	var obj := Attack.new()
	player.add_child(obj)
	if main:
		_unit = obj
		obj.expired.connect(_completed, CONNECT_ONE_SHOT)
		obj.action_flag.connect(_flag)
		if name == "ready":
			obj.struck.connect(_hold)
	# 独立副本只改 ATK，首帧就有判定的动作在 setup 内已经采样。
	var src: Dictionary = data.states[name].duplicate()
	if name != "end":
		src.attacks = src.attacks.duplicate(true)
		for attack: Dictionary in src.attacks:
			attack.knockback = Vector2.ZERO
	if name == "27":
		# 暗气到 3000ms 才销毁，首次出现后每 500ms 清一次命中记录。
		src.frames = src.frames.duplicate(true)
		var last: Dictionary = src.frames.back()
		var duration := 0.0
		for frame: Dictionary in src.frames:
			duration += float(frame.delay)
		last.delay += float(src.life_ms) - duration
	obj.setup(player, src, at, dir)
	return obj

func _stop_unit() -> void:
	if is_instance_valid(_unit) and not _unit.finished:
		_unit.stop()
		_unit.queue_free()
	_unit = null
	if is_instance_valid(_walk) and not _walk.is_queued_for_deletion():
		_walk.retire()
	_walk = null

func _switch(next: String) -> void:
	_stop_unit()
	action = next
	_stones = 0
	_pursuit_ms = 0.0
	if next in ["stay", "move"]:
		var looping: Array = data[next].duplicate(true)
		for track: Dictionary in looping:
			track.loop = true
			track.lifetime_ms = 3600000.0
		_walk = spawn_skill_object(looping, point, facing)
	elif not next.is_empty():
		_spawn(next, point, facing, true)
		if next == "end":
			_light(Color.WHITE, 0, 80, 160, 127)

func _completed() -> void:
	point = _unit.global_position
	match action:
		"start": _switch("ready")
		"ready": _switch("end")
		"end":
			_release()
			_switch("")
		_:
			_drop_stones()
			_switch("stay")

func _assist(id: String) -> void:
	if not assisting() or not data.links.has(id):
		return
	if is_instance_valid(_unit):
		point = _unit.global_position
	spawn_skill_object(data.teleport, point, facing)
	point = player.global_position + Vector2(0.0, 46.0)
	facing = player._facing_sign()
	_switch(str(int(data.links[id])))

func _flag(mark: int) -> void:
	match action:
		"13":
			if mark == 10003:
				_spawn("27", point, facing)
		"15":
			if mark == 10002:
				_light(Color.BLACK, 140, 620, 140, 160)
		"20", "21", "22", "23", "24":
			if mark == 10001:
				CombatCamera.request(player, "zig_slam")
				_light(Color.WHITE, 10, 70, 10, 100)
		"end":
			match mark:
				10: _light(Color.BLACK, 640, 80, 0, 204)
				2: _light(Color.WHITE, 0, 80, 240, 204)
				4: _release()

func _hold(target: Node) -> void:
	if not target is HurtBox or target.get_parent().is_in_group("training_targets"):
		return
	var grip := Grab.new(player)
	if not grip.confirm(target):
		return
	var start: Vector2 = target.global_position
	grip.hold_at(start)
	_captives.append({"grip": grip, "start": start, "age": 0.0})

func _release() -> void:
	for entry: Dictionary in _captives:
		entry.grip.release()
	_captives.clear()

func _drop_stones() -> void:
	if action not in ["14", "19"]:
		return
	var count := int(data.stones)
	var interval := floorf(_unit.life_ms / count)
	while _stones < count and _unit.age_ms >= (_stones + 1) * interval:
		_stones += 1
		var pos := point + Vector2(randi_range(-300, 300), randi_range(-100, 100))
		_spawn("26", pos, facing)

func _find_target() -> Node2D:
	var best: Node2D
	var closest := INF
	for enemy: Node in player.get_tree().get_nodes_in_group("enemy"):
		if not enemy is Node2D or enemy.is_queued_for_deletion():
			continue
		if enemy is BaseEnemy and (enemy.stats == null or enemy.stats.hp <= 0.0):
			continue
		var offset: Vector2 = enemy.global_position - point
		if absf(offset.x) <= 1000.0 and absf(offset.y) <= 200.0 and offset.length_squared() < closest:
			best = enemy
			closest = offset.length_squared()
	return best

func _pursue(delta: float) -> void:
	var target := _find_target()
	if target == null:
		var home := player.global_position + Vector2(0, 46)
		if action == "move" or point.distance_to(home) >= 50.0:
			spawn_skill_object(data.teleport, point, facing)
			point = home
			facing = player._facing_sign()
			_switch("stay")
		return
	var offset := target.global_position - point
	if action == "stay":
		if not is_zero_approx(offset.x):
			facing = signf(offset.x)
		_switch("move")
		return
	# 原 proc 每次从当前位置按 currentT / 50000 逼近。60Hz 等效插值是工程映射。
	_pursuit_ms += delta * 1000.0
	var goal := target.global_position - Vector2(120.0 * facing, 0.0)
	var alpha := 1.0 - pow(1.0 - minf(1.0, _pursuit_ms / 50000.0), delta * 60.0)
	point = point.lerp(goal, alpha)
	_walk.global_position = point
	var distance := point.distance_to(target.global_position)
	if distance >= 50.0 and distance <= 250.0:
		_switch(str(randi_range(12, 15)))

func _light(color: Color, up: float, hold: float, down: float, alpha: int) -> void:
	var layer := _new_stage_tint("ZigLight")
	layer.color = Color.TRANSPARENT
	if color == Color.WHITE:
		layer.z_index = 4000
	_lights.append({"layer": layer, "color": color, "age": 0.0, "up": up,
		"hold": hold, "down": down, "alpha": alpha / 255.0})

func tick(delta: float) -> void:
	if is_instance_valid(_banner):
		_banner.global_position = player.get_canvas_transform().affine_inverse() * Vector2.ZERO
	for i in range(_lights.size()-1, -1, -1):
		var light := _lights[i]
		light.age += delta * 1000.0
		var remaining: float = light.up + light.hold + light.down - light.age
		if remaining <= 0.0:
			light.layer.queue_free()
			_lights.remove_at(i)
			continue
		var fade := minf(light.age / maxf(light.up, 1.0), remaining / maxf(light.down, 1.0))
		light.layer.global_transform = player.get_canvas_transform().affine_inverse()
		light.layer.color = Color(light.color, light.alpha * minf(1.0, fade))
	for entry: Dictionary in _captives:
		entry.age += delta * 1000.0
		entry.grip.follow(entry.start.lerp(point, minf(1.0, entry.age / 1000.0)))
	if action in ["stay", "move"]:
		_pursue(delta)
	elif is_instance_valid(_unit):
		if action == "18":
			_unit.origin = player.global_position + Vector2(0.0, 46.0)
		_drop_stones()

func clear() -> void:
	_stop_unit()
	_release()
	action = ""
	for light: Dictionary in _lights:
		light.layer.hide()
		light.layer.queue_free()
	_lights.clear()
	if is_instance_valid(_banner):
		_banner.retire()
	_banner = null
