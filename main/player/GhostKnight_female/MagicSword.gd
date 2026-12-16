extends RefCounted
## 魔剑降临与飓风魔剑。角色等待方向输入，剑气离体后沿用独立攻击对象时钟。
const CHANGE := "skill/atswordman/changesword.skl"
const SHOOT := "skill/atswordman/magicswordshoot.skl"
const CHOICE := preload("res://main/player/GhostKnight_female/MagicSwordChoice.tscn")
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const DIRECTIONS := {"left":"fire", "right":"dark", "up":"ice", "down":"light"}
var player: BasePlayerCharacter
var prompt: Label
var spawn: Callable
var data: Dictionary
var element := "fire"
var pending := ""
var waiting := false
var space_released := false
var vortex: AttackObject
var action := ""
var loop_ms := 0.0

func _init(actor: BasePlayerCharacter, source: Dictionary, create: Callable) -> void:
	player = actor
	data = source
	spawn = create
	# 原机图标布局的工程提示，使用静态文字展示实测键位，不冒充原机 UI 资源。
	prompt = CHOICE.instantiate()
	player.add_child(prompt)

func select(enchanted: bool) -> Array:
	var suffix := "_magic" if enchanted else ""
	pending = ""
	for key: String in DIRECTIONS:
		if Input.is_action_pressed(key):
			pending = DIRECTIONS[key]
			break
	return ["changesword" + pending + suffix]

func begin(anim: String) -> void:
	var base := anim.trim_suffix("_magic")
	if base == "changesword":
		waiting = true
		space_released = not Input.is_action_pressed("skill_space")
		prompt.show()
	elif base.ends_with("_start"):
		action = "skill_z"
		var hotbar := player.get_hotbar()
		for key: String in hotbar:
			if hotbar[key] == SHOOT and Input.is_action_pressed(key):
				action = key
				break
	elif base.ends_with("_loop"):
		loop_ms = 0.0
		var spec: Dictionary = data.objects[anim][0].duplicate(true)
		# 138/10→11→13 共用一个命中计时器，切换位移速度不能重开首击。
		var duration := float(data.projectile.travel_ms) + float(data.static_data[9])
		var period := 0.0
		for sample: Dictionary in spec.frames:
			period += float(sample.delay)
		var original: Array = spec.frames.duplicate()
		for i in range(1, ceili(duration / period)):
			spec.frames.append_array(original)
		var layers: Array = spec.tracks.duplicate()
		for i in range(1, ceili(duration / period)):
			for track: Dictionary in layers:
				var layer := track.duplicate()
				layer.start_ms = float(track.start_ms) + i * period
				spec.tracks.append(layer)
		spec.life_ms = duration
		vortex = spawn.call(spec)
	elif base.ends_with("_shoot"):
		_launch(data.objects[anim][0])

func update(delta: float, buffs: RefCounted) -> void:
	if waiting:
		for key: String in DIRECTIONS:
			if Input.is_action_pressed(key):
				pending = DIRECTIONS[key]
				waiting = false
				prompt.hide()
				var suffix := "_magic" if str(player.animated_sprite.animation).ends_with("_magic") else ""
				player._skill_anim_queue.append("changesword" + pending + suffix)
				player._skill_anim_total = 2
				player._on_anim_finished(player.State.SkillActive)
				return
		if not Input.is_action_pressed("skill_space"):
			space_released = true
		elif space_released:
			buffs.remove("changesword")
			element = "fire"
			player._change_state(player.State.Stay)
	elif is_instance_valid(vortex):
		loop_ms += 1000.0 * delta
		if player.animated_sprite.frame >= 2 and (not Input.is_action_pressed(action) or loop_ms >= float(data.static_data[9])):
			player._on_anim_finished(player.State.SkillActive)

func _launch(blast: Dictionary) -> void:
	if not is_instance_valid(vortex):
		return
	var shot := vortex
	vortex = null
	shot.life_ms = shot.age_ms + float(data.projectile.travel_ms)
	_set_speed(shot, float(data.projectile.speed))
	shot.struck.connect(_slow.bind(shot), CONNECT_ONE_SHOT)
	shot.expired.connect(_explode.bind(shot, blast), CONNECT_ONE_SHOT)

func _set_speed(shot: AttackObject, speed: float) -> void:
	# 对象时钟从原地旋转时开始。换速时回算原点，保证攻击盒与特效都不会跳变。
	shot.origin = shot.global_position - Vector2.RIGHT * speed * shot.facing * shot.age_ms * 0.001
	shot.definition.motion_velocity = [speed, 0.0]

func _slow(_target: Node, shot: AttackObject) -> void:
	_set_speed(shot, float(data.projectile.contact_speed))

func _explode(shot: AttackObject, blast: Dictionary) -> void:
	var spec := blast.duplicate()
	spec.point = shot.global_position
	spec.facing = shot.facing
	spawn.call(spec)

func finish() -> void:
	waiting = false
	if is_instance_valid(prompt):
		prompt.hide()
	if is_instance_valid(vortex):
		vortex.stop()
		vortex.queue_free()
	vortex = null
