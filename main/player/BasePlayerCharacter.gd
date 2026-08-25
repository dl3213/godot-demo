@tool
class_name BasePlayerCharacter extends PlayerCharacter

# Signals
signal run_started()
signal run_stopped()

# State enum（成员名 = 动画名，见注释；includes Attack4 for 4-hit combo subclasses）
enum State {
	Stay,        # 待机 → 动画 "Stay"
	Move,        # 移动 → 动画 "Move"（running 时 → "Dash"）
	Dash,        # 冲刺 → 动画 "Dash"
	Attack1,     # 攻击1起手 → 动画 "Attack1"
	attack1shootdown,  # 攻击1射击 → 动画 "attack1shootdown"（女枪一击第二段，状态名=动画名）
	Attack2,     # 攻击2起手/男鬼第2段 → 动画 "Attack2"
	attack2shootdown,  # 攻击2射击 → 动画 "attack2shootdown"（女枪末击第二段）
	Attack3,     # 攻击3 → 动画 "Attack3"
	Attack4,     # 攻击4 → 动画 "Attack4"
	Jump,        # 跳跃 → 动画 "Jump"
	JumpAttack,  # 空中攻击 → 动画 "JumpAttack"
	Skill1,      # 技能1 → 动画走 state_animations 配置
	Skill2,      # 技能2 → 动画走 state_animations 配置
	Damage1,     # 受击 → 动画 "Damage1"
	Down,        # 倒地 → 动画 "Down"
	SkillActive, # 技能播放中 → 动画为技能自身动画
	Dead,        # 死亡 → 复用倒地动画 "Down"
}

# Config dictionary (subclass provides via _get_class_config())
var config: Dictionary = {}

# Config params (set by _apply_config())
var SPEED: float = 340.0
var DASH_SPEED: float = 620.0
var JUMP_HEIGHT: float = 85.0
var JUMP_DURATION: float = 0.55
var AIR_CONTROL_MULTIPLIER: float = 0.65
var ATTACK_COMBO_WINDOW: float = 0.3
var SKILL_COMBO_WINDOW: float = 0.3  # 多段技能段间按键窗口（段播完停在原地，窗口内按技能键进下一段）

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

# Node references
var animated_sprite: AnimatedSprite2D
var attack_hit_box: Area2D
var hurt_box: HurtBox
var debug_node: CharacterDebug
# 可见角色渲染层（Equipment 装备根）。运行时 animated_sprite 隐藏（纯动画驱动），
# 实际可见的是 Equipment 下的 skin/coat/weapon 层——跳跃 Z 位移必须作用到这里。
var visual_root: Node2D = null

# State variables
var current_state: State = State.Stay
var previous_state: State = State.Stay

# Combo
var combo_step: int = 0        # 已输入的击数（X 每按一次 +1；进入第 N 击时 = N）
var combo_timer: float = 0.0
var _attack_hit: int = 0       # 当前正在播放的击数（段内自动推进时不变，用于本击结束判断）

# Jump (2.5D Z-axis)
var jump_z: float = 0.0
var jump_velocity: float = 0.0
var jump_gravity: float = 0.0
var is_jumping: bool = false

# Skills
var skill_playing: bool = false
var equipped_skills: Array[SkillData] = []

## 当前转职槽索引（0=基础职业，1~N=转职；见 _get_growtype_names）
var growtype_index: int = 0
var _key_prev_t := false

## DNF 指令输入（方向序列缓冲 + 终结键匹配，→→+Z / ↓↑+Z 等）。
## preload 而非 class_name 引用（--script/headless 全局类缓存未刷新时不可见）
const DnfSkillInputScript := preload("res://main/player/DnfSkillInput.gd")
var _skill_input = null
## 指令签名（"R,R,Z" 等）→ skill key（由 _get_skill_roster + _skills.json command_seq 构建）
var _skill_command_table: Dictionary = {}
var _skill_roster_loaded: bool = false
var current_skill_data: SkillData = null
var _skill_anim_queue: Array[String] = []  # 多段技能动画序列（逐段播放，播完停在原地等按键）
var _skill_combo_step: int = 0             # 技能当前段索引（多段按键：窗口内按技能键进下一段）
var _skill_combo_timer: float = 0.0        # 技能段间按键窗口倒计时

# Skill effects (packed atlas + manifest, PACKED_PREFIX 约定)
const EFFECT_FPS: float = 15.0
const EFFECT_Z_INDEX: int = 500
var _effect_root: Node2D = null          # 特效挂载点（Equipment/SkillEffects，跟随跳跃 Z 与朝向）
var _effect_frames_cache: Dictionary = {}  # { anim_name: SpriteFrames }
var _effect_nodes: Array = []            # 特效节点池（多子动画并行播放）
var _skill_effect_offset: Vector2 = Vector2.ZERO  # 特效播放位置偏移（相对角色脚底，可调）
var _skills_json: Dictionary = {}        # {职业}_skills.json 缓存（含 effect 字段）
var _skills_json_loaded: bool = false

# Run
var running: bool = false
var last_dir_press_time: float = 0.0
var last_dir_pressed: Vector2 = Vector2.ZERO
var running_stop_timer: float = 0.0

# Dash (双击方向键进入；按住方向键保持冲刺，松开退出)
var dash_arm_dir: Vector2 = Vector2.ZERO

# 方向键边沿检测（与移动逻辑一致，不依赖 Input Map action；每帧在 _process 更新）
var _key_prev_left := false
var _key_prev_right := false
var _key_prev_up := false
var _key_prev_down := false
var _key_prev_z := false
var _key_prev_x := false
var _key_prev_space := false
var _key_prev_i := false
var _key_prev_m := false
var _key_prev_k := false
var _key_just_left := false
var _key_just_right := false
var _key_just_up := false
var _key_just_down := false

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
var anim_frame_seq: Dictionary = {}   # 非连续帧动画的精确帧号序列 { anim_name: [帧号...] }

# Equipment system (data-driven, optional)
# 身体锚点参考中心（默认动画首帧 body 中心，对应 DNF .ani 的 IMAGE_POS 恒定锚点）
var _body_ref_center := Vector2.ZERO
var _body_ref_ready := false
var _equip_layer_coords: Dictionary = {}     # { part_name: { layer_id: [{x,y,w,h}] } }
var _equip_layer_textures: Dictionary = {}   # { part_name: { layer_id: {idx: tex} } }
var _equip_layer_sprites: Dictionary = {}    # { part_name: { layer_id: Sprite2D } }
var _use_equip: bool = false
var _equipment_config: Dictionary = {}

# 合并装备库缓存（equipment.json，懒加载一次，避免每次读文件）
var _equip_db: Dictionary = {}
var _equip_db_loaded: bool = false

# 部位渲染顺序（从后到前）。config equipment 键顺序可能被工具/编辑器重写，
# 渲染顺序硬编码在此，不依赖 config 键顺序。
const EQUIP_RENDER_ORDER := [
	"growtype", "skin", "pants", "shoes", "coat", "hair", "cap", "belt", "neck", "face", "weapon",
]


# 运行时装备层异步加载标志
var _equip_loading: bool = false

# Attack frame config
var attack_frame_config: Dictionary = {}

## 攻击帧防重：记录上次已回调 hook 的 (动画, 帧)，_on_animated_frame_changed 会被
## 多处直接调用（装备层同步等），避免同帧重复触发 _on_attack_frame；新攻击段播放时重置
var _last_attack_frame_key: String = ""

# Nested config (from CharacterConfig JSON)
var _state_animations: Dictionary = {}

# Inline animation data (from class JSON config, e.g. GhostKnight_male.json)
var _anim_clips_data: Dictionary = {}
var _attack_frames_data: Dictionary = {}

# 通用移动音效（DNF sounds_effect.npk，所有角色共用）
const MOVE_SOUND_PATH: String = "res://assets/dnf/common/sound/stonewalk_01.ogg"  # 走路（WALK_STONE）
const DASH_SOUND_PATH: String = "res://assets/dnf/common/sound/pub_run_01.ogg"    # 跑步（RUN_STONE_LOOP）

# 通用跳跃音效（common/sound/，所有角色共用）
const JUMP_SOUND_PATH: String = "res://assets/dnf/common/sound/pub_landing_01.ogg"    # 起跳
const LANDING_SOUND_PATH: String = "res://assets/dnf/common/sound/pub_landing_02.ogg" # 落地
var _equip_ui: Control = null          # 装备栏 UI（优先 DnfInventoryWindow，兜底旧 EquipPanel；I 键 toggle）
var _userinfo_ui: Control = null       # 个人信息窗口（UserInfoWindow；M 键 toggle）
var _skillshop_ui: Control = null      # 技能栏窗口（SkillShopWindow；K 键 toggle）
var _move_sfx_blocked_until_ms: int = 0    # 落地音效播放期间抑制移动音效（避免落地+走路声叠响）

# 默认动画（取 state_animations.IDLE，缺省 Stay）+ 编辑器/运行时需加载的帧集合
var _default_anim: String = "Stay"
var _frames_to_load: Dictionary = {}

# 打包 atlas 路径约定：源散图 assets/dnf/ -> 打包产物 main/player/{char}/（角色目录根）
const SOURCE_PREFIX := "res://assets/dnf/"
var _char_name: String = ""        # 角色目录名（GhostKnight_male 等），运行时由脚本路径推导
var _packed_prefix: String = ""    # res://main/player/{char}/，atlas 直接放角色目录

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
##   character_id (default "")
func _get_class_config() -> Dictionary:
	push_error("Subclass must implement _get_class_config()")
	return {}

## Apply config from _get_class_config() into member variables.
func _apply_config() -> void:
	config = _get_class_config()

	# 角色目录名 + packed 前缀：由子类脚本路径推导（res://main/player/{char}/，atlas 直接放角色目录下）
	_char_name = get_script().resource_path.get_base_dir().get_file()
	_packed_prefix = get_script().resource_path.get_base_dir() + "/"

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
	AIR_CONTROL_MULTIPLIER = config.get("air_control_multiplier", 0.65)
	ATTACK_COMBO_WINDOW = config.get("attack_combo_window", 0.3)
	RUN_SPEED_MULTIPLIER = config.get("run_speed_multiplier", 1.6)
	character_id = config.get("character_id", "")
	DOUBLE_TAP_WINDOW = config.get("double_tap_window", 0.25)
	RUN_STOP_DELAY = config.get("run_stop_delay", 0.1)
	DEATH_WAIT_TIME = config.get("death_wait_time", 3.0)

	# 嵌套配置（以 _ 前缀存储，供 _play_animation / coat 等使用）
	_state_animations = config.get("_state_animations", {})
	_use_equip = config.get("_use_equip", false)
	_equipment_config = config.get("_equipment", {})

	# 内联动画数据
	_anim_clips_data = config.get("_anim_clips_data", {})
	_attack_frames_data = config.get("_attack_frames_data", {})

	# 默认动画；编辑器只加载其帧（预览），运行时加载所有动画用到的帧
	_default_anim = _state_animations.get("Stay", "Stay")
	_frames_to_load = _collect_frames_for_anim(_default_anim) if Engine.is_editor_hint() else _collect_used_frame_indices()
	log.info("BasePC 默认动画={} 需加载帧数={} editor={}", _default_anim, _frames_to_load.size(), Engine.is_editor_hint())

