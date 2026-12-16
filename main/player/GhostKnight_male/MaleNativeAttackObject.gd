extends Node2D
## 男鬼剑原生独立攻击对象：原 ANI 帧/攻击盒/关键帧切换 ATK，共用 HitBox 与 BoxGeometry。
## 对象时钟独立于施法者后续动作；出生锁定位置、朝向、攻击力与反馈来源。
## 工程映射：原 XYZ 盒按项目既有二维地面投影，Y +47 仅抵消既定系统偏差。

const Geometry := preload("res://main/player/BoxGeometry.gd")
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
signal struck(target: Node)
signal contact(target: Node)
signal action_flag(value: int)

## 只在对象自然到期时触发。换职、死亡、提前终止不会生成下一阶段。
signal expired

var player: BasePlayerCharacter
var definition: Dictionary = {}
var frames: Array = []
var hit_box: HitBox
var renderer: Node2D
var age_ms: float = 0.0
var delay_ms: float = 0.0
var life_ms: float = 0.0
var frame_index: int = -1
var attack_index: int = 0
var finished: bool = false
var facing: float = 1.0
var origin: Vector2
var _attack: float = 0.0
var _shapes: Array[CollisionShape2D] = []
var _feedback: Array[Dictionary] = []
var _emitted_frames: Dictionary = {}
var _reset_segment := 0
var _renderer_tracks: Array = []
var _renderer_started: bool = false
var _renderer_owns_root_audio: bool = false
var _loop_serial: int = -1
var _loop_manager: Node

## 只复制播放实例，对象结束时按序号停声，同名音效的其他对象仍可继续。
static func play_loop(actor: BasePlayerCharacter, id: String) -> int:
	var manager := actor._audio_manager()
	actor._get_audio_map()
	var events: Array = actor._animation_audio_events.get(id, [])
	if manager == null or events.is_empty():
		push_warning("缺少循环音效映射：" + id)
		return -1
	var event: Dictionary = events.front()
	var stream := DnfRuntimeAssets.packed_sound_stream(event.npk, event.file, actor._char_name)
	if not stream:
		push_warning("缺少循环音效素材：" + id)
		return -1
	var instance := stream.duplicate() as AudioStream
	manager._enable_loop(instance)
	return manager.play_scoped_sfx(instance)

func _stop_loop() -> void:
	if _loop_serial >= 0 and is_instance_valid(_loop_manager):
		_loop_manager.stop_scoped_sfx(_loop_serial)
	_loop_serial = -1

func setup(owner_player: BasePlayerCharacter, source: Dictionary, point: Vector2,
		direction: float, start_delay_ms: float = 0.0) -> void:
	player = owner_player
	definition = source.duplicate(true)
	frames = definition.get("frames", [])
	origin = point
	facing = direction
	delay_ms = maxf(start_delay_ms, 0.0)
	_attack = player.stats.attack if player.stats != null else 0.0
	for frame: Dictionary in frames:
		life_ms += maxf(1.0, float(frame.get("delay", 1.0)))
	life_ms = float(definition.get("life_ms", life_ms))
	top_level = true
	global_position = origin
	hit_box = HitBox.new()
	hit_box.name = "HitArea"
	hit_box.collision_layer = CombatLayers.PLAYER_ATTACK
	hit_box.collision_mask = CombatLayers.ENEMY_HURT
	hit_box.segment_ledger = true
	if definition.get("contact_only", false):
		hit_box.contact_only = true
		hit_box.contact_detected.connect(contact.emit)
	if definition.has("target_multiplier"):
		hit_box.target_multiplier = definition.target_multiplier
	hit_box.guard_current_shapes = true
	hit_box.hit_resolved.connect(_landed)
	add_child(hit_box)
	for attack: Dictionary in definition.get("attacks", []):
		var snapshot: Dictionary = HitFeedback.for_player(player, "", str(attack.get("source", "")), true)
		if snapshot.is_empty():
			push_warning("独立攻击对象缺原 ATK 反馈映射：%s" % str(attack.get("source", "")))
		elif attack.has("knockback"):
			snapshot.facing = direction
		_feedback.append(snapshot)
	var tracks: Array = definition.get("tracks", [])
	if not tracks.is_empty():
		if definition.get("ground_anchored", false):
			# 已放到地面锚点的原生对象不再减施法者的身体偏移，收招转身也不能带翻离体特效。
			for track: Dictionary in tracks:
				track.object_space = true
				track.flip_h_override = facing < 0.0
		_renderer_tracks = tracks
		_renderer_owns_root_audio = _has_rendered_root_audio(tracks)
		renderer = Renderer.new()
		if definition.get("ground_anchored", false):
			renderer.scale = Vector2.ONE * float(definition.get("size_rate", 1.0))
		add_child(renderer)
		if is_instance_valid(player._native_effect_player):
			renderer.call("use_texture_cache", player._native_effect_player.get("_cache"))
		renderer.set("follow_owner_clock", false)
		renderer.set_process(false)
	update_at(0.0)

