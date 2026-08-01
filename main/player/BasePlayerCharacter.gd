@tool
class_name BasePlayerCharacter extends PlayerCharacter

# Signals
signal run_started()
signal run_stopped()

# State enum (includes ATTACK_4 for 4-hit combo subclasses)
enum State {
	IDLE,
	MOVE,
	DASH,
	ATTACK_1,
	ATTACK_2,
	ATTACK_3,
	ATTACK_4,
	JUMP,
	JUMP_ATTACK,
	SKILL_1,
	SKILL_2,
	DAMAGE,
	DOWN,
	SKILL_ACTIVE,
	DEAD,
}

# Config dictionary (subclass provides via _get_class_config())
var config: Dictionary = {}

# Config params (set by _apply_config())
var SPEED: float = 340.0
var DASH_SPEED: float = 620.0
var JUMP_HEIGHT: float = 85.0
var JUMP_DURATION: float = 0.55
var ATTACK_COMBO_WINDOW: float = 0.3

# Run params
var DOUBLE_TAP_WINDOW: float = 0.25
var RUN_SPEED_MULTIPLIER: float = 1.6
var RUN_STOP_DELAY: float = 0.1

# Asset path vars (set by _apply_config())
var ASSET_DIR: String = ""
var ANIM_DIR: String = ""
var DATA_DIR: String = ""
var ANIM_CLIPS_PATH: String = ""
var ATTACK_FRAME_CONFIG_PATH: String = ""
var STATS_PATH: String = ""
var HITBOX_OFFSET: Vector2 = Vector2(40, -30)
var HITBOX_SIZE: Vector2 = Vector2(55, 38)
var COLLISION_SIZE: Vector2 = Vector2(28, 64)
var ANIM_SPRITE_OFFSET: Vector2 = Vector2(0, -40)

# Node references
var animated_sprite: AnimatedSprite2D
var shadow: Sprite2D
var attack_hit_box: Area2D
var hurt_box: HurtBox

# State variables
var current_state: State = State.IDLE
var previous_state: State = State.IDLE

# Combo
var combo_step: int = 0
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
var DEATH_WAIT_TIME: float = 3.0

# Frame animation
var anim_fps: float = 8.0
var anim_timer: float = 0.0
var anim_frame: int = 0
var anim_frames_count: int = 1
var animation_locked: bool = false

# Editor animation preview state
var _editor_anim_name: String = "Stay"
var _editor_anim_frame: int = 0
var _editor_anim_timer: float = 0.0

# Body frame data
var body_texture_cache: Dictionary = {}
var body_coords: Array[Dictionary] = []
var anim_start_frames: Dictionary = {}

# Equipment system (data-driven, optional)
var _equip_layer_coords: Dictionary = {}     # { part_name: { layer_id: [{x,y,w,h}] } }
var _equip_layer_textures: Dictionary = {}   # { part_name: { layer_id: {idx: tex} } }
var _equip_layer_sprites: Dictionary = {}    # { part_name: { layer_id: Sprite2D } }
var _use_equip: bool = false
var _equipment_config: Dictionary = {}

# 部位渲染顺序（从后到前）。config equipment 键顺序可能被工具/编辑器重写，
# 渲染顺序硬编码在此，不依赖 config 键顺序。
const EQUIP_RENDER_ORDER := [
	"growtype", "skin", "pants", "shoes", "coat", "hair", "cap", "belt", "neck", "face", "weapon",
]


# 运行时装备层异步加载标志
var _equip_loading: bool = false

# Attack frame config
var attack_frame_config: Dictionary = {}

# Nested config (from CharacterConfig JSON)
var _state_animations: Dictionary = {}
var _state_audio: Dictionary = {}
var _shadow_scale: Vector2 = Vector2(0.55, 0.25)
var _shadow_modulate: Color = Color(0, 0, 0, 0.3)

# Inline animation data (from class JSON config, e.g. GhostKnight_male.json)
var _anim_clips_data: Dictionary = {}
var _attack_frames_data: Dictionary = {}
var _body_coords_data: Array = []
var _hitbox_frames_data: Dictionary = {}
var body_dir: String = ""

# 默认动画（取 state_animations.IDLE，缺省 Stay）+ 编辑器/运行时需加载的帧集合
var _default_anim: String = "Stay"
var _frames_to_load: Dictionary = {}

# 打包 atlas 路径约定（源散图 assets/dnf/ → 打包产物 assets/packed/）
const PACKED_PREFIX := "res://assets/packed/"
const SOURCE_PREFIX := "res://assets/dnf/"

# 是否启用视口边界 clamp（SeriasRoom 等场景可禁用，用物理墙壁替代）
var _use_viewport_clamp: bool = true

# ============================================================================
# Config helpers (overridden by subclass)
# ============================================================================

## Subclass must override to provide character-specific settings.
## Returns a Dictionary with keys:
##   asset_dir, stats_path, attack_frame_config_path, hitbox_offset,
##   hitbox_size, collision_size, speed, dash_speed, jump_height,
##   jump_duration, attack_combo_window, combo_count (2/3/4)
## Optional keys: run_speed_multiplier (default 1.6),
##   animated_sprite_offset (default Vector2(0, -40)),
##   character_id (default "")
func _get_class_config() -> Dictionary:
	push_error("Subclass must implement _get_class_config()")
	return {}

## Apply config from _get_class_config() into member variables.
func _apply_config() -> void:
	config = _get_class_config()

	# 平铺字段（来自 _get_class_config() 或 CharacterConfig.to_flat()）
	ASSET_DIR = config.get("asset_dir", "")
	ANIM_DIR = config.get("anim_dir", ASSET_DIR + "animation/")
	ANIM_CLIPS_PATH = config.get("anim_clips_path", ASSET_DIR + "anim_clips.json")
	ATTACK_FRAME_CONFIG_PATH = config.get("attack_frame_config_path", "")
	STATS_PATH = config.get("stats_path", "")
	HITBOX_OFFSET = config.get("hitbox_offset", Vector2(40, -30))
	HITBOX_SIZE = config.get("hitbox_size", Vector2(55, 38))
	COLLISION_SIZE = config.get("collision_size", Vector2(28, 64))
	SPEED = config.get("speed", 340.0)
	DASH_SPEED = config.get("dash_speed", 620.0)
	JUMP_HEIGHT = config.get("jump_height", 85.0)
	JUMP_DURATION = config.get("jump_duration", 0.55)
	ATTACK_COMBO_WINDOW = config.get("attack_combo_window", 0.3)
	RUN_SPEED_MULTIPLIER = config.get("run_speed_multiplier", 1.6)
	ANIM_SPRITE_OFFSET = config.get("animated_sprite_offset", Vector2(0, -40))
	character_id = config.get("character_id", "")
	DOUBLE_TAP_WINDOW = config.get("double_tap_window", 0.25)
	RUN_STOP_DELAY = config.get("run_stop_delay", 0.1)
	DEATH_WAIT_TIME = config.get("death_wait_time", 3.0)

	# 嵌套配置（以 _ 前缀存储，供 _play_animation / coat 等使用）
	_state_animations = config.get("_state_animations", {})
	_state_audio = config.get("_state_audio", {})
	_use_equip = config.get("_use_equip", false)
	_equipment_config = config.get("_equipment", {})

	# 视觉参数
	_shadow_scale = config.get("shadow_scale", Vector2(0.55, 0.25))
	_shadow_modulate = config.get("shadow_modulate", Color(0, 0, 0, 0.3))

	# 内联动画数据
	body_dir = config.get("body_dir", "")
	_anim_clips_data = config.get("_anim_clips_data", {})
	_attack_frames_data = config.get("_attack_frames_data", {})
	_body_coords_data = config.get("_body_coords_data", [])
	_hitbox_frames_data = config.get("_hitbox_frames_data", {})

	# 默认动画；编辑器只加载其帧（预览），运行时加载所有动画用到的帧
	_default_anim = _state_animations.get("IDLE", "Stay")
	_frames_to_load = _collect_frames_for_anim(_default_anim) if Engine.is_editor_hint() else _collect_used_frame_indices()
	log.info("BasePC 默认动画={} 需加载帧数={} editor={}", _default_anim, _frames_to_load.size(), Engine.is_editor_hint())

