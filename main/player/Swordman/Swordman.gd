extends PlayerCharacter

# 鈹€鈹€ 淇″彿 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
signal run_started()
signal run_stopped()

# 鈹€鈹€ 鐘舵€佹灇涓?鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
enum State {
	IDLE,
	MOVE,
	DASH,
	ATTACK_1,
	ATTACK_2,
	ATTACK_3,
	JUMP,
	JUMP_ATTACK,
	SKILL_1,       # 拔刀斩
	SKILL_2,       # 暴风式
	DAMAGE,
	DOWN,
	SKILL_ACTIVE,  # 閫氱敤鎶€鑳介噴鏀撅紙N 鎶€鑳界郴缁燂級
	DEAD,          # 姝讳骸
}

# ── 配置参数 ──
@onready var SPEED: float = stats.move_speed
const DASH_SPEED: float = 600.0
const JUMP_HEIGHT: float = 80.0
const JUMP_DURATION: float = 0.6
const ATTACK_COMBO_WINDOW: float = 0.3  # 杩炲嚮杈撳叆绐楀彛(绉?

# 璺戞鍙傛暟
const DOUBLE_TAP_WINDOW: float = 0.25   # 鍙屽嚮妫€娴嬬獥鍙?绉?
const RUN_SPEED_MULTIPLIER: float = 1.6 # 璺戞閫熷害鍊嶇巼
const RUN_STOP_DELAY: float = 0.1       # 鏉惧紑鏂瑰悜鍚庡仠姝㈣窇姝ュ欢杩?绉?

# 鈹€鈹€ 鑺傜偣寮曠敤 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var body_sprite: Sprite2D = $AnimatedSprite2D/BodySprite
@onready var coat_sprite: Sprite2D = $AnimatedSprite2D/CoatSprite
@onready var shadow: Sprite2D = $Shadow
@onready var attack_hit_box: Area2D = $AttackHitBox
@onready var hurt_box: HurtBox = $HurtBox

# 鈹€鈹€ 鐘舵€佸彉閲?鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
var current_state: State = State.IDLE
var previous_state: State = State.IDLE
# 鏀诲嚮杩炲嚮
var combo_step: int = 0           # 0=鏃? 1=Attack1, 2=Attack2, 3=Attack3
var combo_timer: float = 0.0

# 璺宠穬 (2.5D Z杞?
var jump_z: float = 0.0
var jump_velocity: float = 0.0
var jump_gravity: float = 0.0
var is_jumping: bool = false

# 技能
var skill_playing: bool = false
var equipped_skills: Array[SkillData] = []  # 6 槽位 (ASDFGH)
var current_skill_data: SkillData = null    # 当前正在释放的技能数据
# 跑步
var running: bool = false
var last_dir_press_time: float = 0.0   # 上次方向键按下时间(秒)
var last_dir_pressed: Vector2 = Vector2.ZERO  # 上次按下的方向
var running_stop_timer: float = 0.0    # 松开方向后的停止计时

# 鍙楀嚮
var hit_timer: float = 0.0

# 姝讳骸
var death_timer: float = 0.0
var death_overlay: CanvasLayer = null
const DEATH_WAIT_TIME: float = 3.0

# 帧动画
var anim_fps: float = 8.0
var anim_timer: float = 0.0
var anim_frame: int = 0
var anim_frames_count: int = 1
var animation_locked: bool = false

# 鍙屽眰娓叉煋锛圫prite2D 甯у悓姝ワ級
var body_coords: Array[Dictionary] = []
var coat_coords: Array[Dictionary] = []
var body_texture_cache: Dictionary = {}  # int actual_idx 鈫?Texture2D
var coat_texture_cache: Dictionary = {}  # int actual_idx 鈫?Texture2D
var anim_start_frames: Dictionary = {}   # String anim_name 鈫?int start_frame
const COAT_FRAMES_DIR: String = "res://assets/static/dnf/swordman/equipment/coat/frames/"
const COAT_COORDS_PATH: String = "res://assets/static/dnf/swordman/equipment/coat/coords.json"

# 鈹€鈹€ 鏀诲嚮 HitBox 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
var attack_frame_config: Dictionary = {}          # 鏀诲嚮甯ф縺娲婚厤缃?(JSON)
const ATTACK_FRAME_CONFIG_PATH: String = "res://config/swordman_attack_frames.json"
const HITBOX_OFFSET: Vector2 = Vector2(45, -30)   # 姝﹀櫒鍓嶆柟鍋忕Щ