## 根 ANI 的声音只能由一个时钟派发。确认 renderer 中存在同一根 ANI 的完整帧音序列后，
## 交由 NativeSkillEffects 播放；它仍保留 ALS 子层的独立音轨。
## 旧导入数据没有 source_ani 时，要求帧数、每帧延迟和每帧声音全部相同，不能仅按声音名猜。
func _has_rendered_root_audio(tracks: Array) -> bool:
	var source_ani: String = str(definition.get("source_ani", ""))
	for track: Dictionary in tracks:
		if not source_ani.is_empty() and str(track.get("ani", "")) != source_ani:
			continue
		if not is_zero_approx(float(track.get("start_ms", 0.0))):
			continue
		var rendered: Array = track.get("frames", [])
		if rendered.size() != frames.size():
			continue
		var same: bool = true
		for i in frames.size():
			if not is_equal_approx(maxf(1.0, float(rendered[i].get("delay", 1.0))), maxf(1.0, float(frames[i].get("delay", 1.0)))) \
					or rendered[i].get("sounds", []) != frames[i].get("sounds", []):
				same = false
				break
		if same:
			return true
	return false

func _process(delta: float) -> void:
	if not is_instance_valid(player):
		stop()
		queue_free()
		return
	advance(delta)

## 逐 ANI 边界推进，低帧率不会跳过短攻击帧或 ATK 切换关键帧。
func advance(delta: float) -> void:
	if finished:
		return
	var end: float = age_ms + maxf(0.0, delta) * 1000.0 * float(definition.get("playback_rate", 1.0))
	while age_ms < end and not finished:
		var next: float = delay_ms
		if age_ms >= delay_ms:
			for frame: Dictionary in frames:
				next += maxf(1.0, float(frame.get("delay", 1.0)))
				if next > age_ms + 0.00001:
					break
			if next <= age_ms + 0.00001:
				next = delay_ms + life_ms
			# 一张长保持帧内可有多次独立命中。跨越多个间隔时逐段采样。
			var interval := float(definition.get("hit_interval_ms", 0.0))
			for reset: Variant in definition.get("hit_reset_ms", []):
				if delay_ms + float(reset) > age_ms + 0.00001:
					next = minf(next, delay_ms + float(reset))
					break
			if interval > 0.0:
				var pulse := floori((age_ms - delay_ms + 0.00001) / interval) + 1
				if pulse < int(definition.get("max_pulses", pulse + 1)):
					next = minf(next, delay_ms + pulse * interval)
		if (definition.has("motion_velocity") or definition.has("follow_dash_ms")) and age_ms >= delay_ms:
			# 移动剑气在长保持帧内也要扫过中途的目标。
			next = minf(next, age_ms + 16.0)
		update_at(minf(end, maxf(age_ms + 0.00001, next)))

