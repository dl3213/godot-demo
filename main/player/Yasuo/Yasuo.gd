extends "res://main/player/BasePlayerCharacter.gd"
## 用户 GLB 的横版适配。位移、伤害、冷却和暴击强化为本项目映射。
const Art := preload("res://main/player/Yasuo/YasuoArt.gd")
const Field := preload("res://main/player/Yasuo/YasuoField.gd")
const Strike := preload("res://main/player/Yasuo/YasuoHit.gd")
const Audio := preload("res://main/player/Yasuo/YasuoAudio.gd")
const Effects := preload("res://main/player/Yasuo/YasuoEffects.gd")
const Stance := preload("res://main/player/Yasuo/YasuoStance.gd")
const BASIC := ["cut","rise","cleave","chop"]
const BASIC_RATES := {"cut":1.0,"rise":1.15,"cleave":1.6,"chop":1.8,"air":1.3}
const FREE := ["idle","walk","run"]
const IDLE_SECONDS := 400.0/30.0
@onready var melee: Strike = $BoxPainter/AttackBoxes/HitArea
@onready var vortex: Strike = $Vortex/AttackBoxes/HitArea
@onready var cues: Audio = $Audio
@onready var fx: Effects = $Effects
var field := Field.new()
var _stance := Stance.new()
var wind := 0
var wind_time := 0.0
var shield := 0.0
var shield_time := 0.0
var edge_time := 0.0
var dash_stacks := 0
var dash_time := 0.0
var cooldowns: Dictionary = {}
var motion := "idle"
var age := 0.0
var duration := 1.0
var storm_left := 0.0
var storm_sign := 1.0
var _pending: Array[String] = []
var _spin_queued := false
var _early_pierce := false
var _queued_x := false
var _command_age := 0.0
var _hit_once := false
var _storm_hit := false
var _launched := false
var _charged := false
var _serial := 0
var _air_age := 0.0
var _air_swing := false
var _dash_align := 1.0
var _dash_target: BaseEnemy
var _start := Vector2.ZERO
var _end := Vector2.ZERO
var _center := Vector2.ZERO
var _strikes := 0
var _damage_pending := false
var _spin_recovery := 0.0
var _q_icon := CanvasTexture.new()


func _ready() -> void:
	set_process(false)
	add_to_group("player")
	CombatLayers.apply(self,"player")
	_char_name = character_id
	box_painter = $BoxPainter
	animated_sprite = $Body
	visual_root = animated_sprite
	var definition := ConfigStore.read_dict(box_painter.character_json)
	_chr_attributes = definition.chr_attributes
	_anim_clips_data = definition.anim_clips
	animated_sprite.sprite_frames = Art.frames()
	if animated_sprite.sprite_frames == null:
		set_physics_process(false)
		hide()
		return
	cues.prepare()
	playable = PlayableScript.new(self)
	playable.facing_right = facing_right
	stats = BaseStats.new()
	_apply_chr_stats()
	# 风势借用现有 HUD 蓝条，按实际走过的距离积累。
	stats.mp = 0
	_skill_input = DnfSkillInputScript.new()
	_skill_loadout.setup(character_id)
	_build_skill_command_table()
	_find_skillshop_ui()
	$NameTag.text = _get_growtype_names()[0]
	for hit: Strike in [melee,vortex]:
		hit.segment_ledger = true
		hit.guard_current_shapes = true
		hit.feedback_snapshot = {"source_actor":weakref(self),"has_impact_sfx":true,"impact_sfx_id":-1}
		hit.hit_landed.connect(_landed.bind(hit))
	melee.lane = self
	vortex.lane = $Vortex
	vortex.reach = 42.0
	_hurt_box_node().owner_stats = stats
	_hurt_box_node().damage_received.connect(_receive)
	_create_debug_node()
	debug_node.visible = get_tree().debug_collisions_hint
	set_debug_boxes_visible(debug_node.visible)
	_begin("idle",IDLE_SECONDS,State.Stay)
	_pose()


func _get_growtype_names() -> Array:
	return _chr_attributes.growtype_names