## Return max combo hits (2, 3, or 4).
func _get_max_combo() -> int:
	return config.get("combo_count", 3)

## 所有攻击状态（用于攻击分支判断）。近战默认 = 4 段（Attack1~4，状态名=动画名）；
## 子类可覆盖（如女枪 = 起手+射击 4 状态）。
func _get_attack_states() -> Array:
	return [State.Attack1, State.Attack2, State.Attack3, State.Attack4]

## 第 hit 击（1-based）的状态序列：默认单状态 [AttackN]（近战一段一击）。
## 女枪覆盖为一击两状态 [Attack1, attack1shootdown] 等（起手→射击自动衔接）。
func _attack_states_of_hit(hit: int, max_hits: int) -> Array:
	return [_state_for_step(hit)]

## 该状态是否属于"动作状态"（进入时播放攻击音效）。默认所有攻击状态都是；
## 女枪覆盖为仅射击段（起手无声）。
func _is_attack_action_state(state: State) -> bool:
	return true

## Map combo step (1-based) to State enum.
func _state_for_step(step: int) -> State:
	match step:
		1: return State.Attack1
		2: return State.Attack2
		3: return State.Attack3
		4: return State.Attack4
	return State.Attack1

# ============================================================================
# Lifecycle
# ============================================================================

func _ready() -> void:
	if Engine.is_editor_hint():
		print("========== BasePC._ready() EDITOR MODE ==========")
		print("  GhostKnight_male @tool 脚本已执行")
		_apply_config()
		_resolve_equipment_ids()
		print("  _apply_config done")
		print("  _anim_clips_data keys=", _anim_clips_data.keys())
		_build_nodes()
		_create_debug_node()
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
	_find_equip_ui()  # 装备配置注入后绑定 UI，setup 即能显示当前穿戴
	_find_userinfo_ui()  # 个人信息窗口绑定玩家
	_find_skillshop_ui()  # 技能栏窗口绑定玩家（K 键呼出）
	_skill_input = DnfSkillInputScript.new()
	log.info("BasePC  ANIM_DIR={}  ANIM_CLIPS={}  STATS={}  ATK_CFG={}", ANIM_DIR, ANIM_CLIPS_PATH, STATS_PATH, ATTACK_FRAME_CONFIG_PATH)
	_build_nodes()
	_build_effect_root()
	_create_debug_node()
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
	_change_state(State.Stay)
	_on_animated_frame_changed()

	log.info("BasePC._ready() DONE  name={}", name)

	# Damage number popup
	damage_taken.connect(_on_damage_taken)

	# Death handling
	died.connect(_on_died)

	# Init skill system
	if not SkillManager.instance:
		SkillManager._initialize()
	# Init save system (lazy, matches SkillManager pattern)
	if not SaveManager.instance:
		SaveManager._initialize()
	equipped_skills.resize(6)

	level_up.connect(_on_level_up)


## 移动音效（Move 走路声 / Dash 跑步声）：事件驱动 → AudioManager.sfx 循环槽
func _play_move_sfx(path: String) -> void:
	var bus := _audio_bus()
	if bus:
		bus.emit_signal("sfx_loop_start", path, -8.0, 0.0)

## 移动状态进入/退出时控制音效（Move=走路声 / Dash=跑步声）
func _update_move_sfx(state: State) -> void:
	# 落地音效播放期间：抑制移动音效启动（落地瞬间 _change_state(Move) 会走到这里，避免落地音+走路声叠响）
	if state in [State.Move, State.Dash] and Time.get_ticks_msec() < _move_sfx_blocked_until_ms:
		return
	match state:
		State.Move:
			_play_move_sfx(MOVE_SOUND_PATH)
		State.Dash:
			_play_move_sfx(DASH_SOUND_PATH)
		_:
			var am := _audio_manager()
			if am and am.is_loop_sfx_playing():
				var bus := _audio_bus()
				if bus:
					bus.emit_signal("sfx_loop_stop")

## 查找场景中的装备栏 UI（EquipmentUI/EquipPanel），无则 I 键无效果
func _find_equip_ui() -> void:
	if Engine.is_editor_hint():
		return
	var canvas := get_node_or_null("EquipmentUI") as CanvasLayer
	if canvas == null:
		_equip_ui = null
		return
	# 优先用 DnfInventoryWindow（新装备栏窗口，装扮页显示当前穿戴）；
	# 旧 EquipPanel（EquipmentPanel）保留作 fallback，兼容未接入新窗口的 tscn。
	_equip_ui = canvas.get_node_or_null("DnfInventory") as Control
	if _equip_ui == null:
		_equip_ui = canvas.get_node_or_null("EquipPanel") as Control
	if _equip_ui:
		_equip_ui.visible = false
		if _equip_ui.has_method("setup"):
			_equip_ui.setup(self)  # 构建槽位（不刷新：此时 _apply_config 尚未注入装备配置）


## 查找挂在 EquipmentUI 下的个人信息窗口（UserInfo），绑定后调 setup。
## 与 _find_equip_ui 类似：装备配置注入后再调用（_ready 已调整时序）。
func _find_userinfo_ui() -> void:
	if Engine.is_editor_hint():
		return
	var canvas := get_node_or_null("EquipmentUI") as CanvasLayer
	if canvas == null:
		_userinfo_ui = null
		return
	_userinfo_ui = canvas.get_node_or_null("UserInfo") as Control
	if _userinfo_ui:
		_userinfo_ui.visible = false
		if _userinfo_ui.has_method("setup"):
			_userinfo_ui.setup(self)  # 绑定玩家 + 填充属性面板


## 查找/创建技能栏窗口（SkillShopWindow），绑定玩家后 K 键可呼出。
## 优先复用场景中静态摆放的 SkillShop 节点；无则动态实例化并挂到 EquipmentUI。
## 技能数据由 setup(self) 从玩家 _get_skills_json() 读取，按当前转职 growtype_index 过滤。
func _find_skillshop_ui() -> void:
	if Engine.is_editor_hint():
		return
	var canvas := get_node_or_null("EquipmentUI") as CanvasLayer
	if canvas == null:
		_skillshop_ui = null
		return
	# 优先复用场景中已有的 SkillShop 节点
	_skillshop_ui = canvas.get_node_or_null("SkillShop") as Control
	if _skillshop_ui == null:
		# 动态创建：实例化 SkillShopWindow.tscn 并挂到 EquipmentUI
		var packed: PackedScene = load("res://main/ui/dnf/SkillShopWindow.tscn")
		if packed == null:
			log.info("SkillShopWindow.tscn 加载失败，技能栏不可用")
			return
		_skillshop_ui = packed.instantiate()
		_skillshop_ui.name = "SkillShop"
		canvas.add_child(_skillshop_ui)
	# 初始化：默认隐藏，setup 注入玩家引用并加载当前职业技能树
	_skillshop_ui.visible = false
	if _skillshop_ui.has_method("setup"):
		_skillshop_ui.setup(self)
	log.info("技能栏窗口已绑定玩家（K键呼出），当前转职槽={}", growtype_index)

## 一次性音效（跳跃/攻击/命中，事件驱动 → AudioManager.sfx 多声部）
func _play_action_sfx(path: String) -> void:
	var bus := _audio_bus()
	if bus:
		bus.emit_signal("sfx_play", path, -6.0, 0.0)


## 事件总线（运行时解析：--script/headless 编译期 autoload 名不可见）
func _audio_bus() -> Node:
	return get_tree().root.get_node_or_null("EventBus")


## 音频管理器（运行时解析）
func _audio_manager() -> Node:
	return get_tree().root.get_node_or_null("AudioManager")

## 起跳音效
func _play_jump_sfx() -> void:
	_play_action_sfx(JUMP_SOUND_PATH)

## 落地音效；播放期间抑制移动音效避免叠响
func _play_landing_sfx() -> void:
	_play_action_sfx(LANDING_SOUND_PATH)
	_move_sfx_blocked_until_ms = Time.get_ticks_msec() + 280  # 落地音约 0.24s，加余量

## 普攻挥击音效（职业子类覆盖返回武器音效列表，随机选一）
func _get_attack_swing_sfx_paths() -> Array[String]:
	return []

func _play_attack_swing_sfx() -> void:
	var paths := _get_attack_swing_sfx_paths()
	if paths.is_empty():
		return
	_play_action_sfx(paths[randi() % paths.size()])
	# 攻击喊声叠加（事件驱动 → AudioManager.voice 通道，不打断音效）
	var voices := _get_attack_voice_paths()
	if not voices.is_empty():
		var bus := _audio_bus()
		if bus:
			bus.emit_signal("voice_play", voices[randi() % voices.size()], -8.0, 0.0)

## 攻击喊声音效（职业子类覆盖返回角色人声列表，随机选一；空则无喊声）
func _get_attack_voice_paths() -> Array[String]:
	return []

## 普攻命中音效（职业子类覆盖返回命中音效列表，随机选一）
func _get_attack_hit_sfx_paths() -> Array[String]:
	return []

func _play_attack_hit_sfx() -> void:
	var paths := _get_attack_hit_sfx_paths()
	if paths.is_empty():
		return
	_play_action_sfx(paths[randi() % paths.size()])

## 当前装备武器类型（子类按武器 ID/equ_path 解析，基类默认返回空串）
func _get_weapon_type() -> String:
	var weapon_cfg = _equipment_config.get("weapon", {})
	if not (weapon_cfg is Dictionary):
		return ""
	var equ_path: String = weapon_cfg.get("equ_path", "")
	# equ_path 形如 equipment/character/swordman/weapon/katana/xxx.equ
	# 或 equipment/character/swordman/weapon/hsword/（lswd0900 无文件名）→ 取 weapon/ 后第一段
	if equ_path.contains("weapon/"):
		var seg := equ_path.substr(equ_path.find("weapon/") + 7)
		var slash := seg.find("/")
		if slash >= 0:
			return seg.substr(0, slash)
	return ""

