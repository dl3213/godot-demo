class_name Swordman extends PlayerCharacter

static var instance: Swordman

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Swordman.new()
		instance.name = "Swordman"
		instance.visible = false
		parent.add_child(instance)
		log.info("Swordman 单例初始化完成")

# Signals
signal run_started()
signal run_stopped()

# State enum
enum State {
	IDLE,
	MOVE,
	DASH,
	ATTACK_1,
	ATTACK_2,
	ATTACK_3,
	JUMP,
	JUMP_ATTACK,
	SKILL_1,
	SKILL_2,
	DAMAGE,
	DOWN,
	SKILL_ACTIVE,  # Skill cast (N skill system)
	DEAD,
}

# Config params
var SPEED: float = 320.0
const DASH_SPEED: float = 600.0
const JUMP_HEIGHT: float = 80.0
const JUMP_DURATION: float = 0.6
const ATTACK_COMBO_WINDOW: float = 0.3

# Run params
const DOUBLE_TAP_WINDOW: float = 0.25
const RUN_SPEED_MULTIPLIER: float = 1.6
const RUN_STOP_DELAY: float = 0.1

var animated_sprite: AnimatedSprite2D
var body_sprite: Sprite2D
var coat_sprite: Sprite2D
var shadow: Sprite2D
var attack_hit_box: Area2D
var hurt_box: HurtBox

# State variables
var current_state: State = State.IDLE
var previous_state: State = State.IDLE
# Combo
var combo_step: int = 0           # 0=none, 1=Attack1, 2=Attack2, 3=Attack3
var combo_timer: float = 0.0

# Jump (2.5D Z-axis)
var jump_z: float = 0.0
var jump_velocity: float = 0.0
var jump_gravity: float = 0.0
var is_jumping: bool = false

# Skills
var skill_playing: bool = false
var equipped_skills: Array[SkillData] = []
var current_skill_data: SkillData = null
# Run
var running: bool = false
var last_dir_press_time: float = 0.0
var last_dir_pressed: Vector2 = Vector2.ZERO
var running_stop_timer: float = 0.0

# Hit
var hit_timer: float = 0.0

# Death
var death_timer: float = 0.0
var death_overlay: CanvasLayer = null
const DEATH_WAIT_TIME: float = 3.0

# Frame animation
var anim_fps: float = 8.0
var anim_timer: float = 0.0
var anim_frame: int = 0
var anim_frames_count: int = 1
var animation_locked: bool = false

# Dual-layer rendering (Sprite2D frame sync)
var body_coords: Array[Dictionary] = []
var coat_coords: Array[Dictionary] = []
var body_texture_cache: Dictionary = {}  # int actual_idx -> Texture2D
var coat_texture_cache: Dictionary = {}  # int actual_idx -> Texture2D
var anim_start_frames: Dictionary = {}   # String anim_name -> int start_frame
const COAT_FRAMES_DIR: String = "res://assets/static/dnf/swordman/equipment/coat/frames/"
const COAT_COORDS_PATH: String = "res://assets/static/dnf/swordman/equipment/coat/coords.json"

# Attack HitBox
var attack_frame_config: Dictionary = {}
const ATTACK_FRAME_CONFIG_PATH: String = "res://config/swordman_attack_frames.json"
const HITBOX_OFFSET: Vector2 = Vector2(45, -30)

# Lifecycle