# 鈹€鈹€ 鐢熷懡鍛ㄦ湡 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _ready() -> void:
	_load_coords()
	_load_coat_textures()
	_build_sprite_frames()
	_load_attack_frame_config()
	animated_sprite.frame_changed.connect(_on_animated_frame_changed)
	_change_state(State.IDLE)
	_on_animated_frame_changed()  # 鍒濆甯у悓姝?	shadow.scale = Vector2(0.6, 0.3)
	shadow.modulate = Color(0, 0, 0, 0.3)
	# 鍙楀嚮寮瑰嚭浼ゅ鏁板瓧
	damage_taken.connect(_on_damage_taken)

	# 姝讳骸澶勭悊
	died.connect(_on_died)

	# 鍒濆鍖栨妧鑳界郴缁?
	if not SkillManager.instance:
		SkillManager._initialize()
	equipped_skills.resize(6)

	# 升级时自动存档
	level_up.connect(_on_level_up)

func _process(delta: float) -> void:
	# 跑步停止计时（独立于状态运行，保证在任何状态下都能停止跑步）
	if running:
		var dir := Input.get_vector("left", "right", "up", "down")
		if dir.length() <= 0.1:
			running_stop_timer += delta
			if running_stop_timer >= RUN_STOP_DELAY:
				running = false
				run_stopped.emit()
				if current_state == State.MOVE:
					_change_state(State.IDLE)
		else:
			running_stop_timer = 0.0

	# 鏇存柊鎶€鑳藉喎鍗?
	if SkillManager.instance:
		SkillManager.instance._update(delta)

	# 璺宠穬Z杞磋瑙夋洿鏂?
	if is_jumping:
		jump_velocity += jump_gravity * delta
		jump_z += jump_velocity * delta
		if jump_z <= 0:
			jump_z = 0
			is_jumping = false
		animated_sprite.position.y = -jump_z

	# 杩炲嚮绐楀彛璁℃椂
	if combo_timer > 0:
		combo_timer -= delta

	# 鍙楀嚮璁℃椂
	if current_state == State.DAMAGE:
		hit_timer -= delta
		if hit_timer <= 0:
			_change_state(State.JUMP if is_jumping else State.IDLE)
		return

	# 鎶€鑳芥挱鏀句腑锛岀姝㈡墦鏂?
	if skill_playing:
		if !animated_sprite.is_playing():
			skill_playing = false
			current_skill_data = null
			_change_state(State.IDLE)
		return

	# 鏀诲嚮鐘舵€佽嚜鍔ㄧ粨鏉?
	if current_state in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3]:
		if !animated_sprite.is_playing():
			combo_step = 0
			_change_state(State.IDLE)
		return

	if current_state == State.JUMP_ATTACK:
		if !animated_sprite.is_playing():
			_change_state(State.JUMP if is_jumping else State.IDLE)
		return

	# 鍐插埡鐘舵€佽嚜鍔ㄧ粨鏉?
	if current_state == State.DASH:
		if !animated_sprite.is_playing():
			_change_state(State.IDLE)
		return

	# SKILL_ACTIVE 鏃犲姩鐢绘椂鐨勮嚜鍔ㄦ竻鐞?
	if current_state == State.SKILL_ACTIVE and !skill_playing:
		_change_state(State.IDLE)
		return

	# 姝讳骸璁℃椂
	if current_state == State.DEAD:
		death_timer -= delta
		if death_timer <= 0:
			_on_death_timer_end()
		return

	# 杈撳叆澶勭悊锛堜粎鍦ㄩ潪鏀诲嚮/闈炴妧鑳?闈炲啿鍒?闈炴浜＄姸鎬佷笅锛?
	if current_state not in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3, State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE, State.DASH, State.DEAD]:
		_handle_input()

