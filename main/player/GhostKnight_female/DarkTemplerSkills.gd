extends RefCounted
## 暗殿骑士。释魂飞弹为即时对象，灵魂摄取收招后仍由自身计时。
const BUCK := "skill/atswordman/buckshot.skl"
const MADNESS := "skill/atswordman/madness.skl"
var souls := 0
const DRAIN := "skill/atswordman/souldrain.skl"
var player: BasePlayerCharacter
var definitions: Dictionary
var hidden := false
var _opacity := 1.0
var _drains: Array[Dictionary] = []
var _spawn: Callable

func _init(actor: BasePlayerCharacter, data: Dictionary, spawn: Callable) -> void:
	player = actor
	definitions = data
	_spawn = spawn

func _valid(mob: BaseEnemy) -> bool:
	return is_instance_valid(mob) and not mob.is_queued_for_deletion() and not mob._dead and is_instance_valid(mob.hurt_box) and mob.hurt_box.monitorable

func _targets(radius: float, front: bool) -> Array[BaseEnemy]:
	var result: Array[BaseEnemy] = []
	var origin := player.global_position + Vector2.DOWN * 47.0
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not _valid(mob) or mob.hurt_box.is_invincible():
			continue
		var delta := mob.global_position - origin
		if delta.length() > radius or (front and delta.x * player._facing_sign() < 0):
			continue
		result.append(mob)
	result.sort_custom(func(a: BaseEnemy, b: BaseEnemy) -> bool:
		return origin.distance_squared_to(a.global_position) < origin.distance_squared_to(b.global_position))
	return result

func ready_for(key: String) -> bool:
	if key == BUCK:
		return souls >= int(definitions[BUCK].level_one[0])
	if key == MADNESS:
		# 工程映射：与其他主动数据一致，取地下城一级数值，并计入一级薄暮的门槛修正。
		return souls >= int(float(definitions[MADNESS].level_one[0]) * (1.0 + float(definitions[BUCK].vespers[1]) / 100.0))
	return true

func gain(guaranteed: bool = false) -> void:
	if player.growtype_index != 4:
		return
	var evolve: Array = definitions[BUCK].evolve
	if guaranteed or randi_range(0, 99) <= int(evolve[2]):
		souls = mini(souls + 1, int(evolve[0]))

func on_strike(_target: Node, key: String) -> void:
	if key == MADNESS:
		souls = maxi(0, souls - int(definitions[MADNESS].level_one[0]))
	elif key != BUCK and key != DRAIN:
		gain()

func fire() -> void:
	var data: Dictionary = definitions[BUCK]
	player._native_effect_player.play_tracks(player, data.animations.instant)
	# 工程映射：尚无精英怪分级时以距离排序，发射后锁定目标位置。
	var targets := _targets(float(data.static_data[1]), false)
	if targets.is_empty():
		return
	var cost := maxi(1, int(data.level_one[0]))
	var count := mini(int(data.level_one[1]), floori(float(souls) / cost))
	souls -= count * cost
	for i in count:
		var spec: Dictionary = data.objects.instant[0].duplicate()
		spec.point = targets[i % targets.size()].global_position - Vector2.DOWN * 47.0
		spec.start_ms = float(spec.start_ms) + i * float(data.static_data[0])
		spec.detached = true
		spec.soul_key = BUCK
		_spawn.call(spec)

func begin(stage: String) -> void:
	if stage == "shadowhidingmove":
		_opacity = player.visual_root.modulate.a
		player.visual_root.modulate.a = 0.25
		hidden = true
	elif stage == "shadowhidingend":
		finish()
	elif stage == "souldrain":
		var data: Dictionary = definitions[DRAIN]
		var targets := _targets(float(data.static_data[0]), true)
		if targets.is_empty():
			return
		var hit := HitBox.new()
		hit.collision_layer = CombatLayers.PLAYER_ATTACK
		hit.collision_mask = CombatLayers.ENEMY_HURT
		hit.damage = player.stats.attack
		hit.knockback = Vector2.ZERO
		player.add_child(hit)
		var effect := {"targets": targets, "hit": hit, "absorbed": 0, "age": 0.0, "next": 0.0}
		hit.hit_resolved.connect(_drain_landed.bind(effect))
		_drains.append(effect)

func _drain_landed(target: Node, damage: float, info: Dictionary, effect: Dictionary) -> void:
	var snapshot := info.duplicate()
	snapshot.skill_key = DRAIN
	player._on_attack_landed(target, damage, snapshot)
	if int(effect.absorbed) < int(definitions[DRAIN].level_one[2]):
		gain(true)
		effect.absorbed += 1

func tick(delta: float) -> void:
	if hidden and player._body_can_advance():
		var axis := Input.get_vector("left", "right", "up", "down")
		var data: Dictionary = definitions["skill/atswordman/shadowhiding.skl"]
		player.playable.move_native_step(axis * float(data.level_one[1]) * delta)
	for effect: Dictionary in _drains.duplicate():
		effect.age += delta * 1000.0
		var data: Dictionary = definitions[DRAIN]
		var limit := float(data.level_one[0])
		while effect.next <= effect.age:
			var final: bool = effect.next >= limit
			var slot := 2 if final else (0 if effect.next == 0 else 1)
			var hit: HitBox = effect.hit
			hit.feedback_snapshot = HitFeedback.for_player(player, "", data.drain_atk[slot], true)
			for mob: BaseEnemy in effect.targets:
				if _valid(mob):
					hit.global_position = mob.global_position
					mob.hurt_box.receive_hit(hit, true)
			player._emit_skill_audio_id(data.drain_sound[1 if final else 0])
			if final:
				hit.queue_free()
				_drains.erase(effect)
				break
			effect.next += maxf(1.0, float(data.level_one[1]))

func finish() -> void:
	if hidden:
		player.visual_root.modulate.a = _opacity
		hidden = false

func clear() -> void:
	souls = 0
	finish()
	for effect: Dictionary in _drains:
		if is_instance_valid(effect.hit):
			effect.hit.queue_free()
	_drains.clear()