func update_at(time_ms: float) -> void:
	if finished:
		return
	_advance_pull(age_ms, time_ms)
	age_ms = time_ms
	var local_ms: float = age_ms - delay_ms
	if local_ms >= life_ms:
		stop()
		expired.emit()
		queue_free()
		return
	var motion: Array = definition.get("motion_velocity", [0.0, 0.0])
	var travel_ms: float = clampf(local_ms, 0.0, float(definition.get("motion_ms", life_ms)))
	if definition.has("follow_dash_ms"):
		# 猛龙飓风：以二次插值映射 sq_GetAccel，进入消散段后停在最后一次跟随点。
		var duration := float(definition.follow_dash_ms)
		if local_ms <= duration and is_instance_valid(player):
			global_position = origin.lerp(player.global_position, pow(clampf(local_ms / duration, 0.0, 1.0), 2.0))
	else:
		global_position = origin + Vector2(float(motion[0]) * facing, float(motion[1])) * travel_ms * 0.001
		if definition.has("accelerate_x"):
			# 瞬影三绝斩的 sq_GetAccel 工程映射。移动仍逐段扫过，纹理和攻击盒共用同一原点。
			var progress := travel_ms / maxf(1.0, float(definition.motion_ms))
			global_position.x += facing * float(definition.accelerate_x) * progress * progress
	var index: int = -1
	var tick: float = local_ms
	if tick >= 0.0:
		for i in frames.size():
			tick -= maxf(1.0, float(frames[i].get("delay", 1.0)))
			if tick < 0.0:
				index = i
				break
	if index != frame_index:
		frame_index = index
		if index >= 0:
			# 原生对象关键帧事件与命中无关，扫过整帧也要触发。
			if frames[index].has("camera_event"):
				CombatCamera.request(player, str(frames[index].camera_event))
			if frames[index].get("reset_hit", false):
				_reset_segment += 1
			if frames[index].has("attack_index"):
				attack_index = int(frames[index].attack_index)
			var flags: Array = frames[index].get("flags", [])
			for flag: Variant in flags:
				if int(flag) == int(definition.get("attack_switch_flag", -1)):
					attack_index = mini(1, maxi(0, _feedback.size() - 1))
				action_flag.emit(int(flag))
			if not _renderer_owns_root_audio and not _emitted_frames.has(index):
				_emitted_frames[index] = true
				for sound_id: String in frames[index].get("sounds", []):
					player._emit_skill_audio_id(sound_id)
	var rects: Array[Rect2] = []
	if index >= 0:
		rects.assign(Geometry.ani_rects(frames[index].get("attack_box", [])))
	while _shapes.size() < rects.size():
		var collision := CollisionShape2D.new()
		collision.shape = RectangleShape2D.new()
		hit_box.add_child(collision)
		_shapes.append(collision)
	# 破军、剑舞贴地冲击波的画面原点在脚下，判定对齐角色行走轴，其他对象维持原有锚点。
	var attack_origin_y := float(definition.get("attack_origin_y", 47.0))
	var size_rate: float = float(definition.get("size_rate", 1.0))
	if definition.has("expansion"):
		# 对象的两层 ANI 围绕同一个弧心扩张。原点的 +47 补偿不随缩放放大。
		var expansion: Dictionary = definition.expansion
		size_rate += travel_ms * float(expansion.growth_per_ms)
		if is_instance_valid(renderer):
			var pivot := Vector2(float(expansion.pivot[0]) * facing, float(expansion.pivot[1]))
			renderer.scale = Vector2.ONE * size_rate
			renderer.position = Vector2(0.0, float(expansion.center_y)) - pivot * size_rate
	for i in _shapes.size():
		var collision: CollisionShape2D = _shapes[i]
		collision.disabled = i >= rects.size()
		if collision.disabled:
			continue
		var raw_rect: Rect2 = rects[i]
		var rect: Rect2 = Geometry.place(Rect2(raw_rect.position * size_rate, raw_rect.size * size_rate),
			facing, Vector2(0.0, -attack_origin_y))
		collision.position = rect.get_center()
		collision.shape.size = rect.size
	var multipliers: Array = definition.get("damage_multipliers", [1.0])
	hit_box.damage = _attack * float(multipliers[mini(attack_index, multipliers.size() - 1)])
	if definition.has("fixed_damage"):
		hit_box.damage = float(definition.fixed_damage)
	if not _feedback.is_empty():
		hit_box.feedback_snapshot = _feedback[mini(attack_index, _feedback.size() - 1)]
		var attack: Dictionary = definition.attacks[attack_index]
		if attack.has("knockback"):
			hit_box.knockback = attack.knockback
	var interval: float = float(definition.get("hit_interval_ms", 0.0))
	var pulse: int = floori(local_ms / interval) if interval > 0.0 else 0
	pulse = mini(pulse, int(definition.get("max_pulses", pulse + 1)) - 1)
	# 独立时间事件可落在 ANI 帧内，首个事件也未必在对象出生时。
	for reset: Variant in definition.get("hit_reset_ms", []):
		if local_ms >= float(reset):
			pulse += 1
	if definition.get("pulse_by_frame", false):
		pulse = index
	hit_box.set_attack_segment(not rects.is_empty(), "native-object:%d:%d:%d" % [attack_index, pulse, _reset_segment])
	if local_ms == 0.0 and bool(definition.get("share_melee_hit", false)):
		hit_box.share_current_segment(player._attack_box_node())
	hit_box.sample_attack_segment()
	if finished:
		return # 命中监听可同步切换角色状态，不再启动已回收对象的表现。
	if is_instance_valid(renderer):
		renderer.visible = local_ms >= 0.0
		if local_ms >= 0.0:
			if not _renderer_started:
				_renderer_started = true
				if definition.has("loop_audio"):
					_loop_manager = player._audio_manager()
					_loop_serial = play_loop(player, definition.loop_audio)
					tree_exiting.connect(_stop_loop, CONNECT_ONE_SHOT)
				renderer.call("play_tracks", player, _renderer_tracks, false, definition.get("object_audio", []))
				renderer.set_process(false)
			renderer.call("update_at", local_ms)
	queue_redraw()