func _build_nodes() -> void:
	if has_node("AnimatedSprite2D"):
		animated_sprite = $AnimatedSprite2D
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
					if not is_instance_valid(spr) or spr.is_queued_for_deletion():
						# 待删除节点（同帧先前 rebuild 的 queue_free 残留）不可复用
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
		visual_root = $Equipment if has_node("Equipment") else null
		# 场景提供 AnimatedSprite2D 时下方全构造被跳过，攻击箱/受击箱若场景未摆放则动态补齐
		#（三个职业 tscn 均无 AttackHitBox/HurtBox 节点，缺失会导致攻击判定/受击判定失效）
		_ensure_combat_boxes()
		return

	# AnimatedSprite2D
	animated_sprite = AnimatedSprite2D.new()
	animated_sprite.centered = true
	animated_sprite.visible = false
	add_child(animated_sprite)

	# Equipment sprites (optional, skin included via skin.json)
	if _use_equip:
		var equip_root := Node2D.new()
		equip_root.name = "Equipment"
		add_child(equip_root)
		visual_root = equip_root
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

	# 攻击箱/受击箱（全构造路径：场景未提供 AnimatedSprite2D 时）
	_ensure_combat_boxes()


## 动态补齐攻击箱（AttackHitBox）与受击箱（HurtBox）：场景未摆放时创建。
## 攻击箱 layer=4/mask=64（玩家攻击 → 敌人受击），受击箱 layer=32/mask=8（敌人攻击 → 玩家受击）。
func _ensure_combat_boxes() -> void:
	if not is_instance_valid(attack_hit_box):
		attack_hit_box = Area2D.new()
		attack_hit_box.collision_layer = 4
		attack_hit_box.collision_mask = 64
		attack_hit_box.monitoring = false
		attack_hit_box.area_entered.connect(_on_attack_area_entered)
		var hit_rect := RectangleShape2D.new()
		hit_rect.size = HITBOX_SIZE
		var hit_collision := CollisionShape2D.new()
		hit_collision.shape = hit_rect
		attack_hit_box.add_child(hit_collision)
		add_child(attack_hit_box)
	if not is_instance_valid(hurt_box):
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


## 创建角色调试节点（F3 切换显示）：展示状态机当前/上一状态、连击、冲刺、
## 跳跃、资源与动画帧，并记录最近状态切换历史。测试用，正式版可移除。
func _create_debug_node() -> void:
	if is_instance_valid(debug_node):
		return
	# 优先复用场景中直接摆放的 DebugInfo 节点（位置由场景/编辑器决定，脚本不改动）；
	# 没有（如代码动态创建的角色）则兜底动态生成，并应用默认偏移
	debug_node = get_node_or_null("DebugInfo") as CharacterDebug
	if not is_instance_valid(debug_node):
		debug_node = CharacterDebug.new()
		debug_node.position = CharacterDebug.DEFAULT_OFFSET
		debug_node.size = CharacterDebug.DEFAULT_SIZE
		add_child(debug_node)


## 状态枚举 → 可读名称
func _state_name(state: State) -> String:
	var keys := State.keys()
	var idx := int(state)
	return keys[idx] if idx >= 0 and idx < keys.size() else "UNKNOWN"


## 在 SpriteFrames 中按忽略大小写查找动画名（找不到返回空串）。
func _find_animation_case_insensitive(name: String) -> String:
	if animated_sprite == null or animated_sprite.sprite_frames == null or name.is_empty():
		return ""
	var target := name.to_lower()
	for n in animated_sprite.sprite_frames.get_animation_names():
		if String(n).to_lower() == target:
			return String(n)
	return ""


## 连击模式开关：false=打断式（X 立即切段，男鬼/女鬼原行为）；true=预输入式（段播完切段 + 等待窗口，女枪）
func _use_buffered_combo() -> bool:
	return false


## 预输入式连击：段播完的等待窗口时长（秒）。窗口内按 X 接下一段，超时回待机。
func _combo_hold_window() -> float:
	return 0.6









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
		if not is_instance_valid(animated_sprite):
			return  # 编辑器下 _ready 可能尚未完成（或已被中途错误打断），跳过预览
		_editor_animate(delta)
		return

	# 方向键边沿检测（每帧更新，供双击冲刺判定；与移动逻辑一致，不用 Input Map action）
	_key_just_left = Input.is_key_pressed(KEY_LEFT) and not _key_prev_left
	_key_just_right = Input.is_key_pressed(KEY_RIGHT) and not _key_prev_right
	_key_just_up = Input.is_key_pressed(KEY_UP) and not _key_prev_up
	_key_just_down = Input.is_key_pressed(KEY_DOWN) and not _key_prev_down
	_key_prev_left = Input.is_key_pressed(KEY_LEFT)
	_key_prev_right = Input.is_key_pressed(KEY_RIGHT)
	_key_prev_up = Input.is_key_pressed(KEY_UP)
	_key_prev_down = Input.is_key_pressed(KEY_DOWN)

	# I 键边沿检测：切换装备栏 UI 显示/隐藏
	var i_pressed := Input.is_key_pressed(KEY_I)
	if i_pressed and not _key_prev_i:
		if _equip_ui:
			_equip_ui.visible = not _equip_ui.visible
			if _equip_ui.visible and _equip_ui.has_method("refresh"):
				_equip_ui.refresh()  # 打开时刷新当前穿戴图标
	_key_prev_i = i_pressed

	# M 键边沿检测：切换个人信息窗口显示/隐藏
	var m_pressed := Input.is_key_pressed(KEY_M)
	if m_pressed and not _key_prev_m:
		if _userinfo_ui:
			_userinfo_ui.visible = not _userinfo_ui.visible
			if _userinfo_ui.visible and _userinfo_ui.has_method("refresh"):
				_userinfo_ui.refresh()  # 打开时刷新属性面板
	_key_prev_m = m_pressed

	# K 键边沿检测：切换技能栏窗口显示/隐藏（打开时刷新转职+技能网格）
	var k_pressed := Input.is_key_pressed(KEY_K)
	if k_pressed and not _key_prev_k:
		if _skillshop_ui:
			_skillshop_ui.visible = not _skillshop_ui.visible
			if _skillshop_ui.visible and _skillshop_ui.has_method("open"):
				_skillshop_ui.open()  # 打开时重新读取玩家转职并重建技能网格
	_key_prev_k = k_pressed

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
				if current_state == State.Move:
					_change_state(State.Stay)
		else:
			running_stop_timer = 0.0

	# Update skill cooldowns
	if SkillManager.instance:
		SkillManager.instance._update(delta)

	# 落地音效抑制期结束后：若仍处于移动状态且移动音效未播，恢复走路/跑步声
	if _move_sfx_blocked_until_ms > 0 and Time.get_ticks_msec() >= _move_sfx_blocked_until_ms:
		_move_sfx_blocked_until_ms = 0
		var am := _audio_manager()
		if (am == null or not am.is_loop_sfx_playing()) and current_state in [State.Move, State.Dash]:
			_update_move_sfx(current_state)

	# Jump Z-axis visual
	if is_jumping:
		jump_velocity += jump_gravity * delta
		jump_z += jump_velocity * delta
		if jump_z <= 0:
			jump_z = 0
			is_jumping = false
			_play_landing_sfx()
			if current_state == State.Jump:
				_change_state(State.Move if _has_move_input() else State.Stay)
		animated_sprite.position.y = -jump_z
		if is_instance_valid(visual_root) and visual_root != animated_sprite:
			visual_root.position.y = -jump_z
		# 空中水平移动（仅 JUMP 状态，JUMP_ATTACK 锁定方向）
		if current_state == State.Jump and is_jumping:
			_apply_air_movement()

	# Combo window timer
	if combo_timer > 0:
		combo_timer -= delta

	# Hit timer
	if current_state == State.Damage1:
		hit_timer -= delta
		if hit_timer <= 0:
			_change_state(State.Jump if is_jumping else (State.Move if _has_move_input() else State.Stay))
		return

	# Skill playing - block interrupts
	if skill_playing:
		if !animated_sprite.is_playing():
			var in_skill_active := current_state == State.SkillActive and current_skill_data \
					and not _skill_anim_queue.is_empty()
			if in_skill_active and current_skill_data.key_chain \
					and _skill_combo_step + 1 < _skill_anim_queue.size():
				# 按键连段技能：段播完停在原地，窗口内按技能键进下一段（超时回 Stay）
				if _skill_combo_timer <= 0.0:
					_skill_combo_timer = SKILL_COMBO_WINDOW
				_skill_combo_timer -= delta
				if _skill_combo_timer > 0.0:
					var z_pressed := Input.is_key_pressed(KEY_Z)
					if z_pressed and not _key_prev_z:
						_try_use_skill(0)
					_key_prev_z = z_pressed
					return
				_skill_combo_timer = 0.0
			elif in_skill_active and not current_skill_data.key_chain \
					and _skill_anim_queue.size() > 1:
				# 自动连播技能：段播完等 animation_finished 信号续播下一段（不抢先清理）
				return
			skill_playing = false
			current_skill_data = null
			_change_state(State.Stay)
		return

	# Attack state: 攻击中按 X 追加下一段连招（按一次为一段）；动画播完自动结束
	var attack_states := _get_attack_states()
	if current_state in attack_states:
		_handle_input()
		if !animated_sprite.is_playing():
			if _use_buffered_combo():
				# 预输入式（女枪）：动画停住且连击窗口超时才回待机（窗口内保持末帧等待 X）
				if combo_timer <= 0:
					combo_step = 0
					_change_state(State.Stay)
			else:
				# 打断式（男鬼/女鬼原行为）：动画停住即回待机
				combo_step = 0
				_change_state(State.Stay)
		return

	if current_state == State.JumpAttack:
		if !animated_sprite.is_playing():
			_change_state(State.Jump if is_jumping else State.Stay)
		return

	# Dash 位移：按住方向键保持 Dash，松开退出（不自动松开）；冲刺中可上下移动
	if current_state == State.Dash:
		if !_is_dash_dir_held():
			velocity = Vector2.ZERO
			_change_state(State.Stay)
			return
		var vy := (1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0) - (1.0 if Input.is_key_pressed(KEY_UP) else 0.0)
		velocity = Vector2(DASH_SPEED * (1.0 if facing_right else -1.0), vy * SPEED)
		move_and_slide()
		# Scene boundary (与地面移动一致)
		if _use_viewport_clamp:
			var _vp := get_viewport_rect().size
			if _vp.x > 0 and _vp.y > 0:
				position = position.clamp(Vector2(40, 40), _vp - Vector2(40, 40))
		return

	# SKILL_ACTIVE cleanup
	if current_state == State.SkillActive and !skill_playing:
		_change_state(State.Stay)
		return

	if current_state == State.Dead:
		death_timer -= delta
		if death_timer <= 0:
			_on_death_timer_end()
		return

	# Input: only in non-action states
	if current_state not in attack_states + [State.Skill1, State.Skill2, State.SkillActive, State.Dash, State.Dead]:
		_handle_input()


