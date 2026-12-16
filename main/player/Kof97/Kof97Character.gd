extends BasePlayerCharacter
## 试玩用工程映射。动作按图集槽编号选择，连段、位移和起落时间均为项目参数。
## 根节点是地面投影，VisualRoot 独立处理朝向与高度，BodyShape 仅用于物理移动。

const Assets := preload("res://main/player/Kof97/Kof97Assets.gd")
const Playback := preload("res://main/player/Kof97/Kof97Animation.gd")
const Combat := preload("res://main/player/Kof97/Kof97Combat.gd")
const Skills := preload("res://main/player/Kof97/Kof97Skills.gd")
const Grab := preload("res://main/player/Kof97/Kof97Grab.gd")
const Layer := preload("res://main/player/Kof97/Kof97Effect.gd")
## 工程映射：取 DNF 三职业通用技能 169 的 static_data[0]，重量和移速沿用基类属性。
const BACKSTEP_POWER := 200.0

@export_file("*.json") var profile_path: String = "res://main/player/Kof97/characters/kof97_kyo.json"
@export var ground_bounds: Rect2 = Rect2(200, 396, 719, 104)

var assets := Assets.new()
var clock := Playback.new()
var state: String = ""
var act_id: int = -1
var queued: bool = false
var height: float = 0.0
var error: String = ""
var received_damage: float = 0.0
var _hurt_pending: bool = false

var _actions: Dictionary
var _combo: Array
var _foot_offsets: Dictionary
var _settings: Dictionary
var _textures: Dictionary[int, Texture2D] = {}
var _spawn: Vector2
var _grace: float = 0.0
var _air_time: float = 0.0
var _air_used: bool = false
var _backstep_requested: bool = false
var _sheet_dx: float = 0.0
## 技能 ID 保持不变，act_id 随起手、命中段和收招片段变化。
var skill_id: int = -1
var skill_connected: bool = false
var buffered_skill: int = -1
var _clips: Array[int] = []
var _recovering: bool = false
var _contact_x: float = INF
var grab: Grab
var _motion: Array = []
var _phase: float = 0.0
var _skill_lift: float = 0.0
var _repeat_queued: bool = false
var _counter: Dictionary = {}
var _counter_pending: int = -1
var energy: int = 0
var charge_seconds: float = 0.0
var _charge: Dictionary = {}
var _hold_action: String = ""
var _held_by_hud: bool = false
var _strike_layer: Layer
var _flight: Dictionary = {}
var _flight_time: float = 0.0
var _flight_hit: bool = false

@onready var visual: Node2D = $VisualRoot
@onready var body: Sprite2D = $VisualRoot/Body
@onready var shadow: Polygon2D = $Shadow
@onready var combat: Combat = $VisualRoot/Combat
@onready var special: Combat = $SuperStrike
@onready var skills: Skills = $Skills


func _ready() -> void:
	# 继承角色接口，动画与输入只由归档物理时钟推进，不执行 DNF 身体轮询。
	set_process(false)
	_spawn = position
	CombatLayers.apply(self, "player")
	error = _load_profile()
	if not error.is_empty():
		visible = false
		set_physics_process(false)
		push_warning(error)
		return
	grab = Grab.new(self, combat.hit)
	combat.hurt.intercept_hit = _intercept_hit
	clock.entered.connect(_show_frame)
	combat.hurt.damage_received.connect(_receive_impact)
	combat.hit.hit_resolved.connect(_confirm_skill_hit)
	special.hit.hit_resolved.connect(_confirm_skill_hit)
	reset()


## 正式角色和训练场共用同一份状态对应关系，训练场不运行 DNF 状态机。
func _mapped_state() -> State:
	match state:
		"walk": return State.Move
		"run": return State.Dash
		"rise", "fall": return State.Jump
		"backstep": return State.Backstep
		"air_attack": return State.JumpAttack
		"attack": return [State.Attack1, State.Attack2, State.Attack3][combo_step - 1]
		"hurt": return State.Damage1
		"skill": return State.SkillActive
	return State.Stay


func debug_state_name() -> String:
	if current_state == State.Dead:
		return _state_name(State.Dead)
	if state == "skill" and skills.by_id.has(skill_id):
		return str(skills.by_id[skill_id].name)
	return _state_name(_mapped_state())