func get_body_shape_size() -> Vector2:
	return ($BodyShape.shape as RectangleShape2D).size


func set_debug_boxes_visible(value: bool) -> void:
	super.set_debug_boxes_visible(value)
	$Vortex.visible = value
	$BodyShape.visible = value


func skill_icon_texture(key: String) -> Texture2D:
	if key == "pierce":
		if _q_icon.diffuse_texture == null:
			_q_icon.diffuse_texture = Effects.icon("storm" if wind == 2 else "pierce")
		return _q_icon
	return Effects.icon(key)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key or not key.pressed or key.echo or key.get_modifiers_mask() != 0 or motion != "idle":
		return
	if is_instance_valid(_skillshop_ui) and _skillshop_ui.visible:
		return
	var code := key.keycode
	if code >= KEY_1 and code <= KEY_4:
		_stance.gesture(code-KEY_1)
	elif code >= KEY_KP_1 and code <= KEY_KP_4:
		_stance.gesture(code-KEY_KP_1)
	else:
		return
	get_viewport().set_input_as_handled()


func is_skill_implemented(key: String) -> bool:
	return key in ["way","pierce","screen","pass","crown","retreat"]


func assign_hotbar_skill(action: String, skill_key: String, source_action: String = "") -> bool:
	return skill_key != "way" and super.assign_hotbar_skill(action,skill_key,source_action)


func _face() -> float:
	var axis := Input.get_axis("left","right")
	return signf(axis) if not is_zero_approx(axis) else (1.0 if facing_right else -1.0)


func is_skill_hotbar_enabled(key: String) -> bool:
	if key == "way" or not is_skill_implemented(key) or current_state in [State.Dead,State.Damage1] or is_jumping:
		return false
	# HUD 在输入事件里先查可用性，手搓和实际出招在物理步中再查一次。
	# 两次检查都保留 E 起手的短冷却窗口，防止低帧率下吞掉紧接的 Q。
	if key == "pierce" and (motion == "dash" or _pending.has("pass")):
		var remaining := float(cooldowns.get(key,0.0))
		var early := _early_pierce if motion == "dash" else remaining <= 0.5
		return not _spin_queued and (remaining <= 0.0 or early)
	if float(cooldowns.get(key,0.0)) > 0.0:
		return false
	if key == "crown":
		return motion != "finish" and field.nearest(self,_face(),true) != null
	if motion not in FREE and motion not in BASIC and motion != "wall":
		return false
	return key != "pass" or field.nearest(self,_face(),false) != null


func try_cast_skill_key(key: String) -> bool:
	if _pending.has(key) or not is_skill_hotbar_enabled(key):
		return false
	if not _pending.is_empty():
		var next_spin := _pending[-1] == "pass" and key == "pierce"
		var chase := key == "crown" and (motion == "dash" or _pending[0] == "pass")
		if not next_spin and not chase:
			return false
	_pending.append(key)
	return true


func _try_cast_skill(skill: SkillData) -> void:
	try_cast_skill_key(skill.skill_id)


func _commands(delta: float) -> void:
	if not is_skill_command_enabled():
		_skill_input.clear()
		return
	var dir: Vector2 = playable.get_just_pressed_dir()
	_command_age += delta
	if _command_age > 0.36:
		_skill_input.clear()
	if dir != Vector2.ZERO:
		_command_age = 0
	# 横向按键同时选择面朝方向，左右都可接穿行。
	dir.x = absf(dir.x)
	var z := Input.is_action_just_pressed("skill_z")
	var space := Input.is_action_just_pressed("skill_space")
	_skill_input.feed(dir,z,false,space,false)
	if z or space:
		_try_cast_by_command("Z" if z else "Space")


func skill_cooldown_seconds(key: String) -> float:
	var cd := float(_get_skills_json()[key].cooldown)
	return maxf(1.33,cd/get_speed_rate("attack speed")) if key == "pierce" else cd