## Return max combo steps (2, 3, or 4).
func _get_max_combo() -> int:
	return config.get("combo_count", 3)

## Return all attack states for the current combo count.
func _get_attack_states() -> Array:
	var states: Array = []
	for i in range(_get_max_combo()):
		states.append(_state_for_step(i + 1))
	return states

## Map combo step (1-based) to State enum.
func _state_for_step(step: int) -> State:
	match step:
		1: return State.ATTACK_1
		2: return State.ATTACK_2
		3: return State.ATTACK_3
		4: return State.ATTACK_4
	return State.ATTACK_1

## Map State enum to combo step (1-based). Returns 0 if not an attack state.
func _get_step_for_state(state: State) -> int:
	match state:
		State.ATTACK_1: return 1
		State.ATTACK_2: return 2
		State.ATTACK_3: return 3
		State.ATTACK_4: return 4
		_:             return 0

# ============================================================================
# Lifecycle
# ============================================================================

func _ready() -> void:
	if Engine.is_editor_hint():
		print("========== BasePC._ready() EDITOR MODE ==========")
		print("  GhostKnight_male @tool 脚本已执行")
		_apply_config()
		_resolve_equipment_ids()
		print("  _apply_config done, body_dir=", body_dir)
		print("  _anim_clips_data keys=", _anim_clips_data.keys())
		_build_nodes()
		if not _body_coords_data.is_empty():
			body_coords.assign(_body_coords_data)
		_build_sprite_frames()
		print("  body_texture_cache size=", body_texture_cache.size())
		# load equipment textures & coords
		if _use_equip:
			_load_equipment_data()
		# hide AnimatedSprite2D (prevents double-render, body/equip rendered by Sprites)
		animated_sprite.visible = false
		# init editor animation state
		_editor_anim_name = _default_anim
		_editor_anim_frame = 0
		_editor_anim_timer = 0.0
		animated_sprite.animation = _default_anim
		animated_sprite.frame = 0
		animated_sprite.frame_changed.connect(_on_animated_frame_changed) # render initial frame
		_on_animated_frame_changed()
		return

	log.info("BasePC._ready() IN  name={} class={}", name, get_class())
	_apply_config()
	_resolve_equipment_ids()
	log.info("BasePC  ANIM_DIR={}  ANIM_CLIPS={}  STATS={}  ATK_CFG={}", ANIM_DIR, ANIM_CLIPS_PATH, STATS_PATH, ATTACK_FRAME_CONFIG_PATH)
	_build_nodes()
	if not stats:
		stats = load(STATS_PATH)
		log.info("BasePC  stats loaded: {}", stats)
	if stats:
		SPEED = stats.move_speed
	else:
		push_error("BasePC  stats 加载失败!")
	_build_sprite_frames()
	_load_attack_frame_config()
	# 运行时装备层分帧懒加载（body 先出，装备逐层补全，不堵主线程）
	if _use_equip:
		_start_equip_async_load()

	animated_sprite.frame_changed.connect(_on_animated_frame_changed)
	_change_state(State.IDLE)
	_on_animated_frame_changed()
	shadow.scale = _shadow_scale
	shadow.modulate = _shadow_modulate

	log.info("BasePC._ready() DONE  name={}", name)

	# Damage number popup
	damage_taken.connect(_on_damage_taken)

	# Death handling
	died.connect(_on_died)

	# Init skill system
	if not SkillManager.instance:
		SkillManager._initialize()
	equipped_skills.resize(6)

	level_up.connect(_on_level_up)