func _advance_pull(previous_ms: float, next_ms: float) -> void:
	var pull: Dictionary = definition.get("pull", {})
	if pull.is_empty() or not is_instance_valid(player):
		return
	var duration: float = float(pull.get("duration_ms", 0.0))
	var step_ms: float = maxf(0.0, minf(next_ms, duration) - minf(previous_ms, duration))
	if step_ms <= 0.0:
		return
	# 源 range_object.nut 每次 proc 按 moveDistance 移动两个轴，并保留至少 1px 距离。
	# 原机 proc 调用频率尚未采样；以 60Hz 消费源步长是明确的工程映射，不跟渲染帧数走。
	var distance: float = float(pull.get("step_px", 0.0)) * step_ms * 0.06
	var radius: float = float(pull.get("range", 0.0))
	for node: Node in get_tree().get_nodes_in_group("enemy"):
		if not node is Node2D or node.is_in_group("training_targets") or node.is_queued_for_deletion():
			continue
		var actor := node as Node2D
		var offset: Vector2 = origin - actor.global_position
		if offset.length() > radius:
			continue
		actor.global_position += Vector2(signf(offset.x) * minf(distance, maxf(0.0, absf(offset.x) - 1.0)),
			signf(offset.y) * minf(distance, maxf(0.0, absf(offset.y) - 1.0)))

func _landed(target: Node, damage: float, feedback: Dictionary) -> void:
	struck.emit(target)
	if is_instance_valid(player) and definition.get("independent", false):
		# 自动落雷命中时施法者可能正在做无关动作，独立派发原 ATK 命中音。
		var id := str(feedback.get("hit_audio", ""))
		if not id.is_empty():
			player._emit_skill_audio_id(id)
	elif is_instance_valid(player):
		player._on_attack_landed(target, damage, feedback)

func stop() -> void:
	if finished:
		return
	finished = true
	_stop_loop()
	set_process(false)
	if is_instance_valid(hit_box):
		hit_box.set_attack_segment(false, "")
	for shape: CollisionShape2D in _shapes:
		# 死亡可能发生在碰撞回调中。账本已同步封锁，物理形状延迟停用。
		shape.set_deferred("disabled", true)
	if is_instance_valid(renderer):
		renderer.call("stop")
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(player) or player.box_painter == null:
		return
	if not player.box_painter.enabled or not player.box_painter.show_attack_boxes or not player.box_painter.is_visible_in_tree():
		return
	for shape: CollisionShape2D in _shapes:
		if not shape.disabled:
			var rect := Rect2(shape.position - shape.shape.size * 0.5, shape.shape.size)
			draw_rect(rect, Color(0.1, 1.0, 0.2, 0.22), true)
			draw_rect(rect, Color(0.1, 1.0, 0.2, 0.95), false, 1.5)