func _build_nodes() -> void:
	if has_node("AnimatedSprite2D"):
		animated_sprite = $AnimatedSprite2D
		body_sprite = $AnimatedSprite2D/BodySprite
		coat_sprite = $AnimatedSprite2D/CoatSprite
		shadow = $Shadow
		attack_hit_box = $AttackHitBox
		hurt_box = $HurtBox
		return

	# ── AnimatedSprite2D ──
	animated_sprite = AnimatedSprite2D.new()
	animated_sprite.centered = true
	animated_sprite.offset = Vector2(0, -40)
	animated_sprite.visible = false
	add_child(animated_sprite)

	body_sprite = Sprite2D.new()
	body_sprite.centered = true
	add_child(body_sprite)

	coat_sprite = Sprite2D.new()
	coat_sprite.centered = false
	add_child(coat_sprite)

	var collision := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(32, 64)
	collision.shape = rect
	add_child(collision)

	attack_hit_box = Area2D.new()
	attack_hit_box.collision_layer = 4
	attack_hit_box.collision_mask = 64
	attack_hit_box.monitoring = false
	var hit_rect := RectangleShape2D.new()
	hit_rect.size = Vector2(60, 40)
	var hit_collision := CollisionShape2D.new()
	hit_collision.shape = hit_rect
	attack_hit_box.add_child(hit_collision)
	add_child(attack_hit_box)

	# ── Shadow ──
	shadow = Sprite2D.new()
	shadow.position = Vector2(0, 16)
	shadow.scale = Vector2(0.6, 0.3)
	shadow.modulate = Color(0, 0, 0, 0.25)
	add_child(shadow)

	hurt_box = HurtBox.new()
	hurt_box.collision_layer = 32
	hurt_box.collision_mask = 8
	if stats:
		hurt_box.owner_stats = stats
	var hurt_rect := RectangleShape2D.new()
	hurt_rect.size = Vector2(32, 64)
	var hurt_collision := CollisionShape2D.new()
	hurt_collision.shape = hurt_rect
	hurt_box.add_child(hurt_collision)
	add_child(hurt_box)


func _fix_dual_render() -> void:
	if body_sprite and body_sprite.get_parent() == animated_sprite:
		animated_sprite.remove_child(body_sprite)
		add_child(body_sprite)
	if coat_sprite and coat_sprite.get_parent() == animated_sprite:
		animated_sprite.remove_child(coat_sprite)
		add_child(coat_sprite)
	animated_sprite.visible = false


func _ready() -> void:
	_build_nodes()
	if not stats:
		stats = preload("res://config/stats/swordman_base.tres")
	SPEED = stats.move_speed
	_load_coords()
	_load_coat_textures()
	_build_sprite_frames()
	_load_attack_frame_config()
	animated_sprite.frame_changed.connect(_on_animated_frame_changed)
	_change_state(State.IDLE)
	_on_animated_frame_changed()  # Initial frame sync
	shadow.scale = Vector2(0.6, 0.3)
	shadow.modulate = Color(0, 0, 0, 0.3)
	coat_sprite.visible = false
	# Damage number popup
	damage_taken.connect(_on_damage_taken)

	# Death handling
	died.connect(_on_died)

	# Init skill system
	if not SkillManager.instance:
		SkillManager._initialize()
	equipped_skills.resize(6)

	level_up.connect(_on_level_up)

func set_active(active: bool) -> void:
	visible = active
	process_mode = PROCESS_MODE_INHERIT if active else PROCESS_MODE_DISABLED


