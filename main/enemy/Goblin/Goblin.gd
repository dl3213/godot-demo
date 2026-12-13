class_name Goblin extends BaseEnemy
## 哥布林（洛兰普通怪）
## PVF 数据源: monster/Goblin/Goblin.mob（monster.lst id=1，Lv1-6 近战）
## 动作帧: sprite_monster_goblin_event.NPK → Animation_Goblin2/Stay|Move|Attack1|Damage1|Down
## 原ANI: Stay0 / Attack0..4 / Damage5或6 / Down5..9 / Sit10 / Move11..16。

## 唯一来源为同86项目NPK；运行数据由import-goblin生成。
const ENEMY_KEY := "Goblin"                                  # config `npk_roots` / `categories` 的键
const IMG_GOBLIN := "sprite/monster/goblin/event/goblin.img" # sprite_monster_goblin_event.NPK
## 脚底 sprite 偏移（帧画布 200×200，脚底线 y≈156 → 居中偏移 -56）
const SPRITE_OFFSET := Vector2(0, -56)
const Speed := preload("res://common/DnfSpeed.gd")
const AnimationClock := preload("res://common/DnfAnimationClock.gd")

## runtime 模式的 IMG（子类覆盖；部件合成见 GoblinThrower）
var frame_img: String = IMG_GOBLIN
var frame_parts: Array = []
## runtime 帧纹理表（索引 = IMG 帧号，= 旧 PNG 的 frame_NN）
var _runtime_textures: Array = []
var native_role := "melee"
## 此普通有机哥布林允许原ATK blood层；静态训练沙包不继承本类。
var native_data: Dictionary = {}
var ai_config: Dictionary = {}
var _native: Dictionary = {}
var _audio: Dictionary = {}
var _home := Vector2.ZERO
var _attack_cooldown := 0.0
var _attack_sequence := 0
var _talk_remaining := 20.0
var _attack_rect := Rect2()
var _attack_target: Node2D
var _animation_clock := AnimationClock.new()
@export var move_bonus_percent := 0.0
@export var ground_min_y := 295.0
@export var ground_max_y := 600.0

@export var attack_range: float = 60.0
## 面向（1 右 / -1 左），HitBox 判定盒随面向翻转
var facing: int = 1
## 头顶名字（场景静态 NameTag Label）；子类覆盖（如投掷哥布林）
var display_name: String = "哥布林"


func _ready() -> void:
	set_meta("native_hit_blood", true)
	_native = ConfigStore.read_dict("res://main/enemy/Goblin/native_goblin.json")
	native_data = _native.roles[native_role]
	ai_config = _native.controller
	_home = global_position
	stats = BaseStats.new()
	# 等级/难度/伤害公式尚未接入，保留现有战斗数值，移速与动画改读原生属性。
	stats.hp = 160 if native_role == "thrower" else 40
	stats.hp_max = stats.hp
	stats.attack = 12 if native_role == "thrower" else 8
	stats.armor = 4 if native_role == "thrower" else 2
	stats.move_speed = float(ai_config.walk_straight[0])*move_rate()
	stats.hit_stun_duration = float(ai_config.damage_stun_ms)/1000.0

	super._ready()
	hit_box.feedback_provider = _capture_enemy_feedback

	hurt_box.owner_stats = stats
	collision_layer = CombatLayers.ENEMY_BODY
	(detection_area.get_node("CollisionShape2D").shape as CircleShape2D).radius = float(native_data.fields.sight[0])
	hit_box.segment_ledger = true
	hit_box.guard_current_shapes = true
	var attack_shape := hit_box.get_node("CollisionShape2D") as CollisionShape2D
	attack_shape.shape = attack_shape.shape.duplicate()
	for frame: Dictionary in native_data.motions.attack.frames:
		for box: Array in frame.attack_box:
			_attack_rect = load("res://main/player/BoxGeometry.gd").ani_rect(box)
	_setup_frames()
	_prepare_audio()

	ai_state_machine.add_state(AIStateMachine.StateType.IDLE, State_Idle.new())
	ai_state_machine.add_state(AIStateMachine.StateType.PATROL, State_Patrol.new())
	ai_state_machine.add_state(AIStateMachine.StateType.CHASE, State_Chase.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ATTACK, State_Attack.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DAMAGE, State_Damage.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DEATH, State_Death.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ALERT, State_Alert.new())
	ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)

	_update_name_tag()