func _build_nodes() -> void:
	if has_node("AnimatedSprite2D"):
		animated_sprite = $AnimatedSprite2D
		shadow = $Shadow
		shadow.z_index = -10
		hurt_box = $HurtBox if has_node("HurtBox") else null
		attack_hit_box = $AttackHitBox if has_node("AttackHitBox") else null
		if not Engine.is_editor_hint():
			animated_sprite.visible = false
		# 动态创建装备节点（如场景已有同名节点则复用）
		if _use_equip:
			var equip_root: Node2D = $Equipment if has_node("Equipment") else null
			if not equip_root:
				equip_root = Node2D.new()
				equip_root.name = "Equipment"
				add_child(equip_root)
			for part_name: String in _equipment_config:
				var part_node_name := part_name.capitalize()
				var part_container: Node2D = equip_root.get_node_or_null(part_node_name) as Node2D
				if not part_container:
					part_container = Node2D.new()
					part_container.name = part_node_name
					equip_root.add_child(part_container)
				# 部位容器 z=0；渲染顺序由各层 sprite 的 z=layer_variation 全局决定
				part_container.z_index = 0
				var layer_keys: Array = _equipment_config[part_name].get("layers", {}).keys()
				var _layers_dict: Dictionary = _equipment_config[part_name].get("layers", {})
				# 按 layer_variation 优先级排序（低→高，低优先渲染在底层）
				var sorted_layers: Array = layer_keys.duplicate()
				sorted_layers.sort_custom(func(a: String, b: String) -> bool:
					var pa: int = _layers_dict.get(a, {}).get("layer_variation", 0) if typeof(_layers_dict.get(a)) == TYPE_DICTIONARY else 0
					var pb: int = _layers_dict.get(b, {}).get("layer_variation", 0) if typeof(_layers_dict.get(b)) == TYPE_DICTIONARY else 0
					return pa < pb
				)
				for i in sorted_layers.size():
					var layer_id: String = sorted_layers[i] as String
					var node_name: String = "Equip_%s" % part_node_name if i == 0 else "Equip_%s_%s" % [part_node_name, layer_id.to_upper()]
					var spr: Sprite2D = part_container.get_node_or_null(node_name) as Sprite2D
					if not is_instance_valid(spr):
						spr = Sprite2D.new()
						spr.name = node_name
						spr.centered = true
						part_container.add_child(spr)
					# 全局 z = layer_variation（DNF 全局优先级），所有部位统一排序
					var layer_var: int = _layers_dict.get(layer_id, {}).get("layer_variation", 0) if typeof(_layers_dict.get(layer_id)) == TYPE_DICTIONARY else 0
					spr.z_index = layer_var
					if not _equip_layer_sprites.has(part_name):
						_equip_layer_sprites[part_name] = {}
					_equip_layer_sprites[part_name][layer_id] = spr
				# 清理该部件容器中多余的精灵节点（旧图层残留）
				var valid_sprites: Array = []
				for layer_id: String in _equip_layer_sprites.get(part_name, {}):
					valid_sprites.append(_equip_layer_sprites[part_name][layer_id])
				for child in part_container.get_children():
					if child is Sprite2D and child not in valid_sprites:
						child.queue_free()
			# 确保部件容器顺序与配置一致（同 z 内后创建者在上）
			_reorder_equip_containers(equip_root)
			# 清理已从配置中移除的部件的残留精灵节点
			for child in equip_root.get_children():
				if not (child is Node2D): continue
				var child_name_lower: String = child.name.to_lower()
				if not _equipment_config.has(child_name_lower):
					for sprite in child.get_children():
						if sprite is Sprite2D:
							sprite.queue_free()
		return  # 场景已提供基础节点，跳过下方全构造

	# AnimatedSprite2D
	animated_sprite = AnimatedSprite2D.new()
	animated_sprite.centered = true
	animated_sprite.offset = ANIM_SPRITE_OFFSET
	animated_sprite.visible = false
	add_child(animated_sprite)

	# Equipment sprites (optional, skin included via skin.json)
	if _use_equip:
		var equip_root := Node2D.new()
		equip_root.name = "Equipment"
		add_child(equip_root)
		for part_name: String in _equipment_config:
			var part_node_name := part_name.capitalize()
			var part_container := Node2D.new()
			part_container.name = part_node_name
			equip_root.add_child(part_container)
			# 部位容器 z=0；渲染顺序由各层 sprite 的 z=layer_variation 全局决定
			part_container.z_index = 0
			var layer_keys: Array = _equipment_config[part_name].get("layers", {}).keys()
			var _layers_dict: Dictionary = _equipment_config[part_name].get("layers", {})
			var sorted_layers: Array = layer_keys.duplicate()
			sorted_layers.sort_custom(func(a: String, b: String) -> bool:
				var pa: int = _layers_dict.get(a, {}).get("layer_variation", 0) if typeof(_layers_dict.get(a)) == TYPE_DICTIONARY else 0
				var pb: int = _layers_dict.get(b, {}).get("layer_variation", 0) if typeof(_layers_dict.get(b)) == TYPE_DICTIONARY else 0
				return pa < pb
			)
			for i in sorted_layers.size():
				var layer_id: String = sorted_layers[i] as String
				var node_name: String = "Equip_%s" % part_node_name if i == 0 else "Equip_%s_%s" % [part_node_name, layer_id.to_upper()]
				var spr := Sprite2D.new()
				spr.name = node_name
				spr.centered = true
				part_container.add_child(spr)
				var layer_var: int = _layers_dict.get(layer_id, {}).get("layer_variation", 0) if typeof(_layers_dict.get(layer_id)) == TYPE_DICTIONARY else 0
				spr.z_index = layer_var
				if not _equip_layer_sprites.has(part_name):
					_equip_layer_sprites[part_name] = {}
				_equip_layer_sprites[part_name][layer_id] = spr

		# 确保部件容器顺序与渲染顺序一致（不依赖 config 键顺序）
		_reorder_equip_containers(equip_root)

	# Collision
	var collision := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = COLLISION_SIZE
	collision.shape = rect
	add_child(collision)

	# Attack HitBox
	attack_hit_box = Area2D.new()
	attack_hit_box.collision_layer = 4
	attack_hit_box.collision_mask = 64
	attack_hit_box.monitoring = false
	var hit_rect := RectangleShape2D.new()
	hit_rect.size = HITBOX_SIZE
	var hit_collision := CollisionShape2D.new()
	hit_collision.shape = hit_rect
	attack_hit_box.add_child(hit_collision)
	add_child(attack_hit_box)

	# Shadow
	shadow = Sprite2D.new()
	shadow.position = Vector2(0, 16)
	shadow.scale = Vector2(0.55, 0.25)
	shadow.modulate = Color(0, 0, 0, 0.25)
	shadow.z_index = -10
	add_child(shadow)

	# HurtBox
	hurt_box = HurtBox.new()
	hurt_box.collision_layer = 32
	hurt_box.collision_mask = 8
	if stats:
		hurt_box.owner_stats = stats
	var hurt_rect := RectangleShape2D.new()
	hurt_rect.size = COLLISION_SIZE
	var hurt_collision := CollisionShape2D.new()
	hurt_collision.shape = hurt_rect
	hurt_box.add_child(hurt_collision)
	add_child(hurt_box)






func set_active(active: bool) -> void:
	visible = active
	process_mode = PROCESS_MODE_INHERIT if active else PROCESS_MODE_DISABLED


# ============================================================================
# Editor hitbox visualization
# ============================================================================

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	if not attack_hit_box:
		return
	if not attack_hit_box.monitoring:
		return
	var pos := attack_hit_box.position
	var hit_collision := attack_hit_box.get_child(0) as CollisionShape2D
	if not hit_collision or not (hit_collision.shape is RectangleShape2D):
		return
	var size: Vector2 = hit_collision.shape.size
	var rect := Rect2(pos - size * 0.5, size)
	draw_rect(rect, Color(1, 0, 0, 0.25), true)
	draw_rect(rect, Color(1, 0, 0, 0.6), false, 1.0)


# ============================================================================
# Main loop
# ============================================================================

func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		_editor_animate(delta)
		return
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
	var attack_states := _get_attack_states()
	if current_state in attack_states:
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

	# Input: only in non-action states
	if current_state not in attack_states + [State.SKILL_1, State.SKILL_2, State.SKILL_ACTIVE, State.DASH, State.DEAD]:
		_handle_input()


# ============================================================================
# Editor animation (manual timer for @tool preview)
# ============================================================================

func _editor_animate(delta: float) -> void:
	# 隐藏 AnimatedSprite2D 自身，由 BodySprite + 各层 Sprite2D 显示
	animated_sprite.visible = false
	# 跟随用户在 AnimatedSprite2D inspector 中选择的动画
	var current_anim := animated_sprite.animation

	# 动画切换：按需加载新动画帧并重建 SpriteFrames
	if current_anim != _editor_anim_name:
		_editor_set_animation(current_anim)
		return

	var clip: Dictionary = _anim_clips_data.get(current_anim, {})
	if clip.is_empty():
		return
	var fps: float = clip.get("fps", 8.0)
	var frame_count: int = clip.get("count", 0)
	if frame_count <= 0:
		return

	_editor_anim_timer += delta
	var frame_duration: float = 1.0 / fps
	if _editor_anim_timer >= frame_duration:
		_editor_anim_timer -= frame_duration
		_editor_anim_frame = (_editor_anim_frame + 1) % frame_count
		animated_sprite.frame = _editor_anim_frame
		_on_animated_frame_changed()


func _editor_set_animation(anim_name: String) -> void:
	## 编辑器切换到指定动画：按需加载该动画帧并重建 SpriteFrames。
	if not _anim_clips_data.has(anim_name):
		return
	_editor_anim_name = anim_name
	_editor_anim_frame = 0
	_editor_anim_timer = 0.0
	_frames_to_load = _collect_frames_for_anim(anim_name)
	# 先重建 SpriteFrames / 刷新 body_texture_cache，再加载装备。
	# 否则 _load_equip_skin 会用上一个动画的缓存，切换后皮肤不显示。
	_build_sprite_frames_from_inline()
	if _use_equip:
		_load_equipment_data()
	animated_sprite.animation = anim_name
	animated_sprite.frame = 0
	_on_animated_frame_changed()


# ============================================================================
# Input handling
# ============================================================================

