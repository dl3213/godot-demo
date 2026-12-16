extends "res://tools/dnf/Kof97Smoke.gd"
## 真实训练场输入、分段结算、对象出生与声道派发。只记录实际信号。
const Stage := preload("res://main/player/Kof97/Kof97Trial.gd")
const Fighter := preload("res://main/player/Kof97/Kof97Character.gd")
const Trial := preload("res://main/player/Kof97/Kof97Trial.tscn")

var stage: Stage
var actor: Fighter
var sounds: Array[String] = []
var frames: Array[int] = []
var impacts: Array[int] = []


func _check(ok: bool, title: String) -> void:
	if not ok:
		fail += 1
		push_error("KOF97 %s act=%d frame=%d hits=%s audio=%s" % [title, actor.act_id, actor.clock.index, frames, sounds])


func _audio(stream: AudioStream, _volume: float, _pan: float, channel: String) -> void:
	if stream.resource_path.begins_with("res://assets/kof97/"):
		sounds.append("%d/%s/%s" % [actor.clock.index, channel, stream.resource_path.get_file()])


func _run() -> void:
	stage = Trial.instantiate() as Stage
	root.get_node("SceneManager").call("goto", stage, "kof97_trial")
	actor = stage.actor
	await _ticks(2)
	_check(actor.error.is_empty() and actor.skills.missing.is_empty(), "技能资源")
	if fail:
		quit(1)
		return
	var bus := root.get_node("EventBus")
	bus.connect("voice_play_stream", _audio.bind("voice"))
	bus.connect("sfx_play_stream", _audio.bind("sfx"))
	actor.combat.hit.hit_landed.connect(func(_target: Node, _amount: float) -> void: frames.append(actor.clock.index))
	actor.combat.hit.hit_landed.connect(func(_target: Node, _amount: float) -> void: impacts.append(actor.act_id))
	actor.special.hit.hit_resolved.connect(func(_target: Node, _amount: float, info: Dictionary) -> void: impacts.append(int(info.act)))
	await _cast("skill_q", 156, 0.30, 249, [4, 9], 100, 64, ["0/voice/1b4b.wav", "4/sfx/1a14.wav", "6/sfx/1a46.wav", "9/sfx/1a14.wav", "1/voice/1b4c.wav"])
	await _cast("skill_a", 168, 0.42, 249, [4, 9], 120, 64, ["4/sfx/1a14.wav", "7/sfx/1a46.wav", "7/voice/1b4f.wav", "9/sfx/1a14.wav"])
	await _chain(["q","w","e"], [156,156,158,162], 320)
	await _chain(["q","w","y"], [156,156,158,165], 305)
	await _chain(["q","t","e"], [156,156,160,167], 325)
	await _chain(["q","t","y"], [156,156,160,165], 310)
	await _chain(["a","s","d"], [168,168,170,173], 365)
	await _commands()
	await _specials()
	await _counters()
	await _supers()
	await _techniques()
	await _interrupt()
	await _finish("SKILLS")


func _cast(key: String, act: int, delay: float, fx: int, expected: Array, amount: int, dx: int, audio: Array) -> void:
	stage._reset()
	var start := actor.position
	var origin := actor.global_position
	frames.clear()
	sounds.clear()
	Input.action_press(key)
	await _ticks(1)
	_check(actor.state == "skill" and actor.act_id == act, "快捷键 " + key)
	await _ticks(ceili(delay * fps))
	_check(actor.skills.get_child_count() == 1, "只生成一个归档对象")
	if actor.skills.get_child_count() == 1:
		var effect := actor.skills.get_child(0)
		_check(effect.act_id == fx and effect.texture != null and effect.clock.index > 0, "特效图集与独立播放")
		var anchor: Vector2 = effect.global_position
		await _ticks(2)
		_check(effect.global_position == anchor, "对象出生后不随角色前移")
	if act == 156:
		var baked_x := float(actor.clock.frames[actor.clock.index].offset[0]) * actor.visual.scale.x
		_check(is_equal_approx(actor.body.global_position.x, origin.x + baked_x), "图集累计位移只计一次")
	await _ticks(fps)
	Input.action_release(key)
	_check(actor.state == "idle" and actor.skills.get_child_count() == 0, "收招、清理和长按不连发")
	_check(frames == expected and stage.total_damage == amount, "有效窗命中及伤害")
	_check(actor.position == start + Vector2(dx, 0), "归档水平位移")
	_check(sounds == audio, "帧指令声音及声道")


