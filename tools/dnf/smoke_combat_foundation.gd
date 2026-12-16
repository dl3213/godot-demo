extends SceneTree
## 战斗基础回归：真实音频混音、同帧精灵锚点/形状、物理受击与帧级音效防重。

const CHARS := ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]
const BoxGeometry := preload("res://main/player/BoxGeometry.gd")
var fails := 0
var audio_events: Array = []
var capture: AudioEffectCapture
var audio: Node

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)

func _run() -> void:
	root.size = Vector2i(1119, 600)
	audio = root.get_node("AudioManager")
	root.get_node("EventBus").sfx_play_stream.connect(_record_sfx)
	root.get_node("EventBus").voice_play_stream.connect(_record_voice)
	await _audio_mix()
	for char: String in CHARS:
		await _character(char)
	# 末次帧音可能仍在混音线程中，先停各声部再退出，避免播放实例滞留。
	for slots: Array in audio._poly_pan_slots.values():
		for slot: Dictionary in slots:
			slot.player.stop()
	audio_events.clear()
	await _wait_for_mixer(70)
	print("COMBAT FOUNDATION DONE fail=", fails)
	quit(0 if fails == 0 else 1)

func _record_sfx(stream: AudioStream, _volume: float, _pan: float) -> void:
	audio_events.append(["sfx", stream])

func _record_voice(stream: AudioStream, _volume: float, _pan: float) -> void:
	audio_events.append(["voice", stream])

func _audio_mix() -> void:
	var bus := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(bus, "CombatAuditCapture")
	capture = AudioEffectCapture.new()
	AudioServer.add_bus_effect(bus, capture)
	audio.sfx_player.bus = &"CombatAuditCapture"
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 22050
	var bytes := PackedByteArray()
	bytes.resize(22050 * 2)
	for i in 22050:
		bytes.encode_s16(i * 2, int(sin(float(i) * TAU * 440.0 / 22050.0) * 5000.0))
	stream.data = bytes
	var center := await _measure(stream, 0.0, 0.0)
	var quiet := await _measure(stream, -12.0, 0.0)
	var left := await _measure(stream, 0.0, -1.0)
	var right := await _measure(stream, 0.0, 1.0)
	print("MIX center=", center, " quiet=", quiet, " left=", left, " right=", right)
	_check(center.x > 0.01 and center.y > 0.01, "混音从头播放，非负音量秒数偏移")
	var ratio := quiet.length() / maxf(center.length(), 0.00001)
	_check(absf(ratio - db_to_linear(-12.0)) < 0.06, "事件 -12dB 实际混音比例")
	_check(left.x > 0.01 and left.y < left.x * 0.05, "逐声部左声道")
	_check(right.y > 0.01 and right.x < right.y * 0.05, "逐声部右声道")
	# 通道音量只能应用一次，不能被独立声部总线绕开或叠加两次。
	audio._on_bus_volume("sfx", -6.0)
	var bus_quiet := await _measure(stream, 0.0, 0.0)
	_check(absf(bus_quiet.length() / maxf(center.length(), 0.00001) - db_to_linear(-6.0)) < 0.06, "sfx 通道音量")
	audio._on_bus_volume("sfx", 0.0)
	audio._on_bus_pan("sfx", 1.0)
	var bus_right := await _measure(stream, 0.0, 0.0)
	_check(bus_right.y > 0.01 and bus_right.x < bus_right.y * 0.05, "通道 pan 与事件 pan 正确合成")
	audio._on_bus_pan("sfx", 0.0)
	audio._on_sfx_loop_start_stream(stream, -8.0, -0.5)
	await create_timer(0.06).timeout
	_check(audio.is_loop_sfx_playing(), "循环音效可启动")
	audio._on_sfx_loop_stop()
	_check(not audio.is_loop_sfx_playing(), "循环音效可停止")
	_check(stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "循环播放不修改缓存原始音频")
	# 同时播放左右声部时不得互相改 pan，池达到上限后不继续创建总线。
	for i in 14:
		var serial: int = audio._play_voice(&"sfx", stream, 0.0, -1.0 if i % 2 == 0 else 1.0)
		_check(serial > 0, "满池后仍应播出最新一刀")
	var slots: Array = audio._poly_pan_slots.get(&"sfx", [])
	_check(slots.size() == audio.MAX_POLYPHONY, "sfx 声部池上限12")
	_check((slots[0].panner as AudioEffectPanner).pan == -1.0 and (slots[1].panner as AudioEffectPanner).pan == 1.0, "声部 pan 相互独立")
	for slot: Dictionary in slots:
		slot.player.stop()
	audio._on_sfx_loop_start_stream(stream)
	var charge: int = audio.play_scoped_sfx(stream)
	var last: int = -1
	for i in 48:
		last = audio._play_voice(&"sfx", stream, 0.0, 0.0)
	_check(audio.is_loop_sfx_playing() and slots[1].id == charge and slots[1].player.playing, "连斩不抢占循环和蓄力声")
	_check(last > charge and slots.size() == audio.MAX_POLYPHONY, "连斩复用已有声部")
	audio.stop_scoped_sfx(charge)
	audio._on_sfx_loop_stop()
	_check(not slots[1].player.playing and not audio.is_loop_sfx_playing(), "受保护声部正常停止")
	for slot: Dictionary in slots:
		slot.player.stop()
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	audio.sfx_player.bus = &"Master"
	# 此时声部总线仍指向此捕获总线；留到 AudioManager 出树统一释放。
	print("AUDIO PASS")