func _handle_input() -> void:
	# Attack combo (Z / J)
	if Input.is_action_just_pressed("attack"):
		if current_state in [State.IDLE, State.MOVE]:
			combo_step = 1
			_change_state(_state_for_step(1))
		elif current_state == State.JUMP and is_jumping:
			_change_state(State.JUMP_ATTACK)
		elif current_state in _get_attack_states() and combo_timer > 0 and combo_step < _get_max_combo():
			combo_step += 1
			_change_state(_state_for_step(combo_step))
		return

	# Jump (K / C)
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
			if dir.x != 0:
				facing_right = dir.x >= 0
			animated_sprite.flip_h = not facing_right
			_on_animated_frame_changed()  # 同步装备图层 flip_h/位置（含 skin 层），防止裸体闪现
			if current_state != State.MOVE:
				_change_state(State.MOVE)
		else:
			velocity = Vector2.ZERO
			if current_state != State.IDLE:
				_change_state(State.IDLE)
		move_and_slide()
		# Scene boundary (可在场景脚本中置 false 以使用自定义边界)
		if _use_viewport_clamp:
			var _vp := get_viewport_rect().size
			if _vp.x > 0 and _vp.y > 0:
				position = position.clamp(Vector2(40, 40), _vp - Vector2(40, 40))


# ============================================================================
# Skill cast
# ============================================================================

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


# ============================================================================
# Jump
# ============================================================================

func _start_jump() -> void:
	is_jumping = true
	jump_z = 0.0
	jump_velocity = JUMP_HEIGHT * 2.0 / JUMP_DURATION
	jump_gravity = -jump_velocity * 2.0 / JUMP_DURATION
	_change_state(State.JUMP)


# ============================================================================
# State switch
# ============================================================================

func _change_state(new_state: State) -> void:
	var attack_states := _get_attack_states()
	if current_state == new_state and new_state not in attack_states:
		return
	if current_state == State.DAMAGE:
		_cleanup_damage_state()
	previous_state = current_state
	current_state = new_state
	_play_animation(new_state)
	_play_state_sfx(new_state)


## Map state to audio action name
func _state_to_audio_action(state: State) -> String:
	match state:
		State.ATTACK_1:    return "Attack1"
		State.ATTACK_2:    return "Attack2"
		State.ATTACK_3:    return "Attack3"
		State.ATTACK_4:    return "Attack3"
		State.JUMP:        return "Jump"
		State.JUMP_ATTACK: return "JumpAttack"
		State.DAMAGE:      return "Hit"
		State.DASH:        return "Dash"
		_:
			# SKILL_1/SKILL_2 等自定义状态从配置读取
			var keys := State.keys()
			var idx := int(state)
			return _state_audio.get(keys[idx] if idx >= 0 and idx < keys.size() else "", "")


## Play current state SFX
func _play_state_sfx(state: State) -> void:
	var action := _state_to_audio_action(state)
	if action.is_empty():
		return
	if AudioManager.instance:
		AudioManager.instance.play_sfx_for_action(action)


# ============================================================================
# Damage handling
# ============================================================================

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
	if is_instance_valid(hurt_box):
		hurt_box.monitoring = false
	var tween := create_tween().set_loops(3)
	tween.tween_property(animated_sprite, "modulate", Color.RED, stats.hit_stun_duration / 6)
	tween.tween_property(animated_sprite, "modulate", Color.WHITE, stats.hit_stun_duration / 6)
	tween.finished.connect(_on_hurt_effects_end.bind(), CONNECT_ONE_SHOT)


func _on_hurt_effects_end() -> void:
	animated_sprite.modulate = Color.WHITE
	if is_instance_valid(hurt_box):
		hurt_box.monitoring = true


func _cleanup_damage_state() -> void:
	animated_sprite.modulate = Color.WHITE
	if is_instance_valid(hurt_box):
		hurt_box.monitoring = true


# ============================================================================
# Death / Respawn
# ============================================================================

func _on_died() -> void:
	if current_state == State.DEAD:
		return
	_change_state(State.DEAD)
	velocity = Vector2.ZERO
	if is_instance_valid(hurt_box):
		hurt_box.monitoring = false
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

	global_position = Vector2(960, 500)
	velocity = Vector2.ZERO

	is_jumping = false
	jump_z = 0.0

	if is_instance_valid(hurt_box):
		hurt_box.monitoring = true
	animated_sprite.modulate = Color.WHITE
	_change_state(State.IDLE)


func _return_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://main/scene/main.tscn")


# ============================================================================
# Animation playback
# ============================================================================

func _play_animation(state: State) -> void:
	var anim_name: String
	match state:
		State.IDLE:        anim_name = _default_anim
		State.MOVE:        anim_name = _state_animations.get("MOVE_RUNNING", "Dash") if running else _state_animations.get("MOVE", "Move")
		State.DASH:        anim_name = "Dash"
		State.ATTACK_1:    anim_name = "Attack1"
		State.ATTACK_2:    anim_name = "Attack2"
		State.ATTACK_3:    anim_name = "Attack3"
		State.ATTACK_4:    anim_name = "Attack4"
		State.JUMP:        anim_name = "Jump"
		State.JUMP_ATTACK: anim_name = "JumpAttack"
		State.SKILL_ACTIVE:anim_name = current_skill_data.animation_name if current_skill_data and animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(current_skill_data.animation_name) else "Attack1"
		State.DAMAGE:      anim_name = "Damage1"
		State.DOWN:        anim_name = "Down"
		State.DEAD:        anim_name = "Down"
		_:
			# SKILL_1/SKILL_2 等自定义状态从配置读取
			var keys := State.keys()
			var idx := int(state)
			anim_name = _state_animations.get(keys[idx] if idx >= 0 and idx < keys.size() else "", "Stay")

	if animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(anim_name):
		animated_sprite.play(anim_name)
		var attack_states := _get_attack_states()
		if state in attack_states:
			if attack_hit_box.has_method(&"reset_hits"):
				attack_hit_box.reset_hits()
		if state in attack_states + [State.SKILL_ACTIVE, State.DAMAGE, State.DOWN, State.DEAD]:
			animated_sprite.animation_finished.connect(_on_anim_finished.bind(state), CONNECT_ONE_SHOT)
		if state == State.SKILL_ACTIVE:
			skill_playing = true
		if state == State.DAMAGE:
			skill_playing = false
		if state in attack_states and _get_step_for_state(state) < _get_max_combo():
			combo_timer = ATTACK_COMBO_WINDOW


func _on_anim_finished(_state: State) -> void:
	var attack_states := _get_attack_states()
	if _state in attack_states:
		var current_step := _get_step_for_state(_state)
		if current_step > 0 and current_step < _get_max_combo() and combo_step > current_step:
			_change_state(_state_for_step(current_step + 1))
			return
		elif current_step == _get_max_combo() or combo_step <= current_step:
			combo_step = 0
			_change_state(State.IDLE)
			return
	elif _state == State.SKILL_ACTIVE:
		skill_playing = false
		current_skill_data = null
		_change_state(State.IDLE)
		return
	elif _state == State.JUMP_ATTACK:
		_change_state(State.JUMP if is_jumping else State.IDLE)
		return
	elif _state == State.DAMAGE:
		_change_state(State.JUMP if is_jumping else State.IDLE)


# ============================================================================
# Damage feedback
# ============================================================================

func _on_damage_taken(amount: float, _source) -> void:
	var pos := global_position + Vector2(0, -80)
	FloatingText.show_at(pos, int(amount), false, self)