func _chain(keys: Array, expected: Array, amount: int) -> void:
	stage._reset()
	impacts.clear()
	frames.clear()
	sounds.clear()
	for i in keys.size():
		if i > 0:
			var next_id := -1
			for entry: Dictionary in actor.skills.entries:
				if entry.get("action", "") == "skill_" + str(keys[i]):
					next_id = int(entry.act)
			for tick in range(fps * 2):
				if actor.can_start_skill(next_id) or actor.state == "idle":
					break
				await _ticks(1)
			_check(actor.can_start_skill(next_id), "命中开放派生 "+str(next_id))
		await _tap("skill_" + str(keys[i]))
	await _ticks(fps * 2)
	print("KOF97 chain ", keys, " hits=", impacts, " damage=", stage.total_damage)
	_check(impacts == expected and stage.total_damage == amount, "派生 "+str(keys))
	_check(actor.state == "idle" and actor.skill_id == -1 and actor.buffered_skill == -1, "收招清空派生")
	if keys[1] == "w":
		_check("3/sfx/1a46.wav" in sounds and "5/voice/1b4d.wav" in sounds, "九伤帧声音")


func _commands() -> void:
	stage._reset()
	for action: String in ["w","t","e","y","s","d"]:
		await _tap("skill_" + action)
		_check(actor.state == "idle", "派生不得单放 "+action)
	await _tap("down")
	await _tap("right")
	await _tap("skill_z")
	_check(actor.act_id == 156, "方向指令")
	stage._reset()
	actor.position.x = stage.dummy.position.x + 150
	await _tap("down")
	await _tap("left")
	await _tap("skill_z")
	await _ticks(ceili(0.16 * fps))
	await _tap("left")
	await _tap("down")
	await _tap("left")
	await _tap("skill_z")
	for tick in range(fps):
		if actor.act_id == 158:
			break
		await _ticks(1)
	_check(actor.act_id == 158 and not actor.playable.facing_right, "镜像派生")
	await _ticks(ceili(fps * 0.23))
	_check(stage.total_damage == 190 and actor.skills.get_child_count() == 1, "左向上挑命中")
	if actor.skills.get_child_count():
		var effect := actor.skills.get_child(0)
		_check(effect.global_transform.x.x > 0 and effect.global_position.x < actor.global_position.x, "左向特效位置及镜像")
	stage._reset()
	await _ticks(2)
	_check(actor.skills.get_child_count() == 0 and actor.combat.shape_of("attack").disabled, "复位清除对象和形状")
	await _tap("down")
	await _tap("down")
	await _tap("right")
	await _tap("skill_z")
	_check(actor.act_id == 168, "长指令优先于荒咬后缀")
	stage._reset()
	await _tap("down")
	await _ticks(ceili(fps * 0.45))
	await _tap("right")
	await _tap("skill_z")
	_check(actor.state == "idle", "方向指令超时")
	await _tap("jump")
	await _tap("skill_q")
	_check(actor.state == "rise", "空中拒绝地面技能")
	stage._reset()
	actor.position.x = actor.ground_bounds.end.x - 6
	await _tap("skill_q")
	await _ticks(ceili(0.25 * fps))
	await _tap("skill_w")
	_check(actor.buffered_skill == -1 and not actor.skill_connected, "挥空不能派生")
	await _ticks(fps)
	_check(actor.position.x == actor.ground_bounds.end.x and stage.hit_count == 0, "边界截断及挥空")