## 头顶名字（NameTag Label）：显示 display_name（子类可覆盖后重调）
func _update_name_tag() -> void:
	var tag := get_node_or_null("NameTag") as Label
	if tag:
		tag.text = display_name


func _physics_process(_delta: float) -> void:
	# 场景脚底带：洛兰默认295..600，道场局部覆盖为280..480。
	global_position = bound_ai_point(global_position)
	# 面向同步（State_Chase 翻转 flip_h）→ 攻击判定盒随面向镜像
	# ⚠️ 偏移加在 CollisionShape2D 上（tscn 已含 (30,-24)），不可同时改 HitBox.position，
	#    否则与形状自身偏移叠加 → 判定盒跑到两倍偏移处，永远打不到目标
	facing = -1 if animated_sprite.flip_h else 1
	_sync_attack_box()

func _process(delta: float) -> void:
	_animation_clock.advance(animated_sprite,delta)


## 动作帧组 → SpriteFrames（子类换帧目录/帧表覆盖 _build_anims）
func _setup_frames() -> void:
	var sf := SpriteFrames.new()
	_runtime_textures = _load_runtime_textures()
	_build_anims(sf)
	animated_sprite.sprite_frames = sf
	animated_sprite.position = SPRITE_OFFSET
	animated_sprite.play("idle")
	animated_sprite.frame_changed.connect(_on_frame_hook)
	animated_sprite.animation_changed.connect(_on_frame_hook)
	_animation_clock.restart(animated_sprite)


func _build_anims(sf: SpriteFrames) -> void:
	for anim: String in ["idle","alert","walk","run","attack","damage","damage2","death"]:
		var source: Array = native_data.motions["walk" if anim == "run" else anim].frames
		sf.add_animation(anim)
		sf.set_animation_speed(anim,1000.0)
		sf.set_animation_loop(anim,anim in ["idle","alert","walk","run"])
		for frame: Dictionary in source:
			var index := int(frame.param)
			var texture: Texture2D = _runtime_textures[index] if index < _runtime_textures.size() else null
			var delay := float(frame.delay) if frame.delay != null else 1.0
			# 无击飞物理时，死亡控制hold直接释放；原10000ms保留于源数据。
			if anim == "death" and delay >= 10000.0: delay = float(ai_config.death_control_hold_ms)
			sf.add_frame(anim,texture,maxf(1.0,delay))


## 原NPK画布帧；缺失时显式告警，不回落散PNG。
func _load_runtime_textures() -> Array:
	if frame_img.is_empty():
		return []
	var texs: Array = DnfRuntimeAssets.compose_canvas_textures(frame_img, frame_parts, ENEMY_KEY) \
		if not frame_parts.is_empty() else DnfRuntimeAssets.img_canvas_textures(frame_img, ENEMY_KEY)
	if texs.is_empty():
		push_warning("%s：enemy_frame=runtime 直读失败（%s%s）→ 无帧表" % [
			name, frame_img, "" if frame_parts.is_empty() else " + %d 部件" % frame_parts.size()])
	return texs


## 帧变化钩子：攻击判定盒仅在 attack 动画期间启用（避免站立也能打到玩家）；
## 投掷哥布林覆写时需 super._on_frame_hook()
func _on_frame_hook() -> void:
	_sync_attack_box()
	_refresh_anim_speed()

func move_rate() -> float:
	var slow := float(ailments.active.get("orb_slow_pct", {}).get("power", 0.0)) if is_instance_valid(ailments) else 0.0
	return Speed.rate(Speed.effective_raw(float(native_data.fields["move speed"][0]),move_bonus_percent)) * (1.0 - slow * 0.01)

