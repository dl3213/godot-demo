extends "res://main/player/SkillControllerBase.gd"
## 幽魂之布雷德。24370 子类型 1 在原地维持阵体，子类型 3 负责四斩与终结。
## 身体收招后独立推进；再次施放只推进已进入循环的阵体，不重复扣费或播放 grab。

const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
enum Mode { OFF, INTRO, LOOP, SLASH, FINISH, FADE }
var mode: Mode = Mode.OFF
var data: Dictionary
var origin: Vector2
var facing := 1.0
var _loop: Node2D
var _shade: Polygon2D
var _white: Polygon2D
var _attack: AttackObject
var _interval_ms: float
var _next_dash: float
var _next_sweep: float
var _flash_ms := -1.0

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	super._init(actor)
	data = source
	if not data.is_empty():
		# 工程映射：将源 80ms 事件向上取整到固定 60Hz 逻辑刻，避免渲染帧率影响总段数。
		_interval_ms = ceilf(float(data.interval_ms) * 0.06) / 0.06

func prepare() -> void:
	if data.is_empty():
		return
	for tracks: Array in [data.start, data.loop, data.dash]:
		player._native_effect_player.prepare_tracks(player, tracks)

func _visual(tracks: Array, point: Vector2, direction: float, scaled: bool = true) -> Node2D:
	var fx := spawn_skill_object(tracks, point, direction)
	if scaled and is_instance_valid(fx):
		fx.scale = Vector2.ONE * float(data.size_rate)
	return fx

func summon() -> void:
	facing = player._facing_sign()
	origin = player.global_position + Vector2(float(data.offset) * facing, 47.0)
	elapsed_ms = 0.0
	mode = Mode.INTRO
	_visual(data.start, origin, facing)
	_shade = _new_stage_tint("PhantomFieldShade")
	_shade.color = Color.TRANSPARENT
	_white = _new_stage_tint("PhantomFieldFlash")
	_white.color = Color.TRANSPARENT

func recast() -> bool:
	if mode == Mode.LOOP:
		_start_slash()
	return mode != Mode.OFF

func _spawn(source: Dictionary, pos: Vector2) -> void:
	_attack = AttackObject.new()
	player.add_child(_attack)
	_attack.setup(player, source, pos, facing)

func _start_loop() -> void:
	mode = Mode.LOOP
	var loops: Array = data.loop.duplicate(true)
	for track: Dictionary in loops:
		track.loop = true
		track.lifetime_ms = float(data.finish_ms) + 3000.0
	_loop = _visual(loops, origin, facing)
	_next_dash = float(data.intro_ms)
	_next_sweep = _next_dash
	# else.nut 事件 0 检测目标中心的 XYZ 范围，无攻击 ANI。工程投影为地面矩形。
	var rx := float(data.radius_x)
	var ry := float(data.radius_y)
	var duration := float(data.finish_ms) - float(data.intro_ms)
	_spawn({"frames": [{"delay": duration, "attack_box": [[-rx,-ry,-300,2*rx,2*ry,600]]}],
		"attack_origin_y": 0, "attacks": [{"source": data.ghost_atk, "knockback": Vector2.ZERO}],
		"damage_multipliers": [data.ghost_multiplier], "hit_interval_ms": _interval_ms}, origin)

func _start_slash() -> void:
	if is_instance_valid(_attack):
		_attack.stop()
		_attack.queue_free()
	mode = Mode.SLASH
	var source: Dictionary = data.slash.duplicate(true)
	source.size_rate = data.size_rate
	source.attacks[0].knockback = Vector2.ZERO
	_spawn(source, origin)
	_attack.expired.connect(_start_finish, CONNECT_ONE_SHOT)

func _start_finish() -> void:
	mode = Mode.FINISH
	var source: Dictionary = data.finish.duplicate(true)
	source.size_rate = data.size_rate
	# 原对象 Z 增加 60，只抬高表现，攻击盒仍落在阵体的行走轴。
	source.attacks[0].knockback = Vector2(100.0 * facing, -60.0)
	_spawn(source, origin)
	_attack.renderer.position.y = -60.0
	_attack.expired.connect(_fade, CONNECT_ONE_SHOT)

func _fade() -> void:
	mode = Mode.FADE
	elapsed_ms = 0.0
	if is_instance_valid(_loop):
		_loop.retire()
	_visual(data.end, origin, facing)

func tick(delta: float) -> void:
	if mode == Mode.OFF:
		return
	elapsed_ms += delta * 1000.0
	if mode == Mode.INTRO and elapsed_ms >= float(data.intro_ms):
		_start_loop()
	if mode == Mode.LOOP:
		while _next_dash <= elapsed_ms and _next_dash < float(data.finish_ms):
			var x := randi_range(-int(data.radius_x), int(data.radius_x))
			var y := randi_range(-int(data.radius_y), int(data.radius_y)) - 40
			_visual(data.dash, origin + Vector2(x, y), 1.0 if x > 0 else -1.0, false)
			_next_dash += _interval_ms
		if elapsed_ms >= _next_sweep and elapsed_ms < float(data.finish_ms):
			player._emit_skill_audio_id("PHANTOMBLADE_GHOST")
			var sweep := _visual(data.sweep, origin, facing)
			_next_sweep += float(sweep.get("life_ms"))
		if elapsed_ms >= float(data.finish_ms):
			_start_slash()
	var opacity := 110.0 * clampf(elapsed_ms / 500.0, 0.0, 1.0)
	if mode == Mode.FINISH and _flash_ms < 0.0 and _attack.frame_index >= int(data.flash_frame):
		_flash_ms = elapsed_ms
	if mode == Mode.FADE:
		opacity = 130.0 * (1.0 - elapsed_ms / float(data.end_ms))
		if opacity <= 0.0:
			clear_field()
			return
	_shade.global_transform = player.get_canvas_transform().affine_inverse()
	_white.global_transform = _shade.global_transform
	_shade.color = Color(Color.BLACK, opacity / 255.0)
	if _flash_ms >= 0.0 and mode == Mode.FINISH:
		_white.color = Color(Color.WHITE, 200.0 / 255.0 * clampf((400.0 - elapsed_ms + _flash_ms) / 300.0, 0.0, 1.0))
	else:
		_white.color = Color.TRANSPARENT

func clear_field() -> void:
	mode = Mode.OFF
	_flash_ms = -1.0
	if is_instance_valid(_loop) and not _loop.is_queued_for_deletion():
		_loop.retire()
	if is_instance_valid(_attack) and not _attack.finished:
		_attack.stop()
		_attack.queue_free()
	for layer: Polygon2D in [_shade, _white]:
		if is_instance_valid(layer):
			layer.hide()
			layer.queue_free()
	_shade = null
	_white = null
	_attack = null
	_loop = null