func debug_animation_name() -> String:
	return "ACT %03d" % act_id


func debug_animation_frame() -> int:
	return clock.index


func set_debug_boxes_visible(value: bool) -> void:
	combat.visible = value
	special.visible = value


func _load_profile() -> String:
	var data := Assets.read_profile(profile_path)
	config = data
	_actions = data.get("actions", {})
	_combo = data.get("ground_combo", [])
	_foot_offsets = data.get("jump_foot_offsets", {})
	_settings = data.get("controller", {})
	if not _actions.has_all(["idle", "walk", "run", "rise", "fall", "air_attack", "hurt"]) or _combo.is_empty():
		return "缺少试玩动作映射  " + profile_path
	if float(_settings.get("jump_duration", 0)) <= 0 or float(_settings.get("jump_height", 0)) <= 0 or float(_settings.get("combo_grace", -1)) < 0:
		return "试玩控制参数无效  " + profile_path
	if not assets.select_set(int(data.get("set_id", -1))):
		return assets.error
	var skill_error := skills.configure(assets, data.get("skills", []), float(_settings.get("command_window", 0)))
	if not skill_error.is_empty():
		return skill_error
	# 只预载映射内的图集，避免首次出招同步读图。
	for number: Variant in _actions.values() + _combo + Skills.clip_ids(skills.entries):
		var id := int(number)
		_textures[id] = assets.sheet(id)
		if _textures[id] == null:
			return assets.error
	for key: String in _foot_offsets:
		if key not in ["rise", "fall"] or _foot_offsets[key].size() != assets.acts[str(int(_actions[key]))].frame_list.size():
			return "跳跃脚底偏移与帧数不匹配  " + key
	var result := combat.configure(self, data.get("combat", {}), _combo + [_actions.air_attack] + skills.attack_ids, assets.acts)
	if not result.is_empty():
		return result
	return special.configure(self, data.combat, [], assets.acts)


func reset() -> void:
	if not error.is_empty():
		return
	playable = Playable.new(self)
	playable.setup(_settings)
	position = _spawn
	velocity = Vector2.ZERO
	_air_time = 0.0
	_air_used = false
	_hurt_pending = false
	received_damage = 0.0
	energy = int(config.power.max)
	combat.hurt.clear_invincibility()
	skills.reset()
	_clear_chain()
	_clear_combo()
	state = ""
	_play("idle")
	_sync_visual()


func _play(next: String, number: int = -1) -> void:
	if number < 0:
		number = int(_combo[combo_step - 1]) if next == "attack" else int(_actions[next])
	if next == state and number == act_id:
		return
	state = next
	act_id = number
	_sheet_dx = 0.0
	_phase = 0.0
	_skill_lift = 0.0
	_motion = []
	if state == "skill":
		_repeat_queued = false
		_motion = skills.by_id[skill_id].get("motion", {}).get(str(number), [])
		skills.emit_clip(skill_id, number)
		_sync_visual()
	body.texture = _textures[number]
	var act: Dictionary = assets.acts[str(number)]
	clock.looping = state in ["idle", "walk", "run"] or is_charging()
	clock.speed = 1.0
	if state in ["rise", "fall"]:
		clock.speed = float(act.duration_ms) / (500.0 * float(_settings.jump_duration))
	elif state == "backstep":
		clock.speed = float(act.duration_ms) / (500.0 * BACKSTEP_DURATION)
	var attacking := state in ["attack", "air_attack"] or (state == "skill" and skills.attack_ids.has(number))
	combat.begin_action(act, attacking, is_guarding(), skills.impact_id(state, combo_step, skill_id) if attacking else -1)
	clock.start(act.frame_list, true)
	if state in ["rise", "fall"]:
		# 空中踢收招时追到下降段当前时刻，避免从最高点姿势重新开始。
		var start := 0.0 if state == "rise" else float(_settings.jump_duration) * 0.5
		clock.advance(_air_time - start)