func _refresh_anim_speed() -> void:
	if not is_instance_valid(animated_sprite) or native_data.is_empty(): return
	var rate := 1.0
	if animated_sprite.animation in [&"walk",&"run"]: rate = move_rate()
	elif animated_sprite.animation == &"attack":
		rate = Speed.rate(float(native_data.fields["attack speed"][0]))
		rate *= 1.0 - float(ailments.active.get("eye_slow_pct", {}).get("power", 0.0)) * 0.01
		rate *= 1.0 - float(ailments.active.get("rasa_slow_pct", {}).get("power", 0.0)) * 0.01
	animated_sprite.speed_scale = rate*_hitstop_scale()

func play_ai_animation(anim: String, restart: bool = false) -> void:
	var changed := restart or animated_sprite.animation != StringName(anim) or not animated_sprite.is_playing()
	if restart: animated_sprite.stop()
	animated_sprite.play(anim)
	if changed: _animation_clock.restart(animated_sprite)
	_on_frame_hook()

func advance_ai_clock(delta: float) -> void:
	_attack_cooldown = maxf(0.0,_attack_cooldown-delta)
	if _dead: return
	_talk_remaining -= delta
	if _talk_remaining <= 0.0:
		_emit_native_sound("R_GOBLIN_TALK",true)
		_talk_remaining = randf_range(13.0,25.0) # audio.xml LOOP_DELAY19±6，逐怪调度不占全局循环槽。

func find_ai_target() -> Node2D:
	var nearest: Node2D
	var distance := INF
	for body: Node2D in detection_area.get_overlapping_bodies():
		if not body.is_in_group("player") or body.is_queued_for_deletion(): continue
		var target_stats: Variant = body.get("stats")
		if target_stats != null and target_stats.hp <= 0: continue
		var d := global_position.distance_squared_to(body.global_position)
		if d < distance:
			distance = d
			nearest = body
	return nearest

func face_target(target: Node2D) -> void:
	var dx := target.global_position.x-global_position.x
	if absf(dx) > 0.01: animated_sprite.flip_h = dx < 0.0
	facing = -1 if animated_sprite.flip_h else 1
	_sync_attack_box()

func target_hurtbox(target: Node2D) -> HurtBox:
	for node: Node in target.find_children("*","Area2D",true,false):
		if node is HurtBox: return node
	return null

func target_aim(target: Node2D) -> Vector2:
	var hurt := target_hurtbox(target)
	if hurt != null:
		for child: Node in hurt.get_children():
			if child is CollisionShape2D and child.shape != null and not child.disabled: return child.global_position
	return target.global_position

func can_attack_target(target: Node2D) -> bool:
	if native_role == "thrower": return global_position.distance_to(target.global_position) <= attack_range
	var hurt := target_hurtbox(target)
	if hurt == null: return false
	var attack := hit_box.get_node("CollisionShape2D") as CollisionShape2D
	for child: Node in hurt.get_children():
		if child is CollisionShape2D and child.shape != null and not child.disabled:
			if attack.shape.collide(attack.global_transform,child.shape,child.global_transform): return true
	return false

func chase_destination(target: Node2D) -> Vector2:
	if native_role == "thrower": return target.global_position
	var offset := _attack_rect.get_center()+Vector2(float(ai_config.collision_origin[0]),float(ai_config.collision_origin[1]))
	offset.x *= facing
	return target_aim(target)-offset

func bound_ai_point(point: Vector2) -> Vector2:
	var camera := get_viewport().get_camera_2d()
	var left := float(camera.limit_left)+20.0 if camera != null else _home.x-600.0
	var right := float(camera.limit_right)-20.0 if camera != null else _home.x+600.0
	return point.clamp(Vector2(left,ground_min_y),Vector2(right,ground_max_y))

func choose_wander_point() -> Vector2:
	# 有界游荡为项目决策适配；不宣称此分布就是原程序AI。
	var radius := float(ai_config.wander_radius)
	var delta := Vector2.from_angle(randf()*TAU)*randf_range(radius*0.25,radius)
	return bound_ai_point(_home+delta)

