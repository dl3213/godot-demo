extends Node2D
## RX78原生素材/寻敌参数与爆炸原盒，二维地面AI适配。
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const Geometry := preload("res://main/player/BoxGeometry.gd")
var player: BasePlayerCharacter
var config: Dictionary
var renderer: Node2D
var hit_box: HitBox
var age_ms := 0.0
var phase_ms := 0.0
var armed_ms := 0.0
var phase := ""
var facing := 1.0
var target: BaseEnemy
var finished := false

func setup(owner_player: BasePlayerCharacter, data: Dictionary, cache: Dictionary) -> void:
	player = owner_player
	config = data
	top_level = true
	global_position = player.global_position - Vector2(player._fx_dnf_k.x * player._facing_sign(),player._fx_dnf_k.y)
	facing = player._facing_sign()
	renderer = Renderer.new()
	add_child(renderer)
	renderer.use_texture_cache(cache)
	renderer.follow_owner_clock = false
	_play("idle")

func _play(next: String) -> void:
	phase = next
	phase_ms = 0.0
	var tracks: Array = config.tracks[next].duplicate(true)
	for track: Dictionary in tracks:
		track.object_space = true
		track.offset = [0.0,0.0]
		track.flip_h_override = facing < 0.0
		track.loop = next != "boom"
	renderer.play_tracks(player, tracks)
	renderer.set_process(false)

func _nearest() -> BaseEnemy:
	var result: BaseEnemy
	var distance: float = float(config.sight)
	for candidate: Node in get_tree().get_nodes_in_group("enemy"):
		if not candidate is BaseEnemy or candidate.stats == null or candidate.stats.hp <= 0.0: continue
		var d: float = global_position.distance_to(candidate.global_position)
		if d <= distance:
			distance = d
			result = candidate
	return result

func advance(delta: float) -> void:
	if finished: return
	age_ms += delta * 1000.0
	phase_ms += delta * 1000.0
	if phase == "boom":
		if phase_ms >= _duration(config.tracks.boom):
			finished = true
			hit_box.set_attack_segment(false, "")
		else:
			hit_box.sample_attack_segment()
	else:
		target = _nearest()
		if age_ms >= float(config.lifetime_ms):
			_explode()
		elif is_instance_valid(target):
			var difference := target.global_position - global_position
			var close: bool = absf(difference.x) <= float(config.attack_kind[0]) and absf(difference.y) <= float(config.attack_kind[8])
			if close:
				armed_ms += delta * 1000.0
				if phase != "idle": _play("idle")
				if armed_ms >= float(config.attack_delay_ms): _explode()
			else:
				armed_ms = 0.0
				var next_facing: float = signf(difference.x) if not is_zero_approx(difference.x) else facing
				if phase != "move" or next_facing != facing:
					facing = next_facing
					_play("move")
				var direction := difference.normalized()
				# 与项目DNF地面分量同单位，MOB原500千分值保持不变。
				global_position += direction * Vector2(143.0,114.0) * float(config.move_raw) * 0.001 * delta
		else:
			armed_ms = 0.0
			if phase != "idle": _play("idle")
	renderer.update_at(phase_ms)

func _explode() -> void:
	_play("boom")
	hit_box = HitBox.new()
	hit_box.collision_layer = CombatLayers.PLAYER_ATTACK
	hit_box.collision_mask = CombatLayers.ENEMY_HURT
	hit_box.segment_ledger = true
	hit_box.guard_current_shapes = true
	hit_box.damage = player.stats.attack
	add_child(hit_box)
	# RX78Explosion -> FireExplosion.ani唯一原盒；不从视觉尺寸猜爆炸范围。
	for rect: Rect2 in Geometry.ani_rects(config.explosion.frames[0].attack_box):
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		shape.shape.size = rect.size
		shape.position = rect.get_center()
		hit_box.add_child(shape)
	hit_box.set_attack_segment(true, "rx78_explosion")
	hit_box.sample_attack_segment()

func _duration(tracks: Array) -> float:
	var result := 0.0
	for track: Dictionary in tracks:
		var duration := 0.0
		for frame: Dictionary in track.frames: duration += float(frame.delay)
		result = maxf(result,duration)
	return result