func _show_frame(index: int, audible: bool) -> void:
	var frame: Dictionary = clock.frames[index]
	body.region_rect = Assets.frame_rect(frame)
	body.position = Vector2(frame.offset[0], frame.offset[1])
	combat.frame_changed(index, _sustain_strike())
	if state == "skill" and audible:
		# 导出器把累计 offx 烘进了身体图集，盒与对象仍是脚底局部坐标。
		# 移动根节点后只从精灵扣回烘入量，碰到边界也不让精灵滑出判定。
		for command: Dictionary in frame.commands:
			if command.kind == "move":
				_sheet_dx += float(command.dx)
				_move_skill(float(command.dx) * visual.scale.x)
		body.position.x -= _sheet_dx
		var burst_sound := -1
		if grab.active and act_id == int(grab.spec.burst_act):
			if grab.spec.has("anchors"):
				grab.throw_frame(index, -visual.scale.x)
			if index == int(grab.spec.burst_frame):
				var turn := bool(grab.spec.get("turn", false)) and grab.is_holding()
				burst_sound = skills.burst_impact_id(frame, skill_id)
				grab.burst(burst_sound)
				if turn:
					playable.facing_right = not playable.facing_right
		elif grab.active and grab.spec.has("windup") and act_id == int(skills.by_id[skill_id].clips["-1"][0]):
			# 中间过渡片段保持上一个锚点，不重复索引起手帧。
			grab.throw_frame(index, -visual.scale.x, true)
		skills.emit_frame(frame, visual.global_transform, burst_sound)
		for layer: Array in skills.by_id[skill_id].get("layers", {}).get(str(act_id), []):
			if int(layer[0]) == index:
				_spawn_layer(layer)
		# 一步可能跨过短帧，按真实进入顺序查询，持续帧依旧由 HitBox 采样。
		combat.hit.sample_attack_segment()


## 突进中的首帧攻击盒跟随身体移动，整个片段只结算一次。
func _sustain_strike() -> bool:
	if state != "skill":
		return false
	return act_id == int(grab.spec.get("latch_act", -1)) or act_id == int(skills.by_id[skill_id].get("sustain_act", -1))


func _spawn_layer(spec: Array, origin: Transform2D = visual.global_transform) -> void:
	# 招式函数生成的火浪、火柱与残影有自己的时钟。出生后保留世界锚点。
	var number := int(spec[1])
	var effect := Layer.new()
	if number == int(skills.by_id[skill_id].get("radiance_act", -1)):
		var radiance := ShaderMaterial.new()
		radiance.shader = preload("res://main/player/Kof97/Kof97Radiance.gdshader")
		effect.material = radiance
	skills.add_child(effect)
	var act: Dictionary = assets.acts[str(number)]
	var pose := origin.translated_local(Vector2(spec[2], spec[3]))
	if number in skills.attack_ids:
		_clear_flight()
		_strike_layer = effect
		special.ground_reach_y = combat.ground_reach_y
		var flight: Dictionary = skills.by_id[skill_id].get("flight", {})
		if number == int(flight.get("act", -1)):
			# 正式场景的对地判定下沿以角色脚底为原点。直线飞行物以自身为原点，
			# 每次发射按本次高度换算，保留原图轨迹和纵深限制。训练场仍为 -INF。
			if flight.has("speed"):
				special.ground_reach_y -= float(spec[3])
			_flight = flight
			_flight_hit = false
			_flight_time = 0.0
			effect.set_physics_process(false)
		special.global_transform = pose
		special.begin_action(act, true, false, skills.impact_id("skill", 0, skill_id))
		effect.clock.entered.connect(_layer_frame.bind(effect))
	effect.start(act, _textures[number], pose)
	if not _flight.is_empty() and effect == _strike_layer:
		effect.clock.looping = true


func _advance_flight(delta: float) -> void:
	# 暗拂、八酒杯的飞行速度与距离为工程映射。首帧判定盒随火焰移动，整段只命中一次。
	_flight_time += delta
	if not _flight_hit and _flight_time < float(_flight.seconds):
		if _flight.has("orbit"):
			# 水晶波以自身为中心转一圈，椭圆半径和高度是工程参数。
			var orbit: Array = _flight.orbit
			var phase := TAU * _flight_time / float(_flight.seconds)
			_strike_layer.global_position = visual.to_global(Vector2(-orbit[0] * cos(phase), orbit[2] + orbit[1] * sin(phase)))
		else:
			_strike_layer.global_position -= _strike_layer.global_transform.x * float(_flight.speed) * delta
		special.global_transform = _strike_layer.global_transform
		_strike_layer.clock.advance(delta)
		special.hit.sample_attack_segment()
		return
	var pose := _strike_layer.global_transform
	var impact := int(_flight.get("impact", -1))
	_clear_flight()
	special.begin_action({}, false)
	special.frame_changed(0)
	if impact >= 0:
		_spawn_layer([0, impact, 0, 0], pose)


