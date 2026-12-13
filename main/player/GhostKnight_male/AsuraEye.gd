extends "res://main/player/SkillControllerBase.gd"
## 暗天波动眼。持续时间、三刀倍率和对象攻击盒取地下城原表。
## 道场录像确定变招、相对方向和终结顺序，空间间距、接触间隔、屏幕排布为工程映射。
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Field := preload("res://main/player/GhostKnight_male/GhostField.gd")
const SKILL := "skill/swordman/waveeye.skl"
const ALTER := {
	"skill/swordman/normalwave.skl": "waveeyewing",
	"skill/swordman/icewave.skl": "waveeyeclaw",
	"skill/swordman/firewave.skl": "waveeyespear"
}
var data: Dictionary
var enabled := false
var age_ms := 0.0
var objects: Array[Attack] = []
var _last_wheel := -1
var _pulse := 0.0
var _buffs: RefCounted
var _shade: Polygon2D
var _ring: Node2D
var _banner: Node2D
var _screen: Node2D
var _shards: Node2D
var _flash := false

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	super._init(actor)
	data = source
	_buffs = actor.get("_buffs")
	_buffs.connect("removed", _removed)

func _removed(id: String) -> void:
	if enabled and id == "waveeye":
		clear()

func activate() -> void:
	enabled = true
	age_ms = 0
	_pulse = 0
	_flash = false
	_buffs.call("apply", "waveeye", 0.0, 1.0, 0.0, SKILL, true)
	_shade = _new_stage_tint("EyeShade")
	_shade.color = Color(0,0,0,0.42)
	_shade.global_position = _top()
	_ring = spawn_skill_object(data.circle, player.global_position + Vector2.DOWN * 47)
	_ring.modulate.a = 0.56
	_ring.top_level = false
	_ring.position = Vector2.DOWN * 47
	_banner = spawn_skill_object(data.cutin, _top() + Vector2.DOWN * player.get_viewport_rect().size.y)
	_banner.set_process(false)
	player._emit_skill_audio_id("A_DARK")

func _top() -> Vector2:
	return player.get_canvas_transform().affine_inverse() * Vector2.ZERO

func _spawn(src: Dictionary, point: Vector2, wait: float, column: int) -> void:
	var obj := Attack.new()
	player.add_child(obj)
	obj.set_process(false)
	objects.append(obj)
	var layer := src.duplicate()
	layer.attack_origin_y = -47
	if column == 9:
		layer.fixed_damage = data.row[column]
	else:
		layer.damage_multipliers = [float(data.row[column]) * 0.01]
	obj.setup(player, layer, point, player._facing_sign(), wait)

func alter(id: String) -> void:
	var foot := player.global_position + Vector2.DOWN * 47
	var forward := Vector2.RIGHT * player._facing_sign()
	match ALTER[id]:
		"waveeyewing":
			_spawn(data.wing, foot, 0, 6)
		"waveeyeclaw":
			# 天照从远处向自身收回，末柱切换到 WaveEyeClawFinal。
			for i in 10:
				_spawn(data.claw2 if i == 9 else data.claw1, foot + forward * (420 - i * 40), i * 31, 5)
		"waveeyespear":
			for i in 7:
				var point := foot + forward * (32 + i * 18) - Vector2.DOWN * (132 - 15*i)
				var spear: Dictionary = data.spearattack.duplicate(true)
				spear.motion_velocity = [1650, 0]
				spear.motion_ms = 300
				# 射出前只播放凝聚层，离体后再开始碰撞。
				var appear: Dictionary = data.spearappear[0].duplicate()
				appear.start_ms = 15 * i
				spawn_skill_object([appear], point, player._facing_sign())
				spear.tracks.append_array(data.spearflash)
				_spawn(spear, point, 100 + i * 15, 7)

func normal_frame() -> void:
	if not enabled or player.animated_sprite.animation != &"waveeyeattack3" or player.animated_sprite.frame < 2:
		return
	if _last_wheel == player._melee_play_id:
		return
	_last_wheel = player._melee_play_id
	var point := player.global_position + Vector2(150 * player._facing_sign(), -13)
	var stand: Dictionary = data.wheelloop.duplicate(true)
	stand.frames = [{"delay": 460, "attack_box": []}, {"delay": 720, "attack_box": stand.frames[0].attack_box}]
	stand.hit_reset_ms = [610, 760, 910, 1060]
	stand.tracks[0].start_ms = 460
	stand.tracks[0].loop = true
	stand.tracks[0].lifetime_ms = 720
	stand.tracks.append_array(data.wheelappear)
	stand.tracks.append_array(data.wheelspark)
	_spawn(stand, point, 0, 8)
	var roll: Dictionary = data.wheelloop.duplicate(true)
	roll.motion_velocity = [820, 0]
	roll.attacks[0].source = data.wheel_move
	_spawn(roll, point, 1180, 8)

