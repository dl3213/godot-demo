extends RefCounted
## 穿云破空剑。onAttack 锁定首个命中目标，onTimeEvent 只给这个目标发送追击。
const ID := "skill/atswordman/thunderslash.skl"
var player: BasePlayerCharacter
var data: Dictionary
var target: BaseEnemy
var airborne := false
var held := false
var saved: Dictionary = {}
var origin := Vector2.ZERO
var visual := Vector2.ZERO
var strikes := 0
var stage := ""
var elapsed := 0.0

func _init(actor: BasePlayerCharacter, config: Dictionary) -> void:
	player = actor
	data = config
	player._attack_box_node().hit_resolved.connect(_landed)

func _landed(area: Node, _damage: float, _feedback: Dictionary) -> void:
	if stage != "thunderslash1" or is_instance_valid(target):
		return
	var node := area
	while node != null and not node is BaseEnemy:
		node = node.get_parent()
	target = node as BaseEnemy
	if not _valid():
		return
	# 工程映射：训练用固定靶走地面，可移动敌人走浮空。只保存本技能改变的状态。
	airborne = not target.is_in_group("training_targets") and is_instance_valid(target.animated_sprite)
	if airborne:
		held = true
		saved = {"physics":target.is_physics_processing(), "offset":target.animated_sprite.offset,
			"height":target.airborne_height, "ai":is_instance_valid(target.ai_state_machine) and target.ai_state_machine.is_processing()}
		target.set_physics_process(false)
		if is_instance_valid(target.ai_state_machine):
			target.ai_state_machine.set_process(false)
		if is_instance_valid(target.hit_box):
			target.hit_box.set_attack_segment(false, "")

func _valid() -> bool:
	return is_instance_valid(target) and not target.is_queued_for_deletion() and not target._dead and is_instance_valid(target.hurt_box)

func branch() -> void:
	if stage != "thunderslash1":
		return
	var queue := player._skill_anim_queue
	var suffix := "_magic" if str(queue[0]).ends_with("_magic") else ""
	queue.resize(1)
	if _valid():
		var follow := ["thunderslashjump2", "thunderslashair3", "thunderslash_air_finish_body"] if airborne else ["thunderslashdash2", "thunderslashground3"]
		for name: String in follow:
			queue.append(name + suffix)
	player._skill_anim_total = queue.size()

func begin(anim: String) -> void:
	stage = anim.trim_suffix("_magic")
	elapsed = 0.0
	if stage == "thunderslash1":
		origin = player.global_position
		visual = player.visual_root.position
		strikes = 0
	if stage in ["thunderslashair3", "thunderslashground3"]:
		_pursue(1.0)
		_strike()
	if stage == "thunderslash_air_finish_body":
		_release()

func _pursue(progress: float) -> void:
	if not _valid():
		return
	var weight := progress * progress
	if airborne:
		player.visual_root.position = visual + Vector2.UP * float(data.lift) * weight
		target.animated_sprite.offset = Vector2(saved.offset) + Vector2.UP * float(data.distance) * weight
		target.airborne_height = float(saved.height) + float(data.distance) * weight
	else:
		var end := target.global_position.x - player._facing_sign() * float(data.distance)
		player.playable.move_native_step(Vector2(lerpf(origin.x, end, weight) - player.global_position.x, 0.0))

func _strike() -> void:
	strikes += 1
	if not _valid():
		return
	var box := player._attack_box_node()
	box.damage = player.stats.attack
	box.knockback = Vector2.ZERO
	target.hurt_box.receive_hit(box, true)

func advance(ms: float) -> void:
	elapsed += ms
	if stage in ["thunderslashjump2", "thunderslashdash2"]:
		_pursue(minf(1.0, elapsed / float(data.dash_ms)))
	elif stage in ["thunderslashground3", "thunderslashair3"]:
		var interval := float(data.air_ms if airborne else data.ground_ms)
		while strikes < int(data.strikes) and elapsed >= strikes * interval:
			_strike()
	elif stage == "thunderslash_air_finish_body":
		player.visual_root.position = visual + Vector2.UP * float(data.lift) * maxf(0.0, 1.0 - elapsed / float(data.hold_ms))

func _release() -> void:
	if not held:
		return
	held = false
	if not is_instance_valid(target):
		return
	target.airborne_height = float(saved.height)
	if is_instance_valid(target.animated_sprite):
		target.animated_sprite.offset = saved.offset
	if not target._dead:
		target.set_physics_process(saved.physics)
		if is_instance_valid(target.ai_state_machine):
			target.ai_state_machine.set_process(saved.ai)

func finish() -> void:
	_release()
	if not stage.is_empty() and is_instance_valid(player.visual_root):
		player.visual_root.position = visual
	target = null
	airborne = false
	stage = ""
	saved.clear()