func _clear_flight() -> void:
	if _flight.is_empty():
		return
	_flight = {}
	_flight_hit = false
	if is_instance_valid(_strike_layer):
		_strike_layer.hide()
		_strike_layer.queue_free()
	_strike_layer = null


func _layer_frame(index: int, _audible: bool, effect: Layer) -> void:
	# 火柱消散和残影会同时播放，过期的纯画面帧不能关闭下一对象的攻击盒。
	if effect != _strike_layer or _hurt_pending:
		return
	var frame: Dictionary = effect.clock.frames[index]
	if not _flight.is_empty() and (_flight_time > 0.0 or index != 0):
		return
	# 角色图集已经烘入残影的水平位移，独立攻击盒需同步跟进。
	for command: Dictionary in frame.commands:
		if command.kind == "move":
			special.global_position += special.global_transform.x * float(command.dx)
	special.frame_changed(index)
	special.hit.sample_attack_segment()
	skills.emit_frame(frame, effect.global_transform)


func is_charging() -> bool:
	return not _charge.is_empty() and act_id == int(_charge.act)


func _charge_held() -> bool:
	return _held_by_hud or (not _hold_action.is_empty() and Input.is_action_pressed(_hold_action))


func _move_skill(dx: float) -> void:
	# 工程适配：命中后保留间距，避免穿过静态沙包或矮怪。
	if is_finite(_contact_x) and dx * visual.scale.x < 0:
		var gap := (_contact_x - global_position.x) * signf(dx)
		var spacing := float(config.combat.chain_spacing) * visual.scale.y
		dx = signf(dx) * clampf(gap - spacing, 0.0, absf(dx))
	move_and_collide(Vector2(dx, 0.0))
	if ground_bounds.has_area():
		position.x = clampf(position.x, ground_bounds.position.x, ground_bounds.end.x)


func _advance_motion(delta: float) -> void:
	# 工程轨迹按片段时长归一，视觉和攻防盒一起升降，根节点保留地面纵深。
	var prev := _phase
	_phase = minf(1.0, prev + delta * 1000.0 / float(assets.acts[str(act_id)].duration_ms))
	_move_skill(-visual.scale.x * float(_motion[0]) * (_phase - prev))
	_skill_lift = 4.0 * _phase * (1.0 - _phase) * float(_motion[1]) * visual.scale.y
	_sync_visual()


func is_guarding() -> bool:
	for stance: Variant in _counter.get("stances", []):
		if int(stance) == act_id:
			return true
	return false


func _intercept_hit(incoming: HitBox) -> bool:
	if not is_guarding() or _counter_pending >= 0 or _hurt_pending or incoming.damage <= 0.0:
		return false
	# 仅接正面同纵深的身体近战。离体投射物、背击和主动结算不走此分支。
	var attacker: CharacterBody2D = incoming.get_parent() as BaseEnemy
	if incoming is Combat.Attack:
		attacker = incoming.fighter
	if not is_instance_valid(attacker) or not combat.hit.in_depth(attacker):
		return false
	if (attacker.global_position.x - global_position.x) * visual.scale.x >= 0.0:
		return false
	var point := visual.to_local(HitFeedback.impact_point(incoming, combat.hurt))
	# 命中高度分界为工程参数。形状、位移和新攻击留给下一物理步。
	_counter_pending = int(_counter.high if point.y <= float(_counter.split_y) else _counter.low)
	_contact_x = attacker.global_position.x
	return true


func _receive_impact(damage: float, _knockback: Vector2) -> void:
	# 无限生命训练模式。回调可能发生在物理查询中，先关闭命中权限，下一物理步再切形状。
	received_damage += damage
	_hurt_pending = true
	combat.hit.set_attack_segment(false, "")
	special.hit.set_attack_segment(false, "")


func _hurt(delta: float) -> void:
	if _hurt_pending:
		_hurt_pending = false
		_clear_chain()
		skills.reset()
		_clear_combo()
		playable.running = false
		velocity = Vector2.ZERO
		_play("hurt")
	else:
		clock.advance(delta)
	if _air_time > 0.0:
		_air_time += delta
		if _air_time >= float(_settings.jump_duration):
			_air_time = 0.0
	if clock.ended and _air_time == 0.0:
		_play("idle")