func _spent(key: String) -> void:
	var cd := skill_cooldown_seconds(key)
	if key == "pierce":
		# 早接环斩只提前开放输入，余下的冷却顺延到下一次突刺。
		cd += float(cooldowns.get(key,0.0))
	cooldowns[key] = cd
	skill_used.emit(key)


func _cast(key: String) -> void:
	if not is_skill_hotbar_enabled(key):
		return
	if key == "pierce" and motion == "dash":
		_spin_queued = true
		_consume_wind()
		_spent(key)
		return
	var sign_x := _face()
	playable.facing_right = sign_x > 0
	facing_right = playable.facing_right
	match key:
		"pierce":
			_consume_wind()
			var stab := "thrust_b" if wind == 1 else "thrust"
			_begin("storm" if _charged else stab,0.35/get_speed_rate("attack speed"),State.SkillActive)
		"screen":
			_begin("wall",0.29,State.SkillActive)
			field.wall(global_position,sign_x)
		"pass":
			_dash_target = field.nearest(self,sign_x,false)
			_start = global_position
			# 横版距离映射。贴身穿行仍走满一段，远端目标保留越过身后的距离。
			var distance := absf(_dash_target.global_position.x-_start.x)
			var travel := maxf(182,distance+65)
			_end = Vector2(_start.x+sign_x*travel,_dash_target.global_position.y)
			# 横版穿行先对齐目标所在行，再沿该行穿出。贴身错排时留出转向距离。
			_dash_align = maxf(distance,40.)/travel
			_early_pierce = float(cooldowns.get("pierce",0)) <= 0.5
			_begin("dash",0.26,State.SkillActive)
		"crown":
			var mob := field.nearest(self,sign_x,true)
			_center = mob.global_position
			var side := 1.0 if _center.x >= global_position.x else -1.0
			playable.move_native_step(_center + Vector2(48*side,0) - global_position)
			playable.facing_right = side < 0
			facing_right = playable.facing_right
			_strikes = 0
			_wind_reset()
			_flow(stats.mp_max)
			if _spin_queued:
				# 穿行尚未结束就接追击时，环斩随角色转移。在落点按同一帧盒
				# 采样一次，命中产生的新蓄风不能再被本次追击清掉。
				_start_spin()
				fx.spin_at(global_position,_facing_sign(),_charged)
				_pose()
			_capture()
			_begin("finish",1.0,State.SkillActive)
		"retreat":
			_jump(true)
	_spent(key)


func _start_spin() -> void:
	_spin_queued = false
	_spin_recovery = 0.5
	_begin("spin",0.31,State.SkillActive)


func _begin(id: String, seconds: float, state: State) -> void:
	_serial += 1
	age = 0.0
	duration = seconds
	motion = id
	current_state = state
	skill_playing = state == State.SkillActive
	_hit_once = false
	_launched = false
	_queued_x = false
	melee.set_attack_segment(false,"")
	box_painter.apply_attack_state(false)
	_stance.begin(id)
	if id not in FREE:
		velocity = Vector2.ZERO
		cues.begin(id,_charged)


func _pose() -> void:
	animated_sprite.flip_h = not facing_right
	var clip := _stance.sample(motion,age/duration)
	var changed := animated_sprite.animation != StringName(clip)
	if changed:
		animated_sprite.animation = clip
		animated_sprite.offset = Art.offset(clip)
	cues.position.y = animated_sprite.position.y-169
	var voice_span := cues.pose(clip,_stance.phase,changed)
	if voice_span > 0.0:
		_stance.fit_voice(voice_span)
	var count := animated_sprite.sprite_frames.get_frame_count(clip)
	animated_sprite.frame = clampi(int(_stance.phase*count),0,count-1)
	box_painter.position.y = animated_sprite.position.y
	$NameTag.position.y = -161 + animated_sprite.position.y
	var active: bool = _anim_clips_data[clip].get("attack_box",{}).has(str(animated_sprite.frame))
	melee.set_attack_segment(active,str(_serial))
	box_painter.apply_attack_state(active)
	if active:
		melee.reach = 52 if motion == "spin" else 35
		if motion in ["thrust","thrust_b","spin"]:
			_pierce_damage(melee)
		else:
			melee.damage = _attack_power()*float(BASIC_RATES[motion])
			melee.target_multiplier = _crit
		melee.sample_attack_segment()
	fx.sync()