# ============================================================================
# Editor animation (manual timer for @tool preview)
# ============================================================================

func _editor_animate(delta: float) -> void:
	if not is_instance_valid(animated_sprite):
		return  # 节点未构建（_ready 未完成），防御
	# 隐藏 AnimatedSprite2D 自身，由 BodySprite + 各层 Sprite2D 显示
	animated_sprite.visible = false
	# 跟随用户在 AnimatedSprite2D inspector 中选择的动画
	var current_anim := animated_sprite.animation

	# 动画切换：按需加载新动画帧并重建 SpriteFrames
	if current_anim != _editor_anim_name:
		_editor_set_animation(current_anim)
		return

	var clip: Dictionary = _anim_clips_data.get(current_anim, {}) if _anim_clips_data is Dictionary else {}
	if clip.is_empty():
		return
	var fps: float = clip.get("fps", 8.0)
	var frame_count: int = clip.get("count", 0)
	if frame_count <= 0:
		return

	# 用户在 inspector 手动改了 frame（选帧看碰撞箱）→ 采纳并暂停自动走帧，
	# 否则下一帧会被自动播放覆盖。改动画名即恢复自动播放。
	if animated_sprite.frame != _editor_anim_frame:
		_editor_anim_frame = animated_sprite.frame
		_editor_anim_timer = 0.0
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
	# 转职切换（T 键循环，0=基础 → 1..N 转职）
	var t_down := Input.is_key_pressed(KEY_T)
	if t_down and not _key_prev_t:
		var names := _get_growtype_names()
		if names.size() > 1:
			set_growtype((growtype_index + 1) % names.size())
	_key_prev_t = t_down

	# 指令输入喂入（方向边沿 + 终结键）：→→+Z / ↓↑+Z 等 DNF 指令技能
	var just_dir := _get_just_pressed_dir()
	var z_down := Input.is_key_pressed(KEY_Z)
	var x_down := Input.is_key_pressed(KEY_X)
	var space_down := Input.is_key_pressed(KEY_SPACE)
	if _skill_input:
		_skill_input.feed(just_dir, z_down and not _key_prev_z, x_down and not _key_prev_x,
			space_down and not _key_prev_space, false)
	# 终结键按下 → 先查指令表（命中则施放技能并返回；未命中走原逻辑）
	if (z_down and not _key_prev_z) or (x_down and not _key_prev_x) or (space_down and not _key_prev_space):
		var key := ""
		if z_down and not _key_prev_z:
			key = "Z"
		elif x_down and not _key_prev_x:
			key = "X"
		elif space_down and not _key_prev_space:
			key = "Space"
		if key != "" and _try_cast_by_command(key):
			_key_prev_z = z_down
			_key_prev_x = x_down
			_key_prev_space = space_down
			return

	# Attack combo (X)：进入"击"（hit）的起始状态
	if Input.is_action_just_pressed("attack"):
		if current_state in [State.Stay, State.Move]:
			combo_step = 1
			_attack_hit = 1
			_change_state(_attack_states_of_hit(1, _get_max_combo())[0])
		elif current_state == State.Jump and is_jumping:
			_change_state(State.JumpAttack)
		elif current_state in _get_attack_states() and combo_step < _get_max_combo():
			# 预输入最多提前 1 击：快速连按 X 不会跳过中间击（combo_step 封顶 = 当前击+1），
			# 否则播完击1会直接跳到末击
			combo_step = mini(combo_step + 1, _attack_hit + 1)
			if _use_buffered_combo():
				# 预输入式（女枪）：播放中不切段（播完由 _on_anim_finished 切换）；
				# 动画已播完停在末帧（连击等待窗口内）→ 立即切下一击
				if not animated_sprite.is_playing():
					_attack_hit = combo_step
					_change_state(_attack_states_of_hit(combo_step, _get_max_combo())[0])
			else:
				# 打断式（男鬼/女鬼原行为）：X 按下立即切下一击
				_attack_hit = combo_step
				_change_state(_attack_states_of_hit(combo_step, _get_max_combo())[0])
			return

	# Skill1 (Z)：主动技能（无指令匹配时的兜底 = slot 0；攻击中 _try_use_skill 会拒绝）
	if z_down and not _key_prev_z:
		_trigger_skill(0)
	_key_prev_z = z_down
	_key_prev_x = x_down
	_key_prev_space = space_down
	if z_down:
		return

	# Jump (C)：攻击中不可跳跃打断（攻击锁定，仅 X 可追加连段）
	if Input.is_action_just_pressed("jump") and not is_jumping and current_state not in _get_attack_states():
		_start_jump()
		return

	if current_state in [State.Stay, State.Move]:
		if not running:
			var just_pressed_dir := _get_just_pressed_dir()
			if just_pressed_dir != Vector2.ZERO:
				var now := Time.get_ticks_msec() / 1000.0
				if just_pressed_dir == last_dir_pressed and (now - last_dir_press_time) <= DOUBLE_TAP_WINDOW:
					if just_pressed_dir.x != 0.0:
						# 左右双击 → 立即进入 Dash（按住方向键保持冲刺，松开退出）
						dash_arm_dir = just_pressed_dir
						_start_dash()
						return
					else:
						# 上下双击保持原 sprint 行为
						running = true
						running_stop_timer = 0.0
						run_started.emit()
						if current_state == State.Move:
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
			if current_state != State.Move:
				_change_state(State.Move)
		else:
			velocity = Vector2.ZERO
			if current_state != State.Stay:
				_change_state(State.Stay)
		move_and_slide()
		# Scene boundary (可在场景脚本中置 false 以使用自定义边界)
		if _use_viewport_clamp:
			var _vp := get_viewport_rect().size
			if _vp.x > 0 and _vp.y > 0:
				position = position.clamp(Vector2(40, 40), _vp - Vector2(40, 40))


# ============================================================================
# Skill cast
# ============================================================================

## 指令施放：终结键按下时查指令表（方向缓冲 + 键），命中则施放技能。
## 返回是否命中（命中后调用方不再走普攻/原 Z 逻辑）。
func _try_cast_by_command(key: String) -> bool:
	_build_skill_command_table()
	if _skill_command_table.is_empty() or _skill_input == null:
		return false
	# 收集当前缓冲的方向序列，从长到短尝试匹配（仅非空序列；
	# 纯键技能只在缓冲为空时兜底，避免 →→+Z 错配成纯 Z）
	var dir_buf: Array = _skill_input.get_dir_buffer()
	var best: String = ""
	for cut in range(dir_buf.size(), 0, -1):
		var seq: Array = dir_buf.slice(dir_buf.size() - cut)
		var sig: String = _skill_seq_key(seq, key)
		if _skill_command_table.has(sig):
			best = _skill_command_table[sig]
			break
	if best == "" and dir_buf.is_empty():
		var plain: String = _skill_seq_key([], key)
		if _skill_command_table.has(plain):
			best = _skill_command_table[plain]
	if best == "":
		return false
	# 纯键技能（无方向）也允许（如 Z=上挑）——但优先方向指令
	var skill := _build_skill_data(best)
	if not skill:
		return false
	_try_cast_skill(skill)
	_skill_input.clear()
	return true


## 指令签名：方向序列 + 终结键 → "R,R,Z"
func _skill_seq_key(seq: Array, key: String) -> String:
	if seq.is_empty():
		return key
	return ",".join(seq) + "," + key


## 构建指令表：按当前转职过滤技能（_skills.json command_seq + growtype 归属 +
## 动画存在于 anim_clips），同指令冲突时保留更专属（growtype 槽数少）的技能
func _build_skill_command_table() -> void:
	if _skill_roster_loaded:
		return
	_skill_roster_loaded = true
	_skill_command_table.clear()
	var clips := _anim_clips_data
	for skill_key: String in _get_skills_json():
		var entry: Variant = _get_skills_json().get(skill_key)
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		if d.get("type", "") != "[active]":
			continue
		var seq: Variant = d.get("command_seq")
		if not (seq is Dictionary) or (seq as Dictionary).is_empty():
			continue
		# 转职归属：growtype 含当前槽或基础槽 0（JSON 数值解析为 float，int() 归一比较）
		var gts: Array = d.get("growtype", [])
		var in_growtype := false
		for gv in gts:
			if int(gv) == growtype_index or int(gv) == 0:
				in_growtype = true
				break
		if not in_growtype:
			continue
		# 动画必须存在于 anim_clips（大小写敏感，与 _collect_frames_for_anim 一致）
		var anims: Array = d.get("animation", [])
		if anims.is_empty() or not clips.has(String(anims[0])):
			continue
		var dirs: Array = (seq as Dictionary).get("dirs", [])
		var k: String = (seq as Dictionary).get("key", "")
		if k == "":
			continue
		var sig: String = _skill_seq_key(dirs, k)
		if not _skill_command_table.has(sig):
			_skill_command_table[sig] = skill_key
		elif gts.size() < (_get_skills_json().get(_skill_command_table[sig], {}) as Dictionary).get("growtype", []).size():
			# 冲突：更专属（growtype 槽数更少）的技能胜出
			_skill_command_table[sig] = skill_key


## 切换转职：重建指令表（0=基础，1~N=转职索引）
func set_growtype(idx: int) -> void:
	if idx == growtype_index:
		return
	growtype_index = idx
	_skill_roster_loaded = false
	_build_skill_command_table()
	var names := _get_growtype_names()
	if idx >= 0 and idx < names.size():
		log.info("转职切换: {}（槽 {}）", names[idx], idx)


## 子类提供转职名列表（[0]=基础职业，[1..N]=转职）；默认空（无转职）
func _get_growtype_names() -> Array:
	return []