func _process(delta: float) -> void:
	if running:
		var dir := Vector2(
			(1.0 if Input.is_key_pressed(KEY_RIGHT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_LEFT) else 0.0),
			(1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0) - (1.0 if Input.is_key_pressed(KEY_UP) else 0.0)
		)
		if dir.length() <= 0.1:
			running_stop_timer += delta
			if running_stop_timer >= RUN_STOP_DELAY:
				running = false
				run_stopped.emit()
				if current_state == State.MOVE:
					_change_state(State.IDLE)
		else:
			running_stop_timer = 0.0

	# Update skill cooldowns
	if SkillManager.instance:
		SkillManager.instance._update(delta)

	# Jump Z-axis visual
	if is_jumping:
		jump_velocity += jump_gravity * delta
		jump_z += jump_velocity * delta
		if jump_z <= 0:
			jump_z = 0
			is_jumping = false
			if current_state == State.JUMP:
				_change_state(State.IDLE)
		animated_sprite.position.y = -jump_z

	# Combo window timer
	if combo_timer > 0:
		combo_timer -= delta

	# Hit timer
	if current_state == State.DAMAGE:
		hit_timer -= delta
		if hit_timer <= 0:
			_change_state(State.JUMP if is_jumping else State.IDLE)
		return

	# Skill playing - block interrupts
	if skill_playing:
		if !animated_sprite.is_playing():
			skill_playing = false
			current_skill_data = null
			_change_state(State.IDLE)
		return

	# Attack auto-end
	if current_state in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3]:
		if !animated_sprite.is_playing():
			combo_step = 0
			_change_state(State.IDLE)
		return

	if current_state == State.JUMP_ATTACK:
		if !animated_sprite.is_playing():
			_change_state(State.JUMP if is_jumping else State.IDLE)
		return

	# Dash auto-end
	if current_state == State.DASH:
		if !animated_sprite.is_playing():
			_change_state(State.IDLE)
		return

	# SKILL_ACTIVE cleanup
	if current_state == State.SKILL_ACTIVE and !skill_playing:
		_change_state(State.IDLE)
		return

	if current_state == State.DEAD:
		death_timer -= delta
		if death_timer <= 0:
			_on_death_timer_end()
		return

	# Input: only in non-attack/skill/dash/dead states
	if current_state not in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3, State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE, State.DASH, State.DEAD]:
		_handle_input()

func _handle_input() -> void:
	# Attack combo (J)
	if Input.is_action_just_pressed("attack"):
		if current_state in [State.IDLE, State.MOVE]:
			combo_step = 1
			_change_state(State.ATTACK_1)
		elif current_state == State.JUMP and is_jumping:
			_change_state(State.JUMP_ATTACK)
		elif current_state == State.ATTACK_1 and combo_timer > 0:
			combo_step = 2
			_change_state(State.ATTACK_2)
		elif current_state == State.ATTACK_2 and combo_timer > 0:
			combo_step = 3
			_change_state(State.ATTACK_3)
		elif current_state == State.ATTACK_3:
			pass # No further combo
		return

	# Jump (K)
	if Input.is_action_just_pressed("jump") and not is_jumping:
		_start_jump()
		return

	# Skill cast (A/S/D/F/G/H -> skill1~6)
	var skill_actions := ["skill1", "skill2", "skill3", "skill4", "skill5", "skill6"]
	for i in range(6):
		if Input.is_action_just_pressed(skill_actions[i]):
			_try_use_skill(i)
			return

	# Dash (Space)
	if Input.is_action_just_pressed("dash") and current_state in [State.IDLE, State.MOVE]:
		_change_state(State.DASH)
		return

	if current_state in [State.IDLE, State.MOVE]:
		if not running:
			var just_pressed_dir := _get_just_pressed_dir()
			if just_pressed_dir != Vector2.ZERO:
				var now := Time.get_ticks_msec() / 1000.0
				if just_pressed_dir == last_dir_pressed and (now - last_dir_press_time) <= DOUBLE_TAP_WINDOW:
					running = true
					running_stop_timer = 0.0
					run_started.emit()
					if current_state == State.MOVE:
						_play_animation(current_state)
				last_dir_press_time = now
				last_dir_pressed = just_pressed_dir

		var dir := Vector2(
			(1.0 if Input.is_key_pressed(KEY_RIGHT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_LEFT) else 0.0),
			(1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0) - (1.0 if Input.is_key_pressed(KEY_UP) else 0.0)
		)
		if dir.length() > 0.1:
			var current_speed: float = SPEED * (RUN_SPEED_MULTIPLIER if running else 1.0)
			velocity = dir * current_speed
			facing_right = dir.x >= 0
			animated_sprite.flip_h = not facing_right
			body_sprite.flip_h = not facing_right
			coat_sprite.flip_h = not facing_right
			if current_state != State.MOVE:
				_change_state(State.MOVE)
		else:
			velocity = Vector2.ZERO
			if current_state != State.IDLE:
				_change_state(State.IDLE)
		move_and_slide()
		# Demo area boundary: keep character inside viewport
		var _vp := get_viewport_rect().size
		if _vp.x > 0 and _vp.y > 0:
			position = position.clamp(Vector2(40, 40), _vp - Vector2(40, 40))