func _sync_visual() -> void:
	var phase := _air_time / float(_settings.jump_duration)
	var lift := 4.0 * phase * (1.0 - phase)
	height = _skill_lift if state == "skill" and _air_time == 0.0 else lift * float(_settings.jump_height)
	if is_backstepping:
		height = jump_z
	if state == "skill" or is_backstepping:
		lift = minf(1.0, height / float(_settings.jump_height))
	# 起落伸腿帧脚底超出原点，按本套图集的像素测量值调整显示，不改变地面投影。
	var foot := 0.0
	var pose := state
	if is_backstepping:
		pose = "rise" if act_id == int(_actions.rise) else "fall"
	if _foot_offsets.has(pose):
		foot = float(_foot_offsets[pose][clock.index]) * visual.scale.y
	visual.position.y = -roundf(height + foot)
	# 本地归档的原帧朝左，以脚底原点翻转，保留每帧偏移。
	visual.scale.x = visual.scale.y * (-1.0 if playable.facing_right else 1.0)
	shadow.scale = Vector2.ONE * (visual.scale.y * 0.5) * (1.0 - 0.32 * lift)


func _physics_process(delta: float) -> void:
	if _hurt_pending or state == "hurt":
		_hurt(delta)
		_sync_visual()
		return
	playable.process_input(delta)
	if not _flight.is_empty():
		_advance_flight(delta)
	var attack := Input.is_action_just_pressed("attack")
	if _counter_pending >= 0:
		_start_skill(_counter_pending)
		_sync_visual()
		return
	if grab.active and not grab.valid_target():
		_clear_chain()
		_play("idle")
	if not _motion.is_empty():
		_advance_motion(delta)
		if _sustain_strike() and not grab.active:
			combat.hit.sample_attack_segment()
	if not _hold_action.is_empty() and not Input.is_action_pressed(_hold_action):
		_hold_action = ""
	var jump := Input.is_action_just_pressed("jump")
	var manual := jump and is_skill_command_enabled() and Input.is_action_pressed("down")
	if (_backstep_requested or manual) and _can_backstep():
		_start_backstep()
	_backstep_requested = false
	if not is_backstepping:
		clock.advance(delta)
	if is_backstepping:
		_advance_backstep(delta)
	elif _air_time > 0.0:
		_air(delta, attack)
	elif state == "attack":
		_continue_attack(attack)
	elif state == "skill":
		_continue_skill(delta)
	elif jump:
		skills.clear_input()
		_clear_combo()
		playable.running = false
		_air_used = false
		_air(delta, attack)
	else:
		_grace = maxf(0.0, _grace - delta)
		if _grace == 0.0:
			_clear_combo()
		var skill := _poll_skill(delta)
		if skill >= 0 and can_start_skill(skill):
			_clear_combo()
			playable.running = false
			velocity = Vector2.ZERO
			if skills.command_facing != 0:
				playable.facing_right = skills.command_facing > 0
			elif playable.move_dir.x != 0.0:
				playable.facing_right = playable.move_dir.x > 0.0
			_sync_visual()
			_start_skill(skill)
		elif attack:
			skills.clear_input()
			if playable.move_dir.x != 0.0:
				playable.facing_right = playable.move_dir.x > 0.0
			_strike()
		else:
			_ground(delta)
	if ground_bounds.has_area():
		position = position.clamp(ground_bounds.position, ground_bounds.end)
	_sync_visual()


func _can_backstep() -> bool:
	return not _hurt_pending and _air_time == 0.0 and state in ["idle", "walk", "run", "attack"]


func _start_backstep() -> void:
	_clear_combo()
	skills.clear_input()
	_begin_backstep_motion(BACKSTEP_POWER)
	_play("backstep", int(_actions.rise))


## 用本人的起落动作表现短跳。只在顶点切片，不进入普通跳跃的转向和空中攻击分支。
func _advance_backstep_pose(step: float) -> void:
	if act_id == int(_actions.rise):
		var until_peak := maxf(0.0, -jump_velocity / jump_gravity)
		if step >= until_peak:
			_play("backstep", int(_actions.fall))
			step -= until_peak
	clock.advance(step)