func _intent() -> float:
	return maxf(0.0,get_attr("physical critical hit")*2.0)


func _attack_power() -> float:
	# 工程映射。基础值沿用项目力量口径，溢出暴击率只在结算时计入，避免修改原始属性。
	return stats.attack + maxf(0.0,_intent()-100.0)*0.5


func _pierce_damage(hit: Strike) -> void:
	# 两次突刺、环斩和已离手的旋风共享同一伤害公式。只对攻击力部分计算暴击。
	var entry: Dictionary = _get_skills_json()["pierce"]
	var scaling := _attack_power()*float(entry.attack_ratio)
	hit.damage = float(entry.base_damage)+scaling
	hit.target_multiplier = _crit.bind(scaling/hit.damage)


func _crit(_hurt: HurtBox, snapshot: Dictionary, fraction: float = 1.0) -> float:
	# 项目没有护甲减免，追击后以暴击增伤映射穿甲收益。
	var chance := minf(_intent(),100.0)
	if chance < 100.0 and randf()*100.0 >= chance:
		return 1.0
	snapshot["critical"] = true
	var multiplier := 2.15 if edge_time > 0 else 1.9
	return 1.0+(multiplier-1.0)*fraction


func _landed(target: Node, _amount: float, hit: Strike) -> void:
	var mob := target.get_parent() as BaseEnemy
	fx.spark(mob.global_position + Vector2.UP*(57+mob.airborne_height),"storm" if hit == vortex else motion)
	# 旋风离手后可能已经进入另一个动作，按飞行物单独去重。
	if hit == vortex:
		if not _storm_hit:
			_storm_hit = true
			cues.impact("storm",true)
		field.lift(mob,false,0.9)
		return
	if motion == "spin" and _charged:
		field.lift(mob,false,0.9)
	if _hit_once:
		return
	_hit_once = true
	if motion in ["thrust","thrust_b"] or (motion == "spin" and not _charged):
		wind = mini(2,wind+1)
		wind_time = 6.0
		if wind == 2:
			_q_icon.diffuse_texture = Effects.icon("storm")
			cues.charge()
			return
	cues.impact(motion,_charged)


func _wind_reset(expired: bool = false) -> void:
	if wind == 2:
		cues.clear_wind(expired)
		_q_icon.diffuse_texture = Effects.icon("pierce")
	wind = 0
	wind_time = 0


func _consume_wind() -> void:
	_charged = wind == 2
	if _charged:
		_wind_reset()


func _flow(amount: float) -> void:
	var before := stats.mp
	stats.mp = clampf(amount,0,stats.mp_max)
	if before != stats.mp:
		mp_changed.emit(before,stats.mp,stats.mp_max)


func _storm() -> void:
	_storm_hit = false
	storm_sign = _facing_sign()
	storm_left = 540
	$Vortex.global_position = global_position + Vector2(storm_sign*34,0)
	_pierce_damage(vortex)
	vortex.set_attack_segment(true,str(_serial))
	$Vortex.apply_attack_state(true)
	vortex.sample_attack_segment()


func _capture() -> void:
	for node: Node in get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not Field.valid(mob) or mob.airborne_height <= 0:
			continue
		if absf(mob.global_position.x-_center.x) > 144 or absf(mob.global_position.y-_center.y) > 65:
			continue
		if not field.lifts.get(mob,{}).get("held",false):
			field.lift(mob,true)


func _strike(mob: BaseEnemy, power: float) -> void:
	if not Field.valid(mob):
		return
	melee.damage = _attack_power()*power
	melee.target_multiplier = Callable()
	mob.hurt_box.receive_hit(melee,true)


