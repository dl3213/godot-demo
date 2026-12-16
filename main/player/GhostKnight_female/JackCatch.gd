extends RefCounted
## 幻剑阵。固定沙包保持原位，由终结的身体攻击盒判定。可抓目标由阵心按距离选定。
const ID := "skill/atswordman/jackcatch.skl"
const STAGES := ["jackcatch_light", "jackcatch_fire", "jackcatch_ice", "jackcatch_dark", "jackcatch_finish"]

var player: BasePlayerCharacter
var field: Dictionary
var targets: Array[Dictionary] = []
var active := false
var age_ms := 0.0
var start_visual := Vector2.ZERO
var facing := 1.0
var origin := Vector2.ZERO
var destination := Vector2.ZERO
var lift_start := 0.0
var lift_end := 0.0
var duration := 0.0
var elapsed := 0.0

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	player = actor
	field = source

func begin(animation: String) -> void:
	var stage := animation.trim_suffix("_magic")
	if stage == "jackcatchcast":
		_capture()
		return
	var index := STAGES.find(stage)
	if not active or index < 0:
		return
	var step: Array = field.path[index]
	origin = player.global_position
	destination = origin + Vector2(float(step[0]) * facing, float(step[1]))
	lift_start = start_visual.y - player.visual_root.position.y
	lift_end = float(step[2])
	duration = 100.0 if stage == "jackcatch_finish" else 20.0
	elapsed = 0.0
	if stage == "jackcatch_finish":
		return
	# SQR 的 1～4 段对已被阵法拘束的目标直接发送命中。每段只结算一次。
	var area := player._attack_box_node()
	area.damage = player.stats.attack
	area.knockback = Vector2.ZERO
	for entry: Dictionary in targets.duplicate():
		if not is_instance_valid(entry.actor):
			continue
		var mob: BaseEnemy = entry.actor
		if not mob._dead and is_instance_valid(mob.hurt_box):
			mob.hurt_box.receive_hit(area, true)

func _capture() -> void:
	finish()
	active = true
	age_ms = 0.0
	duration = 0.0
	start_visual = player.visual_root.position
	facing = player._facing_sign()
	# 玩家原点到怪物脚底沿用剑魂暴风式的工程映射。浮空只抬精灵，不动行走轴。
	var center := player.global_position + Vector2(float(field.center[0]) * facing, float(field.center[1]) + 47.0)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not is_instance_valid(mob) or mob.is_queued_for_deletion() or mob.is_in_group("training_targets"):
			continue
		if mob._dead or mob.stats == null or mob.stats.hp <= 0.0 or not is_instance_valid(mob.animated_sprite):
			continue
		if not is_instance_valid(mob.hurt_box) or mob.hurt_box.is_invincible() or not mob.hurt_box.monitorable:
			continue
		if mob.global_position.distance_to(center) >= float(field.radius):
			continue
		targets.append({"actor": mob, "offset": mob.animated_sprite.offset, "height": mob.airborne_height,
			"physics": mob.is_physics_processing(), "ai": is_instance_valid(mob.ai_state_machine) and mob.ai_state_machine.is_processing()})
		mob.set_physics_process(false)
		if is_instance_valid(mob.ai_state_machine):
			mob.ai_state_machine.set_process(false)
		if is_instance_valid(mob.hit_box):
			mob.hit_box.set_attack_segment(false, "")

func advance(ms: float) -> void:
	if not active:
		return
	age_ms += ms
	if age_ms >= float(field.timeout_ms):
		finish()
		return
	if elapsed < duration:
		elapsed = minf(duration, elapsed + ms)
		var weight := elapsed / duration
		# 工程映射：源动作前三维位移分为有碰撞的平面步进与显示高度。
		var point := origin.lerp(destination, weight)
		player.playable.move_native_step(point - player.global_position)
		player.visual_root.position = start_visual + Vector2.UP * lerpf(lift_start, lift_end, weight)
	var height := float(field.lift) * minf(age_ms / float(field.lift_ms), 1.0)
	for entry: Dictionary in targets:
		if not is_instance_valid(entry.actor):
			continue
		var mob: BaseEnemy = entry.actor
		if not mob._dead and is_instance_valid(mob.animated_sprite):
			mob.animated_sprite.offset = Vector2(entry.offset) + Vector2.UP * height
			mob.airborne_height = float(entry.height) + height

func finish() -> void:
	if not active:
		return
	active = false
	if is_instance_valid(player.visual_root):
		player.visual_root.position = start_visual
	for entry: Dictionary in targets:
		if not is_instance_valid(entry.actor):
			continue
		var mob: BaseEnemy = entry.actor
		if is_instance_valid(mob.animated_sprite):
			mob.animated_sprite.offset = entry.offset
		mob.airborne_height = float(entry.height)
		if not mob._dead:
			mob.set_physics_process(entry.physics)
			if is_instance_valid(mob.ai_state_machine):
				mob.ai_state_machine.set_process(entry.ai)
	targets.clear()