# Skill cast
func _try_use_skill(slot: int) -> void:
	if slot < 0 or slot >= equipped_skills.size():
		return
	var skill: SkillData = equipped_skills[slot]
	if not skill:
		return
	if current_state not in [State.IDLE, State.MOVE]:
		return

	# MP check
	if stats.mp < skill.mp_cost:
		return

	# Cooldown check
	if SkillManager.instance and SkillManager.instance.is_on_cooldown(skill.skill_id):
		return

	# Consume MP
	var old_mp := stats.mp
	stats.mp -= skill.mp_cost
	mp_changed.emit(old_mp, stats.mp, stats.mp_max)

	# Start cooldown
	if SkillManager.instance:
		SkillManager.instance.start_cooldown(skill.skill_id, skill.cooldown)

	# Set skill data and enter cast state
	current_skill_data = skill
	skill_playing = true
	_change_state(State.SKILL_ACTIVE)
	skill_used.emit(skill.skill_id)


# Jump
func _start_jump() -> void:
	is_jumping = true
	jump_z = 0.0
	jump_velocity = JUMP_HEIGHT * 2.0 / JUMP_DURATION
	jump_gravity = -jump_velocity * 2.0 / JUMP_DURATION
	_change_state(State.JUMP)

# State switch
func _change_state(new_state: State) -> void:
	if current_state == new_state and new_state not in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3]:
		return
	# Reset modulate and monitoring when leaving DAMAGE
	if current_state == State.DAMAGE:
		_cleanup_damage_state()
	previous_state = current_state
	current_state = new_state
	_play_animation(new_state)
	# Play state SFX
	_play_state_sfx(new_state)


## Map state to audio_map action name
func _state_to_audio_action(state: State) -> String:
	match state:
		State.ATTACK_1:    return "Attack1"
		State.ATTACK_2:    return "Attack2"
		State.ATTACK_3:    return "Attack3"
		State.JUMP:        return "Jump"
		State.JUMP_ATTACK: return "JumpAttack"
		State.DAMAGE:      return "Hit"
		State.DASH:        return "Dash"
		State.SKILL_1:     return "MomentarySlash"
		_:
			return ""


## Play current state SFX
func _play_state_sfx(state: State) -> void:
	var action := _state_to_audio_action(state)
	if action.is_empty():
		return
	if AudioManager.instance:
		AudioManager.instance.play_sfx_for_action(action)

# Damage handling
func _on_damage_received(damage: float, knockback: Vector2) -> void:
	if current_state == State.DAMAGE:
		return
	if running:
		running = false
		run_stopped.emit()
	hit_timer = stats.hit_stun_duration
	_change_state(State.DAMAGE)
	_start_hurt_effects()

func _start_hurt_effects() -> void:
	## Hit flash + brief invincibility
	hurt_box.monitoring = false
	var tween := create_tween().set_loops(3)
	tween.tween_property(animated_sprite, "modulate", Color.RED, stats.hit_stun_duration / 6)
	tween.tween_property(animated_sprite, "modulate", Color.WHITE, stats.hit_stun_duration / 6)
	tween.finished.connect(_on_hurt_effects_end.bind(), CONNECT_ONE_SHOT)

func _on_hurt_effects_end() -> void:
	animated_sprite.modulate = Color.WHITE
	hurt_box.monitoring = true

func _cleanup_damage_state() -> void:
	## Cleanup damage state
	animated_sprite.modulate = Color.WHITE
	hurt_box.monitoring = true