func _land_backstep(remaining: float) -> void:
	_play("idle")
	clock.advance(remaining)


func _poll_skill(delta: float) -> int:
	return skills.poll(delta, playable.get_just_pressed_dir(), skill_id, true, _air_time > 0.0)


func _poll_repeat() -> bool:
	return skills.repeat_pressed(skill_id, true)


func can_start_skill(id: int) -> bool:
	if _hurt_pending or buffered_skill >= 0:
		return false
	if id == skill_id and id >= 0:
		var repeat_entry := skills.by_id[id]
		return not _repeat_queued and (int(repeat_entry.get("repeat_at", -1)) == act_id or repeat_entry.get("followups", {}).has(str(act_id)))
	if not id in skills.next_ids.get(skill_id, []):
		return false
	if skill_id < 0:
		var entry := skills.by_id[id]
		if energy < int(entry.get("power_cost", 0)):
			return false
		if entry.get("air", false):
			return _air_time > 0.0 and not _air_used and state in ["rise", "fall"]
		if _air_time > 0.0 or state not in ["idle", "walk", "run"]:
			return false
		if entry.get("grab", {}).has("anchors"):
			var facing := -visual.scale.x if playable.move_dir.x == 0.0 else signf(playable.move_dir.x) * visual.scale.y
			return grab.nearest(facing, float(entry.grab.reach)) != null
		return true
	return state == "skill" and skill_connected


func _confirm_skill_hit(target: Node, amount: float, feedback: Dictionary) -> void:
	# 只认当前招式的真实伤害回调。切片和换形状留到物理步。
	if amount <= 0:
		return
	skills.play_impact(int(feedback.get("impact_sfx_id", -1)))
	if _hurt_pending:
		return
	var entry: Dictionary = skills.by_id.get(skill_id, {})
	if state in ["attack", "air_attack"] or (state == "skill" and not entry.has("power_cost")):
		energy = mini(int(config.power.max), energy + int(config.power.per_hit))
	if state != "skill":
		return
	var hit_act := int(feedback.get("act", -1))
	if not _flight.is_empty() and hit_act == int(_flight.act):
		_flight_hit = true
		special.hit.set_attack_segment(false, "")
		skill_connected = true
		return
	if hit_act != act_id and not entry.has("power_cost"):
		return
	# 八酒杯定身借用项目已有强制硬直，时长是工程参数。火柱实际命中才生效。
	var stun_ms := int(entry.get("stun_ms", {}).get(str(hit_act), 0))
	if stun_ms > 0 and target.get_parent() is BaseEnemy:
		(target.get_parent() as BaseEnemy).force_hit_stun(stun_ms)
	skill_connected = true
	if (grab.spec.has("dash") or grab.spec.has("latch_act")) and act_id == int(grab.spec.get("latch_act", skill_id)):
		grab.contact(target)
	if target is Node2D:
		_contact_x = target.global_position.x


func _clear_chain() -> void:
	_backstep_requested = false
	is_backstepping = false
	is_jumping = false
	jump_z = 0.0
	jump_velocity = 0.0
	_clear_flight()
	_strike_layer = null
	_charge = {}
	_hold_action = ""
	_held_by_hud = false
	charge_seconds = 0.0
	special.begin_action({}, false)
	special.frame_changed(0)
	_counter_pending = -1
	_counter = {}
	grab.release()
	grab.spec = {}
	_repeat_queued = false
	skill_id = -1
	buffered_skill = -1
	skill_connected = false
	_recovering = false
	_contact_x = INF
	_clips.clear()
	skills.clear_input()


func _queue_clips(sequence: Array) -> void:
	_clips.clear()
	for number: Variant in sequence:
		_clips.append(int(number))


func _start_skill(id: int) -> void:
	var entry := skills.by_id[id]
	grab.spec = entry.get("grab", {})
	if grab.spec.has("anchors"):
		var victim := grab.nearest(-visual.scale.x, float(grab.spec.reach))
		if victim == null:
			grab.spec = {}
			return
		grab.contact(victim)
	energy -= int(entry.get("power_cost", 0))
	_charge = entry.get("charge", {})
	if not _charge.is_empty():
		_hold_action = skills.pressed_action
	_counter_pending = -1
	_counter = entry.get("counter", {})
	if not _counter.is_empty():
		combat.configure_guard(_counter.stances, assets.acts)
	_queue_clips(entry.get("clips", {}).get(str(skill_id), [id]))
	skill_id = id
	buffered_skill = -1
	skill_connected = false
	_recovering = false
	skills.clear_input()
	_play("skill", _clips.pop_front())