## 子类提供技能清单（skill key 列表，指令表构建用）；默认空
func _get_skill_roster() -> Array[String]:
	return []


func _try_use_skill(slot: int) -> void:
	if slot < 0 or slot >= equipped_skills.size():
		return
	var skill: SkillData = equipped_skills[slot]
	if not skill:
		return
	_try_cast_skill(skill)


## 施放技能核心（slot 与指令两条路径共用）：
## 按键连段推进 / 状态与 MP 冷却检查 / 进入 SkillActive / 特效 / 音效
func _try_cast_skill(skill: SkillData) -> void:
	if not skill:
		return

	# 按键连段技能：段播完停在原地，窗口内再按技能键 → 进下一段（不重复扣 MP/冷却）
	if skill.key_chain and current_state == State.SkillActive and _skill_combo_timer > 0 \
			and _skill_combo_step + 1 < _skill_anim_queue.size():
		_skill_combo_step += 1
		_skill_combo_timer = 0.0
		_play_animation(State.SkillActive)
		# 重播当前段特效（按段裁剪帧范围）
		var fx := _get_skill_effect_cfg(skill.skill_id)
		if not fx.is_empty():
			_play_skill_effect(fx, _skill_combo_step)
		return

	if current_state not in [State.Stay, State.Move]:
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
	# 多段技能动画队列：animation_names 非空时按序播放（按键推进，非自动衔接）
	_skill_anim_queue.clear()
	_skill_anim_queue.assign(skill.animation_names)
	_skill_combo_step = 0
	_skill_combo_timer = 0.0
	skill_playing = true
	_change_state(State.SkillActive)
	skill_used.emit(skill.skill_id)

	# 播放技能特效（packed atlas + manifest）
	var fx := _get_skill_effect_cfg(skill.skill_id)
	if not fx.is_empty():
		_play_skill_effect(fx)

	# 技能音效（sound 字段 → AudioManager.sfx 事件）
	_play_skill_sfx(skill.skill_id)


## 技能音效：_skills.json 的 sound 字段（effect 音效 ogg），AudioManager.sfx 事件播放
func _play_skill_sfx(skill_key: String) -> void:
	var entry: Variant = _get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return
	var snd: Variant = (entry as Dictionary).get("sound")
	if not (snd is String) or snd == "":
		return
	var base: String = get_script().resource_path.get_base_dir().path_join("sound/effect/")
	var bus: Node = get_tree().root.get_node_or_null("EventBus")
	if bus:
		bus.emit_signal("sfx_play", base + snd, 0.0, 0.0)


## 按槽位触发技能：子类 _get_skill_key 决定技能，缺 SkillData 时从 {职业}_skills.json 构建
func _trigger_skill(slot: int) -> void:
	if slot < 0 or slot >= equipped_skills.size():
		return
	if equipped_skills[slot] == null:
		equipped_skills[slot] = _build_skill_data(_get_skill_key(slot))
	_try_use_skill(slot)


## 子类提供技能槽位对应的 skill key（默认无技能）
func _get_skill_key(_slot: int) -> String:
	return ""


## 读取 {职业}_skills.json（技能 JSON，含 effect 字段），带 BOM 剥离与缓存
func _get_skills_json() -> Dictionary:
	if _skills_json_loaded:
		return _skills_json
	_skills_json_loaded = true
	var json_path: String = get_script().resource_path.get_base_dir().path_join(
		get_script().resource_path.get_file().get_basename() + "_skills.json"
	)
	var file := FileAccess.open(json_path, FileAccess.READ)
	if not file:
		return _skills_json
	var t: String = file.get_as_text()
	if t.length() > 0 and t.unicode_at(0) == 0xFEFF:
		t = t.substr(1)
	var d: Variant = JSON.parse_string(t)
	if d is Dictionary:
		_skills_json = d
	return _skills_json


## 从技能 JSON 构建 SkillData。MP/冷却来自 .skl [dungeon] 段提取（inject_skill_balance.py）。
func _build_skill_data(skill_key: String) -> SkillData:
	var entry: Variant = _get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return null
	var sd := SkillData.new()
	sd.skill_id = skill_key
	sd.name = (entry as Dictionary).get("name", "")
	var anims: Array = (entry as Dictionary).get("animation", [])
	sd.animation_names.assign(anims)
	sd.animation_name = anims[0] if not anims.is_empty() else ""
	sd.key_chain = (entry as Dictionary).get("key_chain", false)
	sd.mp_cost = int((entry as Dictionary).get("mp_cost", 0))
	sd.cooldown = float((entry as Dictionary).get("cooldown", 0.0))
	return sd


## 技能 JSON 的 effect 字段（{"dir","anims"}）
func _get_skill_effect_cfg(skill_key: String) -> Dictionary:
	var entry: Variant = _get_skills_json().get(skill_key)
	if entry is Dictionary:
		var fx: Variant = (entry as Dictionary).get("effect", {})
		if fx is Dictionary:
			return fx as Dictionary
	return {}


# ============================================================================
# Jump
# ============================================================================

func _start_jump() -> void:
	is_jumping = true
	jump_z = 0.0
	jump_velocity = JUMP_HEIGHT * 2.0 / JUMP_DURATION
	jump_gravity = -jump_velocity * 2.0 / JUMP_DURATION
	_play_jump_sfx()
	_change_state(State.Jump)


## 是否有任意方向输入（供跳跃落地/空中移动判定）
func _has_move_input() -> bool:
	return _get_move_dir().length() > 0.1


## 方向键输入向量
func _get_move_dir() -> Vector2:
	return Vector2(
		(1.0 if Input.is_key_pressed(KEY_RIGHT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_LEFT) else 0.0),
		(1.0 if Input.is_key_pressed(KEY_DOWN) else 0.0) - (1.0 if Input.is_key_pressed(KEY_UP) else 0.0)
	)


## 空中水平移动：仅处理 X 轴（左右），速度按 AIR_CONTROL_MULTIPLIER 衰减，并同步转向
func _apply_air_movement() -> void:
	velocity.y = 0.0  # 清除地面残留 Y 速度，空中仅水平移动
	var dir := _get_move_dir()
	if dir.x != 0:
		velocity.x = dir.x * SPEED * AIR_CONTROL_MULTIPLIER
		facing_right = dir.x >= 0
		animated_sprite.flip_h = not facing_right
		_on_animated_frame_changed()  # 同步装备图层 flip_h
	else:
		velocity.x = move_toward(velocity.x, 0.0, SPEED * 2.0 * get_process_delta_time())
	move_and_slide()
	# Scene boundary (与地面移动一致)
	if _use_viewport_clamp:
		var _vp := get_viewport_rect().size
		if _vp.x > 0 and _vp.y > 0:
			position = position.clamp(Vector2(40, 40), _vp - Vector2(40, 40))


# ============================================================================
# Dash
# ============================================================================

func _start_dash() -> void:
	facing_right = dash_arm_dir.x >= 0.0
	animated_sprite.flip_h = not facing_right
	_on_animated_frame_changed()  # 同步装备图层 flip_h
	_change_state(State.Dash)


## Dash 方向键是否仍按住（保持 Dash 状态的条件；松开则退出）
func _is_dash_dir_held() -> bool:
	if dash_arm_dir.x < 0.0:
		return Input.is_key_pressed(KEY_LEFT)
	elif dash_arm_dir.x > 0.0:
		return Input.is_key_pressed(KEY_RIGHT)
	return false


# ============================================================================
# State switch
# ============================================================================

func _change_state(new_state: State) -> void:
	var attack_states := _get_attack_states()
	if current_state == new_state and new_state not in attack_states:
		return
	if current_state == State.Damage1:
		_cleanup_damage_state()
	previous_state = current_state
	current_state = new_state
	_update_move_sfx(new_state)
	if new_state in _get_attack_states():
		# 攻击音效仅"动作状态"播放（女枪仅射击段发声，起手无声）
		if _is_attack_action_state(new_state):
			_play_attack_swing_sfx()
	_play_animation(new_state)


# ============================================================================
# Damage handling
# ============================================================================

func _on_damage_received(damage: float, knockback: Vector2) -> void:
	if current_state == State.Damage1:
		return
	if running:
		running = false
		run_stopped.emit()
	velocity = Vector2.ZERO  # 打断 dash/移动残留速度，防止滑行
	hit_timer = stats.hit_stun_duration
	_change_state(State.Damage1)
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
	if current_state == State.Dead:
		return
	_change_state(State.Dead)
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
	# 重置跳跃残留位移（可能死在半空中）
	animated_sprite.position.y = 0.0
	if is_instance_valid(visual_root):
		visual_root.position.y = 0.0

	if is_instance_valid(hurt_box):
		hurt_box.monitoring = true
	animated_sprite.modulate = Color.WHITE
	_change_state(State.Stay)


func _return_to_main_menu() -> void:
	get_tree().change_scene_to_file("res://main/scene/main.tscn")


# ============================================================================
# Animation playback
# ============================================================================

## 跳跃动画播放速度：Jump 剪辑 fps×count 时长 vs JUMP_DURATION。
## 返回 1.0 表示正常速度；JUMP 状态下加速使整段剪辑在跳跃过程中播完。
func _jump_speed_scale(anim_name: String, state: State) -> float:
	if state != State.Jump:
		return 1.0
	var clip: Dictionary = _anim_clips_data.get(anim_name, {})
	var count: int = clip.get("count", 0)
	var fps: float = clip.get("fps", 8.0)
	if count <= 0 or fps <= 0.0 or JUMP_DURATION <= 0.0:
		return 1.0
	var clip_duration: float = count / fps
	return clip_duration / JUMP_DURATION