# Death / Respawn
func _on_died() -> void:
	if current_state == State.DEAD:
		return
	_change_state(State.DEAD)
	# Stop movement & disable HurtBox
	velocity = Vector2.ZERO
	hurt_box.monitoring = false
	# Show death overlay
	_show_death_overlay()
	death_timer = DEATH_WAIT_TIME


func _show_death_overlay() -> void:
	death_overlay = CanvasLayer.new()
	death_overlay.layer = 100

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.6)
	bg.size = Vector2(1920, 1080)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_overlay.add_child(bg)

	var label := Label.new()
	label.text = "你死了"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = Vector2(1920, 1080)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	label.add_theme_font_size_override("font_size", 72)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_overlay.add_child(label)

	add_child(death_overlay)


func _on_death_timer_end() -> void:
	if death_overlay:
		death_overlay.queue_free()
		death_overlay = null

	if SaveManager.instance and SaveManager.instance.has_save():
		_respawn_from_save()
	else:
		_return_to_main_menu()


func _respawn_from_save() -> void:
	var data: SaveData = SaveManager.instance.load_save()
	if data:
		var old_hp := stats.hp
		var old_mp := stats.mp
		stats.hp = data.hp
		stats.mp = data.mp
		hp_changed.emit(old_hp, stats.hp, stats.hp_max)
		mp_changed.emit(old_mp, stats.mp, stats.mp_max)

	# Reset position to spawn point
	global_position = Vector2(960, 500)
	velocity = Vector2.ZERO

	# Reset jump state
	is_jumping = false
	jump_z = 0.0

	# Restore collision & state
	hurt_box.monitoring = true
	animated_sprite.modulate = Color.WHITE
	_change_state(State.IDLE)


func _return_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://main/scene/main.tscn")


# Animation playback
func _play_animation(state: State) -> void:
	var anim_name: String
	match state:
		State.IDLE:        anim_name = "Stay"
		State.MOVE:        anim_name = "Dash" if running else "Move"
		State.DASH:        anim_name = "Dash"
		State.ATTACK_1:    anim_name = "Attack1"
		State.ATTACK_2:    anim_name = "Attack2"
		State.ATTACK_3:    anim_name = "Attack3"
		State.JUMP:        anim_name = "Jump"
		State.JUMP_ATTACK: anim_name = "JumpAttack"
		State.SKILL_1:     anim_name = "MomentarySlash"
		State.SKILL_2:     anim_name = "HundredSwordReady"
		State.SKILL_ACTIVE:anim_name = current_skill_data.animation_name if current_skill_data else "Stay"
		State.DAMAGE:      anim_name = "Damage1"
		State.DOWN:        anim_name = "Down"
		State.DEAD:        anim_name = "Down"
		_:                 anim_name = "Stay"

	if animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(anim_name):
		animated_sprite.play(anim_name)
			# Reset HitBox hit tracking on attack
		if state in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3]:
			if attack_hit_box.has_method(&"reset_hits"):
				attack_hit_box.reset_hits()
		if state in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3, State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE, State.DAMAGE, State.DOWN, State.DEAD]:
			animated_sprite.animation_finished.connect(_on_anim_finished.bind(state), CONNECT_ONE_SHOT)
		if state in [State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE]:
			skill_playing = true
		if state == State.DAMAGE:
			skill_playing = false
		if state in [State.ATTACK_1, State.ATTACK_2]:
			combo_timer = ATTACK_COMBO_WINDOW