func _debuff() -> void:
	for node in player.get_tree().get_nodes_in_group("enemy"):
		var enemy := node as BaseEnemy
		if enemy == null or enemy.stats.hp <= 0 or enemy.is_queued_for_deletion():
			continue
		var distance := Field.projected_distance(player.global_position + Vector2.DOWN * 47, enemy.global_position)
		if distance <= float(data.row[11]):
			enemy.ailments.apply("eye_slow_pct", 1, 300, float(data.row[1]) * 0.1, player, null)
		# 命中率暂仅登记状态，项目当前攻击结算不掷命中骰。
		if distance <= float(data.row[10]):
			enemy.ailments.apply("eye_accuracy_pct", 1, 300, float(data.row[0]) * 0.1, player, null)

func tick(delta: float) -> void:
	if not enabled and objects.is_empty():
		return
	for obj: Attack in objects.duplicate():
		if is_instance_valid(obj) and not obj.finished:
			obj.advance(delta)
		if not is_instance_valid(obj) or obj.finished:
			objects.erase(obj)
	if not enabled:
		return
	age_ms += delta * 1000.0
	_pulse -= delta * 1000.0
	if _pulse <= 0.0:
		_pulse += 250.0
		_debuff()
	var remaining := float(data.row[13]) - age_ms
	var top := _top()
	_shade.global_position = top
	if is_instance_valid(_banner) and not _banner.is_queued_for_deletion():
		_banner.global_position = top + Vector2.DOWN * player.get_viewport_rect().size.y
		_banner.call("update_at", age_ms)
	if remaining <= 3000.0:
		if not is_instance_valid(_screen):
			_open_eyes(top)
		_screen.global_position = top
		_screen.call("update_at", minf(2999, 3000.0 - remaining))
		if remaining <= 1950 and not _flash:
			_flash = true
			player._emit_skill_audio_id("A_EYE_FLASH")
		if remaining <= 850 and not is_instance_valid(_shards):
			player._emit_skill_audio_id("A_GLASS_BREAK")
			_break_glass(top)
		if is_instance_valid(_shards):
			_shards.global_position = top
			_shards.call("update_at", minf(849, 850.0 - remaining))
		if remaining < 0.001:
			var point := player.global_position + Vector2.DOWN * 47
			player._emit_skill_audio_id("A_FINISH")
			_close()
			_spawn(data.finishhit, point, 0, 9)

func _open_eyes(top: Vector2) -> void:
	var layers: Array = []
	# 一个屏幕对象共用纹理和时钟，避免每只眼都播放同一个闪光音。
	var size := player.get_viewport_rect().size
	for i in 28:
		var x := size.x * (0.09 + (i % 7) * 0.13 + (i % 3) * 0.016)
		var y := size.y * (0.04 + floorf(i / 7.0) * 0.103 + (i % 5) * 0.012)
		var start := (i * 283) % 720
		for name: String in ["finisheye2", "finisheye1", "finisheyehorror2", "finisheyehorror1", "finisheyelight"]:
			var track: Dictionary = data[name][0].duplicate(true)
			track.start_ms = start
			track.offset = [x, y]
			for frame: Dictionary in track.frames:
				frame.sounds = []
			if name in ["finisheye1","finisheye2"]:
				track.frames.back().delay += 1200 - start - 420
			elif name == "finisheyelight":
				track.start_ms = 1050 + (i % 5) * 40
			else:
				track.start_ms = 1200
				track.frames.back().delay += 1200
			layers.append(track)
	_screen = spawn_skill_object(layers, top)
	_screen.set_process(false)

func _break_glass(top: Vector2) -> void:
	var layers: Array = []
	var size := player.get_viewport_rect().size
	# 玻璃裂片与散落粒子为两组独立动画。
	for i in 19:
		var glass: Dictionary = data["finishglass" + str(1 + i % 2)][0].duplicate(true)
		glass.start_ms = (i * 23) % 180
		var pane: Dictionary = glass.frames[0]
		glass.offset = [(i % 10 + 0.45) * size.x / 10.0, size.y * (0.46 + 0.15*sin(2.7*i))]
		pane.delay = 640
		layers.append(glass)
	for i in 4:
		var track: Dictionary = data.finishglassbreak[0].duplicate(true)
		track.start_ms = (i % 2) * 60
		track.offset = [size.x * (0.25 + (i%2) * 0.5), size.y * (0.24 + floorf(i/2.0) * 0.5)]
		track.frames.back().delay += 500
		layers.append(track)
	_shards = spawn_skill_object(layers, top)
	_shards.set_process(false)

func _close() -> void:
	enabled = false
	for node in [_shade, _ring, _banner, _screen, _shards]:
		if is_instance_valid(node):
			node.queue_free()
	_screen = null
	_shards = null
	if _buffs.has("waveeye"):
		_buffs.call("remove", "waveeye")

func clear() -> void:
	if enabled:
		_close()
	for obj: Attack in objects:
		if is_instance_valid(obj):
			obj.stop()
			obj.queue_free()
	objects.clear()