func _play_animation(state: State) -> void:
	# 默认动画名 = 状态名（枚举成员名即动画名）；state_animations 配置可覆盖
	var state_name := _state_name(state)
	var anim_name: String = _state_animations.get(state_name, state_name)
	match state:
		State.Move:
			if running:
				anim_name = _state_animations.get("MOVE_RUNNING", "Dash")
		State.Dead:
			anim_name = "Down"  # 死亡复用倒地动画
		State.SkillActive:
			# 多段技能：按当前段索引播放（_skill_combo_step 由按键推进）；无队列时回退 animation_name
			if current_skill_data and not _skill_anim_queue.is_empty():
				anim_name = _skill_anim_queue[clampi(_skill_combo_step, 0, _skill_anim_queue.size() - 1)]
			elif current_skill_data and animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(current_skill_data.animation_name):
				anim_name = current_skill_data.animation_name
			else:
				anim_name = "Attack1"

	# 攻击状态：状态名即动画名（枚举成员名 = 动画名，如 attack1shootdown），无需映射。
	# 发射等行为由子类监听动画播放（animation_changed）或 _is_attack_action_state 驱动。

	if animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(anim_name):
		animated_sprite.play(anim_name)
	else:
		# 动画名大小写不敏感兜底（clip 键名可能与引用大小写不同，如 Attack1 vs attack1）
		var found := _find_animation_case_insensitive(anim_name)
		if found != "":
			animated_sprite.play(found)
			anim_name = found
		# 未找到则跳过播放（保持当前帧，防御空动画）
	# 跳跃动画加速：使 Jump 剪辑时长与 JUMP_DURATION 匹配（起跳到落地正好播完）
	animated_sprite.speed_scale = _jump_speed_scale(anim_name, state)
	var attack_states := _get_attack_states()
	if state in attack_states:
		# 场景可能未提供 AttackHitBox，防御空引用
		if is_instance_valid(attack_hit_box) and attack_hit_box.has_method(&"reset_hits"):
			attack_hit_box.reset_hits()
		# 新攻击状态开始：重置攻击帧防重（重播同动画同帧也要重新回调 hook）
		_last_attack_frame_key = ""
	if state in attack_states + [State.SkillActive, State.Damage1, State.Down, State.Dead]:
		# 打断式切段时旧动画未播完会导致同 callable 连接残留（Godot 按对象+方法判定相等，
		# 忽略 bind 参数）——先检查再连接，避免重复连接报错
		var bound := _on_anim_finished.bind(state)
		if not animated_sprite.animation_finished.is_connected(bound):
			animated_sprite.animation_finished.connect(bound, CONNECT_ONE_SHOT)
	if state == State.SkillActive:
		skill_playing = true
	if state == State.Damage1:
		skill_playing = false
	# 非末击进入时开启连击窗口（攻击中按 X 可追加下一击）
	if state in attack_states and _attack_hit < _get_max_combo():
		combo_timer = ATTACK_COMBO_WINDOW


func _on_anim_finished(_state: State) -> void:
	# 连段会用 _change_state 打断上一段动画，上一段绑定的 animation_finished(ONE_SHOT)
	# 连接仍残留，会在后续动画结束时用过期状态触发——状态已切走则忽略。
	if current_state != _state:
		return
	var attack_states := _get_attack_states()
	if _state in attack_states:
		var max_combo := _get_max_combo()
		var current_hit := _attack_hit  # 当前击（进入击时设置，段内自动推进不变）
		var hit_states: Array = _attack_states_of_hit(current_hit, max_combo)
		var seg_idx := hit_states.find(_state)
		if seg_idx >= 0 and seg_idx < hit_states.size() - 1:
			# 本击内还有下一段（女枪：起手 → 射击）→ 自动衔接，不消耗输入
			_change_state(hit_states[seg_idx + 1])
			return
		# 本击结束
		if _use_buffered_combo():
			# 预输入式（女枪）：本击播完 → 有预输入（combo_step > 当前击）切下一击；
			# 否则进入连击等待窗口（窗口内按 X 接下一击，超时回待机）
			if current_hit > 0 and current_hit < max_combo:
				if combo_step > current_hit:
					_attack_hit = combo_step
					_change_state(_attack_states_of_hit(combo_step, max_combo)[0])
				else:
					combo_timer = _combo_hold_window()
				return
			else:
				combo_step = 0
				_change_state(State.Stay)
				return
		else:
			# 打断式（男鬼/女鬼原行为）
			if current_hit > 0 and current_hit < max_combo and combo_step > current_hit:
				_attack_hit = combo_step
				_change_state(_attack_states_of_hit(combo_step, max_combo)[0])
				return
			elif current_hit >= max_combo or combo_step <= current_hit:
				combo_step = 0
				_change_state(State.Stay)
				return
	elif _state == State.SkillActive:
		if current_skill_data and current_skill_data.key_chain:
			# 按键连段：段播完停在原地，启动按键窗口（窗口内按技能键进下一段，超时回 Stay）
			if not _skill_anim_queue.is_empty() and _skill_combo_step + 1 < _skill_anim_queue.size():
				_skill_combo_timer = SKILL_COMBO_WINDOW
				return
		else:
			# 自动连播：弹出当前段，若还有下一段则继续播放（一次按键播完全部段）
			if not _skill_anim_queue.is_empty():
				_skill_anim_queue.pop_front()
				if not _skill_anim_queue.is_empty() and animated_sprite.sprite_frames.has_animation(_skill_anim_queue[0]):
					_play_animation(State.SkillActive)
					# 自动连播切段：按段重播特效（当前段索引 = 总段数 - 剩余队列数）
					if current_skill_data:
						var fx := _get_skill_effect_cfg(current_skill_data.skill_id)
						if not fx.is_empty():
							var cur_seg: int = current_skill_data.animation_names.size() - _skill_anim_queue.size()
							_play_skill_effect(fx, cur_seg)
					return
		skill_playing = false
		current_skill_data = null
		_change_state(State.Stay)
		return
	elif _state == State.JumpAttack:
		_change_state(State.Jump if is_jumping else (State.Move if _has_move_input() else State.Stay))
		return
	elif _state == State.Damage1:
		_change_state(State.Jump if is_jumping else (State.Move if _has_move_input() else State.Stay))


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
	# 非连续帧动画：实际 body 帧号从精确序列取（如 113,114,115,116,118...）
	var seq: Array = anim_frame_seq.get(anim_name, [])
	var actual_idx: int = int(seq[local_frame]) if not seq.is_empty() and local_frame < seq.size() else start_frame + local_frame

	if attack_hit_box:
		var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
		# 攻击判定：仅攻击动画激活（attack_frame_config = 手工 attack_frames 帧范围）。
		# .ani 的 DAMAGE BOX 是受击碰撞箱（hurtbox），不用于攻击判定——攻击箱用
		# 固定 HITBOX_OFFSET/SIZE（或将来独立的攻击 box 数据）。
		if anim_name in attack_frame_config:
			var frame_range: Array = attack_frame_config[anim_name]
			var frame_active := (
				local_frame >= int(frame_range[0]) and local_frame <= int(frame_range[1])
			)
			# 近战判定开关：枪手类角色关闭（改由子弹承担伤害），近战角色默认开启
			attack_hit_box.monitoring = frame_active and _attack_hitbox_enabled(anim_name)
			if frame_active:
				_update_hitbox_frame(anim_name, local_frame, facing_sign)
				# 同帧防重：_on_animated_frame_changed 会被多处直接调用，仅帧变化时回调 hook
				var atk_key := anim_name + ":" + str(local_frame)
				if atk_key != _last_attack_frame_key:
					_last_attack_frame_key = atk_key
					_on_attack_frame(anim_name, local_frame, facing_sign)
		else:
			attack_hit_box.monitoring = false

	# DAMAGE BOX = 受击碰撞箱：每帧同步角色受击判定（随动画姿态变化）
	_update_hurtbox_frame(anim_name, local_frame)

	# body 渲染已移交给 skin 装备层

	# 初始化身体锚点参考（默认动画首帧 body 中心，对应 .ani 的 IMAGE_POS 恒定锚点）
	if not _body_ref_ready and not body_coords.is_empty():
		var ref_start: int = anim_start_frames.get(_default_anim, 0)
		if ref_start < body_coords.size():
			var rb: Dictionary = body_coords[ref_start]
			_body_ref_center = Vector2(float(rb.x) + float(rb.w) / 2.0, float(rb.y) + float(rb.h) / 2.0)
			_body_ref_ready = true

	# 每动画锚点参考 = 基础参考 + (当前动画 image_pos - Stay image_pos)
	var _ref_center := _body_ref_center
	var _clip_pos: Variant = _anim_clips_data.get(anim_name, {}).get("image_pos", [])
	var _stay_pos: Variant = _anim_clips_data.get(_default_anim, {}).get("image_pos", [])
	if _clip_pos is Array and _clip_pos.size() >= 2 and _stay_pos is Array and _stay_pos.size() >= 2:
		_ref_center += Vector2(float(_clip_pos[0]) - float(_stay_pos[0]), float(_clip_pos[1]) - float(_stay_pos[1]))

	# Update equipment layers (from config.equipment.*.layers)
	if _use_equip:
		for part_name: String in _equip_layer_sprites.keys():
			var part_sprites: Dictionary = _equip_layer_sprites[part_name]
			var part_coords: Dictionary = _equip_layer_coords.get(part_name, {})
			var part_textures: Dictionary = _equip_layer_textures.get(part_name, {})
			for layer_id: String in part_sprites.keys():
				var spr_v: Variant = part_sprites[layer_id]
				if not is_instance_valid(spr_v):
					part_sprites.erase(layer_id)  # 惰性清理 freed 引用（防御，正常路径不应出现）
					continue
				var spr: Sprite2D = spr_v as Sprite2D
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
					# 锚点修正：每动画参考锚点，保持头部/躯干固定（对应 .ani 的 IMAGE_POS）
					var anchor_x: float = (float(b.x) + float(b.w) / 2.0) - _ref_center.x
					var anchor_y: float = (float(b.y) + float(b.h) / 2.0) - _ref_center.y
					var fx: float = offset_x if not animated_sprite.flip_h else -offset_x
					var ax: float = anchor_x if not animated_sprite.flip_h else -anchor_x
					spr.position = Vector2(fx + ax, offset_y + anchor_y)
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
	# 攻击判定：固定位置/尺寸（.ani DAMAGE BOX 是受击箱，不用于攻击）
	attack_hit_box.position = Vector2(HITBOX_OFFSET.x * facing_sign, HITBOX_OFFSET.y)
	var hit_collision := attack_hit_box.get_child(0) as CollisionShape2D
	if hit_collision and hit_collision.shape is RectangleShape2D:
		hit_collision.shape.size = HITBOX_SIZE


## 攻击箱命中敌人（HurtBox 进入）时播放武器命中音效
func _on_attack_area_entered(_area: Area2D) -> void:
	_play_attack_hit_sfx()


## 攻击激活帧回调 hook：attack_frame_config 帧范围内每帧调用（子类可覆盖，
## 如枪手在射击帧发射子弹）。同动画同帧只回调一次由调用侧保证（帧变化才触发）。
func _on_attack_frame(_anim_name: String, _local_frame: int, _facing_sign: float) -> void:
	pass