func _dash(t: float) -> void:
	var next := _start.lerp(_end,t)
	next.y = lerpf(_start.y,_end.y,minf(t/_dash_align,1.))
	playable.move_native_step(next-global_position)
	if not _hit_once and Field.valid(_dash_target) and global_position.distance_to(_dash_target.global_position) < 32:
		_strike(_dash_target,1.05*(1.0+0.25*dash_stacks))
		if _hit_once:
			field.marks[_dash_target] = 6.0
			dash_stacks = mini(4,dash_stacks+1)
			dash_time = 5.0


func _finish(t: float) -> void:
	_capture()
	animated_sprite.position.y = -100*smoothstep(0,0.14,t)*(1.0-smoothstep(0.82,1,t))
	if _strikes < 3 and t >= [0.17,0.46,1.0][_strikes]:
		_strikes += 1
		if _strikes == 3:
			cues.play("finish_end")
		fx.slash(_center,_strikes,_facing_sign())
		for mob: BaseEnemy in field.lifts:
			if field.lifts[mob].held:
				_strike(mob,2.4 if _strikes == 3 else 1.1)
	if t >= 1:
		field.release(true)
		edge_time = 15


func _tick(delta: float) -> void:
	field.tick(get_tree(),delta)
	_spin_recovery = maxf(0,_spin_recovery-delta)
	for key: String in cooldowns:
		cooldowns[key] = maxf(0,cooldowns[key]-delta)
	shield_time = maxf(0,shield_time-delta)
	if shield_time == 0:
		shield = 0
	edge_time = maxf(0,edge_time-delta)
	wind_time = maxf(0,wind_time-delta)
	if wind_time == 0 and wind > 0:
		_wind_reset(true)
	dash_time = maxf(0,dash_time-delta)
	if dash_time == 0:
		dash_stacks = 0
	if storm_left > 0:
		var step := minf(780*delta,storm_left)
		$Vortex.global_position.x += step * storm_sign
		storm_left -= step
		vortex.sample_attack_segment()
		if storm_left <= 0:
			vortex.set_attack_segment(false,"")
			$Vortex.apply_attack_state(false)
	fx.tick(delta)


func _basic(index: int) -> void:
	_begin(BASIC[index],[0.28,0.31,0.4,0.44][index]/get_speed_rate("attack speed"),[State.Attack1,State.Attack2,State.Attack3,State.Attack4][index])


func _jump(backwards: bool) -> void:
	_air_age = 0
	_air_swing = false
	if backwards:
		_begin_backstep_motion(get_attr("backstep power"))
		_begin("fall",BACKSTEP_DURATION,State.Backstep)
	else:
		is_jumping = true
		_begin("jump",get_attr("jump speed"),State.Jump)


func _advance_backstep_pose(step: float) -> void:
	age += step


func _land_backstep(remaining: float) -> void:
	_begin("idle",IDLE_SECONDS,State.Stay)
	age = remaining


func _air(delta: float, x: bool) -> void:
	_air_age += delta
	var t := minf(1,_air_age/get_attr("jump speed"))
	playable.move_air(delta)
	facing_right = playable.facing_right
	if x and not _air_swing:
		_air_swing = true
		_begin("air",0.29,State.JumpAttack)
	animated_sprite.position.y = -4*t*(1-t)*get_attr("jump power")
	if t >= 1:
		is_jumping = false
		_begin("idle",IDLE_SECONDS,State.Stay)


func _ground(delta: float) -> void:
	var tap: Vector2 = playable.poll_double_tap()
	if tap.x != 0:
		playable.dash_arm_dir = tap
	var run: bool = (tap.x != 0 or motion == "run") and playable.is_dash_dir_held()
	if run:
		playable.facing_right = playable.dash_arm_dir.x > 0
		playable.move_dash(delta)
	else:
		playable.move(delta)
	facing_right = playable.facing_right
	var gait := "run" if run else ("idle" if playable.move_dir.is_zero_approx() else "walk")
	if motion != gait:
		_begin(gait,{"idle":IDLE_SECONDS,"walk":0.55,"run":0.35}[gait],{"idle":State.Stay,"walk":State.Move,"run":State.Dash}[gait])
	age = fmod(age,duration)