func _on_anim_finished(_state: State) -> void:
	# Combo chain check
	if _state == State.ATTACK_1 and combo_step >= 2:
		_change_state(State.ATTACK_2)
		return
	elif _state == State.ATTACK_2 and combo_step >= 3:
		_change_state(State.ATTACK_3)
		return
	elif _state == State.ATTACK_3:
		combo_step = 0
		_change_state(State.IDLE)
		return
	elif _state in [State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE]:
		skill_playing = false
		current_skill_data = null
		_change_state(State.IDLE)
		return
	elif _state == State.JUMP_ATTACK:
		_change_state(State.JUMP if is_jumping else State.IDLE)
		return
	elif _state == State.DAMAGE:
		_change_state(State.JUMP if is_jumping else State.IDLE)

# Damage feedback
func _on_damage_taken(amount: float, _source) -> void:
	var pos := global_position + Vector2(0, -80)
	FloatingText.show_at(pos, int(amount), false, self)


# Level up auto-save
func _on_level_up(new_level: int) -> void:
	var data := SaveData.new()
	data.current_level = new_level
	data.hp = int(stats.hp)
	data.mp = int(stats.mp)

	SaveManager.instance.save(data)

	var scene: Node = Engine.get_main_loop().current_scene if Engine.get_main_loop() else null
	if scene:
		SaveIndicator.show_save(scene)


# Frame sync (dual-layer rendering)
func _on_animated_frame_changed() -> void:
	var anim_name := animated_sprite.animation
	var local_frame := animated_sprite.frame
	var start_frame: int = anim_start_frames.get(anim_name, 0)
	var actual_idx := start_frame + local_frame

	if anim_name in attack_frame_config:
		var frame_range: Array = attack_frame_config[anim_name]
		var active: bool = local_frame >= frame_range[0] and local_frame <= frame_range[1]
		attack_hit_box.monitoring = active
		var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
		attack_hit_box.position = Vector2(HITBOX_OFFSET.x * facing_sign, HITBOX_OFFSET.y)
	else:
		attack_hit_box.monitoring = false

	# Update body Sprite2D
	if body_texture_cache.has(actual_idx):
		body_sprite.texture = body_texture_cache[actual_idx]
		body_sprite.centered = true

	# Update coat Sprite2D (only show on Stay animation)
	if anim_name == "Stay" and coat_texture_cache.has(actual_idx) \
			and actual_idx < coat_coords.size() and actual_idx < body_coords.size():
		var c: Dictionary = coat_coords[actual_idx]
		var b: Dictionary = body_coords[actual_idx]

		coat_sprite.texture = coat_texture_cache[actual_idx]
		coat_sprite.centered = true

		var offset_x: float = (float(c.x) - float(b.x)) - float(b.w) / 2.0
		var offset_y: float = (float(c.y) - float(b.y)) - float(b.h) / 2.0
		coat_sprite.position = Vector2(offset_x if facing_right else -offset_x, offset_y)
	else:
		# Non-Stay or missing frame -> hide coat
		coat_sprite.texture = null
		coat_sprite.position = Vector2.ZERO


# Double-tap direction detection
func _get_just_pressed_dir() -> Vector2:
	## Return just-pressed direction, priority left > right > up > down
	if Input.is_action_just_pressed("left"):
		return Vector2.LEFT
	if Input.is_action_just_pressed("right"):
		return Vector2.RIGHT
	if Input.is_action_just_pressed("up"):
		return Vector2.UP
	if Input.is_action_just_pressed("down"):
		return Vector2.DOWN
	return Vector2.ZERO

# Coord loading
func _load_coords() -> void:
	# Body coords
	var file := FileAccess.open("res://assets/static/dnf/swordman/data/body_coords.json", FileAccess.READ)
	if file:
		var json := JSON.new()
		var err := json.parse(file.get_as_text())
		if err == OK:
			var data: Dictionary = json.data
			body_coords.assign(data["frames"] as Array)
		else:
			push_error("瑙ｆ瀽 body_coords.json 澶辫触: ", json.get_error_message())
	else:
		push_error("鏃犳硶鎵撳紑 body_coords.json")

	# Coat coords
	file = FileAccess.open(COAT_COORDS_PATH, FileAccess.READ)
	if file:
		var json := JSON.new()
		var err := json.parse(file.get_as_text())
		if err == OK:
			var data: Dictionary = json.data
			coat_coords.assign(data["frames"] as Array)
		else:
			push_error("瑙ｆ瀽 coat/coords.json 澶辫触: ", json.get_error_message())
	else:
		push_error("鏃犳硶鎵撳紑 coat/coords.json")