# ============================================================================
# Level up auto-save
# ============================================================================

func _on_level_up(new_level: int) -> void:
	var data := SaveData.new()
	data.current_level = new_level
	data.hp = int(stats.hp)
	data.mp = int(stats.mp)

	SaveManager.instance.save(data)

	var scene: Node = Engine.get_main_loop().current_scene if Engine.get_main_loop() else null
	if scene:
		SaveIndicator.show_save(scene)


# ============================================================================
# Frame sync
# ============================================================================

func _on_animated_frame_changed() -> void:
	var anim_name := animated_sprite.animation
	var local_frame := animated_sprite.frame
	var start_frame: int = anim_start_frames.get(anim_name, 0)
	var actual_idx := start_frame + local_frame

	if anim_name in attack_frame_config:
		var frame_range: Array = attack_frame_config[anim_name]
		var active: bool = local_frame >= frame_range[0] and local_frame <= frame_range[1]
		if attack_hit_box:
			attack_hit_box.monitoring = active
		var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
		if attack_hit_box:
			_update_hitbox_frame(anim_name, local_frame, facing_sign)
	elif attack_hit_box:
		attack_hit_box.monitoring = false

	# body 渲染已移交给 skin 装备层

	# Update equipment layers (from config.equipment.*.layers)
	if _use_equip:
		for part_name: String in _equip_layer_sprites:
			var part_coords: Dictionary = _equip_layer_coords.get(part_name, {})
			var part_textures: Dictionary = _equip_layer_textures.get(part_name, {})
			for layer_id: String in _equip_layer_sprites[part_name]:
				var spr: Sprite2D = _equip_layer_sprites[part_name][layer_id]
				if not is_instance_valid(spr):
					continue
				var coords: Array = part_coords.get(layer_id, [])
				var textures: Dictionary = part_textures.get(layer_id, {})
				if textures.has(actual_idx) and actual_idx < coords.size() and actual_idx < body_coords.size():
					var e: Dictionary = coords[actual_idx] as Dictionary
					var b: Dictionary = body_coords[actual_idx] as Dictionary
					# 1×1 占位帧跳过
					if int(e.get("w", 0)) <= 1 or int(e.get("h", 0)) <= 1:
						spr.visible = false
						spr.texture = null
						spr.position = Vector2.ZERO
						continue
					spr.visible = true
					spr.texture = textures[actual_idx] as Texture2D
					spr.centered = true
					spr.flip_h = animated_sprite.flip_h
					var offset_x: float = (float(e.x) - float(b.x)) - float(b.w) / 2.0 + float(e.w) / 2.0
					var offset_y: float = (float(e.y) - float(b.y)) - float(b.h) / 2.0 + float(e.h) / 2.0
					spr.position = Vector2(offset_x if not animated_sprite.flip_h else -offset_x, offset_y)
				else:
					spr.visible = false
					spr.texture = null
					spr.position = Vector2.ZERO

	# Editor hitbox overlay refresh
	queue_redraw()


# ============================================================================
# Per-frame hitbox update
# ============================================================================

func _update_hitbox_frame(anim_name: String, local_frame: int, facing_sign: float) -> void:
	var frame_key := str(local_frame)
	var use_per_frame: bool = (
		_hitbox_frames_data.has(anim_name)
		and _hitbox_frames_data[anim_name] is Dictionary
		and _hitbox_frames_data[anim_name].has(frame_key)
	)

	if use_per_frame:
		var hb: Dictionary = _hitbox_frames_data[anim_name][frame_key]
		attack_hit_box.position = Vector2(
			float(hb.get("x", HITBOX_OFFSET.x)) * facing_sign,
			float(hb.get("y", HITBOX_OFFSET.y))
		)
		var hb_size := Vector2(
			float(hb.get("w", HITBOX_SIZE.x)),
			float(hb.get("h", HITBOX_SIZE.y))
		)
		var hit_collision := attack_hit_box.get_child(0) as CollisionShape2D
		if hit_collision and hit_collision.shape is RectangleShape2D:
			hit_collision.shape.size = hb_size
	else:
		# Fallback to global config
		attack_hit_box.position = Vector2(HITBOX_OFFSET.x * facing_sign, HITBOX_OFFSET.y)
		var hit_collision := attack_hit_box.get_child(0) as CollisionShape2D
		if hit_collision and hit_collision.shape is RectangleShape2D:
			hit_collision.shape.size = HITBOX_SIZE


# ============================================================================
# Double-tap direction detection
# ============================================================================

func _get_just_pressed_dir() -> Vector2:
	if Input.is_action_just_pressed("left"):
		return Vector2.LEFT
	if Input.is_action_just_pressed("right"):
		return Vector2.RIGHT
	if Input.is_action_just_pressed("up"):
		return Vector2.UP
	if Input.is_action_just_pressed("down"):
		return Vector2.DOWN
	return Vector2.ZERO


# ============================================================================
# Attack frame config loading
# ============================================================================

func _load_attack_frame_config() -> void:
	if not _attack_frames_data.is_empty():
		attack_frame_config = _attack_frames_data
		return
	# fallback: 从文件读取
	var file := FileAccess.open(ATTACK_FRAME_CONFIG_PATH, FileAccess.READ)
	if not file:
		push_error("无法读取攻击帧配置: " + ATTACK_FRAME_CONFIG_PATH)
		return
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	if err == OK:
		attack_frame_config = json.data
	else:
		push_error("解析攻击帧配置失败: ", json.get_error_message())


# ============================================================================
# Equipment ID resolver (per-part, same pattern as weapon JSON)
# ============================================================================

## 遍历 _equipment_config 中的每个装扮位，将 String ID 解析为完整配置字典。
func _resolve_equipment_ids() -> void:
	if not _use_equip or _equipment_config.is_empty():
		return
	# 用 keys() 快照遍历，避免迭代中 erase() 引起问题
	var part_names: Array = _equipment_config.keys()
	for part_name: String in part_names:
		var value = _equipment_config.get(part_name)
		if value == null:
			_equipment_config.erase(part_name)
			continue
		if (value is String) and (value as String).is_empty():
			_equipment_config.erase(part_name)  # 空字符串 → 不渲染
			continue
		if not (value is String):
			continue  # 已存在完整内联配置，跳过
		var equip_id: String = value as String
		var path := _get_equip_part_path(part_name)
		var file := FileAccess.open(path, FileAccess.READ)
		if not file:
			push_error("装扮部件配置不存在: " + path)
			_equipment_config.erase(part_name)
			continue
		var parsed = JSON.parse_string(file.get_as_text())
		if not (parsed is Dictionary):
			push_error("装扮部件配置解析失败: " + path)
			_equipment_config.erase(part_name)
			continue
		var equip_data = parsed.get(equip_id)
		if not (equip_data is Dictionary):
			push_error("装扮部件 [{}] 不存在于 {} 中", equip_id, path)
			_equipment_config.erase(part_name)
			continue
		_equipment_config[part_name] = equip_data
		log.info("装扮部件已加载: {}={}  layers=[{}]", part_name, equip_id, ", ".join(equip_data.get("layers", {}).keys()))

	# ── 皮肤（addition_skin）约束 ──
	# 皮肤是全身替换贴图（如 sg_body3013 星河轻纱），对应 .equ 的
	#   [hide equipment]  → 隐藏全部 avatar 部位（cap/hair/face/coat/pants/belt/shoes）
	#   [hide grow avatar] → 隐藏转职觉醒特效（growtype）
	# 强制清空这些部位，避免皮肤与装备叠加渲染；保留 weapon。
	# 注意：皮肤预置（如 "星河轻纱"）应保持 skin=皮肤id、其余部位为空。
	if _equipment_config.has("skin") and (_equipment_config.get("skin") is Dictionary):
		var _skin_cfg: Dictionary = _equipment_config.get("skin")
		var _skin_id: String = _skin_cfg.get("id", "body")
		if _skin_id != "body":
			for _hide_part: String in ["coat", "cap", "hair", "face", "neck", "pants", "belt", "shoes"]:
				_equipment_config.erase(_hide_part)
			_equipment_config.erase("growtype")
			log.info("皮肤 {} 已启用：隐藏全部 avatar 装备部位 + 转职特效", _skin_cfg.get("name", _skin_id))