func _specials() -> void:
	for right: bool in [true, false]:
		stage._reset()
		actor.position.x = stage.dummy.position.x + (-200 if right else 200)
		await _tap("right" if right else "left")
		await _tap("down")
		await _tap("down")
		await _tap("left" if right else "right")
		await _tap("skill_z")
		_check(actor.skill_id == 137 and actor.playable.facing_right == right, "琴月阳手搓方向")
		await _ticks(ceili(fps * 0.6))
		_check(actor.grab.active, "琴月阳冲刺抓取")
	for test: Array in [["r", [128,130], 145], ["f", [152], 135], ["g", [144], 70], ["g", [144,147], 175]]:
		stage._reset()
		impacts.clear()
		sounds.clear()
		var key := "skill_" + str(test[0])
		var start := actor.position
		Input.action_press(key)
		await _ticks(ceili(fps * 0.35))
		_check(actor.height > 0.0 and actor.position.y == start.y, "升空不改变纵深 " + key)
		if test[2] == 175:
			Input.action_release(key)
			await _ticks(1)
			_check(actor.can_start_skill(144), "七十五式改追加窗口")
			await _tap(key)
			_check(not actor.can_start_skill(144), "追加只缓存一次")
		await _ticks(fps)
		Input.action_release(key)
		print("KOF97 ", key, " hits=", impacts, " damage=", stage.total_damage, " sounds=", sounds)
		_check(impacts == test[1] and stage.total_damage == test[2] and not sounds.is_empty(), "升空招式 " + key)
		_check(actor.state == "idle" and actor.height == 0.0 and actor.position.x > start.x, "落地收招 " + key)
	stage._reset()
	impacts.clear()
	sounds.clear()
	var anchor := stage.dummy.global_position
	await _tap("skill_h")
	for tick in range(fps * 3):
		if impacts.has(140):
			break
		await _ticks(1)
	_check(impacts == [137,138,140] and stage.total_damage == 172, "琴月阳三段")
	_check(actor.skills.get_child_count() == 1 and actor.skills.get_child(0).act_id == 248, "琴月阳引爆对象")
	_check(not actor.grab.active and stage.dummy.global_position == anchor, "沙包不搬动、引爆后释放")
	await _ticks(fps * 2)
	_check(actor.state == "idle" and stage.hit_count == 3 and actor.skills.get_child_count() == 0, "引爆只结算一次")
	for far: bool in [true, false]:
		stage._reset()
		if far:
			actor.position.x = actor.ground_bounds.position.x
		else:
			actor.position.y = actor.ground_bounds.position.y
		await _tap("skill_h")
		await _ticks(ceili(fps * 0.5))
		_check(actor.act_id == 136 and not actor.grab.active, "远距或纵深错开时冲刺落空")
		await _ticks(fps)
		_check(stage.hit_count == 0 and actor.state == "idle", "落空不引爆")


func _counters() -> void:
	stage._reset()
	impacts.clear()
	sounds.clear()
	await _tap("skill_space")
	_check(actor.is_guarding() and not actor.can_start_skill(179) and not actor.can_start_skill(180), "接招姿势与自动派生门禁")
	await _ticks(fps)
	_check(impacts == [178] and stage.total_damage == 65 and actor.state == "idle", "未接招只打收尾一击")
	_check("0/voice/1b50.wav" in sounds and "0/sfx/1a46.wav" in sounds, "鵺摘入口声道")
	for high: bool in [true, false]:
		impacts.clear()
		var key := InputEventKey.new()
		key.keycode = KEY_1 if high else KEY_2
		key.pressed = true
		root.push_input(key)
		key.pressed = false
		root.push_input(key)
		_check(is_instance_valid(stage.partner) and not stage.dummy.visible, "数字键切换陪练")
		await _ticks(ceili(fps * 0.72))
		await _tap("skill_space")
		await _ticks(ceili(fps * 0.44))
		var branch := 180 if high else 179
		print("KOF97 guard high=", high, " act=", actor.act_id, " hits=", impacts, " received=", actor.received_damage)
		_check(actor.act_id == branch and actor.received_damage == 0 and not actor.combat.hurt.is_invincible(), "反击不受伤、不给无敌")
		_check(impacts == [branch] and stage.total_damage == (160 if high else 155), "反击真实命中一次")
		await _ticks(fps)
		_check(actor.state == "idle" and stage.hit_count == 1, "反击取消普通收尾")
	stage._start_drill(true)
	await _ticks(fps)
	_check(actor.received_damage == 35, "未接招正常受击")
	stage._start_drill(true)
	# 背身时上身盒偏向前侧，贴近到拳头仍可实际碰到肩膀的位置。
	stage.partner.position.x = actor.position.x + 90.0
	await _ticks(ceili(fps * 0.72))
	actor.playable.facing_right = false
	await _tap("skill_space")
	await _ticks(ceili(fps * 0.17))
	_check(actor.received_damage == 35 and actor.state == "hurt", "背后攻击不能反击")
	stage._start_drill(false)
	await _ticks(ceili(fps * 0.72))
	await _tap("skill_space")
	stage._reset()
	await _ticks(fps)
	_check(stage.hit_count == 0 and actor.received_damage == 0 and actor.state == "idle", "复位取消接招和陪练攻击")
	stage._reset()
	await _ticks(2)
	_check(stage.dummy.visible and stage.partner == null and not actor.is_guarding(), "退出陪练恢复沙包")


