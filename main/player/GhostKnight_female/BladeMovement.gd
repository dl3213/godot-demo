extends RefCounted
## 夜皇地面施放的鬼缚钉和冲击斩。水平距离走碰撞移动，升空仅移动显示层。
const NAIL := "skill/atswordman/rustynail.skl"
const SLICE := "skill/atswordman/sliceimpact.skl"
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
var player: BasePlayerCharacter
var definitions: Dictionary
var target: BaseEnemy
var active := ""
var origin := Vector2.ZERO
var visual := Vector2.ZERO
var facing := 1.0
var wire: Node2D
var anchor: Node2D

func _init(actor: BasePlayerCharacter, source: Dictionary) -> void:
	player = actor
	definitions = source

func find_target(trace: bool) -> BaseEnemy:
	var data: Array = definitions[NAIL].static_data
	var reach := float(data[1])
	if trace:
		reach *= 1.0 + float(definitions["skill/atswordman/trace.skl"].level_one[2]) / 1000.0
	var chosen: BaseEnemy
	var best := -1.0
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not is_instance_valid(mob) or mob.is_queued_for_deletion() or mob._dead or mob.stats == null or mob.stats.hp <= 0:
			continue
		if not is_instance_valid(mob.hurt_box) or mob.hurt_box.is_invincible() or not mob.hurt_box.monitorable:
			continue
		var delta := mob.global_position - player.global_position - Vector2.DOWN * 47
		var front := delta.x * player._facing_sign()
		if front < 0 or front > reach or absf(delta.y) > float(data[2]) or mob.airborne_height > float(data[3]):
			continue
		# 工程映射：怪物强度排序暂用最大生命，等强目标优先距离近者。
		if mob.stats.hp_max > best or (mob.stats.hp_max == best and front < absf(chosen.global_position.x - player.global_position.x)):
			chosen = mob
			best = mob.stats.hp_max
	return chosen

func begin(anim: String, trace: bool) -> void:
	match anim:
		"rustynailready_body":
			target = find_target(trace)
			origin = player.global_position
			visual = player.visual_root.position
			facing = player._facing_sign()
			active = NAIL
		"rustynailstart_body":
			player.visual_root.position = visual + Vector2.UP * 120
			if _valid():
				anchor = _effect(definitions[NAIL].anchor)
				anchor.global_position = _anchor_point()
		"rustnailattack_body":
			_follow(1.0)
			finish()
		"sliceimpactmove_body":
			origin = player.global_position
			facing = player._facing_sign()
			active = SLICE
			player.animated_sprite.flip_h = facing > 0.0
			player.playable.facing_right = facing < 0.0
		"sliceimpactattack_body":
			_slide(1.0)
			finish()

func _effect(layers: Array) -> Node2D:
	var effect := Renderer.new()
	effect.use_texture_cache(player._native_effect_player.get("_cache"))
	player.add_child(effect)
	effect.follow_owner_clock = false
	effect.play_tracks(player, layers)
	return effect

func _valid() -> bool:
	return is_instance_valid(target) and not target.is_queued_for_deletion() and not target._dead

func _anchor_point() -> Vector2:
	# 未接入原机对象高度查询，按受击图层的脚底偏移近似目标中心。
	return target.global_position - Vector2.DOWN * (47.0 + target.airborne_height)

func _follow(progress: float) -> void:
	if _valid():
		var end := target.global_position + Vector2(-100 * facing, 2 - 47)
		player.playable.move_native_step(origin.lerp(end, progress) - player.global_position)
	player.visual_root.position = visual + Vector2.UP * 120 * (1.0 - progress)

func _slide(progress: float) -> void:
	var x := origin.x + facing * float(definitions[SLICE].static_data[0]) * progress
	player.playable.move_native_horizontal(facing, (x - player.global_position.x) * facing)

func sync() -> void:
	var body := player.animated_sprite
	match body.animation:
		&"sliceimpactmove_body":
			_slide((float(body.frame) + body.frame_progress) / body.sprite_frames.get_frame_count(body.animation))
		&"rustynailready_body":
			player.visual_root.position = visual + Vector2.UP * 120 * body.frame_progress
		&"rustynaildash_body":
			_follow(body.frame_progress * body.frame_progress)
	if active != NAIL or not _valid():
		if is_instance_valid(wire):
			wire.hide()
		return
	if body.animation == &"rustynailstart_body" and body.frame >= 1 and not is_instance_valid(wire):
		wire = _effect(definitions[NAIL].wire)
	if is_instance_valid(wire):
		var height := 74.0 if body.animation == &"rustynailstart_body" else 54.0
		wire.global_position = player.global_position + Vector2.DOWN * (47 + player.visual_root.position.y - visual.y - height)
		var line := _anchor_point() - wire.global_position
		wire.visible = absf(line.x) >= 120
		wire.scale = Vector2(line.x / 552.0, 1)
		wire.rotation = atan2(line.y, absf(line.x)) * signf(line.x) * 0.5

func finish() -> void:
	if active == NAIL:
		player.visual_root.position = visual
	for effect: Node2D in [wire, anchor]:
		if is_instance_valid(effect):
			effect.hide()
			effect.queue_free()
	wire = null
	anchor = null
	target = null
	active = ""