func _handle_input() -> void:
	# 鈹€鈹€ 鏀诲嚮杩炲嚮 (J) 鈹€鈹€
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
			pass # 绗?娈典笉鍙户缁繛鍑?		return

	# 鈹€鈹€ 璺宠穬 (K) 鈹€鈹€
	if Input.is_action_just_pressed("jump") and not is_jumping:
		_start_jump()
		return

	# 鈹€鈹€ N 鎶€鑳介噴鏀?(A/S/D/F/G/H 鈫?skill1~6) 鈹€鈹€
	var skill_actions := ["skill1", "skill2", "skill3", "skill4", "skill5", "skill6"]
	for i in range(6):
		if Input.is_action_just_pressed(skill_actions[i]):
			_try_use_skill(i)
			return

	# 鈹€鈹€ 鍐插埡 (Space) 鈹€鈹€
	if Input.is_action_just_pressed("dash") and current_state in [State.IDLE, State.MOVE]:
		_change_state(State.DASH)
		return

	# ── 移动 ──
	if current_state in [State.IDLE, State.MOVE]:
		# 双击方向检测（跑步触发）
		if not running:
			var just_pressed_dir := _get_just_pressed_dir()
			if just_pressed_dir != Vector2.ZERO:
				var now := Time.get_ticks_msec() / 1000.0
				if just_pressed_dir == last_dir_pressed and (now - last_dir_press_time) <= DOUBLE_TAP_WINDOW:
					running = true
					running_stop_timer = 0.0
					run_started.emit()
					# 如果已在 MOVE 状态，刷新动画为 Dash
					if current_state == State.MOVE:
						_play_animation(current_state)
				last_dir_press_time = now
				last_dir_pressed = just_pressed_dir

		var dir := Input.get_vector("left", "right", "up", "down")
		if dir.length() > 0.1:
			var current_speed: float = SPEED * (RUN_SPEED_MULTIPLIER if running else 1.0)
			velocity = dir * current_speed
			facing_right = dir.x >= 0
			animated_sprite.flip_h = not facing_right
			if current_state != State.MOVE:
				_change_state(State.MOVE)
		else:
			if current_state != State.IDLE:
				_change_state(State.IDLE)
		move_and_slide()


# ── 技能释放 ──────────────────────────────────────────────────
func _try_use_skill(slot: int) -> void:
	## 尝试释放指定槽位的技能
	if slot < 0 or slot >= equipped_skills.size():
		return
	var skill: SkillData = equipped_skills[slot]
	if not skill:
		return
	if current_state not in [State.IDLE, State.MOVE]:
		return

	# MP 妫€鏌?
	if stats.mp < skill.mp_cost:
		return

	# 鍐峰嵈妫€鏌ワ紙浣跨敤 SkillManager锛?
	if SkillManager.instance and SkillManager.instance.is_on_cooldown(skill.skill_id):
		return

	# 娑堣€?MP
	var old_mp := stats.mp
	stats.mp -= skill.mp_cost
	mp_changed.emit(old_mp, stats.mp, stats.mp_max)

	# 寮€濮嬪喎鍗?
	if SkillManager.instance:
		SkillManager.instance.start_cooldown(skill.skill_id, skill.cooldown)

	# 淇濆瓨鎶€鑳芥暟鎹苟杩涘叆閲婃斁鐘舵€?	current_skill_data = skill
	skill_playing = true
	_change_state(State.SKILL_ACTIVE)
	skill_used.emit(skill.skill_id)


# 鈹€鈹€ 璺宠穬 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _start_jump() -> void:
	is_jumping = true
	jump_z = 0.0
	jump_velocity = JUMP_HEIGHT * 2.0 / JUMP_DURATION
	jump_gravity = -jump_velocity * 2.0 / JUMP_DURATION
	_change_state(State.JUMP)

# 鈹€鈹€ 鐘舵€佸垏鎹?鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _change_state(new_state: State) -> void:
	if current_state == new_state and new_state not in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3]:
		return
	# 绂诲紑 DAMAGE 鐘舵€佹椂鎭㈠ modulate 鍜?monitoring
	if current_state == State.DAMAGE:
		_cleanup_damage_state()
	previous_state = current_state
	current_state = new_state
	_play_animation(new_state)
	# 鐘舵€佸垏鎹㈡椂瑙﹀彂瀵瑰簲闊虫晥
	_play_state_sfx(new_state)


## 鏍规嵁鐘舵€佽繑鍥炲搴旂殑 audio_map 鍔ㄤ綔鍚嶏紝鏃犻煶鏁堝垯杩斿洖绌哄瓧绗︿覆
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


## 鎾斁褰撳墠鐘舵€佸搴旂殑闊虫晥
func _play_state_sfx(state: State) -> void:
	var action := _state_to_audio_action(state)
	if action.is_empty():
		return
	if AudioManager.instance:
		AudioManager.instance.play_sfx_for_action(action)

