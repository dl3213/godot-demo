extends RefCounted
## 流浪武士。两仪功切换副手不占用攻击段，四象引和樱花劫按原脚本选取目标。
const DUAL := "skill/atswordman/dualweapon.skl"
const FIVE := "skill/atswordman/fivecircle.skl"
const FORMS := ["beamsword", "shortsword", "katana", "blunt", "longsword"]
const WEAPONS := {"ssword":"shortsword", "katana":"katana", "club":"blunt", "hsword":"longsword"}
var player: BasePlayerCharacter
var definitions: Dictionary
var form := -1
var targets: Array[BaseEnemy] = []
var stage := ""
var start_x := 0.0
var distance := 0.0
var duration := 0.0
var return_x := 0.0
var sent := false

func _init(actor: BasePlayerCharacter, data: Dictionary) -> void:
	player = actor
	definitions = data

func normal(index: int) -> String:
	if form < 0 or index < 0 or index > 2:
		return ""
	return "dualweapon_%s%02d_body" % [FORMS[form], index + 1]

func select(id: String, available: Array) -> Array:
	var forward := Input.is_action_pressed("right" if player._facing_sign() > 0 else "left")
	match id.get_file().get_basename():
		"cometblade":
			var weapon: String = WEAPONS.get(player._get_weapon_type(), "beamsword")
			return available.filter(func(anim: String) -> bool:
				return not anim.begins_with("cometbladestartmotion") or anim.ends_with(weapon + "_body"))
		"overblowslash":
			return [available[1 if forward else 0], available[2]]
		"nearblow":
			return [available[0], available[3 if forward else 2]]
		"blastsword":
			return [available[0], available[1]] if not forward else [available[2], available[3], available[4]]
	return available

func begin(anim: String, data: Dictionary) -> void:
	stage = anim
	sent = false
	start_x = player.global_position.x
	distance = 0.0
	var clip: Dictionary = player._anim_clips_data[stage]
	duration = 0.0
	for ms: Variant in clip.get("playback_delay", clip.delay):
		duration += float(ms)
	match anim:
		"rapidstep_body":
			distance = float(data.static_data[0])
			duration = 550.0
		"inhalationcast":
			_collect(float(data.static_data[2]), 50.0, true)
		"hermittriplestepcast":
			return_x = start_x
			_collect(300.0, 130.0, false)
		"hermittriplestepattack1", "hermittriplestepattack2", "hermittriplestepattack3":
			distance = 150.0
		"hermittriplesteplast1":
			distance = (return_x - start_x) * player._facing_sign()

func _collect(width: float, depth: float, forward: bool) -> void:
	targets.clear()
	var origin := player.global_position + Vector2.DOWN * 47.0
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not _valid(mob):
			continue
		var delta := mob.global_position - origin
		if absf(delta.x) > width or absf(delta.y) > depth or (forward and delta.x * player._facing_sign() < 0):
			continue
		targets.append(mob)

func _valid(mob: BaseEnemy) -> bool:
	return is_instance_valid(mob) and not mob.is_queued_for_deletion() and not mob._dead and is_instance_valid(mob.hurt_box) and mob.hurt_box.monitorable and not mob.hurt_box.is_invincible()

func advance(ms: float) -> void:
	if duration <= 0.0:
		return
	var t := clampf(ms / duration, 0.0, 1.0)
	var facing := player._facing_sign()
	if not is_zero_approx(distance):
		# 工程映射：脚本的多次加速插值按累计动作时钟求位置，移动仍受墙体限制。
		var x := start_x + facing * distance * smoothstep(0.0, 1.0, t)
		player.playable.move_native_step(Vector2(x - player.global_position.x, 0.0))
	if stage == "inhalationgrab":
		for mob: BaseEnemy in targets:
			if _valid(mob) and not mob.is_in_group("training_targets"):
				var destination := player.global_position.x + 100.0 * facing
				mob.global_position.x = lerpf(mob.global_position.x, destination, t)

func frame() -> void:
	if sent or player.animated_sprite.frame < 1 or stage != str(player.animated_sprite.animation):
		return
	if stage not in ["hermittriplesteplast2", "inhalationthrow"]:
		return
	# 樱花劫收刀帧对已选中的目标直接发送命中。四象引不可抓目标保持原位。
	sent = true
	var area := player._attack_box_node()
	area.damage = player.stats.attack
	area.knockback = Vector2.ZERO
	for mob: BaseEnemy in targets:
		if _valid(mob):
			mob.hurt_box.receive_hit(area, true)

func finish() -> void:
	targets.clear()
	stage = ""
	distance = 0.0
	duration = 0.0