func _continue_skill(delta: float) -> void:
	var entry := skills.by_id[skill_id]
	if is_charging():
		charge_seconds += delta
		if _charge_held() and charge_seconds < float(_charge.seconds):
			return
		_held_by_hud = false
		_hold_action = ""
		_play("skill", _clips.pop_front())
		return
	if grab.spec.has("dash") or grab.spec.has("latch_act"):
		if act_id == int(grab.spec.get("dash", -1)) and grab.nearest(-visual.scale.x, float(grab.spec.reach)) != null:
			_queue_clips(entry.clips.near)
			_play("skill", _clips.pop_front())
			return
		if grab.active:
			grab.place(-visual.scale.x, act_id == int(grab.spec.burst_act))
			if act_id == int(grab.spec.get("latch_act", skill_id)):
				_queue_clips(entry.clips.hold)
				_play("skill", _clips.pop_front())
				return
	if can_start_skill(skill_id) and _poll_repeat():
		var branch := str(entry.get("followups", {}).get(str(act_id), "repeat"))
		_queue_clips(entry.clips[branch])
		_repeat_queued = true
	# 工程输入窗：命中后可缓存一招，主段放完衔接；已进收招可立即取消。
	if skills.next_ids.has(skill_id) and buffered_skill < 0:
		var choice := _poll_skill(delta)
		if choice >= 0 and can_start_skill(choice):
			buffered_skill = choice
	if buffered_skill >= 0 and (_recovering or clock.ended):
		_start_skill(buffered_skill)
	elif clock.ended and _flight.is_empty():
		if not _clips.is_empty():
			_play("skill", _clips.pop_front())
		elif not _recovering and skills.by_id[skill_id].has("recovery"):
			_recovering = true
			_play("skill", int(skills.by_id[skill_id].recovery))
		else:
			_clear_chain()
			_play("idle")


func _ground(delta: float) -> void:
	var tap: Vector2 = playable.poll_double_tap()
	if tap.x != 0.0 and tap.x * playable.move_dir.x > 0.0:
		playable.running = true
		playable.run_dir = tap.x
	playable.update_running(delta)
	if playable.move_dir.x == 0.0:
		playable.running = false
	playable.move_dir = playable.move_dir.limit_length()
	playable.move(delta)
	if playable.move_dir.is_zero_approx():
		_play("idle")
	else:
		_clear_combo()
		_play("run" if playable.running else "walk")


func _air(delta: float, attack: bool) -> void:
	_air_time += delta
	var duration := float(_settings.jump_duration)
	if _air_time >= duration:
		_air_time = 0.0
		velocity = Vector2.ZERO
		if state == "skill":
			_recovering = true
			_play("skill", int(skills.by_id[skill_id].recovery))
			return
		_play("idle")
		return
	playable.move_air(delta)
	# 奈落落仍使用同一次跳跃的轨迹。空中片段播完保持末姿，到地面才切收招。
	if state == "skill":
		return
	if not _air_used and state in ["rise", "fall"]:
		var choice := _poll_skill(delta)
		if choice >= 0 and can_start_skill(choice):
			_air_used = true
			_start_skill(choice)
			return
	if attack and not _air_used:
		_air_used = true
		_play("air_attack")
	elif state != "air_attack" or clock.ended:
		_play("rise" if _air_time < duration * 0.5 else "fall")


func _clear_combo() -> void:
	queued = false
	combo_step = 0
	_grace = 0.0


func _strike() -> void:
	queued = false
	_grace = 0.0
	combo_step += 1
	playable.running = false
	velocity = Vector2.ZERO
	_play("attack")


func _continue_attack(attack: bool) -> void:
	# 每段最多缓存一次按下，持续按住不连发。收招后短时间内可原地续段。
	if attack and combo_step < _combo.size():
		queued = true
	if not clock.ended:
		return
	if queued:
		_strike()
		return
	if combo_step < _combo.size():
		_grace = float(_settings.combo_grace)
	else:
		_clear_combo()
	_play("idle")