func _act(delta: float) -> void:
	if is_backstepping:
		_advance_backstep(delta)
		animated_sprite.position.y = -jump_z
		return
	age += delta
	var x := Input.is_action_just_pressed("attack") and _spin_recovery <= 0
	if is_jumping:
		_air(delta,x)
		return
	if motion in BASIC and x:
		_queued_x = true
	if motion in FREE:
		if x:
			playable.facing_right = _face() > 0
			facing_right = playable.facing_right
			_basic(0)
		else:
			_ground(delta)
		return
	var t := minf(1,age/duration)
	match motion:
		"wall":
			# 风墙固定施放朝向，角色可在出招时向任意方向移动。
			playable.move(delta)
		"storm":
			if not _launched and t >= 0.33:
				_launched = true
				_storm()
		"dash":
			_dash(t)
		"finish":
			_finish(t)
	if t < 1:
		return
	if motion == "dash" and _hit_once and not _spin_queued:
		cues.dash_end()
	if motion == "dash" and _spin_queued:
		_start_spin()
	elif _queued_x and motion in BASIC and motion != BASIC[-1]:
		_basic(BASIC.find(motion)+1)
	else:
		_begin("idle",IDLE_SECONDS,State.Stay)


func _physics_process(delta: float) -> void:
	if current_state == State.Dead:
		age = minf(duration,age+delta)
		_pose()
		death_timer -= delta
		if death_timer <= 0:
			set_physics_process(false)
			_on_death_timer_end.call_deferred()
		return
	_tick(delta)
	_sync_playable()
	playable.process_input(delta)
	if Input.is_action_just_pressed("ui_skillshop"):
		if _skillshop_ui.visible:
			_skillshop_ui.hide()
		else:
			_skillshop_ui.open()
	_commands(delta)
	if not _pending.is_empty():
		var inputs := _pending
		_pending = []
		for key: String in inputs:
			# 输入到结算间目标可能已消失。被取消的穿行不能转成原地突刺。
			if key == "pierce" and inputs[0] == "pass" and motion != "dash":
				continue
			_cast(key)
	elif Input.is_action_just_pressed("jump") and not is_jumping:
		if Input.is_action_pressed("down") and is_skill_hotbar_enabled("retreat"):
			_cast("retreat")
		elif motion in FREE:
			_jump(false)
	var before := global_position
	_act(delta)
	_stance.advance(motion,delta)
	var distance := global_position.distance_to(before)
	cues.travel(delta, motion in ["walk","run"] and distance > 0.0)
	if distance > 0:
		_flow(stats.mp + stats.mp_max*distance/get_attr("flow_distance"))
	_pose()


func _receive(amount: float, _push: Vector2) -> void:
	if current_state == State.Dead or _damage_pending or amount <= 0:
		return
	if stats.mp >= stats.mp_max and shield <= 0:
		_flow(0)
		shield = get_attr("shield")
		shield_time = 1
		cues.play("shield")
	var absorbed := minf(amount,shield)
	if absorbed > 0:
		fx.guard_hit()
	shield -= absorbed
	if absorbed >= amount:
		return
	_damage_pending = true
	_take_hit.call_deferred(amount-absorbed,HitFeedback.source_actor(_hurt_box_node().current_hit_feedback))


func _take_hit(amount: float, source: Node) -> void:
	_damage_pending = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var old := stats.hp
	stats.hp = maxf(0,stats.hp-amount)
	hp_changed.emit(old,stats.hp,stats.hp_max)
	damage_taken.emit(amount,source)
	if motion == "finish" and stats.hp > 0:
		return
	is_jumping = false
	is_backstepping = false
	jump_z = 0.0
	_pending.clear()
	_spin_queued = false
	animated_sprite.position.y = 0
	if stats.hp <= 0:
		field.release()
		_begin("down",89.0/30.0,State.Dead)
		vortex.set_attack_segment(false,"")
		$Vortex.apply_attack_state(false)
		death_timer = DEATH_WAIT_TIME
		died.emit()
		_show_death_overlay()
	else:
		_begin("hurt",0.22,State.Damage1)
	_pose()


func _exit_tree() -> void:
	field.release()