# Attack frame config loading
func _load_attack_frame_config() -> void:
	var file := FileAccess.open(ATTACK_FRAME_CONFIG_PATH, FileAccess.READ)
	if not file:
		push_error("鏃犳硶璇诲彇鏀诲嚮甯ч厤缃? " + ATTACK_FRAME_CONFIG_PATH)
		return

	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	if err == OK:
		attack_frame_config = json.data
	else:
		push_error("瑙ｆ瀽鏀诲嚮甯ч厤缃け璐? ", json.get_error_message())


# Coat texture preload (Stay frames 90~95)
func _load_coat_textures() -> void:
	for i in range(90, 96):  # 0090~0095.png
		var path := COAT_FRAMES_DIR.path_join("%04d.png" % i)
		var tex: Texture2D = load(path) as Texture2D
		if tex:
			coat_texture_cache[i] = tex
		# missing frame -> transparent coat


# SpriteFrames building
func _build_sprite_frames() -> void:
	var json_path: String = "res://assets/static/dnf/swordman/data/anim_clips.json"
	var file := FileAccess.open(json_path, FileAccess.READ)
	if not file:
		push_error("鏃犳硶璇诲彇鍔ㄧ敾閰嶇疆: " + json_path)
		return

	var json_text := file.get_as_text()
	var json := JSON.new()
	var parse_err := json.parse(json_text)
	if parse_err != OK:
		push_error("瑙ｆ瀽 anim_clips.json 澶辫触: " + json.get_error_message())
		return

	var clips: Dictionary = json.data
	var sf := SpriteFrames.new()

	for anim_name: String in clips.keys():
		var clip: Dictionary = clips[anim_name]
		var dir_path: String = "res://assets/static/dnf/swordman/animation/" + clip["dir"]
		var fps: float = clip.get("fps", 8.0)
		var loop: bool = clip.get("loop", false)
		var start_frame: int = clip.get("start", 0)
		var frame_count: int = clip.get("count", 0)

		anim_start_frames[anim_name] = start_frame

		var dir := DirAccess.open(dir_path)
		if not dir:
			push_warning("动画目录不存在: " + dir_path)
			continue

		var png_files: Array[String] = []
		dir.list_dir_begin()
		var f_name := dir.get_next()
		while f_name != "":
			if f_name.ends_with(".png"):
				png_files.append(f_name)
			f_name = dir.get_next()
		dir.list_dir_end()
		png_files.sort()

		if png_files.is_empty():
			push_warning("鐩綍鏃?PNG 鏂囦欢: " + dir_path)
			continue

		var loaded_count: int = 0
		for png_name in png_files:
			var frame_num := int(png_name.get_basename())
			if frame_num >= start_frame and frame_num < start_frame + frame_count:
				var tex_path: String = dir_path.path_join(png_name)
				var tex: Texture2D = load(tex_path) as Texture2D
				if tex:
					if loaded_count == 0:
						sf.add_animation(anim_name)
						sf.set_animation_speed(anim_name, fps)
						sf.set_animation_loop(anim_name, loop)
					sf.add_frame(anim_name, tex)
					body_texture_cache[frame_num] = tex
					loaded_count += 1

		if loaded_count == 0:
			push_warning("鍔ㄧ敾 %s: 鏈姞杞藉埌浠讳綍甯?(start=%d, count=%d)" % [anim_name, start_frame, frame_count])

	animated_sprite.sprite_frames = sf
	animated_sprite.animation = "Stay"
	animated_sprite.play()