# 鈹€鈹€ 鍙楀嚮澶勭悊 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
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
	## 鍙楀嚮闂儊 + 鐭殏鏃犳晫
	hurt_box.monitoring = false
	var tween := create_tween().set_loops(3)
	tween.tween_property(animated_sprite, "modulate", Color.RED, stats.hit_stun_duration / 6)
	tween.tween_property(animated_sprite, "modulate", Color.WHITE, stats.hit_stun_duration / 6)
	tween.finished.connect(_on_hurt_effects_end.bind(), CONNECT_ONE_SHOT)

func _on_hurt_effects_end() -> void:
	animated_sprite.modulate = Color.WHITE
	hurt_box.monitoring = true

func _cleanup_damage_state() -> void:
	## 绂诲紑 DAMAGE 鐘舵€佹椂鎭㈠ modulate 鍜?monitoring
	animated_sprite.modulate = Color.WHITE
	hurt_box.monitoring = true


# 鈹€鈹€ 姝讳骸 / 閲嶇敓 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _on_died() -> void:
	## 尝试释放指定槽位的技能
	if current_state == State.DEAD:
		return
	_change_state(State.DEAD)
	# 鍋滄绉诲姩 & 绂佺敤 HurtBox
	velocity = Vector2.ZERO
	hurt_box.monitoring = false
	# 鏄剧ず姝讳骸瑕嗙洊灞?	_show_death_overlay()
	death_timer = DEATH_WAIT_TIME


func _show_death_overlay() -> void:
	## 尝试释放指定槽位的技能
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
	## 尝试释放指定槽位的技能
	if death_overlay:
		death_overlay.queue_free()
		death_overlay = null

	if SaveManager.instance and SaveManager.instance.has_save():
		_respawn_from_save()
	else:
		_return_to_main_menu()


func _respawn_from_save() -> void:
	## 尝试释放指定槽位的技能
	var data: SaveData = SaveManager.instance.load_save()
	if data:
		var old_hp := stats.hp
		var old_mp := stats.mp
		stats.hp = data.hp
		stats.mp = data.mp
		hp_changed.emit(old_hp, stats.hp, stats.hp_max)
		mp_changed.emit(old_mp, stats.mp, stats.mp_max)

	# 閲嶇疆浣嶇疆鍒板嚭鐢熺偣
	global_position = Vector2(960, 500)
	velocity = Vector2.ZERO

	# 閲嶇疆璺宠穬鐘舵€?	is_jumping = false
	jump_z = 0.0

	# 鎭㈠纰版挒涓庣姸鎬?	hurt_box.monitoring = true
	animated_sprite.modulate = Color.WHITE
	_change_state(State.IDLE)


func _return_to_main_menu() -> void:
	## 尝试释放指定槽位的技能
	get_tree().change_scene_to_file("res://main/scene/main.tscn")


# 鈹€鈹€ 鍔ㄧ敾鎾斁 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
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
		# 杩涘叆鏀诲嚮鐘舵€佹椂閲嶇疆 HitBox 鍛戒腑璁板綍
		if state in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3]:
			attack_hit_box.reset_hits()
		# 非循环动画播放完后停在最后一帧
		if state in [State.ATTACK_1, State.ATTACK_2, State.ATTACK_3, State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE, State.DAMAGE, State.DOWN, State.DEAD]:
			animated_sprite.animation_finished.connect(_on_anim_finished.bind(state), CONNECT_ONE_SHOT)
		if state in [State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE]:
			skill_playing = true
		if state == State.DAMAGE:
			skill_playing = false
		if state in [State.ATTACK_1, State.ATTACK_2]:
			combo_timer = ATTACK_COMBO_WINDOW

func _on_anim_finished(_state: State) -> void:
	# 鏀诲嚮杩炲嚮妫€娴?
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

# 鈹€鈹€ 鍙楀嚮鍙嶉 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _on_damage_taken(amount: float, _source) -> void:
	var pos := global_position + Vector2(0, -80)  # 澶撮《涓婃柟
	FloatingText.show_at(pos, int(amount), false, self)


# 鈹€鈹€ 鍗囩骇鑷姩瀛樻。 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _on_level_up(new_level: int) -> void:
	var data := SaveData.new()
	data.current_level = new_level
	data.hp = int(stats.hp)
	data.mp = int(stats.mp)

	SaveManager.instance.save(data)

	var scene: Node = Engine.get_main_loop().current_scene if Engine.get_main_loop() else null
	if scene:
		SaveIndicator.show_save(scene)