func _supers() -> void:
	stage._reset()
	actor.energy = 0
	impacts.clear()
	sounds.clear()
	Input.action_press("kof_wave")
	await _ticks(ceili(fps * 0.14))
	var flashes: Array[int] = []
	for effect: Node in actor.skills.get_children():
		flashes.append(effect.act_id)
		if effect.act_id == 72:
			_check(effect.material is ShaderMaterial and effect.material.shader == actor.Skills.SuperGlow, "公共聚光使用去黑底材质")
		elif effect.act_id == 58:
			_check(effect.material == null, "中心闪光保留原透明度")
	_check(58 in flashes and 72 in flashes, "两层公共超必杀闪光")
	await _ticks(ceili(fps * 0.65))
	_check(actor.is_charging() and actor.energy == 0 and impacts.is_empty(), "零能量可蓄力大蛇薙")
	Input.action_release("kof_wave")
	await _ticks(fps * 2)
	print("KOF97 wave ", impacts, " damage=", stage.total_damage, " sounds=", sounds)
	_check(impacts == [193] and stage.total_damage == 380 and actor.energy == 0, "松开火浪独立命中且能量不变")
	_check(sounds.filter(func(s: String) -> bool: return s.ends_with("/sfx/1a15.wav")).size() == 1, "离体火浪只播一次超杀命中音")
	_check(actor.state == "idle" and actor.skills.get_child_count() == 0, "大蛇薙收招清理")
	stage._reset()
	actor.energy = 0
	impacts.clear()
	sounds.clear()
	await _tap("kof_pillar")
	await _ticks(fps * 3)
	print("KOF97 pillar ", impacts, " damage=", stage.total_damage, " sounds=", sounds)
	_check(impacts == [210,210,210,204,205] and stage.total_damage == 370, "火柱三段、残影、本体")
	_check(sounds.filter(func(s: String) -> bool: return s.ends_with("/sfx/1a15.wav")).size() == 5, "无式五段各播一次超杀命中音")
	_check(actor.energy == 0 and actor.state == "idle", "无式零能量施放且自身不回能")
	_check("8/sfx/1a96.wav" in sounds and "2/voice/1b54.wav" in sounds, "无式火柱与起手声道")
	stage._reset()
	impacts.clear()
	actor.position.x = stage.dummy.position.x + 130.0
	actor.playable.facing_right = false
	actor._sync_visual()
	await _tap("kof_pillar")
	await _ticks(fps * 3)
	_check(impacts == [210,210,210,204,205] and stage.total_damage == 370, "向左火柱、残影与本体")
	stage._reset()
	actor.position.y = actor.ground_bounds.position.y
	await _tap("kof_wave")
	await _ticks(fps * 2)
	_check(stage.hit_count == 0 and actor.energy == 100 and actor.state == "idle", "点按挥空不耗能，火浪受纵深限制")
	stage._reset()
	impacts.clear()
	Input.action_press("kof_wave")
	await _ticks(fps * 4)
	Input.action_release("kof_wave")
	_check(impacts == [193] and actor.state == "idle" and actor.energy == 100, "到时自动释放且按住不连发")
	actor.energy = 40
	await _tap("attack")
	await _ticks(fps)
	_check(actor.energy == 50 and actor.can_start_skill(184), "普攻命中回能")
	await _tap("down")
	await _tap("left")
	await _tap("down")
	await _tap("right")
	Input.action_press("skill_z")
	await _ticks(ceili(fps * 0.4))
	_check(actor.is_charging() and actor.energy == 50, "方向指令长按 Z 蓄力不耗能")
	actor.combat.hurt.damage_received.emit(1.0, Vector2.ZERO)
	await _ticks(fps)
	Input.action_release("skill_z")
	_check(actor.energy == 50 and actor.state == "idle" and not actor.is_charging() and actor.skills.get_child_count() == 0, "蓄力中断清理且能量不变")
	stage._reset()
	await _tap("kof_pillar")
	await _ticks(ceili(fps * 0.81))
	stage._reset()
	await _ticks(fps)
	_check(stage.hit_count == 0 and actor.special.shape_of("attack").disabled and actor.energy == 100, "复位取消火柱后续命中")