## 近战判定开关 hook：返回 false 时攻击帧不激活 AttackHitBox（子弹类角色用），默认开启
func _attack_hitbox_enabled(_anim_name: String) -> bool:
	return true


## DAMAGE BOX → 受击碰撞箱：每帧把角色的受击判定同步到该动画/帧的 box 并集
## hitboxes 已整合进 anim_clips[anim].hitboxes（动画属性内嵌，不再独立顶层键）
func _update_hurtbox_frame(anim_name: String, local_frame: int) -> void:
	if hurt_box == null:
		return
	var clip: Variant = _anim_clips_data.get(anim_name)
	if not (clip is Dictionary):
		return
	var box_data: Variant = (clip as Dictionary).get("hitboxes")
	if not (box_data is Dictionary):
		return
	var combined := _combined_box((box_data as Dictionary).get(str(local_frame)))
	if combined.is_empty():
		# 该动画无 DAMAGE BOX：受击箱重置为默认，避免残留上一动画的尺寸
		hurt_box.position = Vector2.ZERO
		var reset_col := hurt_box.get_child(0) as CollisionShape2D
		if reset_col and reset_col.shape is RectangleShape2D:
			reset_col.shape.size = COLLISION_SIZE
		return
	var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
	# 受击箱位置叠加 image_pos 差值（渲染锚点按此平移，与装备层对齐）
	var delta := _image_pos_delta(anim_name)
	hurt_box.position = Vector2(
		(float(combined.get("x", 0.0)) - delta.x) * facing_sign,
		float(combined.get("y", 0.0)) - delta.y
	)
	var collision := hurt_box.get_child(0) as CollisionShape2D
	if collision and collision.shape is RectangleShape2D:
		collision.shape.size = Vector2(
			float(combined.get("w", COLLISION_SIZE.x)),
			float(combined.get("h", COLLISION_SIZE.y))
		)


## 当前动画 image_pos 相对 Stay 的差值（渲染锚点 _ref_center 按此平移）
func _image_pos_delta(anim_name: String) -> Vector2:
	var clip_pos: Variant = _anim_clips_data.get(anim_name, {}).get("image_pos", [])
	var stay_pos: Variant = _anim_clips_data.get(_default_anim, {}).get("image_pos", [])
	if clip_pos is Array and clip_pos.size() >= 2 and stay_pos is Array and stay_pos.size() >= 2:
		return Vector2(float(clip_pos[0]) - float(stay_pos[0]), float(clip_pos[1]) - float(stay_pos[1]))
	return Vector2.ZERO


## 取一帧所有 box 的并集（包围盒）。单个 Dictionary 直接返回；数组取 min/max
func _combined_box(raw: Variant) -> Dictionary:
	var boxes: Array = []
	if raw is Dictionary:
		return raw as Dictionary
	if not (raw is Array):
		return {}
	for b: Variant in raw:
		if b is Dictionary:
			boxes.append(b)
	if boxes.is_empty():
		return {}
	var min_x: float = INF
	var min_y: float = INF
	var max_x: float = -INF
	var max_y: float = -INF
	for b in boxes:
		var bx := float(b.get("x", 0.0))
		var by := float(b.get("y", 0.0))
		var bw := float(b.get("w", 0.0))
		var bh := float(b.get("h", 0.0))
		min_x = min(min_x, bx - bw / 2.0)
		max_x = max(max_x, bx + bw / 2.0)
		min_y = min(min_y, by - bh / 2.0)
		max_y = max(max_y, by + bh / 2.0)
	return {
		"x": (min_x + max_x) / 2.0,
		"y": (min_y + max_y) / 2.0,
		"w": max_x - min_x,
		"h": max_y - min_y,
	}


# ============================================================================
# Double-tap direction detection
# ============================================================================

func _get_just_pressed_dir() -> Vector2:
	# 用原始按键边沿检测（_process 每帧更新），不依赖 Input Map action
	if _key_just_left:
		return Vector2.LEFT
	if _key_just_right:
		return Vector2.RIGHT
	if _key_just_up:
		return Vector2.UP
	if _key_just_down:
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
	var db := _get_equip_db()
	if db.is_empty():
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
		var equip_data: Variant = (db.get(part_name, {}) as Dictionary).get(equip_id)
		if not (equip_data is Dictionary):
			push_error("装扮部件 [{}] 不存在于装备库 {} 中", equip_id, part_name)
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


## 懒加载合并装备库 equipment.json（脚本所在目录），一次读取并缓存。
## 结构: { 部位名: { 装备id: {id/name/equ_path/layers/...} } }
func _get_equip_db() -> Dictionary:
	if _equip_db_loaded:
		return _equip_db
	_equip_db_loaded = true
	var script_path: String = get_script().resource_path
	var path: String = script_path.get_base_dir().path_join("equipment.json")
	if not FileAccess.file_exists(path):
		push_error("装备库不存在: " + path)
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("装备库打开失败: " + path)
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_error("装备库解析失败: " + path)
		return {}
	_equip_db = parsed
	log.info("装备库已加载: {} ({} 个部位)", path, _equip_db.size())
	return _equip_db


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
	var db := _get_equip_db()
	if db.is_empty():
		push_error("切换装扮部件失败，装备库为空")
		return
	var equip_data: Variant = (db.get(part_name, {}) as Dictionary).get(equip_id)
	if not (equip_data is Dictionary):
		push_error("切换装扮部件失败，[{}] 不存在于装备库 {} 中", equip_id, part_name)
		return
	_equipment_config[part_name] = equip_data
	log.info("切换装扮部件: {}={}  layers=[{}]", part_name, equip_id, ", ".join(equip_data.get("layers", {}).keys()))
	_rebuild_equip_nodes()
	_equip_loading = false  # 取消在途异步加载，改为同步全量重载
	_load_equipment_data()
	if animated_sprite:
		_on_animated_frame_changed()
	if _equip_ui and _equip_ui.has_method("refresh"):
		_equip_ui.refresh()  # 装扮栏同步刷新当前穿戴图标


## 背包装备入口：运行时换装 + 把当前穿戴配置写回 {职业}.json 的 config.equipment 节。
func equip_item_from_bag(part_name: String, equip_id: String) -> void:
	switch_equip_part(part_name, equip_id)
	_persist_equipment_to_json()


## 把当前穿戴（_equipment_config 的 String id）写回 {职业}.json 的 config.equipment 节。
## 用文本级替换（仅替换 equipment 节整行区域），避免 JSON 全量重写导致格式/浮点差异。
## 缩进动态采样原文件（不写死），结束行整行替换（消除双逗号）。
func _persist_equipment_to_json() -> void:
	if Engine.is_editor_hint():
		return
	var class_json_path: String = get_script().resource_path.get_base_dir().path_join(_char_name + ".json")
	if not FileAccess.file_exists(class_json_path):
		push_error("角色 json 不存在: " + class_json_path)
		return
	var text: String = FileAccess.get_file_as_string(class_json_path)
	var marker := "\"equipment\": {"
	var start: int = text.find(marker)
	if start == -1:
		push_error("未找到 equipment 节: " + class_json_path)
		return
	# 节起始行首（含原缩进）
	var line_start: int = text.rfind("\n", start) + 1
	var indent := text.substr(line_start, start - line_start)  # 原缩进（如 16 空格）
	# 深度匹配定位 equipment 节结束的 '}'（跳过字符串字面量，防误计数）
	var depth := 0
	var i := start + marker.length() - 1  # 指向 '{'
	var in_str := false
	var end := -1
	while i < text.length():
		var ch := text[i]
		if in_str:
			if ch == "\\":
				i += 1
			elif ch == "\"":
				in_str = false
		else:
			match ch:
				"\"": in_str = true
				"{": depth += 1
				"}":
					depth -= 1
					if depth == 0:
						end = i
						break
		i += 1
	if end == -1:
		push_error("equipment 节未闭合")
		return
	# 结束行行尾（原文件 equipment 节整行如 "        },"，整行替换掉）
	var line_end: int = text.find("\n", end)
	if line_end == -1:
		line_end = text.length()
	# 按 EQUIP_RENDER_ORDER 固定 11 部位顺序生成新节（缩进与原文件一致）
	var key_indent := indent + "    "
	var lines := PackedStringArray()
	lines.append("%s\"equipment\": {" % indent)
	for part_name: String in EQUIP_RENDER_ORDER:
		var v: Variant = _equipment_config.get(part_name)
		var equip_id := ""
		if v is Dictionary:
			equip_id = str(v.get("id", ""))
		lines.append("%s\"%s\": \"%s\"," % [key_indent, part_name, equip_id])
	if lines.size() > 1:
		lines[lines.size() - 1] = lines[lines.size() - 1].trim_suffix(",")
	lines.append("%s}," % indent)  # equipment 是 config 中间节，结束带逗号
	var new_section := "\n".join(lines)
	text = text.substr(0, line_start) + new_section + text.substr(line_end)
	var f := FileAccess.open(class_json_path, FileAccess.WRITE)
	if f == null:
		push_error("写回失败（文件被占用?）: " + class_json_path)
		return
	f.store_string(text)
	f.close()
	log.info("已写回装备配置: {} ({} 部位)", class_json_path, _equipment_config.size())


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
			if not is_instance_valid(spr) or spr.is_queued_for_deletion():
				# 待删除节点（同帧先前 rebuild 的 queue_free 残留）不可复用，
				# 复用会导致字典持有 freed 引用，下次渲染崩溃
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



func _load_equipment_data() -> void:
	## 同步加载全部装备（编辑器预览 / switch_equip_part 换装用）。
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
	## 从皮肤的 layers 配置加载纹理/坐标；否则用基础 body（equip/skin.json 的 body 层）。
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
	# 直接按打包产物加载（不再回退散图）
	_load_equip_layer_packed(part_name, layer_id, frames_dir)


func _load_equip_layer_packed(part_name: String, layer_id: String, frames_dir: String) -> bool:
	## 直接按打包目录加载 atlas + manifest：frames_dir = res://main/player/{char}/equipment/.../set/，atlas 在该目录下
	if frames_dir.is_empty():
		return false
	var atlas_path := frames_dir + layer_id + "_atlas.png"
	var manifest_path := frames_dir + layer_id + "_atlas.json"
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
	# 身体贴图由 equipment.skin 统一管理（body atlas + manifest）
	if not _preload_body_textures_packed():
		push_error("body atlas 加载失败（检查 equip/skin.json 的 body 层配置）")