## 构造装扮部件 JSON 文件路径：脚本所在目录 equip/{part_name}.json
func _get_equip_part_path(part_name: String) -> String:
	var script_path: String = get_script().resource_path
	return script_path.get_base_dir().path_join("equip/%s.json" % part_name)


## 运行时切换单个装扮部件。
func switch_equip_part(part_name: String, equip_id: String) -> void:
	if not _use_equip:
		return
	if not _equipment_config.has(part_name):
		push_error("不存在的装扮位: " + part_name)
		return
	if equip_id.is_empty():
		_equipment_config.erase(part_name)
		_rebuild_equip_nodes()
		return
	var path := _get_equip_part_path(part_name)
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("切换装扮部件失败，文件不存在: " + path)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("切换装扮部件失败，JSON 解析错误: " + path)
		return
	var equip_data = parsed.get(equip_id)
	if not (equip_data is Dictionary):
		push_error("切换装扮部件失败，[{}] 不存在于 {} 中", equip_id, path)
		return
	_equipment_config[part_name] = equip_data
	log.info("切换装扮部件: {}={}  layers=[{}]", part_name, equip_id, ", ".join(equip_data.get("layers", {}).keys()))
	_rebuild_equip_nodes()
	_equip_loading = false  # 取消在途异步加载，改为同步全量重载
	_load_equipment_data()
	if animated_sprite:
		_on_animated_frame_changed()


## 输出全局装备渲染顺序（按 z=layer_variation 升序），供场景树对比验证。
func _log_equip_render_order() -> void:
	var items: Array = []
	for part_name: String in _equipment_config:
		if not (_equipment_config[part_name] is Dictionary):
			continue
		var layers: Dictionary = _equipment_config[part_name].get("layers", {})
		for layer_id: String in layers:
			if not (layers[layer_id] is Dictionary):
				continue
			var lv: int = int(layers[layer_id].get("layer_variation", 0))
			items.append({"part": part_name, "layer": layer_id, "z": lv, "lv": lv})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["z"] < b["z"])
	var parts: Array = []
	for it in items:
		parts.append("%s/%s(%d)" % [it["part"], it["layer"], it["z"]])
	log.info("装备全局渲染顺序(从后到前): {}", " <- ".join(parts))

## 将 Equipment 子节点重排为 EQUIP_RENDER_ORDER 顺序（同 z 层级的稳定 tiebreak）。
## 装备层 sprite 各自 z=layer_variation，跨部位堆叠已由 z 决定，此处仅保持结构顺序。
func _reorder_equip_containers(equip_root: Node) -> void:
	var idx: int = 0
	for part_name: String in EQUIP_RENDER_ORDER:
		var part_node_name := part_name.capitalize()
		var part_container: Node = equip_root.get_node_or_null(part_node_name)
		if part_container:
			equip_root.move_child(part_container, idx)
			idx += 1
	# config 中有但不在渲染顺序表里的未知部位，追加到末尾
	for part_name: String in _equipment_config:
		if part_name in EQUIP_RENDER_ORDER:
			continue
		var part_node_name := part_name.capitalize()
		var part_container: Node = equip_root.get_node_or_null(part_node_name)
		if part_container:
			equip_root.move_child(part_container, idx)
			idx += 1

## 根据当前 _equipment_config 重建所有装扮节点（部件容器 + 层 Sprite）。
## 新增的部件/层创建，移除的部件/层清理。
func _rebuild_equip_nodes() -> void:
	if not _use_equip or _equipment_config.is_empty():
		return
	# 确保 Equipment 根节点存在
	if not has_node("Equipment"):
		var equip_root := Node2D.new()
		equip_root.name = "Equipment"
		add_child(equip_root)
	var equip_root: Node2D = $Equipment

	# 清空 sprites 字典，后续重新注册
	var old_sprites: Dictionary = _equip_layer_sprites.duplicate(true)
	_equip_layer_sprites.clear()

	# 遍历当前配置的每个部件/层
	for part_name: String in _equipment_config:
		var part_node_name := part_name.capitalize()
		var part_container: Node2D = equip_root.get_node_or_null(part_node_name) as Node2D
		if not part_container:
			part_container = Node2D.new()
			part_container.name = part_node_name
			equip_root.add_child(part_container)
		# 部位容器 z=0；渲染顺序由各层 sprite 的 z=layer_variation 全局决定
		part_container.z_index = 0
		var layer_keys: Array = _equipment_config[part_name].get("layers", {}).keys()
		var _layers_dict: Dictionary = _equipment_config[part_name].get("layers", {})
		var sorted_layers: Array = layer_keys.duplicate()
		sorted_layers.sort_custom(func(a: String, b: String) -> bool:
			var pa: int = _layers_dict.get(a, {}).get("layer_variation", 0) if typeof(_layers_dict.get(a)) == TYPE_DICTIONARY else 0
			var pb: int = _layers_dict.get(b, {}).get("layer_variation", 0) if typeof(_layers_dict.get(b)) == TYPE_DICTIONARY else 0
			return pa < pb
		)
		for i in sorted_layers.size():
			var layer_id: String = sorted_layers[i] as String
			var node_name: String = "Equip_%s" % part_node_name if i == 0 else "Equip_%s_%s" % [part_node_name, layer_id.to_upper()]
			var spr: Sprite2D = part_container.get_node_or_null(node_name) as Sprite2D
			if not is_instance_valid(spr):
				spr = Sprite2D.new()
				spr.name = node_name
				spr.centered = true
				part_container.add_child(spr)
			# 全局 z = layer_variation（DNF 全局优先级），所有部位统一排序
			var layer_var: int = _layers_dict.get(layer_id, {}).get("layer_variation", 0) if typeof(_layers_dict.get(layer_id)) == TYPE_DICTIONARY else 0
			spr.z_index = layer_var
			if not _equip_layer_sprites.has(part_name):
				_equip_layer_sprites[part_name] = {}
			_equip_layer_sprites[part_name][layer_id] = spr

	# 确保部件容器顺序与配置一致（同 z 内后创建者在上）
	_reorder_equip_containers(equip_root)
	_log_equip_render_order()

	# 清理不再需要的部件容器和层节点
	for child in equip_root.get_children():
		if not (child is Node2D):
			continue
		var child_name_lower: String = child.name.to_lower()
		if not _equipment_config.has(child_name_lower):
			# 整个部件被移除
			child.queue_free()
		else:
			# 部件保留，但移除多余的层节点
			var valid_sprites: Array = []
			for layer_id: String in _equip_layer_sprites.get(child_name_lower, {}):
				valid_sprites.append(_equip_layer_sprites[child_name_lower][layer_id])
			for layer_child in child.get_children():
				if layer_child is Sprite2D and layer_child not in valid_sprites:
					layer_child.queue_free()

	# 清理旧 sprites 字典中不再有效的引用
	for part_name: String in old_sprites:
		for layer_id: String in old_sprites[part_name]:
			var old_spr: Sprite2D = old_sprites[part_name][layer_id]
			if is_instance_valid(old_spr):
				var found: bool = false
				if _equip_layer_sprites.has(part_name) and _equip_layer_sprites[part_name].has(layer_id):
					if _equip_layer_sprites[part_name][layer_id] == old_spr:
						found = true
				if not found and is_instance_valid(old_spr):
					old_spr.queue_free()