func _techniques() -> void:
	for test: Array in [["kof_kick",182,[3,5],120], ["kof_sweep",181,[1,5],100], ["kof_throw",240,[5],120], ["kof_seoi",241,[9],135]]:
		stage._reset()
		actor.energy = 0
		frames.clear()
		sounds.clear()
		var origin := stage.dummy.position
		# 第一脚上沿距脚底 48px，悬挂沙包底部高 49px。稍向上走可两脚全中。
		if test[1] == 181:
			actor.position.y -= 6
		await _tap(test[0])
		_check(actor.act_id == test[1], "地面按键 " + test[0])
		await _ticks(fps * 2)
		print("KOF97 tech ", test[1], " frames=",frames," damage=",stage.total_damage," sounds=",sounds)
		_check(frames == test[2] and stage.total_damage == test[3], "分段伤害 " + test[0])
		_check(actor.energy == test[2].size() * 10 and not actor.grab.active and actor.state == "idle", "命中回能与收招")
		_check(stage.dummy.position == origin, "固定沙包不搬动")
		if test[1] in [240, 241]:
			_check("1/sfx/1a25.wav" in sounds and sounds.count("%d/sfx/1a13.wav" % test[2][0]) == 1, "抓取与落点原声不叠播")
	stage._reset()
	frames.clear()
	await _tap("kof_sweep")
	await _ticks(fps)
	_check(frames == [5] and stage.total_damage == 50, "原位低扫第一脚从沙包下方穿过")
	stage._reset()
	actor.position.x -= 100
	await _tap("kof_throw")
	_check(actor.state == "idle", "远处不可投")
	actor.position = stage.dummy.position + Vector2(100, 0)
	await _tap("kof_seoi")
	_check(actor.state == "idle", "背后不可投")
	actor.playable.facing_right = false
	actor.position.y -= 40
	await _ticks(1)
	await _tap("kof_throw")
	_check(actor.state == "idle", "跨纵深不可投")
	actor.position.y += 40
	await _tap("kof_seoi")
	_check(actor.grab.active and not actor.playable.facing_right, "面左近身抓取")
	actor.combat.hurt.damage_received.emit(1.0, Vector2.ZERO)
	await _ticks(fps)
	_check(not actor.grab.active and actor.combat.hit.held == null and stage.hit_count == 0, "投技中断不补伤害")
	stage._reset()
	frames.clear()
	await _tap("jump")
	await _tap("kof_kick")
	_check(actor.act_id == 222 and actor.height > 0.0 and not actor.can_start_skill(222), "空中 B 不重置高度")
	await _tap("attack")
	await _tap("kof_kick")
	for i in range(fps):
		if actor.act_id == 223:
			break
		await _ticks(1)
	_check(actor.act_id == 223 and actor.height == 0.0 and frames == [1] and stage.total_damage == 95, "奈落落落地收招与单次命中")
	await _ticks(ceili(fps * 0.2))
	_check(actor.state == "idle" and actor.skill_id == -1 and not actor.can_start_skill(222), "落地解除技能状态")
	await _tap("jump")
	await _tap("attack")
	await _tap("kof_kick")
	_check(actor.state == "air_attack" and actor.skill_id == -1, "跳踢后不能再出奈落落")


func _interrupt() -> void:
	# 第二名真实角色的第一拳打断已经缓存的九伤。
	stage._reset()
	var other := (load("res://main/player/Kof97/Kof97Character.tscn") as PackedScene).instantiate() as Fighter
	other.position = actor.position - Vector2(100, 0)
	stage.get_node("%Deck").add_child(other)
	other.combat.hit.collision_layer = CombatLayers.ENEMY_ATTACK
	other.combat.hit.collision_mask = CombatLayers.PLAYER_HURT
	await _ticks(2)
	sounds.clear()
	other.set_physics_process(false)
	await _tap("skill_q")
	await _ticks(ceili(0.17 * fps))
	await _tap("skill_w")
	_check(actor.buffered_skill == 158, "缓存九伤")
	other.position = actor.position - Vector2(30, 0)
	sounds.clear()
	other.set_physics_process(true)
	await _tap("attack")
	await _ticks(ceili(fps * 0.18))
	_check(actor.state == "hurt" and actor.received_damage == 35, "荒咬受击中断")
	await _ticks(ceili(fps * 0.4))
	_check(actor.buffered_skill == -1 and actor.skill_id == -1 and not "5/voice/1b4d.wav" in sounds, "中断后无迟发派生")