func _preload_body_textures_packed() -> bool:
	## 从 equipment.skin 的 body 层配置取打包目录，加载 body atlas + manifest。
	## frames_dir = res://main/player/{char}/equipment/skin/，body_atlas 在该目录下
	var skin_part: Variant = _equipment_config.get("skin")
	if not (skin_part is Dictionary):
		return false
	var layer_cfg: Variant = (skin_part as Dictionary).get("layers", {}).get("body", {})
	if not (layer_cfg is Dictionary):
		return false
	var frames_dir: String = (layer_cfg as Dictionary).get("frames_dir", "")
	if frames_dir.is_empty():
		return false
	var atlas_path := frames_dir + "body_atlas.png"
	var manifest_path := frames_dir + "body_atlas.json"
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
	# body 坐标与贴图同源：manifest frames 即源 body_coords 的拷贝（x/y/w/h 一致）
	body_coords.assign(manifest_frames)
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
		var frame_seq: Array = clip.get("frames", [])
		if not frame_seq.is_empty():
			# 精确帧号序列（技能动画帧可能不连续，如 113,114,115,116,118...）
			anim_frame_seq[anim_name] = frame_seq
			anim_start_frames[anim_name] = int(frame_seq[0])
			for frame_idx: Variant in frame_seq:
				if body_texture_cache.has(int(frame_idx)):
					sf.add_frame(anim_name, body_texture_cache[int(frame_idx)])
					loaded_count += 1
		else:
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


# ============================================================================
# Skill effects (技能特效播放器：packed atlas + manifest)
# ============================================================================

## 构建特效挂载节点：Equipment 下（跟随跳跃 Z 与朝向翻转），渲染在装备层之上
func _build_effect_root() -> void:
	if _use_equip and has_node("Equipment"):
		var equip_root: Node2D = $Equipment
		if not equip_root.has_node("SkillEffects"):
			var fx_root := Node2D.new()
			fx_root.name = "SkillEffects"
			fx_root.z_index = EFFECT_Z_INDEX
			equip_root.add_child(fx_root)
		_effect_root = equip_root.get_node("SkillEffects") as Node2D
	elif not is_instance_valid(_effect_root):
		_effect_root = Node2D.new()
		_effect_root.name = "SkillEffects"
		_effect_root.z_index = EFFECT_Z_INDEX
		add_child(_effect_root)


## 播放技能特效：anims 中每个子动画一个 AnimatedSprite2D 并行播放，播完停在末帧
func _play_skill_effect(fx: Dictionary, seg_idx: int = 0) -> void:
	if not is_instance_valid(_effect_root):
		return
	# 隐藏上一技能残留的特效节点
	for n in _effect_nodes:
		if is_instance_valid(n):
			n.visible = false
			n.stop()
	# 当前段动画时长：与 _play_animation 相同的段索引逻辑（key_chain 用 _skill_combo_step 推进，自动连播 pop_front 后队首即当前段）
	var seg_duration := 0.0
	if current_skill_data and not _skill_anim_queue.is_empty() and animated_sprite.sprite_frames:
		var seg_anim: String = _skill_anim_queue[clampi(_skill_combo_step, 0, _skill_anim_queue.size() - 1)]
		# 帧时长均匀（delay 未消费，每帧 duration 默认 1.0）→ 时长 = 帧数 / fps（SpriteFrames 无 get_animation_length）
		var seg_fps := animated_sprite.sprite_frames.get_animation_speed(seg_anim)
		if animated_sprite.sprite_frames.has_animation(seg_anim) and seg_fps > 0.0:
			seg_duration = animated_sprite.sprite_frames.get_frame_count(seg_anim) / seg_fps
	var anims: Array = fx.get("anims", [])
	var dir: String = fx.get("dir", "")
	if dir.is_empty() or anims.is_empty():
		return
	var segments: Array = fx.get("segments", [])
	for anim_name in anims:
		# 按段裁剪帧范围：segments[seg_idx] = [start, end]；无 segments 配置则播全部帧
		var frame_range: Array = []
		if seg_idx >= 0 and seg_idx < segments.size() and segments[seg_idx] is Array:
			frame_range = segments[seg_idx]
		var sf := _load_effect_frames(dir, anim_name, frame_range)
		if sf == null:
			continue
		# 特效 fps 按段动画时长动态计算：特效总时长 = 动画段时长（帧数相同则同时结束）
		var fx_frames := sf.get_frame_count(anim_name)
		if seg_duration > 0.0 and fx_frames > 0:
			sf.set_animation_speed(anim_name, fx_frames / seg_duration)
		var node := _ensure_effect_node(anim_name)
		node.sprite_frames = sf
		node.position = _skill_effect_offset
		node.flip_h = animated_sprite.flip_h
		node.visible = true
		node.play(anim_name)
		# 监听播完自动隐藏，防止特效残留在画面上
		if not node.animation_finished.is_connected(_on_effect_finished.bind(node)):
			node.animation_finished.connect(_on_effect_finished.bind(node))


## 特效播完自动隐藏（一次性连接，每次 play 前重新绑定）
func _on_effect_finished(node: AnimatedSprite2D) -> void:
	if is_instance_valid(node):
		node.visible = false
		node.stop()


## 复用空闲特效节点（同名优先，避免频繁创建/释放）
func _ensure_effect_node(anim_name: String) -> AnimatedSprite2D:
	for n in _effect_nodes:
		if is_instance_valid(n) and n.name == anim_name and not n.visible:
			return n
	var n := AnimatedSprite2D.new()
	n.name = anim_name
	n.centered = true
	n.z_index = EFFECT_Z_INDEX
	_effect_root.add_child(n)
	_effect_nodes.append(n)
	return n


## 加载特效 SpriteFrames：skill 级合并 atlas + manifest（v3 格式）
## dir 形如 "assets/dnf/{char}/effect/{skill}/"，manifest 为 {skill}_atlas.json：
##   {"atlas_files":["{skill}_atlas_0.png",...], "anims":{anim:{"start":i,"count":n}},
##    "frames":[{"atlas":k,"ax":..,"ay":..,"w":..,"h":..}]}（帧级图集索引，帧按 anim 顺序平铺）
## frame_range=[start,end] 时只取该 anim 帧中的子区间（segments 分段裁剪）
func _load_effect_frames(dir: String, anim_name: String, frame_range: Array = []) -> SpriteFrames:
	var cache_key := anim_name + str(frame_range)
	if _effect_frames_cache.has(cache_key):
		return _effect_frames_cache[cache_key]
	var frames_dir := "res://" + dir
	if not frames_dir.begins_with(SOURCE_PREFIX):
		return null
	# dir 已含角色前缀 {char}/effect/{skill}/，去掉 {char}/ 段映射到角色目录
	var rel: String = frames_dir.trim_prefix(SOURCE_PREFIX)
	if rel.begins_with(_char_name + "/"):
		rel = rel.trim_prefix(_char_name + "/")
	# rel 形如 effect/{skill}/ → skill 名 = 去掉末尾斜杠后的最后一段
	var rel_trimmed: String = rel.trim_suffix("/")
	var skill_name: String = rel_trimmed.get_slice("/", rel_trimmed.get_slice_count("/") - 1) if rel_trimmed.contains("/") else rel_trimmed
	var manifest_path := _packed_prefix + rel + skill_name + "_atlas.json"
	if not FileAccess.file_exists(manifest_path):
		push_warning("特效未打包: " + skill_name + "（运行 tools/dnf/pack_atlas.gd）")
		return null
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if not f:
		return null
	var manifest: Variant = JSON.parse_string(f.get_as_text())
	if not (manifest is Dictionary):
		return null
	var anims: Dictionary = (manifest as Dictionary).get("anims", {})
	if not anims.has(anim_name):
		push_warning("特效动画不存在: " + skill_name + "/" + anim_name)
		return null
	var anim_range: Dictionary = anims[anim_name]
	var start: int = int(anim_range.get("start", 0))
	var count: int = int(anim_range.get("count", 0))
	# 帧全局索引区间（frames 平铺数组中该 anim 的帧）
	var lo: int = start
	var hi: int = start + count - 1
	# segments 分段裁剪（frame_range 是该 anim 内的子区间）
	if frame_range.size() > 1:
		lo = start + int(frame_range[0])
		hi = start + int(frame_range[1])
	var manifest_frames: Array = (manifest as Dictionary).get("frames", [])
	var atlas_files: Array = (manifest as Dictionary).get("atlas_files", [])
	var sf := SpriteFrames.new()
	sf.add_animation(anim_name)
	sf.set_animation_speed(anim_name, EFFECT_FPS)
	sf.set_animation_loop(anim_name, false)
	for i in range(lo, hi + 1):
		if i < 0 or i >= manifest_frames.size():
			continue
		var fr: Dictionary = manifest_frames[i]
		var w: int = int(fr.get("w", 0))
		var h: int = int(fr.get("h", 0))
		if w <= 1 or h <= 1:
			continue  # 1×1 占位帧跳过
		var atlas_idx: int = int(fr.get("atlas", 0))
		if atlas_idx < 0 or atlas_idx >= atlas_files.size():
			continue
		var atlas_tex: Texture2D = _load_effect_atlas_tex(_packed_prefix + rel, atlas_files[atlas_idx])
		if not atlas_tex:
			continue
		var at := AtlasTexture.new()
		at.atlas = atlas_tex
		at.region = Rect2(float(fr.get("ax", 0)), float(fr.get("ay", 0)), float(w), float(h))
		sf.add_frame(anim_name, at)
	if sf.get_frame_count(anim_name) == 0:
		push_warning("特效无有效帧: " + skill_name + "/" + anim_name)
		return null
	_effect_frames_cache[cache_key] = sf
	log.info("特效加载: {}/{} 帧={} range={} atlas×{}", skill_name, anim_name, sf.get_frame_count(anim_name), str(frame_range), atlas_files.size())
	return sf


## 加载特效图集纹理（带缓存，同一 atlas 文件复用 Texture2D）
var _effect_atlas_tex_cache: Dictionary = {}

func _load_effect_atlas_tex(packed_dir: String, atlas_file: String) -> Texture2D:
	if _effect_atlas_tex_cache.has(atlas_file):
		return _effect_atlas_tex_cache[atlas_file]
	var path := packed_dir + atlas_file
	if not FileAccess.file_exists(path):
		return null
	var tex: Texture2D = load(path) as Texture2D
	if tex:
		_effect_atlas_tex_cache[atlas_file] = tex
	return tex