func _load_equipment_data() -> void:
	## 同步加载全部装备（编辑器预览 / switch_equip_part 换装用）。
	if not _body_coords_data.is_empty():
		body_coords.assign(_body_coords_data)
	_load_equip_skin()
	for part_name: String in _equipment_config:
		if part_name == "skin":
			continue
		if not (_equipment_config[part_name] is Dictionary):
			continue
		var cfg: Dictionary = _equipment_config[part_name] as Dictionary
		for layer_id: String in cfg.get("layers", {}):
			var layer_cfg: Dictionary = cfg.get("layers", {}).get(layer_id, {}) as Dictionary
			_load_equip_layer(part_name, layer_id, layer_cfg)


func _load_equip_skin() -> void:
	## 皮肤（addition_skin）优先：若配置了非 base 皮肤（如 sg_body3013），
	## 从皮肤的 layers 配置加载纹理/坐标；否则用基础 body（body_dir + body_coords）。
	var _skin_part: Variant = _equipment_config.get("skin")
	if _skin_part is Dictionary:
		var _skin_id: String = (_skin_part as Dictionary).get("id", "body")
		if _skin_id != "body":
			var _layer_cfg: Dictionary = (_skin_part as Dictionary).get("layers", {}).get("body", {}) as Dictionary
			if not _layer_cfg.is_empty():
				var _frames_dir: String = _layer_cfg.get("frames_dir", "")
				if _load_equip_layer_packed("skin", "body", _frames_dir):
					return
				_load_equip_layer("skin", "body", _layer_cfg)
				return
	if body_coords.is_empty():
		return
	_equip_layer_coords["skin"] = { "body": body_coords }
	_equip_layer_textures["skin"] = { "body": body_texture_cache.duplicate() }


func _load_equip_layer(part_name: String, layer_id: String, layer_cfg: Dictionary) -> void:
	if layer_cfg.is_empty():
		return
	var frames_dir: String = layer_cfg.get("frames_dir", "")
	# 优先：打包 atlas + manifest
	if _load_equip_layer_packed(part_name, layer_id, frames_dir):
		return
	# 回退：散图 PNG + 坐标 JSON
	var coords_path: String = layer_cfg.get("coords_path", "")
	if not coords_path.is_empty():
		var f := FileAccess.open(coords_path, FileAccess.READ)
		if f:
			var j := JSON.new()
			if j.parse(f.get_as_text()) == OK:
				var d: Dictionary = j.data
				if not _equip_layer_coords.has(part_name):
					_equip_layer_coords[part_name] = {}
				_equip_layer_coords[part_name][layer_id] = d.get("frames", [])
	if not frames_dir.is_empty():
		var dir := DirAccess.open(frames_dir)
		if dir:
			var textures: Dictionary = {}
			dir.list_dir_begin()
			var f_name := dir.get_next()
			while f_name != "":
				if f_name.ends_with(".png"):
					var idx := int(f_name.get_basename())
					if _frames_to_load.is_empty() or _frames_to_load.has(idx):
						var tex: Texture2D = load(frames_dir.path_join(f_name)) as Texture2D
						if tex:
							textures[idx] = tex
				f_name = dir.get_next()
			dir.list_dir_end()
			if not _equip_layer_textures.has(part_name):
				_equip_layer_textures[part_name] = {}
			_equip_layer_textures[part_name][layer_id] = textures
			log.info("装备层 {}/{} 纹理 {}张", part_name, layer_id, textures.size())


func _load_equip_layer_packed(part_name: String, layer_id: String, frames_dir: String) -> bool:
	## 优先加载打包 atlas + manifest（每帧一个 AtlasTexture，渲染代码不变）。
	if not frames_dir.begins_with(SOURCE_PREFIX):
		return false
	var rel: String = frames_dir.trim_prefix(SOURCE_PREFIX).trim_suffix(layer_id + "/")
	var atlas_path := PACKED_PREFIX + rel + layer_id + "_atlas.png"
	var manifest_path := PACKED_PREFIX + rel + layer_id + "_atlas.json"
	if not FileAccess.file_exists(atlas_path) or not FileAccess.file_exists(manifest_path):
		return false
	var atlas_tex: Texture2D = load(atlas_path) as Texture2D
	if not atlas_tex:
		return false
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if not f:
		return false
	var manifest: Variant = JSON.parse_string(f.get_as_text())
	if not (manifest is Dictionary):
		return false
	var manifest_frames: Array = (manifest as Dictionary).get("frames", [])
	var textures: Dictionary = {}
	for i in manifest_frames.size():
		var fr: Dictionary = manifest_frames[i]
		var w: int = int(fr.get("w", 0))
		var h: int = int(fr.get("h", 0))
		if w <= 1 or h <= 1:
			continue
		if not (_frames_to_load.is_empty() or _frames_to_load.has(i)):
			continue
		var at := AtlasTexture.new()
		at.atlas = atlas_tex
		at.region = Rect2(float(fr.get("ax", 0)), float(fr.get("ay", 0)), float(w), float(h))
		textures[i] = at
	if not _equip_layer_coords.has(part_name):
		_equip_layer_coords[part_name] = {}
	_equip_layer_coords[part_name][layer_id] = manifest_frames
	if not _equip_layer_textures.has(part_name):
		_equip_layer_textures[part_name] = {}
	_equip_layer_textures[part_name][layer_id] = textures
	log.info("装备层 {}/{} ATLAS {}张 (atlas={}x{})", part_name, layer_id, textures.size(), atlas_tex.get_width(), atlas_tex.get_height())
	return true


func _start_equip_async_load() -> void:
	if _equip_loading:
		return
	_equip_loading = true
	log.info("装备异步加载开始 (editor={})", Engine.is_editor_hint())
	_load_equipment_async()


func _load_equipment_async() -> void:
	## 运行时装备层分帧懒加载：每加载一层让出一帧，主线程不被堵住。
	if not _body_coords_data.is_empty():
		body_coords.assign(_body_coords_data)
	_load_equip_skin()
	var t0: int = Time.get_ticks_msec()
	for part_name: String in _equipment_config:
		if part_name == "skin":
			continue
		if not (_equipment_config[part_name] is Dictionary):
			continue
		var cfg: Dictionary = _equipment_config[part_name] as Dictionary
		for layer_id: String in cfg.get("layers", {}):
			await get_tree().process_frame
			if not is_instance_valid(self):
				return
			if not _equip_loading:
				return
			var layer_cfg: Dictionary = cfg.get("layers", {}).get(layer_id, {}) as Dictionary
			_load_equip_layer(part_name, layer_id, layer_cfg)
			_on_animated_frame_changed()
	_equip_loading = false
	log.info("装备异步加载完成 耗时{}ms", Time.get_ticks_msec() - t0)