# 鈹€鈹€ 甯у悓姝ュ鐞嗭紙鍙屽眰娓叉煋锛夆攢鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _on_animated_frame_changed() -> void:
	var anim_name := animated_sprite.animation
	var local_frame := animated_sprite.frame
	var start_frame: int = anim_start_frames.get(anim_name, 0)
	var actual_idx := start_frame + local_frame

	# ── 攻击 HitBox 激活控制 ──
	if anim_name in attack_frame_config:
		var frame_range: Array = attack_frame_config[anim_name]
		var active: bool = local_frame >= frame_range[0] and local_frame <= frame_range[1]
		attack_hit_box.monitoring = active
		# HitBox 定位到武器前方（根据朝向翻转）
		var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
		attack_hit_box.position = Vector2(HITBOX_OFFSET.x * facing_sign, HITBOX_OFFSET.y)
	else:
		attack_hit_box.monitoring = false

	# 鈹€鈹€ 鏇存柊韬綋 Sprite2D 鈹€鈹€
	if body_texture_cache.has(actual_idx):
		body_sprite.texture = body_texture_cache[actual_idx]
		body_sprite.centered = true

	# 鈹€鈹€ 鏇存柊涓婅。 Sprite2D锛堜粎 Stay 鍔ㄧ敾鏄剧ず涓婅。锛夆攢鈹€
	if anim_name == "Stay" and coat_texture_cache.has(actual_idx) \
			and actual_idx < coat_coords.size() and actual_idx < body_coords.size():
		var c: Dictionary = coat_coords[actual_idx]
		var b: Dictionary = body_coords[actual_idx]

		coat_sprite.texture = coat_texture_cache[actual_idx]
		coat_sprite.centered = false

		# 鍋忕Щ鍏紡: offset = (coat.x - body.x) - body.w/2
		var offset_x: float = (float(c.x) - float(b.x)) - float(b.w) / 2.0
		var offset_y: float = (float(c.y) - float(b.y)) - float(b.h) / 2.0
		coat_sprite.position = Vector2(offset_x, offset_y)
	else:
		# 闈?Stay 鐘舵€佹垨缂哄抚 鈫?涓婅。閫忔槑
		coat_sprite.texture = null
		coat_sprite.position = Vector2.ZERO


# 鈹€鈹€ 鍙屽嚮鏂瑰悜妫€娴?鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _get_just_pressed_dir() -> Vector2:
	## 杩斿洖褰撳墠甯у垰鎸変笅鐨勬柟鍚戯紝浼樺厛 left > right > up > down
	if Input.is_action_just_pressed("left"):
		return Vector2.LEFT
	if Input.is_action_just_pressed("right"):
		return Vector2.RIGHT
	if Input.is_action_just_pressed("up"):
		return Vector2.UP
	if Input.is_action_just_pressed("down"):
		return Vector2.DOWN
	return Vector2.ZERO

# 鈹€鈹€ 鍧愭爣鍔犺浇 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _load_coords() -> void:
	# 韬綋鍧愭爣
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

	# 涓婅。鍧愭爣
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


# 鈹€鈹€ 鏀诲嚮甯ч厤缃姞杞?鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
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


# 鈹€鈹€ 涓婅。绾圭悊棰勫姞杞斤紙浠?Stay 甯?90~95锛夆攢鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
func _load_coat_textures() -> void:
	for i in range(90, 96):  # 0090~0095.png
		var path := COAT_FRAMES_DIR.path_join("%04d.png" % i)
		var tex: Texture2D = load(path) as Texture2D
		if tex:
			coat_texture_cache[i] = tex
		# 缂哄抚涓嶆姤閿?鈫?coat_sprite.texture = null 閫忔槑鏄剧ず


# 鈹€鈹€ SpriteFrames 鏋勫缓 鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€鈹€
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

		# 加载目录下所有 PNG 帧
		var dir := DirAccess.open(dir_path)
		if not dir:
			push_warning("动画目录不存在: " + dir_path)
			continue

		# 读取并按文件名排序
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

		# 鎸夊抚鍙疯繃婊わ細浠庢枃浠跺悕涓彁鍙栨暟瀛楋紝鍖归厤 [start_frame, start_frame + count)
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