func move_ai_towards(point: Vector2, delta: float) -> void:
	if ailments.active.has("hold"):
		velocity = Vector2.ZERO
		return
	if delta <= 0.0 or _dead or _hitstop_scale() == 0.0: return
	var diff := bound_ai_point(point)-global_position
	var diagonal := absf(diff.x)>1.0 and absf(diff.y)>1.0
	var basis: Array = ai_config.walk_diagonal if diagonal else ai_config.walk_straight
	velocity = Vector2(signf(diff.x)*float(basis[0]),signf(diff.y)*float(basis[1]))*move_rate()
	velocity.x = 0.0 if absf(diff.x)<=1.0 else signf(diff.x)*minf(absf(velocity.x),absf(diff.x)/delta)
	velocity.y = 0.0 if absf(diff.y)<=1.0 else signf(diff.y)*minf(absf(velocity.y),absf(diff.y)/delta)
	if not is_zero_approx(velocity.x):
		animated_sprite.flip_h = velocity.x < 0
		facing = -1 if animated_sprite.flip_h else 1
	move_and_slide()
	global_position = bound_ai_point(global_position)
	_sync_attack_box()

func attack_is_ready() -> bool:
	return _attack_cooldown <= 0.0

func begin_ai_attack() -> void:
	_attack_target = find_ai_target()
	if is_instance_valid(_attack_target): face_target(_attack_target)
	_attack_cooldown = float(native_data.fields["attack delay"][0])/1000.0
	_attack_sequence += 1
	hit_box.damage = stats.attack
	hit_box.reset_hits()
	play_ai_animation("attack",true)

func end_ai_attack() -> void:
	hit_box.set_attack_segment(false,"")
	(hit_box.get_node("CollisionShape2D") as CollisionShape2D).set_deferred("disabled",true)

func _sync_attack_box() -> void:
	if not is_instance_valid(hit_box) or native_data.is_empty(): return
	var cs := hit_box.get_node("CollisionShape2D") as CollisionShape2D
	if _attack_rect.has_area():
		if (cs.shape as RectangleShape2D).size != _attack_rect.size: (cs.shape as RectangleShape2D).size = _attack_rect.size
		var center := _attack_rect.get_center()
		center.x *= facing
		cs.position = center+Vector2(float(ai_config.collision_origin[0]),float(ai_config.collision_origin[1]))
	var active := false
	if not _dead and native_role == "melee" and animated_sprite.animation == &"attack" and is_instance_valid(ai_state_machine) and ai_state_machine.is_processing():
		var frames: Array = native_data.motions.attack.frames
		active = animated_sprite.frame < frames.size() and not frames[animated_sprite.frame].attack_box.is_empty()
	hit_box.set_attack_segment(active,str(_attack_sequence))
	cs.set_deferred("disabled",not active)

func _prepare_audio() -> void:
	for id: String in _native.audio:
		_audio[id] = []
		for event: Dictionary in _native.audio[id]:
			var prepared := event.duplicate()
			prepared.stream = DnfRuntimeAssets.packed_sound_stream(event.npk,event.file,ENEMY_KEY)
			_audio[id].append(prepared)
	_talk_remaining = randf_range(13.0,25.0)

func _emit_native_sound(id: String, voice: bool = false) -> void:
	var group: Array = _audio.get(id,[])
	var total := 0.0
	for event: Dictionary in group: total += float(event.weight)
	var draw := randf()*total
	for event: Dictionary in group:
		draw -= float(event.weight)
		if draw <= 0.0:
			if event.stream != null:
				if voice: get_tree().root.get_node("EventBus").voice_play_stream.emit(event.stream,-6.0,0.0)
				else: get_tree().root.get_node("EventBus").sfx_play_stream.emit(event.stream,-6.0,0.0)
			return

func take_damage(amount: float, source = null) -> void:
	if stats != null and not _dead and amount > 0.0 and amount < stats.hp:
		_emit_native_sound("R_GOBLIN_DMG",true)
	super.take_damage(amount,source)

func _on_hit_landed(target: Node, amount: float, feedback: Dictionary = {}) -> void:
	super._on_hit_landed(target,amount,feedback)
	_emit_native_sound("STAFF_HIT")

func _capture_enemy_feedback() -> Dictionary:
	return HitFeedback.for_enemy(native_role, self)

func die() -> void:
	if _dead: return
	_emit_native_sound("R_GOBLIN_DIE",true)
	super.die()