# ============================================================================
# 需加载帧集合（编辑器只加载默认动画帧；运行时加载所有动画用到的帧）
# ============================================================================

## 单个动画 clip 覆盖的帧集合（[start, start+count)）
func _collect_frames_for_anim(anim_name: String) -> Dictionary:
	var frames: Dictionary = {}
	if _anim_clips_data.has(anim_name):
		var clip: Dictionary = _anim_clips_data[anim_name]
		var start: int = clip.get("start", 0)
		for i in range(clip.get("count", 0)):
			frames[start + i] = true
	return frames


## 全部动画 clip 覆盖帧的并集
func _collect_used_frame_indices() -> Dictionary:
	var frames: Dictionary = {}
	for anim_name: String in _anim_clips_data:
		var clip: Dictionary = _anim_clips_data[anim_name]
		var start: int = clip.get("start", 0)
		for i in range(clip.get("count", 0)):
			frames[start + i] = true
	return frames


# ============================================================================
# Anim start frames (populated from inline anim_clips for offset calc)
# ============================================================================

func _build_anim_start_frames() -> void:
	anim_start_frames.clear()
	for anim_name: String in _anim_clips_data:
		var clip: Dictionary = _anim_clips_data[anim_name]
		anim_start_frames[anim_name] = clip.get("start", 0)


# ============================================================================
# SpriteFrames building
# ============================================================================

func _preload_body_textures() -> void:
	# 优先：body atlas + manifest
	if _preload_body_textures_packed():
		return
	if body_dir.is_empty():
		push_error("body_dir 未配置")
		return
	var dir := DirAccess.open(body_dir)
	if not dir:
		push_error("body_dir 不存在: " + body_dir)
		return
	dir.list_dir_begin()
	var f_name := dir.get_next()
	while f_name != "":
		if f_name.ends_with(".png"):
			var idx := int(f_name.get_basename())
			if _frames_to_load.is_empty() or _frames_to_load.has(idx):
				var tex: Texture2D = load(body_dir.path_join(f_name)) as Texture2D
				if tex:
					body_texture_cache[idx] = tex
		f_name = dir.get_next()
	dir.list_dir_end()
	log.info("_preload_body_textures loaded {} textures  (帧集合 {})", body_texture_cache.size(), _frames_to_load.size())


func _preload_body_textures_packed() -> bool:
	## 优先加载打包 body atlas + manifest（每帧一个 AtlasTexture，供 SpriteFrames 与 skin 共用）。
	if not body_dir.begins_with(SOURCE_PREFIX):
		return false
	var rel: String = body_dir.trim_prefix(SOURCE_PREFIX).trim_suffix("body/")
	var atlas_path := PACKED_PREFIX + rel + "body_atlas.png"
	var manifest_path := PACKED_PREFIX + rel + "body_atlas.json"
	if not FileAccess.file_exists(atlas_path) or not FileAccess.file_exists(manifest_path):
		return false
	var atlas_tex: Texture2D = load(atlas_path) as Texture2D
	if not atlas_tex:
		return false
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if not f:
		return false
	var manifest: Variant = JSON.parse_string(f.get_as_text())
	if not (manifest is Dictionary):
		return false
	var manifest_frames: Array = (manifest as Dictionary).get("frames", [])
	body_texture_cache.clear()
	for i in manifest_frames.size():
		if not (_frames_to_load.is_empty() or _frames_to_load.has(i)):
			continue
		var fr: Dictionary = manifest_frames[i]
		var w: int = int(fr.get("w", 0))
		var h: int = int(fr.get("h", 0))
		if w <= 1 or h <= 1:
			continue
		var at := AtlasTexture.new()
		at.atlas = atlas_tex
		at.region = Rect2(float(fr.get("ax", 0)), float(fr.get("ay", 0)), float(w), float(h))
		body_texture_cache[i] = at
	log.info("_preload_body_textures ATLAS {} 帧 (atlas={}x{})", body_texture_cache.size(), atlas_tex.get_width(), atlas_tex.get_height())
	return true


func _build_sprite_frames() -> void:
	# 优先使用内联动画数据（GhostKnight_male 等新系统）
	if not _anim_clips_data.is_empty():
		_build_sprite_frames_from_inline()
		return

	# fallback: 从 ANIM_CLIPS_PATH 读取文件（旧系统，各子类兼容）
	_build_sprite_frames_from_file()


func _build_sprite_frames_from_inline() -> void:
	log.info("_build_sprite_frames_from_inline  clips_count={}", _anim_clips_data.size())
	_preload_body_textures()

	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	for anim_name: String in _anim_clips_data.keys():
		var clip: Dictionary = _anim_clips_data[anim_name]
		var fps: float = clip.get("fps", 8.0)
		var loop: bool = clip.get("loop", false)
		var start_frame: int = clip.get("start", 0)
		var frame_count: int = clip.get("count", 0)
		anim_start_frames[anim_name] = start_frame

		if frame_count <= 0:
			continue

		# 全量动画列表：所有动画都建条目（编辑器里只当前动画填了帧，其余为空）
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, fps)
		sf.set_animation_loop(anim_name, loop)

		var loaded_count: int = 0
		for i in range(frame_count):
			var frame_idx: int = start_frame + i
			if body_texture_cache.has(frame_idx):
				sf.add_frame(anim_name, body_texture_cache[frame_idx])
				loaded_count += 1

		if loaded_count == 0 and not Engine.is_editor_hint():
			push_warning("动画 %s: 未加载到任何帧 (start=%d, count=%d)" % [anim_name, start_frame, frame_count])

	log.info("_build_sprite_frames_from_inline DONE  anim_count={}", sf.get_animation_names().size())
	animated_sprite.sprite_frames = sf
	animated_sprite.animation = _default_anim
	if not Engine.is_editor_hint():
		animated_sprite.play()


func _build_sprite_frames_from_file() -> void:
	log.info("_build_sprite_frames_from_file  path={}", ANIM_CLIPS_PATH)
	var file := FileAccess.open(ANIM_CLIPS_PATH, FileAccess.READ)
	if not file:
		push_error("无法读取动画配置: " + ANIM_CLIPS_PATH)
		return

	var json_text := file.get_as_text()
	var json := JSON.new()
	var parse_err := json.parse(json_text)
	if parse_err != OK:
		push_error("解析 anim_clips.json 失败: " + json.get_error_message())
		return

	var clips: Dictionary = json.data
	log.info("_build_sprite_frames_from_file  clips keys count={}", clips.size())
	var sf := SpriteFrames.new()

	for anim_name: String in clips.keys():
		var clip: Dictionary = clips[anim_name]
		var dir_path: String = ANIM_DIR + clip["dir"]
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
			push_warning("目录无PNG文件: " + dir_path)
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
			push_warning("动画 %s: 未加载到任何帧 (start=%d, count=%d)" % [anim_name, start_frame, frame_count])

	log.info("_build_sprite_frames_from_file DONE  anim_count={}  frame_total={}", sf.get_animation_names().size(), sf.get_frame_count("Stay") if sf.has_animation("Stay") else 0)
	animated_sprite.sprite_frames = sf
	animated_sprite.animation = "Stay"
	animated_sprite.play()