## --fixed-fps 只加速游戏时钟。混音线程按真实时间产出采样，不能用游戏秒数控制采集。
func _wait_for_mixer(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame

func _measure(stream: AudioStream, volume: float, pan: float) -> Vector2:
	await _wait_for_mixer(70)
	capture.clear_buffer()
	var id: int = audio._play_voice(&"sfx", stream, volume, pan)
	_check(id >= 0, "声部申请成功")
	await _wait_for_mixer(180)
	var data := capture.get_buffer(capture.get_frames_available())
	var power := Vector2.ZERO
	for frame: Vector2 in data:
		power += frame * frame
	var result := Vector2(sqrt(power.x / max(data.size(), 1)), sqrt(power.y / max(data.size(), 1)))
	for slot: Dictionary in audio._poly_pan_slots.get(&"sfx", []):
		if slot.id == id:
			slot.player.stop()
	return result

func _character(char: String) -> void:
	var scene: PackedScene = load("res://main/player/%s/%s.tscn" % [char, char])
	var player = scene.instantiate()
	root.add_child(player)
	player.set_process(false)
	player.position = Vector2(500, 300)
	var origin: Vector2 = player.position
	var sprite: AnimatedSprite2D = player.animated_sprite
	var painter: BoxPainter = player.box_painter
	var base_index: int = player.anim_start_frames.get("Stay", 0)
	var body: Dictionary = player.body_coords[base_index]
	var center := Vector2(body.x + body.w / 2.0, body.y + body.h / 2.0)
	var stay: Array = player._anim_clips_data.Stay.image_pos
	var checked_frames := 0
	for anim: StringName in sprite.sprite_frames.get_animation_names():
		var clip: Dictionary = player._anim_clips_data.get(String(anim), {})
		var ip: Array = clip.get("image_pos", stay)
		# 血魔·弑天化身的盒相对角色原点，画布偏移仍由下方逐帧渲染断言校验。
		var actor_origin := char == "GhostKnight_male" and String(anim) in ["bloodrivencharge", "bloodrivenjump"]
		_check(bool(clip.get("actor_box_origin", false)) == actor_origin, char + "/" + String(anim) + " 盒原点")
		var delta := Vector2.ZERO if actor_origin else Vector2(ip[0] - stay[0], ip[1] - stay[1])
		for flip: bool in [false, true]:
			sprite.flip_h = flip
			sprite.animation = anim
			for frame in sprite.sprite_frames.get_frame_count(anim):
				sprite.frame = frame
				player._on_animated_frame_changed()
				# 86女鬼Jump的IMAGE POS逐帧变化，不能仍以首帧常量核对渲染。
				# 判定盒沿用历史坐标合同；本轮不借动态渲染位置改变全局盒补偿。
				var positions: Array = clip.get("image_pos_frames", [])
				var render_ip: Array = positions[frame] if frame < positions.size() else ip
				var k := center + Vector2(render_ip[0] - stay[0], render_ip[1] - stay[1]) + Vector2(render_ip[0], render_ip[1])
				_check(player._fx_dnf_k.is_equal_approx(k), char + "/" + String(anim) + " 锚点")
				var facing := -1.0 if flip else 1.0
				for field: String in ["damage", "attack", "weapon"]:
					var raw: Array = painter.damage_boxes(anim, frame) if field == "damage" else (painter.attack_boxes_raw(anim, frame) if field == "attack" else painter.weapon_boxes_raw(anim, frame))
					var rects: Array = painter.damage_rects(anim, frame, facing) if field == "damage" else (painter.attack_rects(anim, frame, facing) if field == "attack" else painter.weapon_rects(anim, frame, facing))
					var index := 0
					for box: Array in raw:
						var native: Rect2 = BoxGeometry.damage_rect(box) if field == "damage" else BoxGeometry.ani_rect(box)
						if native.size.x <= 0 or native.size.y <= 0:
							continue
						# 保留既有判定坐标合同；渲染 k 单独核对，不能用相等断言冒充原版验证。
						var expected := Rect2(native.position - delta, native.size)
						if flip:
							expected.position.x = -expected.end.x
						_check(index < rects.size() and rects[index].is_equal_approx(expected), char + "/" + String(anim) + "/" + field)
						index += 1
				checked_frames += 1
	_check(player.position == origin, char + " 根节点保持身体中心")
	print("GEOMETRY REGRESSION PASS ", char, " frames×facing=", checked_frames, " measured Stay render k=", center + Vector2(stay[0], stay[1]))
	sprite.flip_h = false
	await _incoming_hit(player, char)
	if char != "Gunner_female":
		await _outgoing_hit(player, char)
	await _frame_audio(player, char)
	player.queue_free()
	await process_frame

func _incoming_hit(player: Node2D, char: String) -> void:
	player._change_state(player.State.Stay)
	player.animated_sprite.pause()
	player._on_animated_frame_changed()
	await physics_frame
	await physics_frame
	var shape: CollisionShape2D = player.box_painter.shape_of("damage")
	var enemy_attack := HitBox.new()
	enemy_attack.collision_layer = CombatLayers.ENEMY_ATTACK
	enemy_attack.collision_mask = CombatLayers.PLAYER_HURT
	enemy_attack.damage = 1.0
	var cs := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(2, 2)
	cs.shape = rect
	enemy_attack.add_child(cs)
	enemy_attack.position = Vector2(-5000, -5000)
	root.add_child(enemy_attack)
	var hp: float = player.stats.hp
	await physics_frame
	await physics_frame
	_check(is_equal_approx(player.stats.hp, hp), char + " 远处攻击不命中")
	enemy_attack.global_position = shape.global_position
	await physics_frame
	await physics_frame
	await process_frame
	_check(is_equal_approx(player.stats.hp, hp - 1.0), char + " 实际物理重叠触发受击且只扣一次")
	_check(player._hitstop_until_ms > 0, char + " 命中触发 hit stop")
	enemy_attack.queue_free()
	var deadline := Time.get_ticks_msec() + 400
	while player.animated_sprite.speed_scale <= 0.0 and Time.get_ticks_msec() < deadline:
		OS.delay_msec(10)
		await process_frame
	_check(player.animated_sprite.speed_scale > 0.0, char + " hit stop 到期恢复")
	print("PHYSICS PASS ", char)

func _outgoing_hit(player: Node2D, char: String) -> void:
	player.position.y = 430.0
	player._change_state(player.State.Attack1)
	player.animated_sprite.pause()
	var active := Rect2()
	for frame in player.animated_sprite.sprite_frames.get_frame_count("Attack1"):
		player.animated_sprite.frame = frame
		player._on_animated_frame_changed()
		if player._has_attack_box_on("Attack1", frame):
			var rects: Array = player.box_painter.attack_rects("Attack1", frame, 1.0)
			rects.append_array(player.box_painter.weapon_rects("Attack1", frame, 1.0))
			if not rects.is_empty():
				active = rects[0]
				break
	_check(active.has_area(), char + " 普攻有激活帧")
	var scene: PackedScene = load("res://main/enemy/Goblin/Goblin.tscn")
	var enemy = scene.instantiate()
	enemy.position = Vector2(-5000, -5000)
	root.add_child(enemy)
	enemy.set_process(false)
	enemy.set_physics_process(false)
	var ai := enemy.get_node_or_null("AIStateMachine")
	if ai != null:
		ai.process_mode = Node.PROCESS_MODE_DISABLED
	var hp: float = enemy.stats.hp
	await physics_frame
	await physics_frame
	_check(is_equal_approx(enemy.stats.hp, hp), char + " 普攻远处不伤敌")
	var target_shape := enemy.get_node("HurtBox/CollisionShape2D") as CollisionShape2D
	enemy.global_position = player.to_global(active.get_center()) - target_shape.position
	await physics_frame
	await physics_frame
	await process_frame
	_check(enemy.stats.hp < hp, char + " 真实哥布林受伤")
	_check(player._hitstop_until_ms > 0, char + " 普攻命中反馈返回攻击方")
	enemy.queue_free()
	var deadline := Time.get_ticks_msec() + 400
	while player.animated_sprite.speed_scale <= 0.0 and Time.get_ticks_msec() < deadline:
		OS.delay_msec(10)
		await process_frame
	print("OUTGOING PASS ", char)

func _frame_audio(player: Node, char: String) -> void:
	var old_grow: int = player.growtype_index
	if char == "GhostKnight_male": player.set_growtype(3) # 第14帧第三刀仅属于狂战。
	var slug: String = {"GhostKnight_male": "gorecross", "GhostKnight_female": "guard", "Gunner_female": "fastknee"}[char]
	var frame: int = {"GhostKnight_male": 14, "GhostKnight_female": 1, "Gunner_female": 0}[char]
	var key := "skill/%s/%s.skl" % [{"GhostKnight_male": "swordman", "GhostKnight_female": "atswordman", "Gunner_female": "atgunner"}[char], slug]
	player._change_state(player.State.Stay)
	audio_events.clear()
	player._try_cast_skill(player._build_skill_data(key))
	player.animated_sprite.pause()
	_check(player.current_skill_data != null, char + " 技能真实施放")
	# 女鬼剑格挡由技能轨道第0帧 SW_GUARD 喊声和身体第1帧 GUARD_SWD 效果声组成。
	var guard := char == "GhostKnight_female"
	var per_cast := 2 if guard else 1
	_check(audio_events.size() == (1 if guard or frame == 0 else 0), char + " 首帧事件/无抢播旧施放音")
	player.animated_sprite.frame = frame
	player._on_animated_frame_changed()
	player._on_animated_frame_changed()
	_check(audio_events.size() == per_cast, char + " 指定帧只播一次")
	var channel := "voice" if char == "Gunner_female" else "sfx"
	_check(audio_events.size() == per_cast and audio_events.back()[0] == channel and
		(not guard or audio_events[0][0] == "voice"), char + " 喊声/效果音正确通道")
	player._play_animation(player.State.SkillActive)
	player.animated_sprite.pause()
	player.animated_sprite.frame = frame
	player._on_animated_frame_changed()
	_check(audio_events.size() == 2 * per_cast, char + " 重播同动画可再次触发")
	if guard:
		_check(audio_events.size() == 4 and audio_events[2][0] == "voice" and audio_events[3][0] == "sfx",
			"格挡重播时人声和效果音顺序不变")
	player._change_state(player.State.Stay)
	player.animated_sprite.animation = slug
	player.animated_sprite.frame = frame
	player._on_animated_frame_changed()
	_check(audio_events.size() == 2 * per_cast, char + " 打断后不补播技能音")
	if char == "GhostKnight_male": player.set_growtype(old_grow)
	print("FRAME AUDIO PASS ", char)
