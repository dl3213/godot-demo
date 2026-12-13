extends "res://main/player/SkillControllerBase.gd"
## 鬼斩·炼狱（238）。起手近身攻击、24370 地裂和每个受控目标的延迟结算分开计时。
## 原脚本 sq_HoldAndDelayDie 在项目中映射到强制硬直；目标已死亡则直接撤掉印记。

const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const SKILL := "skill/swordman/swordman_slashofhell.skl"
var data: Dictionary
var _marks: Array[Dictionary] = []
var _shade: Polygon2D
var _age := 0.0

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	super._init(actor)
	data = source

func prepare() -> void:
	if not data.is_empty():
		for tracks: Array in [data.wave.tracks, data.mark, data.release]:
			player._native_effect_player.prepare_tracks(player, tracks)

func begin_cast() -> void:
	if not is_instance_valid(_shade):
		_shade = _new_stage_tint("SlashOfHellShade")
	_age = 0.0
	tick(0.0)

func before_sample() -> void:
	var box := player._attack_box_node()
	box.damage *= float(data.melee_multiplier)
	box.knockback = Vector2(float(data.melee.push) * player._facing_sign() * 0.5, -float(data.melee.lift) * 0.2)

func spawn_wave() -> void:
	var facing := player._facing_sign()
	var point := player.global_position + Vector2(float(data.forward) * facing, 47.0)
	var wave := Attack.new()
	player.add_child(wave)
	var source: Dictionary = data.wave.duplicate(true)
	source.attacks[0].knockback = Vector2.ZERO
	wave.struck.connect(_mark.bind(wave.get_instance_id(), facing, player.stats.attack))
	wave.setup(player, source, point, facing)

func _mark(target: Node, wave_id: int, facing: float, power: float) -> void:
	if not is_instance_valid(target) or not target is HurtBox or target.get_parent().is_in_group("training_targets"):
		return
	for entry: Dictionary in _marks:
		if entry.wave == wave_id and entry.target == target:
			return
	var actor := target.get_parent() as BaseEnemy
	if actor != null:
		actor.force_hit_stun(int(data.hold_ms))
	var height := 0.0
	for child: Node in target.get_children():
		if child is CollisionShape2D and not child.disabled and child.shape != null:
			height = maxf(height, child.shape.get_rect().size.y)
	var center := Vector2(0, -height * 0.5)
	var layers: Array = data.mark.duplicate(true)
	for layer: Dictionary in layers:
		layer.lifetime_ms = data.hold_ms
	var effect := spawn_skill_object(layers, target.global_position, facing)
	effect.reparent(target, false)
	effect.top_level = false
	effect.position = center + Vector2(0, 10)
	effect.scale = Vector2.ONE * maxf(height, 1.0) / 180.0
	_marks.append({"target": target, "wave": wave_id, "facing": facing, "power": power, "effect": effect,
		"left": float(data.hold_ms), "center": center})

func tick(delta: float) -> void:
	if is_instance_valid(_shade):
		_age += delta * 1000.0
		_shade.global_transform = player.get_canvas_transform().affine_inverse()
		_shade.color = Color(Color.BLACK, 0.6 * clampf(minf(_age, 1000.0 - _age) / 100.0, 0, 1))
		if _age >= 1000.0:
			_clear_shade()
	for i in range(_marks.size() - 1, -1, -1):
		if i >= _marks.size():
			continue
		var entry := _marks[i]
		entry.left -= delta * 1000.0
		var alive: bool = is_instance_valid(entry.target) and entry.target.is_inside_tree() and not entry.target.get_parent().is_queued_for_deletion() \
			and (entry.target.owner_stats == null or entry.target.owner_stats.hp > 0)
		if alive and entry.left > 0.00001:
			continue
		_retire(i)
		if alive:
			_release(entry)

func _release(entry: Dictionary) -> void:
	var target: HurtBox = entry.target
	var hit := HitBox.new()
	hit.collision_layer = 0
	hit.collision_mask = 0
	player.add_child(hit)
	hit.damage = float(entry.power) * float(data.return_multiplier)
	hit.knockback = Vector2(float(data.return_atk.push) * 0.5 * float(entry.facing), -float(data.return_atk.lift) * 0.2)
	hit.feedback_snapshot = HitFeedback.for_player(player, "", data.return_atk.source, true)
	hit.feedback_snapshot.skill_key = SKILL
	hit.feedback_snapshot.facing = entry.facing
	hit.hit_resolved.connect(player._on_attack_landed)
	spawn_skill_object(data.release, target.global_position + Vector2(entry.center), entry.facing)
	CombatCamera.request(player, "slashofhell_return")
	target.receive_hit(hit, true)
	hit.queue_free()

func _retire(index: int) -> void:
	var entry: Dictionary = _marks.pop_at(index)
	if is_instance_valid(entry.effect):
		entry.effect.retire()

func _clear_shade() -> void:
	if is_instance_valid(_shade):
		_shade.hide()
		_shade.queue_free()
	_shade = null

func clear() -> void:
	_clear_shade()
	while not _marks.is_empty():
		_retire(_marks.size() - 1)
