@tool
class_name BasePlayerCharacter extends CharacterBody2D

## 手搓指令总开关（方向序列+终结键 Z/X/Space、↓+C 后跳、空中Z、倒地C）。
## 2026-10-25 曾按用户要求全局锁定；2026-11-01 用户要求重新开启。
## ⚠️ 这里是唯一开关：改这一处即全局生效，禁止在别处复制一份判断或加临时解锁按钮。
const SKILL_COMMANDS_ENABLED := true

static func is_skill_command_enabled(_skill_key: String = "") -> bool:
	return SKILL_COMMANDS_ENABLED

# Export properties (migrated from PlayerCharacter.gd)
@export var stats: BaseStats
@export var character_id: String
@export var grow_type: int = 0
@export var facing_right: bool = true

# Signals
signal run_started()
signal run_stopped()
signal hp_changed(old_value: float, new_value: float, max_value: float)
signal mp_changed(old_value: float, new_value: float, max_value: float)
signal sp_changed(old_value: float, new_value: float, max_value: float)
signal speed_changed()
signal skills_changed()
signal hotbar_changed()
signal damage_taken(amount: float, source)
signal skill_used(skill_id: String)
signal level_up(level: int)
signal died()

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
	Backstep,    # 后跳 → 动画 "Backstep"（按住 ↓ + C；复用跳跃 Z 轴 + 背向水平位移）
	DashAttack,  # 女角色普通冲刺攻击；追加枚举，不改变已有状态编号。
}

# Config dictionary (subclass provides via _get_class_config())
var config: Dictionary = {}
var _normal_presentation: Dictionary = {}
var _last_normal_audio_frame: String = ""

# Config params (set by _apply_config())
var SPEED: float = 340.0
var DASH_SPEED: float = 620.0
var JUMP_HEIGHT: float = 85.0
var JUMP_DURATION: float = 0.55
# 后跳派生快照（非可调标尺）：技能力/有效重量/世界重力和Move倍率求得。
var BACKSTEP_HEIGHT: float = 0.0
var BACKSTEP_DURATION: float = 0.0
var BACKSTEP_DISTANCE: float = 0.0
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
var STATS_PATH: String = ""
# Node references
var animated_sprite: AnimatedSprite2D
var debug_node: CharacterDebug
## 碰撞箱绘制节点（场景里的 `BoxPainter` 节点；独立类 BoxPainter，反向不依赖本类）。
## 角色侧持有引用以便后续把数据推给它（如当前装备武器条目）；场景里没有该节点时为 null。
## ⚠️ 用 preload 常量而非 class_name 做类型：--script/headless 下全局类缓存未刷新时 class_name 不可见
##    （同 DnfSkillInput/Playable 的约定；重命名/新增类后尤其明显）
const BoxPainterScript := preload("res://main/player/BoxPainter.gd")
## `.ani` 盒几何的唯一换算处（左上角 + 尺寸口径）；详见 BoxGeometry 头注释
const BoxGeometryScript := preload("res://main/player/BoxGeometry.gd")
var box_painter: BoxPainterScript = null
# 可见角色渲染层（Equipment 装备根）。运行时 animated_sprite 隐藏（纯动画驱动），
# 实际可见的是 Equipment 下的 skin/coat/weapon 层——跳跃 Z 位移必须作用到这里。
var visual_root: Node2D = null
const NormalAttackAfterimage := preload("res://main/player/NormalAttackAfterimage.gd")
var _normal_attack_afterimage: NormalAttackAfterimage

# 动画进度条（头顶名字上方，tscn 根下静态 ColorRect：AnimBarBg 背景 / AnimBarFill 金色填充；
# AnimName Label 可选——进度条上方显示当前动画名，缺该节点不影响进度条）：
# 惰性解析一次（_anim_bar_resolved 哨兵防逐帧重试/告警刷屏）；tscn 里 visible=false 保编辑器干净，
# 首次成功解析后由运行时打开（_update_anim_bar 在编辑器 guard 之后调用，@tool 不会写回场景）。
var _anim_bar_bg: ColorRect = null
var _anim_bar_fill: ColorRect = null
var _anim_bar_name: Label = null
var _anim_bar_resolved: bool = false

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
var _jump_prepare_left: float = 0.0
var _jump_landing: bool = false
var _jump_phases: Dictionary = {}
var _jump_air_delta: float = 0.0
# 后跳中（与 is_jumping 同时为真：复用 Z 轴起落，额外叠加背向水平位移）
var is_backstepping: bool = false
# 后跳水平方向（±1；进入时取当时朝向的反向 = 背向）
var _backstep_dir_x: float = 1.0
var _backstep_landing: bool = false
var _backstep_phases: Dictionary = {}
var _backstep_key: String = ""
# 后跳起始 Y：位移期间锁定（后跳不产生任何向下/纵向位移）
var _backstep_y0: float = 0.0

# Hit stop（卡肉/顿帧）：命中瞬间冻结动画时钟 N ms（P0 常量，P1 改数据驱动）
# 冻结 = speed_scale 乘 0；命中判定走墙钟、到期由 Timer 唤醒（均不受节点冻结影响）
const HITSTOP_VICTIM_MS: float = 100.0   # 受方时长 ms（采用 DNF 文档值 90~100）
const HITSTOP_ATTACKER_MS: float = 60.0   # 攻方时长 ms（DNF 攻方=基础值×(2−攻速)，此处取基础值量级）
var _hitstop_until_ms: int = 0
var _anim_speed_normal: float = 1.0
var _hitstop_timer: Timer = null

# Skills
var skill_playing: bool = false
var equipped_skills: Array[SkillData] = []

## 当前转职槽索引（0=基础职业，1~N=转职；见 _get_growtype_names）
var growtype_index: int = 0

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
var _skill_anim_total: int = 0             # 本次施放**筛选后**的段总数（段索引计算用；勿用 animation_names.size()——那含被筛掉的其它武器段）

# Skill effects (packed atlas + manifest, PACKED_PREFIX 约定)
const EFFECT_FPS: float = 15.0
## 特效渲染层级：必须高过所有装备层的 z_index（= 装备数据的 layer_variation，三职业实测最大 2804），
## 否则武器/头发等高层会盖住特效（2026-09-27 用户实测：聚光被人物盖住）。
const EFFECT_Z_INDEX: int = 3000
## 特效是否采用 .ani 显示偏移 (effect.offsets) + 帧在 IMG 画布内坐标（manifest frames.x/y）。
## 模型：帧左上角 = 角色原点 + .ani(x,y) + 帧画布坐标(x,y)（随挥砍移动）；关闭则旧居中行为。
const EFFECT_USE_ANI_OFFSET: bool = true
const BaseAttributes := preload("res://common/DnfBaseAttributes.gd")
var _effect_root: Node2D = null          # 特效挂载点（Equipment/SkillEffects，跟随跳跃 Z 与朝向）
var _buff_cast_indicator: Node2D
var _buff_head_top := 0.0
var _buff_body_height := 0.0
var _runtime_effect_cache: Dictionary = {}  # 特效 SpriteFrames 缓存（键含角色/包/slug/动画/帧选）
var _effect_nodes: Array = []            # 特效节点池（多子动画并行播放）
var _effect_cast_id: int = 0             # 本次技能施放序号（延迟起播的特效据此判断是否已过时）
var _native_effect_player: Node2D = null
var _native_effect_data: Dictionary = {}
var _pending_effects: Array[Dictionary] = []
var _fx_dnf_k := Vector2.ZERO            # DNF坐标→本节点坐标平移 k（= 当前动画 image_pos + _ref_center；与装备层同一锚点数学）
var _skill_effect_offset: Vector2 = Vector2.ZERO  # 特效播放位置偏移（相对角色脚底，可调）
var _skills_json: Dictionary = {}        # {职业}_skills.json 缓存（含 effect 字段）
var _skills_json_loaded: bool = false
var _hotbar_json: Dictionary = {}        # {职业}_hotbar.json 缓存（快捷栏 action 名 → skill key）
var _hotbar_json_loaded: bool = false
var _native_skill_catalog: Dictionary = {}
var _native_skill_catalog_loaded: bool = false
const DnfSkillLoadout := preload("res://main/player/DnfSkillLoadout.gd")
var _skill_loadout := DnfSkillLoadout.new()
var _audio_map: Dictionary = {}          # config/dnf_audio_map.json 的 sounds（DNF audio.xml id → 本工程 ogg 文件名）
var _animation_audio_events: Dictionary = {}
var _unmapped_audio_warned: Dictionary = {}
var _last_skill_audio_frame := ""
var _audio_map_loaded: bool = false
# 蓄力技能（拔刀斩）：按下技能键进入蓄力（播前段动画并停在 hold 帧，聚光循环），
# 松开技能键后从 release_from 帧继续播（拔刀 + 刀身特效）。空 = 未蓄力。
var _charging_skill_key: String = ""
var _charge_hold_frame: int = -1
var _charge_release_from: int = -1
# 聚光覆盖值运行期微调（蓄力中按住 Ctrl + 方向键，Shift 加速 5px）；log 打印当前值，
# 调到贴手后把数字写进 {职业}_skills.json 的 effect.offset_overrides 即可永久生效。
var _dbg_charge_base := Vector2.ZERO
var _dbg_charge_base_set: bool = false

# Run/Dash/方向输入（组合：方向移动逻辑在 common/Playable.gd，本类持有组件）
## 方向移动组件脚本（preload 而非 class_name：--script/headless 全局类缓存未刷新时不可见）
const PlayableScript := preload("res://common/Playable.gd")
var playable = null  # Playable 组件实例（_setup 中创建，见 _sync_playable）

# 键边沿检测：**仅剩调试键 F10**（技能/窗口/方向键已全部改走 InputMap 动作 +
# `Input.is_action_just_pressed`，不再需要手工维护 prev 状态，2026-10-04 统一）
var _key_prev_f10 := false  # F10：打印素材缓存占用（NPK 读取器/解码帧/纹理/音频流）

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
const DnfAnimationClock := preload("res://common/DnfAnimationClock.gd")
var _body_clock := DnfAnimationClock.new()

# Editor animation preview state
## 编辑器预览：false（默认）= 交还 Godot 原生显示 AnimatedSprite2D 帧（可自由切动画/帧，不空白）；
## true = 脚本手动推进帧 + 装备层渲染（看"带装备的动画"，但只认 anim_clips 内的动画名）
@export var editor_preview_play: bool = false
## 编辑器预览：暂停自动走帧（仅 `editor_preview_play=true` 时有意义）。
## 勾上后帧完全由你控制——Inspector 的 `AnimatedSprite2D.Frame` 滑条，或 `BoxPainter.Scrub Frame`；
## 不勾则按 anim_clips 的 fps 自动推进（此时手动改帧会在 1/fps 秒后被覆盖）。
## 用途：定格某一帧看判定盒/对比五种 slot 读法。
@export var editor_preview_pause: bool = false

var _editor_native_mode_applied := false  # 原生帧模式是否已应用（避免每帧遍历装备层）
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
var _last_equipment_animation: StringName = &""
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
var _equip_load_generation: int = 0  # 过期异步任务不能覆盖新穿戴

# Attack frame config
var attack_frame_config: Dictionary = {}

## 攻击帧防重：记录上次已回调 hook 的 (动画, 帧)，_on_animated_frame_changed 会被
## 多处直接调用（装备层同步等），避免同帧重复触发 _on_attack_frame；新攻击段播放时重置
var _last_attack_frame_key: String = ""

# Nested config (from CharacterConfig JSON)
var _state_animations: Dictionary = {}

# 盒数据（攻击盒/受击盒）**不在这里存**：唯一来源 = 场景里的 BoxPainter 节点（见 box_painter 字段）

# Inline animation data (from class JSON config, e.g. GhostKnight_male.json)
var _anim_clips_data: Dictionary = {}
var _attack_frames_data: Dictionary = {}

# PVF 原始属性层（chr_attributes，来自角色 JSON 顶层）：玩家属性 API 的数据源
var _chr_attributes: Dictionary = {}
const DnfSpeed := preload("res://common/DnfSpeed.gd")
## 各来源的速度加成，单位为百分比点（10=+10%），不与PVF原始千分整数混用。
var _speed_bonuses: Dictionary = {}

# 身体形状（BodyShape）：角色自身的物理形状，所有场景一致；尺寸逐帧由 DNF DAMAGE BOX 数据驱动
const BODY_SHAPE_FALLBACK := Vector2(30.0, 100.0)
var _body_shape_key: String = ""

# 通用移动音效（DNF sounds_effect.npk，所有角色共用）
const MOVE_SOUND_PATH: String = "res://assets/dnf/common/sound/stonewalk_01.ogg"  # 走路（WALK_STONE）
const DASH_SOUND_PATH: String = "res://assets/dnf/common/sound/pub_run_01.ogg"    # 跑步（RUN_STONE_LOOP）

# 通用跳跃音效（common/sound/，所有角色共用）
const JUMP_SOUND_PATH: String = "res://assets/dnf/common/sound/pub_landing_01.ogg"    # 起跳
const LANDING_SOUND_PATH: String = "res://assets/dnf/common/sound/pub_landing_02.ogg" # 落地
var _equip_ui: Control = null          # 三职业共享 DnfInventoryWindow；I键开关
var _userinfo_ui: Control = null       # 个人信息窗口（UserInfoWindow；M 键 toggle）
var _skillshop_ui: Control = null      # 技能栏窗口（SkillShopWindow；K 键 toggle）
var _move_sfx_blocked_until_ms: int = 0    # 落地音效播放期间抑制移动音效（避免落地+走路声叠响）

# 默认动画（取 state_animations.IDLE，缺省 Stay）+ 编辑器/运行时需加载的帧集合
var _default_anim: String = "Stay"
var _frames_to_load: Dictionary = {}

var _char_name: String = ""        # 角色目录名（GhostKnight_male 等），运行时由脚本路径推导
var _packed_prefix: String = ""    # res://main/player/{char}/（角色目录；UI 侧取它定位 NPK/配置表）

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
## 角色配置来源。子类可覆盖提供自定义配置；
## 默认从同目录 {类名}.json 读取（CharacterConfig 组合加载：config 节 + 根级注入 + to_flat）。
func _get_class_config() -> Dictionary:
	return CharacterConfig.load_class_config(get_script().resource_path)

## Apply config from _get_class_config() into member variables.
func _apply_config() -> void:
	config = _get_class_config()
	_chr_attributes = config.get("chr_attributes", {})

	# 角色目录名 + packed 前缀：由子类脚本路径推导（res://main/player/{char}/，atlas 直接放角色目录下）
	_char_name = get_script().resource_path.get_base_dir().get_file()
	_packed_prefix = get_script().resource_path.get_base_dir() + "/"
	_normal_presentation = ConfigStore.read_dict(_packed_prefix + _char_name + ".json").get("native_normal_presentation", {})

	# 平铺字段（来自 _get_class_config() 或 CharacterConfig.to_flat()）
	ASSET_DIR = config.get("asset_dir", "")
	ANIM_DIR = config.get("anim_dir", ASSET_DIR + "animation/")
	STATS_PATH = config.get("stats_path", "")
	SPEED = config.get("speed", 340.0)
	DASH_SPEED = config.get("dash_speed", 620.0)
	JUMP_HEIGHT = config.get("jump_height", 150.0)
	JUMP_DURATION = config.get("jump_duration", 0.6)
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


# ============================================================================
# 属性 API（UI 唯一读取入口）
# ============================================================================

## chr_attributes.initial_value 键 → BaseStats 字段（属性系统接入映射）
## 角色 JSON 的初始值和成长表生成未转职属性。资源池和 UI 读取同一份计算结果。
##   三速恢复原始千分值；像素运动标尺在config.controller，不把850当px/s。
##   攻速/施放/移速分别计算，1000=1倍速；百分比来源经set_speed_bonus_percent合并。
## ⚠️ 键名陷阱（2026-09-23 考证）：`physical attack`/`physical defense`/`magical attack`/`magical defense`
##   在 PVF 里是 **力量/体力/智力/精神**（4 维主属性），**不是**物攻/物防/魔攻/魔防
##   → 故 `physical attack→attack` 实为「力量」、`physical defense→armor` 实为「体力」。
const CHR_STAT_MAP: Dictionary = {
	"HP MAX": "hp_max",
	"MP MAX": "mp_max",
	"physical attack": "attack",
	"physical defense": "armor",
	"attack speed": "attack_speed",
}

## 属性快照：基础值副本，三速合入当前百分比来源。PVF 原值用 get_chr_attributes。
## UI经此读取，不直挖player.config；调用方修改副本不会污染角色。
func get_attrs() -> Dictionary:
	var result: Dictionary = (_chr_attributes.get("initial_value", {}) as Dictionary).duplicate()
	result.merge(config.get("unadvanced_profile", {}), true)
	for key: String in DnfSpeed.KEYS:
		if result.has(key):
			result[key] = get_speed_raw(key)
	return result


func get_speed_bonus_percent(key: String) -> float:
	var total: float = 0.0
	for contribution: Dictionary in _speed_bonuses.values():
		total += float(contribution.get(key, 0.0))
	return total


func get_speed_raw(key: String) -> float:
	return DnfSpeed.effective_raw(get_attr(key, DnfSpeed.NEUTRAL_RAW), get_speed_bonus_percent(key))


func get_speed_rate(key: String) -> float:
	return DnfSpeed.rate(get_speed_raw(key))


## 同一来源替换而非累加；装备原始speed整数必须先确认单位，不直接塞进百分比接口。
func set_speed_bonus_percent(source: String, bonuses: Dictionary) -> void:
	if source.is_empty():
		return
	var accepted: Dictionary = {}
	for key: String in bonuses:
		if key in DnfSpeed.KEYS and (bonuses[key] is float or bonuses[key] is int) and is_finite(float(bonuses[key])):
			accepted[key] = float(bonuses[key])
	if accepted.is_empty():
		_speed_bonuses.erase(source)
	else:
		_speed_bonuses[source] = accepted
	_refresh_speed_attributes()


func remove_speed_bonus(source: String) -> void:
	if _speed_bonuses.erase(source):
		_refresh_speed_attributes()


func _refresh_speed_attributes() -> void:
	SPEED = DnfSpeed.movement_velocity(Vector2.RIGHT, get_speed_raw("move speed")).x
	DASH_SPEED = DnfSpeed.movement_velocity(Vector2.RIGHT, get_speed_raw("move speed"), true).x
	if stats:
		stats.move_speed = SPEED
		stats.attack_speed = get_speed_raw("attack speed")
	_sync_playable()
	if is_instance_valid(animated_sprite) and animated_sprite.sprite_frames != null:
		var anim: String = String(animated_sprite.animation)
		_set_anim_speed(_animation_speed_scale(current_state, anim))
	speed_changed.emit()

## 单个基础属性值；缺失返回 default。
func get_attr(key: String, default: float = 0.0) -> float:
	var profile: Dictionary = config.get("unadvanced_profile", {})
	if profile.has(key):
		return float(profile[key])
	var init: Dictionary = _chr_attributes.get("initial_value", {})
	return float(init.get(key, default))

## 是否拥有该基础属性。
func has_attr(key: String) -> bool:
	var init: Dictionary = _chr_attributes.get("initial_value", {})
	return init.has(key) or config.get("unadvanced_profile", {}).has(key)

## 角色 PVF 原始属性层全量（job / growtype_names / width / initial_value）。
func get_chr_attributes() -> Dictionary:
	return _chr_attributes.duplicate(true)

## 资源池运行值（HUD 用；来源 BaseStats，已按 chr 初始化）
func get_hp() -> float:
	return stats.hp if stats else 0.0

func get_hp_max() -> float:
	return stats.hp_max if stats else 0.0

func get_mp() -> float:
	return stats.mp if stats else 0.0

func get_mp_max() -> float:
	return stats.mp_max if stats else 0.0


## 用当前角色基础属性覆盖 BaseStats 可映射字段，
## 并把资源池当前值置满。仅运行时调用（编辑器 _setup 提前 return，不会写回共享 .tres）。
func _apply_chr_stats() -> void:
	if stats == null:
		return
	var init: Dictionary = _chr_attributes.get("initial_value", {})
	if init.is_empty():
		push_warning("BasePC: chr_attributes.initial_value 缺失，stats 保持 .tres 默认值")
		return
	for chr_key: String in CHR_STAT_MAP:
		if has_attr(chr_key):
			stats.set(CHR_STAT_MAP[chr_key], get_attr(chr_key))
	stats.hp = stats.hp_max
	stats.mp = stats.mp_max
	_refresh_speed_attributes()

## Return max combo hits (2, 3, or 4).
func _get_max_combo() -> int:
	return config.get("combo_count", 3)

## 所有攻击状态（用于攻击分支判断）。近战默认 = 4 段（Attack1~4，状态名=动画名）；
## 子类可覆盖（如女枪 = 起手+射击 4 状态）。
func _get_attack_states() -> Array:
	return [State.Attack1, State.Attack2, State.Attack3, State.Attack4]

## 普攻动作名钩子：状态与取消权限不变，职业增益可以选择自己的原生动作。
func _normal_attack_animation(state: State) -> String:
	var name: String = _state_name(state)
	return str(_state_animations.get(name, name))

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

## 角色初始化主入口。父类不占 `_ready` 生命周期回调——由各职业子类的
## `_ready()` 显式调用本方法，子类可在 _setup 前后插入角色特有初始化。
func _setup() -> void:
	# 碰撞箱数据源（场景静态 BoxPainter，独立类）：**编辑器/运行期都要解析**——
	# 盒数据、判定形状、绘制全由它负责；本类不再自己解析盒 JSON，也不写判定形状几何
	box_painter = get_node_or_null("BoxPainter") as BoxPainterScript
	if box_painter == null:
		push_warning("BasePC: 场景缺少 BoxPainter 节点——盒数据/判定形状都依赖它（角色 tscn 应挂一个）")
	if Engine.is_editor_hint():
		print("========== BasePC._setup() EDITOR MODE ==========")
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
		# init editor animation state
		_editor_anim_name = _default_anim
		_editor_anim_frame = 0
		_editor_anim_timer = 0.0
		if editor_preview_play:
			# 脚本接管预览：隐藏原始帧防双重渲染（身体/装备由 Sprite 层渲染），从默认动画起播
			animated_sprite.visible = false
			animated_sprite.animation = _default_anim
			animated_sprite.frame = 0
		else:
			# 原生帧模式（默认）：显示 AnimatedSprite2D 自身帧，且不碰 animation/frame ——
			# 保留场景里保存的动画与帧号，编辑器动画面板/帧列表自由切换
			animated_sprite.visible = true
		animated_sprite.frame_changed.connect(_on_animated_frame_changed) # render initial frame
		_on_animated_frame_changed()
		return

	log.info("BasePC._setup() IN  name={} class={}", name, get_class())
	# 碰撞层唯一来源 = CombatLayers（场景文件不再写裸数字；本类身体层 + BoxPainter 的 HitArea/HurtArea）
	CombatLayers.apply(self, "player")
	_apply_config()
	_skill_loadout = DnfSkillLoadout.new()
	_skill_loadout.setup(_char_name)
	growtype_index = _skill_loadout.growtype if _skill_loadout.growtype >= 0 and _skill_loadout.growtype < _get_growtype_names().size() else 0
	_resolve_equipment_ids()
	_find_equip_ui()  # 装备配置注入后绑定 UI，setup 即能显示当前穿戴
	_find_userinfo_ui()  # 个人信息窗口绑定玩家
	_find_skillshop_ui()  # 技能栏窗口绑定玩家（K 键呼出）
	_skill_input = DnfSkillInputScript.new()
	log.info("BasePC  ANIM_DIR={}  STATS={}  （动画/攻击帧均来自主 JSON 内联节）", ANIM_DIR, STATS_PATH)
	_build_nodes()
	_build_effect_root()
	if not Engine.is_editor_hint():
		_cache_buff_head_geometry()
		_buff_cast_indicator = (load("res://main/player/BuffCastIndicator.tscn") as PackedScene).instantiate()
		add_child(_buff_cast_indicator)
		_buff_cast_indicator.setup(self)
	_create_debug_node()
	if not stats:
		stats = load(STATS_PATH)
		log.info("BasePC  stats loaded: {}", stats)
	if stats:
		# 防污染：stats 常为 tscn 共享资源（ExtResource("..._base.tres")），
		# chr 覆盖前先复制成本实例私有副本，避免写回共享 .tres
		stats = stats.duplicate() as BaseStats
		_apply_chr_stats()
		SPEED = stats.move_speed
		log.info("BasePC  stats(chr) hp={}/{} mp={}/{} atk={} def={} spd={}",
			stats.hp, stats.hp_max, stats.mp, stats.mp_max, stats.attack, stats.armor, stats.move_speed)
	else:
		push_error("BasePC  stats 加载失败!")
	_build_sprite_frames()
	_load_attack_frame_config()
	# 玩家受击判定区（BoxPainter/DamageBoxes/HurtArea, layer32/mask8）：被敌人攻击盒命中 → 扣血/硬直/闪红
	var hurt_box := _hurt_box_node()
	if hurt_box and not hurt_box.damage_received.is_connected(_queue_received_damage):
		hurt_box.damage_received.connect(_queue_received_damage)
	# 攻击命中反馈：敌人 HurtBox 侧命中后回调本盒 hit_landed → 播命中音效（各职业 _get_attack_hit_sfx_paths）
	var atk_box := _attack_box_node()
	if atk_box and not atk_box.hit_resolved.is_connected(_on_attack_landed):
		atk_box.hit_resolved.connect(_on_attack_landed)
	if atk_box:
		atk_box.feedback_provider = _capture_hit_feedback
	if atk_box and not atk_box.contact_detected.is_connected(_on_attack_contact):
		atk_box.contact_detected.connect(_on_attack_contact)
	# 运行时装备层分帧懒加载（body 先出，装备逐层补全，不堵主线程）
	if _use_equip:
		_start_equip_async_load()

	animated_sprite.frame_changed.connect(_on_animated_frame_changed)
	animated_sprite.animation_finished.connect(_on_body_animation_finished)
	_change_state(State.Stay)
	_on_animated_frame_changed()

	log.info("BasePC._setup() DONE  name={}", name)

	# Damage number popup

	# Death handling
	died.connect(_on_died)

	# 技能/存档系统为 autoload（2026-10-03 收口）——启动即存在，此处无需惰性初始化
	equipped_skills.resize(6)

	level_up.connect(_on_level_up)

	# 方向移动组合组件（组合优先于继承；SPEED 已被 stats.move_speed 覆盖，故在此创建并同步）
	playable = PlayableScript.new(self)
	_sync_playable()
	_prewarm_normal_audio()

func _prewarm_normal_audio() -> void:
	if _normal_presentation.is_empty(): return
	_get_audio_map()
	var ids: Dictionary = {}
	for id: String in HitFeedback.data().get("roles", {}).get(_char_name, {}).get("audio_ids", []): ids[id] = true
	for field: String in ["swing_groups","hit_groups","voice_groups"]:
		for value: Variant in _normal_presentation.get(field, {}).values():
			for id: Variant in (value if value is Array else [value]): ids[str(id)] = true
	for alias: String in _normal_presentation.get("frame_audio_aliases", []):
		for events: Array in _anim_clips_data.get(alias, {}).get("sounds", {}).values():
			for id: String in events: ids[id] = true
	for id: String in ids:
		for event: Dictionary in _animation_audio_events.get(id, []):
			if not bool(event.get("silent", false)):
				DnfRuntimeAssets.packed_sound_stream(str(event.npk), str(event.file), _char_name)


## 同步基类速度/边界参数到 playable 组件。_setup 创建后与 _process 每帧调用，
## 场景运行期改 _use_viewport_clamp/SPEED 等由下一帧生效。
func _sync_playable() -> void:
	if playable == null:
		return
	playable.speed = SPEED
	playable.dash_speed = DASH_SPEED
	playable.dnf_movement = true
	playable.dnf_move_raw = get_speed_raw("move speed")
	playable.run_speed_multiplier = RUN_SPEED_MULTIPLIER
	playable.double_tap_window = DOUBLE_TAP_WINDOW
	playable.air_control_multiplier = AIR_CONTROL_MULTIPLIER
	playable.run_stop_delay = RUN_STOP_DELAY
	playable.viewport_clamp = _use_viewport_clamp
	# 兼容旧基类 facing_right/is_facing_right() API：同步 Playable 真源
	facing_right = playable.facing_right


func is_facing_right() -> bool:
	return facing_right


## 移动音效（Move 走路声 / Dash 跑步声）：事件驱动 → AudioManager.sfx 循环槽
func _play_move_sfx(path: String) -> void:
	var bus := _audio_bus()
	if bus == null:
		return
	# 单一事实源（2026-10-03）：非技能音效只认 SoundPacks，读不到就是没声音（不回落 res:// ogg）
	var st := _runtime_sfx_stream(path)
	if st != null:
		bus.emit_signal("sfx_loop_start_stream", st, -8.0, 0.0)


## ⚠️ 音效包的**角色码与 PVF 码不同**（2026-10-03）：女鬼是 `swordman_f`、女枪是 `gunner_f`（PVF 码分别是
## atswordman/atgunner）；客户端没有 `sounds_char_atswordman*.npk`。
func _sound_char_code() -> String:
	# 映射表在 DnfRuntimeAssets（单一来源：tools/dnf/smoke_runtime_assets.gd 门禁共用）
	var c := DnfRuntimeAssets.sound_char_code(_char_name)
	return c if not c.is_empty() else _pvf_char_code()


func _runtime_sfx_stream(path: String) -> AudioStream:
	var fn := path.get_file()
	# audio.xml 把走跑、起跳和落地明确指向 sounds/effect，避免在角色包里误报缺失。
	if path in [MOVE_SOUND_PATH, DASH_SOUND_PATH, JUMP_SOUND_PATH, LANDING_SOUND_PATH]:
		return DnfRuntimeAssets.common_sound_stream(fn, _char_name)
	var st := DnfRuntimeAssets.sound_stream_any(_sound_char_code(), fn, _char_name)
	if st == null:
		st = DnfRuntimeAssets.common_sound_stream(fn, _char_name)
	return st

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

## 装备栏 UI 的**节点名**（EquipmentUI 下）。**单一事实源（2026-10-02 用户要求）**：
## 由角色类显式声明，不再"先找新窗口、找不到再退旧面板"的静默回退。
## 三职业均静态挂同一个 DnfInventoryWindow 场景，不再保留旧面板回退。
func _equip_ui_node_name() -> String:
	return "DnfInventory"


## 绑定装备栏 UI（EquipmentUI/<_equip_ui_node_name()>），节点缺失则 I 键无效果并告警
func _find_equip_ui() -> void:
	if Engine.is_editor_hint():
		return
	var canvas := get_node_or_null("EquipmentUI") as CanvasLayer
	if canvas == null:
		_equip_ui = null
		return
	_equip_ui = canvas.get_node_or_null(_equip_ui_node_name()) as Control
	if _equip_ui == null:
		push_warning("%s：EquipmentUI 下找不到装备栏节点 '%s' → I 键无效" % [character_id, _equip_ui_node_name()])
		return
	_equip_ui.visible = false
	if _equip_ui.has_method("setup"):
		_equip_ui.setup(self)  # 装备配置已注入；绑定共享物品窗口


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


## 创建技能栏窗口（SkillShopWindow），绑定玩家后 K 键可呼出。
## **单一事实源（2026-10-02）**：窗口只有一个来源 = `res://main/ui/dnf/SkillShopWindow.tscn`
## （全项目没有任何场景静态摆放 SkillShop 节点）；不再"先找节点、找不到再实例化"。
## 技能数据由 setup(self) 从玩家 _get_skills_json() 读取，按当前转职 growtype_index 过滤。
func _find_skillshop_ui() -> void:
	if Engine.is_editor_hint():
		return
	var canvas := get_node_or_null("EquipmentUI") as CanvasLayer
	if canvas == null:
		_skillshop_ui = null
		return
	var packed: PackedScene = load("res://main/ui/dnf/SkillShopWindow.tscn")
	if packed == null:
		push_warning("SkillShopWindow.tscn 加载失败 → K 键技能栏不可用")
		_skillshop_ui = null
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
	if bus == null:
		return
	# 单一事实源（2026-10-03）：一次性音效只认 SoundPacks（不回落 res:// ogg）
	var st := _runtime_sfx_stream(path)
	if st != null:
		bus.emit_signal("sfx_play_stream", st, -6.0, 0.0)


## 事件总线（运行时解析：--script/headless 编译期 autoload 名不可见）
func _audio_bus() -> Node:
	return get_tree().root.get_node_or_null("EventBus")


## 音频管理器（运行时解析）
func _audio_manager() -> Node:
	return get_tree().root.get_node_or_null("AudioManager")


## 技能/存档管理器（autoload，**运行时解析**）。
## ⚠️ 不能直接写 `SkillManager.xxx()`：`--script`/headless 上下文里脚本会在 autoload 注册**之前**编译，
##    直接引用 autoload 名会让 BasePlayerCharacter 整个脚本编译失败（`Identifier not found: SkillManager`），
##    连 `bake_player_frames.gd` 这类要实例化玩家的工具都会连带挂掉（2026-10-04 实测修复方案）。
##    缺失时返回 null → 调用点照旧 `if m and ...` 兜底（行为与旧的 `if SkillManager.instance` 一致）。
func _skill_manager() -> Node:
	return get_tree().root.get_node_or_null("SkillManager")


func _save_manager() -> Node:
	return get_tree().root.get_node_or_null("SaveManager")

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
	if not _normal_presentation.is_empty() and current_state in _get_attack_states():
		var groups: Array = _normal_presentation.get("swing_groups", {}).get(_get_weapon_type(), [])
		if not groups.is_empty():
			# 原A/B组不再混在同一随机池；末击分派为项目段位适配，非原生帧回调。
			_emit_skill_audio_id(str(groups[mini(1, groups.size()-1) if current_state == State.Attack3 else 0]))
		var voice: String = str(_normal_presentation.get("voice_groups", {}).get(_state_name(current_state), ""))
		if not voice.is_empty(): _emit_skill_audio_id(voice)
		return
	var paths := _get_attack_swing_sfx_paths()
	if paths.is_empty():
		return
	_play_action_sfx(paths[randi() % paths.size()])
	# 攻击喊声叠加（事件驱动 → AudioManager.voice 通道，不打断音效）
	var voices := _get_attack_voice_paths()
	if not voices.is_empty():
		var bus := _audio_bus()
		if bus:
			var vp: String = voices[randi() % voices.size()]
			var st := DnfRuntimeAssets.sound_stream(_sound_char_code(), "char", vp.get_file(), _char_name)
			if st != null:
				bus.emit_signal("voice_play_stream", st, -8.0, 0.0)

## 攻击喊声音效（职业子类覆盖返回角色人声列表，随机选一；空则无喊声）
func _get_attack_voice_paths() -> Array[String]:
	return []

## 只在普通攻击运行态派发原ANI声音；技能借用同名身体不会叠加。
func _play_normal_frame_audio() -> void:
	if Engine.is_editor_hint() or not is_instance_valid(animated_sprite): return
	if current_state not in _get_attack_states() + [State.JumpAttack]: return
	var animation: String = str(animated_sprite.animation)
	if animation not in _normal_presentation.get("frame_audio_aliases", []): return
	var key: String = "%d:%s:%d" % [_melee_play_id, animation, animated_sprite.frame]
	if key == _last_normal_audio_frame: return
	_last_normal_audio_frame = key
	for id: String in _anim_clips_data.get(animation, {}).get("sounds", {}).get(str(animated_sprite.frame), []):
		_emit_skill_audio_id(id)

## 普攻命中音效（职业子类覆盖返回命中音效列表，随机选一）
func _get_attack_hit_sfx_paths() -> Array[String]:
	return []

func _play_attack_hit_sfx() -> void:
	if not _normal_presentation.is_empty() and current_state in _get_attack_states() + [State.JumpAttack]:
		var hit_groups: Dictionary = _normal_presentation.get("hit_groups", {})
		var entry: Variant = hit_groups.get(_state_name(current_state), hit_groups.get("normal", hit_groups.get(_get_weapon_type(), "")))
		var id: String = str(entry[mini(1, entry.size()-1) if current_state == State.Attack3 else 0]) if entry is Array and not entry.is_empty() else (str(entry) if entry is String else "")
		if not id.is_empty():
			_emit_skill_audio_id(id)
			return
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
	# 身体形状（BodyShape）= 角色自身的物理形状，**场景静态节点**（所有场景一致，副本不再代劳）。
	# 尺寸逐帧由 DNF DAMAGE BOX 数据驱动（anim_clips[anim].damage_box 全帧并集，
	# 即 HitboxDebug 显示的那套受击盒数据）；用途：Area2D 感知——
	# 敌人 DetectionArea 索敌 / 副本门扇 Trigger 传送 / 城镇 body_entered 交互。
	# 身体形状 = **场景静态节点**（节点化约定：不在代码里动态生成，避免"找不到来源"）
	# 各角色 tscn 内已有 CollisionShape2D「BodyShape」；缺节点时告警（而非静默创建）
	if get_node_or_null("BodyShape") == null:
		push_warning("BasePC: 场景缺少 BodyShape 节点——请在角色 tscn 中添加 CollisionShape2D（名 BodyShape）")
	if has_node("AnimatedSprite2D"):
		animated_sprite = $AnimatedSprite2D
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


## 攻击判定区（BoxPainter 子树：`AttackBoxes/HitArea`）——几何由 BoxPainter 驱动；无该节点 = 无近战盒
func _attack_box_node() -> HitBox:
	if box_painter == null:
		return null
	return box_painter.area_of("attack") as HitBox


## 受击判定区（BoxPainter 子树：`DamageBoxes/HurtArea`）——几何由 BoxPainter 驱动
func _hurt_box_node() -> HurtBox:
	if box_painter == null:
		return null
	return box_painter.area_of("damage") as HurtBox


## 攻击盒（BoxPainter 子树 `AttackBoxes/HitArea`）帧驱动：只在攻击帧区间内激活。
## **几何由 BoxPainter 唯一写入**（身体盒 ∪ 武器盒，或本类给的手写回退）；本类只决定
## "这一帧算不算攻击帧" + 伤害/击退参数。
## 激活口径（2026-09-14 定稿）：
##   ① 该动画有真实盒数据（身体 ∪ 武器）→ **有盒的帧**就是攻击帧（数据说了算）
##   ② 整个动画一个盒都没有（盒 JSON 缺失 / 该动作确实无盒）→ 手写 attack_frames 窗口 + config 盒
## 命中链：本区 layer=4 → 敌人 HurtBox(layer64/mask4) 的 area_entered → damage_received → 扣血。
## 子类可关闭：_attack_hitbox_enabled()（如女枪普攻伤害全交子弹 → false）
func _update_attack_hitbox(anim_name: String, local_frame: int) -> void:
	if box_painter == null:
		return
	box_painter.set_weapon_dirs(_weapon_dirs_packed())   # 传当前装备武器的模型目录（判定/绘制共用）
	var enabled := _attack_hitbox_enabled(anim_name)
	var native: Dictionary = _anim_clips_data.get(anim_name, {}).get("native_basic_collision", {})
	var normal: Dictionary = _anim_clips_data.get(anim_name, {}).get("native_normal_collision", {})
	if not native.is_empty():
		enabled = enabled and bool(native.get("enabled", false)) and current_state == State.SkillActive
	if not normal.is_empty():
		enabled = _attack_hitbox_enabled(anim_name) and bool(normal.get("enabled", false)) and current_state in _get_attack_states() + [State.JumpAttack]
	var active := false
	var fallback := Rect2()
	if _has_attack_box_data(anim_name):
		active = enabled and _has_attack_box_on(anim_name, local_frame)
	elif native.is_empty() and normal.is_empty():
		var rng: Variant = attack_frame_config.get(anim_name)
		if enabled and rng is Array and (rng as Array).size() >= 2 \
				and local_frame >= int((rng as Array)[0]) and local_frame <= int((rng as Array)[1]):
			active = true
			var center: Vector2 = config.get("hitbox_offset", Vector2(40, -30))
			var size: Vector2 = config.get("hitbox_size", Vector2(55, 38))
			fallback = Rect2(Vector2(center.x * _facing_sign(), center.y) - size * 0.5, size)
	box_painter.apply_attack_state(active, fallback)
	if Engine.is_editor_hint():
		return  # HitBox不是@tool；编辑器只预览几何，不调用运行期命中账本或物理查询。
	var area := _attack_box_node()
	if area == null:
		return
	area.segment_ledger = not native.is_empty() or not normal.is_empty() or _normal_attack_uses_segment_ledger(anim_name) or _skill_uses_segment_ledger()
	area.contact_only = bool(native.get("query_only",false))
	area.guard_current_shapes = area.guard_current_shapes or area.segment_ledger
	if area.segment_ledger:
		var first := local_frame
		# 原生重置标记会在连续攻击窗内重新开放同一目标。帧内多次采样仍共用同一段。
		var resets: Dictionary = _anim_clips_data.get(anim_name, {}).get("hit_resets", {})
		while first > 0 and not resets.has(str(first)) and _has_attack_box_on(anim_name, first - 1):
			first -= 1
		# 同一次动作存在多个不连续盒但不清空命中名单时，所有窗口共用一次身体命中。
		if _anim_clips_data.get(anim_name, {}).get("single_hit", false):
			first = 0
		area.set_attack_segment(active, "%d:%s:%d" % [_melee_play_id, anim_name, first])
	# 转职替换动作和技能保留各自的倍率入口，普通动作单独取空槽物攻。
	area.damage = stats.attack if stats else 10.0
	if active and normal.has("damage_pct"):
		area.damage = _native_normal_damage(anim_name, area.damage, float(normal.damage_pct))
	elif active and not normal.is_empty():
		area.damage = normal_attack_damage(anim_name)
	# 击退/浮空：技能若带 .atk 属性（push aside / lift up），按其取值（缩放 0.5 / 0.2），否则旧默认
	var kb := Vector2(50.0, 20.0)
	if current_skill_data != null:
		var atk_v: Variant = _get_skills_json().get(current_skill_data.skill_id, {}).get("atk", {})
		if atk_v is Dictionary and not (atk_v as Dictionary).is_empty():
			var a1_v: Variant = (atk_v as Dictionary).values()[0]
			if a1_v is Dictionary:
				kb = Vector2(
						float(str((a1_v as Dictionary).get("push aside", "100"))) * 0.5,
						float(str((a1_v as Dictionary).get("lift up", "100"))) * 0.2)
	area.knockback = Vector2(kb.x * _facing_sign(), -kb.y)
	if active and current_state == State.SkillActive:
		_before_skill_sample(anim_name, local_frame)
	area.sample_attack_segment()


## 工程映射为零防、无暴击普通命中。各段取地下城 ATK 的 100 + damage bonus，
## 女枪普通弹取被动对象的 ATK，不套射击动作自身近身段的系数。
func normal_attack_damage(animation: String) -> float:
	var strength := stats.attack if stats else 10.0
	var base: Dictionary = config.get("unadvanced_base", {})
	var rates: Dictionary = base.get("normal_attack_percent", {})
	if not rates.has(animation) or not has_attr("panel physical attack"):
		return strength
	var physical := BaseAttributes.scaled(int(base["physical"]), int(strength))
	return physical * BaseAttributes.mastery_multiplier(int(get_attr("level"))) * float(rates[animation]) / 100.0


func _native_normal_damage(_animation: String, base: float, percent: float) -> float:
	return base * percent * 0.01


func _skill_uses_segment_ledger() -> bool:
	return false


## 先在当前段登记已锁定的目标，再查询其余重叠目标，防止同一终结击结算两次。
func _before_skill_sample(_anim_name: String, _frame: int) -> void:
	pass


## 该动画是否**有任何**真实攻击盒数据（身体 ∪ 武器；frame < 0 = 全部帧）
## false → 该动画只能走手写回退（② 分支）
func _has_attack_box_data(anim: String) -> bool:
	if box_painter == null:
		return false
	if not box_painter.attack_boxes_raw(anim, -1).is_empty():
		return true
	return not get_weapon_attack_boxes_raw(anim, -1).is_empty()


## 该**帧**是否有真实攻击盒（身体 ∪ 武器）
func _has_attack_box_on(anim: String, frame: int) -> bool:
	if box_painter == null or frame < 0:
		return false
	if not box_painter.attack_boxes_raw(anim, frame).is_empty():
		return true
	return not get_weapon_attack_boxes_raw(anim, frame).is_empty()


# ══════════════════════ 盒数据源（唯一来源 = BoxPainter 节点） ══════════════════════
## 本类**不再解析** `{职业}.json` 的 `damage_box`（受击盒，对应 .ani DAMAGE BOX）与 `{职业}_weapon_attack_boxes.json`，也**不写判定形状几何**：
##   · `BoxPainter` 是盒数据的唯一读取 + 换算 + **形状写入**处（内部走 `BoxGeometry.gd`）
##   · 判定节点都在 BoxPainter 子树里：`AttackBoxes/HitArea`(HitBox) / `DamageBoxes/HurtArea`(HurtBox)
##   · 唯一留在角色根下的是 `BodyShape`——它是 `CharacterBody2D` 的**物理形状**（副本查询半箱用），
##     不是判定盒；由 `_sync_body_shape()` 按 BoxPainter 的受击盒并集驱动
## 攻击盒 JSON v4 结构（2026-09-14）：`{version, body, weapon_dir, weapon_item}`；读法见 BoxGeometry

## 朝向符号（+1 右 / -1 左）：与 BoxPainter `_frame_state()` 同源，保证形状与绘制一致
func _facing_sign() -> float:
	return -1.0 if (animated_sprite and animated_sprite.flip_h) else 1.0


## 某动画某帧的**受击盒并集矩形**（角色本地；已镜像/已减锚点差）——BodyShape 与 HurtBox 共用
func _body_box_rect(anim: String, frame: int) -> Rect2:
	if box_painter == null:
		return Rect2()
	return _union_box_rect(box_painter.damage_rects(anim, frame, _facing_sign()))


## 某动画某帧的**身体攻击盒并集矩形**（同口径）；无数据 → 空 Rect2（调用方走手写回退）
func _attack_box_rect(anim: String, frame: int) -> Rect2:
	if box_painter == null or frame < 0:
		return Rect2()
	return _union_box_rect(box_painter.attack_rects(anim, frame, _facing_sign()))


## 某动画**逐帧**攻击盒矩形（`[[Rect2,…], …]`）——供 HitboxDebug 这类按读法考古对照的调试器用
func _get_attack_boxes(anim: String) -> Array:
	return box_painter.attack_frames_rects(anim) if box_painter != null else []


## 身体动画某帧的攻击盒**原始六元组**（无数据返回空数组）
## 供 HitboxDebug 判定 .ani 槽位语义用——数据源 = BoxPainter；运行期判定不含武器盒（第 2 步再接）
func get_attack_boxes_raw(anim: String, frame: int) -> Array:
	return box_painter.attack_boxes_raw(anim, frame) if box_painter != null else []


## 当前装备**武器本体**某帧的攻击盒**原始六元组**（同帧多目录合并）
## 目录来源：武器条目 → 该 `.equ` 声明的**模型目录**（BoxPainter 的 `weapon_item`），类别只是目录分组
## 数据源 = BoxPainter（本类只负责"当前装备是哪个条目"）
func get_weapon_attack_boxes_raw(anim: String, frame: int) -> Array:
	if box_painter == null:
		return []
	return box_painter.weapon_boxes_raw_of(_weapon_dirs_packed(), anim, frame)


## 当前装备武器的模型目录（PackedStringArray，供 BoxPainter 用）
func _weapon_dirs_packed() -> PackedStringArray:
	var out := PackedStringArray()
	for d: Variant in get_weapon_ani_dirs():
		out.append(str(d))
	return out


## 当前装备武器使用的武器动画**模型目录**列表（空 = 无数据/未装备）
## 条目查不到声明目录 → 回退按武器类别（旧 v2 口径）
func get_weapon_ani_dirs() -> Array:
	var weapon_cfg: Variant = _equipment_config.get("weapon", {})
	var item_id := ""
	if weapon_cfg is Dictionary:
		item_id = str((weapon_cfg as Dictionary).get("id", ""))
	if box_painter != null and not item_id.is_empty():
		var dirs := box_painter.dirs_for_weapon_item(item_id, str(animated_sprite.animation) if animated_sprite else "")
		var clip: Dictionary = _anim_clips_data.get(str(animated_sprite.animation), {})
		if clip.has("native_basic_collision") or clip.has("native_normal_collision") or clip.has("native_job_collision"):
			return Array(dirs)  # 已审计动作缺女性EQU绑定时，不走类别/旧男模型回退。
		if not dirs.is_empty():
			return Array(dirs)
	var cls := _get_weapon_type()   # v2 回退：按类别
	return [cls] if not cls.is_empty() else []


## 一帧多盒 → 并集矩形（输入 = 该帧的 Rect2 数组，口径见 BoxGeometry；空/退化 → 空 Rect2）
func _union_box_rect(boxes: Array) -> Rect2:
	return BoxGeometryScript.union_rects(boxes)


## 身体形状尺寸：当前动画帧的 DAMAGE BOX 并集（无数据 → 回退常量）
func get_body_shape_size() -> Vector2:
	var span := _boxes_span(_anim_clips_anim(), _anim_clips_frame())
	return span if span != Vector2.ZERO else BODY_SHAPE_FALLBACK


## 换帧同步身体形状（同帧去重；无数据帧保留旧形状，避免 Area2D 感知抖动）
## **位置 + 尺寸都跟盒走**（与 HurtBox 完全同源），不再只改尺寸
func _sync_body_shape() -> void:
	var col := get_node_or_null("BodyShape") as CollisionShape2D
	if col == null or animated_sprite == null:
		return
	var key := "%s/%d/%s" % [animated_sprite.animation, animated_sprite.frame, animated_sprite.flip_h]
	if key == _body_shape_key:
		return
	var rect := _body_box_rect(_anim_clips_anim(), _anim_clips_frame())
	if rect.size == Vector2.ZERO:
		return
	_body_shape_key = key
	var sh := col.shape as RectangleShape2D
	if sh:
		sh.size = rect.size
	col.position = rect.get_center()


func _anim_clips_anim() -> String:
	return str(animated_sprite.animation) if animated_sprite else _default_anim


func _anim_clips_frame() -> int:
	return animated_sprite.frame if animated_sprite else -1


## 取某动画某帧的 DAMAGE BOX 并集**尺寸**（frame < 0 → 该动画全部帧）；无数据返回 ZERO
## ⚠️ 口径：`damage_box[*]`（原名 `hitboxes`）是**中心 + 宽高**——它就是 pvf `.ani` 的 `[DAMAGE BOX]`
##    （六槽 = 两对角点 + 深度范围）换算后的存储形式，见 `BoxGeometry` 头注释；
##    2026-09-14 曾误按左上角读 → 红/蓝框右下偏半个盒，当天已回退）
## 数据源 = BoxPainter；只需要尺寸的调用方（`get_body_shape_size()`）用它，形状同步用 `_body_box_rect()`
func _boxes_span(anim: String, frame: int) -> Vector2:
	return _body_box_rect(anim, frame).size


## 调试面板共用布局和 F3 开关，具体角色提供实际状态和动画时钟。
func debug_state_name() -> String:
	if current_state == State.SkillActive and is_instance_valid(current_skill_data):
		return str(current_skill_data.animation_name)
	return _state_name(current_state)


func debug_animation_name() -> String:
	return str(animated_sprite.animation) if is_instance_valid(animated_sprite) else "-"


func debug_animation_frame() -> int:
	return animated_sprite.frame if is_instance_valid(animated_sprite) else -1


## 仅切换画布，保留攻击许可、物理形状和命中。
func set_debug_boxes_visible(value: bool) -> void:
	if box_painter != null:
		box_painter.visible = value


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


## 女枪在整击结束后衔接；近战在当前击的有效攻击帧结束后允许衔接。
func _use_buffered_combo() -> bool:
	return false


## 按键只排入下一击，不能跳过起手/有效攻击帧。具体原生取消窗尚未核定，
## 当前以已有attack_frames结束帧作为保护边界；缺数据时等animation_finished。
func _queue_attack_combo() -> void:
	combo_step = mini(combo_step + 1, _attack_hit + 1)
	if _use_buffered_combo():
		if not animated_sprite.is_playing():
			_advance_attack_combo()
	else:
		_try_advance_attack_combo()


func _advance_attack_combo() -> void:
	_attack_hit = combo_step
	_change_state(_attack_states_of_hit(combo_step, _get_max_combo())[0])


func _try_advance_attack_combo() -> void:
	if _use_buffered_combo() or current_state not in _get_attack_states():
		return
	if combo_step <= _attack_hit or _hitstop_scale() == 0.0:
		return
	var active: Array = _attack_frames_data.get(String(animated_sprite.animation), [])
	if active.size() < 2 or animated_sprite.frame <= int(active[1]):
		return
	_advance_attack_combo()


## 预输入式连击：段播完的等待窗口时长（秒）。窗口内按 X 接下一段，超时回待机。
func _combo_hold_window() -> float:
	return 0.6









func set_active(active: bool) -> void:
	visible = active
	process_mode = PROCESS_MODE_INHERIT if active else PROCESS_MODE_DISABLED


# ============================================================================
# Main loop
# ============================================================================

func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		if not is_instance_valid(animated_sprite):
			return  # 编辑器下 _ready 可能尚未完成（或已被中途错误打断），跳过预览
		# 编辑器预览两模式（见 editor_preview_play 说明）：
		#   false（默认）：交还 Godot 原生——显示 AnimatedSprite2D 自身帧，可自由切动画/拖帧，不空白
		#   true         ：脚本手动推进帧 + 装备层渲染（看"带装备的动画"，但只认 anim_clips 内的动画名）
		if editor_preview_play:
			_editor_animate(delta)
		else:
			_editor_show_native_frames()
		return

	# 普通Jump由物理阶段分段推进身体；其余动作使用同一个逐帧整数毫秒时钟。
	if is_instance_valid(_normal_attack_afterimage):
		_normal_attack_afterimage.advance(delta)
	if not is_jumping and not _native_skill_active():
		_advance_body_animation(delta)

	# 动画进度条：始终跟踪当前动画进度（所有动画都显示；编辑器下上面已 return，不会改写场景）
	_update_anim_bar()
	_advance_pending_effects(delta)

	# 实机 M 面板给出每分钟恢复量。未接入该面板的角色保持旧单位。
	if stats and current_state != State.Dead:
		var mp_cap := stats.mp_max
		if stats.mp < mp_cap:
			var old_mp := stats.mp
			var profile: Dictionary = config.get("unadvanced_profile", {})
			var per_second := get_attr("MP regen speed", 50.0) / (60.0 if profile.has("MP regen speed") else 10.0)
			stats.mp = minf(mp_cap, stats.mp + per_second * delta)
			if int(old_mp) != int(stats.mp):
				mp_changed.emit(old_mp, stats.mp, mp_cap)

	# 蓄力技能：按住期间停在 hold 帧（直接冻结 speed_scale，保持 is_playing；
	# ⚠️ 不能用 _set_anim_speed(0)——它会把 _anim_speed_normal 也写成 0，松开后无法恢复）
	if not _charging_skill_key.is_empty() and is_instance_valid(animated_sprite) and animated_sprite.sprite_frames != null:
		if animated_sprite.frame >= _charge_hold_frame:
			animated_sprite.frame = _charge_hold_frame
			animated_sprite.speed_scale = 0.0
			for n in _effect_nodes:
				if is_instance_valid(n):
					n.speed_scale = 0.0

	# 聚光位置微调（蓄力中）：方向键 1px，叠加 Shift 5px；实时挪动 + log 打印覆盖值。
	# 方向走 InputMap 动作（2026-10-04 统一）。⚠️ 旧注释称「project.godot 绑的是 Godot3 键码 1677723x
	# Godot4 匹配不上」早已过期——现绑 Godot4 物理键码（left=4194319），移动本身也已改走 action。
	# Shift 是修饰键（无重绑定需求）→ 仍读原始键。
	if not _charging_skill_key.is_empty() and _dbg_charge_base_set:
		var st := 5.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
		var nud := Vector2.ZERO
		if Input.is_action_just_pressed("up"):
			nud.y -= st
		if Input.is_action_just_pressed("down"):
			nud.y += st
		if Input.is_action_just_pressed("left"):
			nud.x -= st
		if Input.is_action_just_pressed("right"):
			nud.x += st
		if nud != Vector2.ZERO:
			_dbg_charge_base += nud
			for n in _effect_nodes:
				if is_instance_valid(n) and n.visible and n.has_meta("fx_anchor"):
					n.set_meta("fx_anchor", _dbg_charge_base)
					_apply_effect_offset(n)
			log.info("聚光 offset_overrides = [{}, {}]", _dbg_charge_base.x, _dbg_charge_base.y)

	# 带整段平移的特效每帧重算偏移（frame_changed 只在换帧时触发，帧少时会变成几步跳）
	for n in _effect_nodes:
		if is_instance_valid(n) and n.visible and n.has_meta("fx_translate"):
			_apply_effect_offset(n)

	# 方向输入（组合组件 Playable）：方向键边沿 + 双击检测 + 位移应用
	_sync_playable()
	playable.process_input(delta)

	# I 键：切换装备栏 UI 显示/隐藏（InputMap 动作 ui_inventory）
	if Input.is_action_just_pressed("ui_inventory"):
		if _equip_ui:
			_equip_ui.visible = not _equip_ui.visible
			if _equip_ui.visible and _equip_ui.has_method("refresh"):
				_equip_ui.refresh()  # 打开时刷新当前穿戴图标

	# M 键：切换个人信息窗口显示/隐藏（InputMap 动作 ui_userinfo）
	if Input.is_action_just_pressed("ui_userinfo"):
		if _userinfo_ui:
			_userinfo_ui.visible = not _userinfo_ui.visible
			if _userinfo_ui.visible and _userinfo_ui.has_method("refresh"):
				_userinfo_ui.refresh()  # 打开时刷新属性面板

	# K 键：切换技能栏窗口显示/隐藏（InputMap 动作 ui_skillshop；打开时刷新转职+技能网格）
	if Input.is_action_just_pressed("ui_skillshop"):
		if _skillshop_ui:
			_skillshop_ui.visible = not _skillshop_ui.visible
			if _skillshop_ui.visible and _skillshop_ui.has_method("open"):
				_skillshop_ui.open()  # 打开时重新读取玩家转职并重建技能网格

	# 奔跑自动停止（Playable 内部计时：松开方向 RUN_STOP_DELAY 后退出）
	if playable.update_running(delta):
		run_stopped.emit()
		if current_state == State.Move:
			_change_state(State.Stay)

	# 冷却改到期时间戳模型（SkillManager 内部 Time 判断），无需每帧 _update 驱动（2026-09-02 R4）

	# 落地音效抑制期结束后：若仍处于移动状态且移动音效未播，恢复走路/跑步声
	if _move_sfx_blocked_until_ms > 0 and Time.get_ticks_msec() >= _move_sfx_blocked_until_ms:
		_move_sfx_blocked_until_ms = 0
		var am := _audio_manager()
		if (am == null or not am.is_loop_sfx_playing()) and current_state in [State.Move, State.Dash]:
			_update_move_sfx(current_state)

	# 条件技能的表现控制在公共UI/输入采集后运行，避免空中技能重复推进身体时钟。
	if _process_native_skill(delta):
		return

	# Jump / Backstep Z-axis visual
	if is_jumping:
		if is_backstepping:
			_advance_backstep(delta)
		else:
			_advance_normal_jump(delta)
		animated_sprite.position.y = -jump_z
		if is_instance_valid(visual_root) and visual_root != animated_sprite:
			visual_root.position.y = -jump_z
		# 后跳在_advance_backstep内按真实腾空步长积分；普通Jump仍允许空中方向控制。
		if current_state == State.Jump and is_jumping and _jump_air_delta > 0.0:
			_apply_air_movement(_jump_air_delta)

	# Combo window timer
	if combo_timer > 0:
		combo_timer -= delta

	# Hit timer
	if current_state == State.Damage1:
		hit_timer -= delta * _hitstop_scale()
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
					if is_skill_command_enabled() and Input.is_action_just_pressed("skill_z"):
						_try_use_skill(0)
					return
				_skill_combo_timer = 0.0
				# 连打增段技能（如幻影剑舞）：窗口超时不再回待机，而是直接跳到**最后一段**收招——
				# 玩家连打几次就走几段，没连打的段被跳过（对应 PVF [explain]"连按攻击键增加斩击次数"）。
				var last_i: int = _skill_anim_queue.size() - 1
				var kw: Variant = _get_skills_json().get(current_skill_data.skill_id, {})
				if kw is Dictionary and bool((kw as Dictionary).get("chain_auto_final", false)) \
						and _skill_combo_step < last_i:
					_skill_combo_step = last_i
					_play_animation(State.SkillActive)
					var fx_final := _get_skill_effect_cfg(current_skill_data.skill_id)
					if not fx_final.is_empty():
						_play_skill_effect(fx_final, _skill_combo_step, "", _get_skill_effect_variant(current_skill_data))
					return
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
		_try_advance_attack_combo()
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

	# Dash 位移（Playable）：按住方向键保持 Dash，松开退出（不自动松开）；冲刺中可上下移动
	if current_state == State.Dash:
		if Input.is_action_just_pressed("attack") and _try_start_dash_attack():
			return
		if not playable.move_dash(delta):
			velocity = Vector2.ZERO
			_change_state(State.Stay)
			return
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


## 子类可接管条件技能的身体时钟和状态推进，公共UI/输入仍由基类处理。
func _native_skill_active() -> bool:
	return false

## 普通冲刺攻击与技能手搓开关分开；已接男鬼仍由原基础控制器处理。
func _try_start_dash_attack() -> bool:
	return false

func _process_native_skill(_delta: float) -> bool:
	return false

# ============================================================================
# Animation progress bar（头顶名字上方：当前动画 start→end 进度）
# ============================================================================

## 每帧把头顶进度条填到"当前动画已播比例"（所有动画都显示，含 idle/移动循环）。
## 进度按**时间加权**而非帧数——.ani 的逐帧 delay 已烘成 SpriteFrames 帧时长
## （hold 帧压 0.5s、正常帧 ≥0.016s），按帧数算会在 hold 帧严重失真；
## speed_scale 不参与比值（acc/total 同乘约掉），hitstop/蓄力冻结 speed_scale=0 时
## frame_progress 也冻结 → 进度条随动画时钟一起停，正是期望行为。
func _update_anim_bar() -> void:
	var progress := _animation_progress()
	if progress < 0.0:
		return
	# 惰性解析 tscn 静态节点：成功 → 首次打开显隐；失败 → 只告警一次（哨兵不逐帧重试）
	if not _anim_bar_resolved:
		_anim_bar_bg = get_node_or_null("AnimBarBg") as ColorRect
		_anim_bar_fill = get_node_or_null("AnimBarFill") as ColorRect
		_anim_bar_name = get_node_or_null("AnimName") as Label  # 可选：缺标签只影响名字显示，不影响进度条
		_anim_bar_resolved = true
		if _anim_bar_bg == null or _anim_bar_fill == null:
			push_warning("%s：场景缺少 AnimBarBg/AnimBarFill（根下 ColorRect）→ 动画进度条不显示" % character_id)
			_anim_bar_bg = null
			_anim_bar_fill = null
			_anim_bar_name = null
			return
		# tscn 里两者 visible=false（编辑器保持干净），运行时首次成功解析后打开
		_anim_bar_bg.visible = true
		_anim_bar_fill.visible = true
		if _anim_bar_name != null:
			_anim_bar_name.visible = true
	if not is_instance_valid(_anim_bar_bg) or not is_instance_valid(_anim_bar_fill):
		return
	_anim_bar_fill.offset_right = _anim_bar_fill.offset_left + _anim_bar_bg.size.x * progress
	var anim_name := debug_animation_name()
	if is_instance_valid(_anim_bar_name) and _anim_bar_name.text != anim_name:
		_anim_bar_name.text = anim_name


## 无可用动画时返回负值，保留上次显示。
func _animation_progress() -> float:
	if not is_instance_valid(animated_sprite):
		return -1.0
	# 时间加权进度：acc = 当前帧之前的总时长 + 当前帧内已过比例；p = acc / 全动画总时长
	var sf := animated_sprite.sprite_frames
	var anim := animated_sprite.animation
	if sf == null or not sf.has_animation(anim) or sf.get_frame_count(anim) <= 0:
		return -1.0
	var n := sf.get_frame_count(anim)
	var f := clampi(animated_sprite.frame, 0, n - 1)
	var total := 0.0
	for i in n:
		total += sf.get_frame_duration(anim, i)
	if total <= 0.0:
		return -1.0
	if f == n - 1 and not animated_sprite.is_playing():
		return 1.0
	var acc := 0.0
	for i in f:
		acc += sf.get_frame_duration(anim, i)
	acc += sf.get_frame_duration(anim, f) * animated_sprite.frame_progress
	return clampf(acc / total, 0.0, 1.0)


# ============================================================================
# Editor animation (manual timer for @tool preview)
# ============================================================================

## 编辑器"原生帧"模式（editor_preview_play=false）：把动画交还给 Godot——
##   · AnimatedSprite2D 显示自身帧（Inspector 选任意动画/拖帧都能正常显示，不再空白）
##   · 装备层 Sprite 隐藏（避免与原始帧双重显示；要看装备请开 editor_preview_play）
func _editor_show_native_frames() -> void:
	if not _editor_native_mode_applied:
		_editor_native_mode_applied = true
		if is_instance_valid(animated_sprite):
			animated_sprite.visible = true
		var equip_root := get_node_or_null("Equipment")
		if equip_root:
			for part in equip_root.get_children():
				for spr in part.get_children():
					if spr is Sprite2D:
						spr.visible = false
				if part is Sprite2D:
					part.visible = false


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

	# 暂停：帧完全交给用户（Inspector 的 Frame 滑条 / BoxPainter.Scrub Frame），不自动推进。
	# 这里同步一次 _editor_anim_frame，取消暂停时从当前帧继续播。
	# ⚠️ 旧实现是"检测到手动改帧就暂停"，但它只停一帧——下一次判断时"精灵帧==脚本帧"已成立，
	#    1/fps 秒后照旧自动推进，表现为"点了帧还是继续播"。改为显式开关。
	if editor_preview_pause:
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
	# 转职切换（InputMap 动作 growtype_next = Tab，循环 0=基础 → 1..N 转职）
	if Input.is_action_just_pressed("growtype_next"):
		var names := _get_growtype_names()
		if names.size() > 1:
			set_growtype((growtype_index + 1) % names.size())

	# F10：打印素材缓存占用（调试键，不进 InputMap —— 无重绑定需求）
	var f10_down := Input.is_key_pressed(KEY_F10)
	if f10_down and not _key_prev_f10:
		log.info(DnfRuntimeAssets.cache_stats_text())
	_key_prev_f10 = f10_down

	# 指令输入喂入（方向边沿 + 终结键）：→→+Z / ↓↑+Z 等 DNF 指令技能。
	# 终结键走 InputMap：skill_z(Z) / attack(X) / skill_space(Space) —— X 既是普攻键也是指令终结键，
	# 与 DNF 原版语义一致（终结键就是攻击键），故直接复用 attack 动作。
	var just_dir := _get_just_pressed_dir()
	var commands_enabled := is_skill_command_enabled()
	var z_just := commands_enabled and Input.is_action_just_pressed("skill_z")
	var x_just := Input.is_action_just_pressed("attack")
	var space_just := Input.is_action_just_pressed("skill_space")
	if _skill_input:
		if commands_enabled: _skill_input.feed(just_dir, z_just, x_just, space_just, false)
		else: _skill_input.clear()
	# 终结键按下 → 先查指令表（命中则施放技能并返回；未命中走原逻辑）
	if commands_enabled and (z_just or x_just or space_just):
		var key := ""
		if z_just:
			key = "Z"
		elif x_just:
			key = "X"
		elif space_just:
			key = "Space"
		if key != "" and _try_cast_by_command(key):
			return

	# Attack combo (X)：进入"击"（hit）的起始状态
	if Input.is_action_just_pressed("attack"):
		if current_state in [State.Stay, State.Move]:
			combo_step = 1
			_attack_hit = 1
			_change_state(_attack_states_of_hit(1, _get_max_combo())[0])
		elif current_state == State.Jump and is_jumping:
			if _jump_prepare_left <= 0.0:
				_change_state(State.JumpAttack)
		elif current_state in _get_attack_states() and combo_step < _get_max_combo():
			_queue_attack_combo()
			return

	# Skill1 (Z)：无指令匹配时兜底slot0；普攻取消权限由目标技能统一判定。
	if z_just:
		_trigger_skill(0)
	if commands_enabled and Input.is_action_pressed("skill_z"):
		return

	# 普攻中只允许已确认的后跳取消；普通C跳跃仍保持攻击锁定。
	if Input.is_action_just_pressed("jump") and not is_jumping:
		# ↓ 判定双保险：InputMap 的 down 动作，或 Playable 的方向读取（KEY_DOWN，与移动同源）
		var down_held: bool = commands_enabled and (Input.is_action_pressed("down") or _get_move_dir().y > 0.0)
		if current_state in _get_attack_states():
			if down_held:
				try_cast_skill_key(_backstep_skill_key())
			return
		if down_held:
			_start_backstep()
		else:
			_start_jump()
		return

	if current_state in [State.Stay, State.Move]:
		# 双击检测（Playable）：左右双击 → Dash；上下双击 → 奔跑
		if not playable.running:
			var tap: Vector2 = playable.poll_double_tap()
			if tap != Vector2.ZERO:
				if tap.x != 0.0:
					# 左右双击 → 立即进入 Dash（按住方向键保持冲刺，松开退出）
					playable.dash_arm_dir = tap
					_start_dash()
					return
				# 纵向双击不再触发未经原生证实的1.6倍sprint。

		# 地面移动（Playable：velocity 计算 + move_and_slide + 视口边界 + facing）
		playable.move(get_process_delta_time())
		if playable.move_dir.length() > 0.1:
			animated_sprite.flip_h = not playable.facing_right
			_on_animated_frame_changed()  # 同步装备图层 flip_h/位置（含 skin 层），防止裸体闪现
			if current_state != State.Move:
				_change_state(State.Move)
		else:
			if current_state != State.Stay:
				_change_state(State.Stay)


# ============================================================================
# Skill cast
# ============================================================================

## 指令施放：终结键按下时查指令表（方向缓冲 + 键），命中则施放技能。
## 返回是否命中（命中后调用方不再走普攻/原 Z 逻辑）。
func _try_cast_by_command(key: String) -> bool:
	if not is_skill_command_enabled(): return false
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
## 动画存在于 anim_clips），同指令冲突时保留更专属（growtype 槽数少）的技能。
## 目录、指令和快捷栏共用职业/接入门禁，不检查人物等级或学习等级。
func _build_skill_command_table() -> void:
	if _skill_roster_loaded:
		return
	_skill_roster_loaded = true
	_skill_command_table.clear()
	for skill_key: String in _get_skills_json():
		var entry: Variant = _get_skills_json().get(skill_key)
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		if not is_skill_available(skill_key):
			continue
		var seq: Variant = d.get("command_seq")
		if not (seq is Dictionary) or (seq as Dictionary).is_empty():
			continue
		# 转职归属：growtype 含当前槽或基础槽 0（JSON 数值解析为 float，int() 归一比较）。
		var gts: Array = d.get("growtype", [])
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
	if idx < 0 or idx >= _get_growtype_names().size():
		idx = 0
	if idx == growtype_index:
		return
	_skill_loadout.store(growtype_index, get_hotbar())
	growtype_index = idx
	_skill_roster_loaded = false
	_build_skill_command_table()
	_skill_loadout.store(growtype_index, get_hotbar())
	skills_changed.emit()
	hotbar_changed.emit()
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


## 已确认的技能普攻取消权限；不将物理Z或体术逆改当成全局取消开关。
func _can_cancel_normal_attack(skill_key: String) -> bool:
	if current_state not in _get_attack_states() or is_jumping or skill_playing:
		return false
	return bool(_get_skills_json().get(skill_key, {}).get("cancel_normal_attack", false))


## 快捷栏只显示职业/接入及当前普攻取消权限；MP/CD仍由真正施放入口验证。
func is_skill_hotbar_enabled(skill_key: String) -> bool:
	if not is_skill_available(skill_key):
		return false
	if current_state == State.JumpAttack:
		return false  # 当前只授权地面普攻取消，空中普攻不开放。
	if current_state in _get_attack_states() and not is_jumping and not skill_playing:
		return _can_cancel_normal_attack(skill_key)
	return true


func _cancel_normal_attack() -> void:
	_capture_normal_attack_afterimage()
	combo_step = 0
	_attack_hit = 0
	combo_timer = 0.0
	_last_attack_frame_key = ""
	velocity = Vector2.ZERO


func _capture_normal_attack_afterimage() -> void:
	if not is_instance_valid(visual_root) or current_state not in _get_attack_states():
		return
	if not is_instance_valid(_normal_attack_afterimage):
		_normal_attack_afterimage = NormalAttackAfterimage.new()
		visual_root.add_child(_normal_attack_afterimage)
		visual_root.move_child(_normal_attack_afterimage, 0)
	# 按场景真实树序收集装备，保留同z层的遮盖顺序；不复制SkillEffects。
	var layers: Array[Sprite2D] = []
	for part: Node in visual_root.get_children():
		for node: Node in part.get_children():
			if node is Sprite2D:
				for sprites: Dictionary in _equip_layer_sprites.values():
					if sprites.values().has(node):
						layers.append(node as Sprite2D)
						break
	_normal_attack_afterimage.capture(visual_root, layers)


## 施放技能核心（slot 与指令两条路径共用）：
## 按键连段推进 / 状态与 MP 冷却检查 / 进入 SkillActive（动画存在时）/ 特效 / 音效。
func _can_start_active_skill(_skill_key: String, cancel_attack: bool) -> bool:
	return current_state in [State.Stay, State.Move] or cancel_attack


func _key_chain_window_open(_skill_key: String) -> bool:
	return _skill_combo_timer > 0.0


## 已通过通用消耗和冷却门禁，无身体动作的转职切换技在这里完成。
func _cast_instant_job_skill(_skill: SkillData) -> bool:
	return false

func _try_cast_skill(skill: SkillData) -> void:
	if not skill:
		return
	if not is_skill_available(skill.skill_id):
		return

	# 按键连段技能：段播完停在原地，窗口内再按技能键 → 进下一段（不重复扣 MP/冷却）
	if skill.key_chain and current_skill_data != null and skill.skill_id == current_skill_data.skill_id \
			and current_state == State.SkillActive and _skill_combo_step + 1 < _skill_anim_queue.size() \
			and _key_chain_window_open(skill.skill_id):
		_skill_combo_step += 1
		_skill_combo_timer = 0.0
		_play_animation(State.SkillActive)
		# 重播当前段特效（按段裁剪帧范围）
		var fx := _get_skill_effect_cfg(skill.skill_id)
		if not fx.is_empty():
			_play_skill_effect(fx, _skill_combo_step, "", _get_skill_effect_variant(skill))
		return

	var cancel_attack: bool = _can_cancel_normal_attack(skill.skill_id)
	if not _can_start_active_skill(skill.skill_id, cancel_attack):
		return

	# 身体动画缺失时提前退出，避免不可用技能消耗 MP/冷却却没有任何表现。
	# `_try_cast_skill` 后段仍保留同一门禁，负责真正进入 SkillActive 的安全检查。
	if not _skill_has_body_anim(skill):
		return

	# MP check
	if stats.mp < skill.mp_cost:
		return

	# Cooldown check
	var skm := _skill_manager()
	if skm and skm.is_on_cooldown(skill.skill_id):
		return

	# 目标技能验证成功后才取消普攻；失败不能吞掉当前攻击或已缓存的下一击。
	if cancel_attack:
		_cancel_normal_attack()

	# Consume MP
	var old_mp := stats.mp
	stats.mp -= skill.mp_cost
	mp_changed.emit(old_mp, stats.mp, stats.mp_max)

	# Start cooldown
	if skm:
		skm.start_cooldown(skill.skill_id, skill.cooldown)

	if _cast_instant_job_skill(skill):
		skill_used.emit(skill.skill_id)
		return

	# 快捷栏后跳与↓+C共用物理控制；不能只进SkillActive播一个不位移的身体。
	if skill.skill_id == _backstep_skill_key():
		_start_backstep()
		skill_used.emit(skill.skill_id)
		return

	current_skill_data = skill
	# 多段技能动画队列：animation_names 非空时按序播放（按键推进，非自动衔接）。
	# 经 `_filter_skill_animation_names()` 过滤——默认恒等（其它职业/技能零影响）；
	# 子类可覆盖做"按当前装备武器筛选变体"（如男鬼里·鬼剑术 5 武器 16 段）。
	_skill_anim_queue.clear()
	_skill_anim_queue.assign(_filter_skill_animation_names(skill))
	_skill_anim_total = _skill_anim_queue.size()
	_skill_combo_step = 0
	_skill_combo_timer = 0.0
	skill_playing = true
	_change_state(State.SkillActive)
	skill_used.emit(skill.skill_id)
	# 播放技能特效（packed atlas + manifest）
	var fx := _get_skill_effect_cfg(skill.skill_id)
	if not fx.is_empty():
		_play_skill_effect(fx, 0, "", _get_skill_effect_variant(skill))

	# 技能音效（sound 字段 → AudioManager.sfx 事件）+ 释放音/喊声（cast_sound / cast_voice）
	_play_skill_sfx(skill.skill_id)
	_play_skill_cast_sfx(skill.skill_id)


## 技能首段身体动画是否存在于当前 SpriteFrames（含大小写兜底）**且有帧**。
## 决定能否进入 SkillActive——动画缺失/0 帧仍进入会导致 _play_animation 跳过 play()、
## 旧动画（loop=true）的 is_playing() 恒真 → _process 的 skill_playing 分支永久阻塞、
## 角色锁死（2026-09-26 教训）。任何缺失都 push_warning 精确报告（技能 key + 动画名 + 原因），
## 不做静默失败。
func _skill_has_body_anim(skill: SkillData) -> bool:
	if skill == null:
		return false
	if skill.animation_names.is_empty() and _instant_job_ready(skill.skill_id):
		return true
	if skill.animation_names.is_empty():
		push_warning("技能 %s：skills.json 的 animation 列表为空（无身体动画数据）→ 跳过 SkillActive（防锁死）" % skill.skill_id)
		return false
	if not (animated_sprite and animated_sprite.sprite_frames):
		push_warning("技能 %s：SpriteFrames 未就绪 → 跳过 SkillActive（防锁死）" % skill.skill_id)
		return false
	var an: String = skill.animation_names[0]
	var resolved := an
	if not animated_sprite.sprite_frames.has_animation(an):
		resolved = _find_animation_case_insensitive(an)
		if resolved == "":
			push_warning("技能 %s：首段动画 '%s' 不在 anim_clips/SpriteFrames（角色主 JSON 缺该 clip）→ 跳过 SkillActive（防锁死）" % [skill.skill_id, an])
			return false
	if animated_sprite.sprite_frames.get_frame_count(resolved) <= 0:
		push_warning("技能 %s：动画 '%s' 条目存在但 0 帧（帧号越出身体帧表/帧未加载）→ 跳过 SkillActive（防锁死）" % [skill.skill_id, resolved])
		return false
	return true


## 技能动画名筛选钩子（**默认恒等**）：返回本次施放实际要播放的动画名序列。
## 基类恒等 → 其它职业/技能零影响。子类可覆盖做"按当前装备武器筛选变体"
## （如男鬼里·鬼剑术：16 条 clip 分 5 武器，按 `_get_weapon_type()` 取对应子集）。
func _filter_skill_animation_names(skill: SkillData) -> Array:
	if skill == null:
		return []
	return skill.animation_names.duplicate()


## 技能特效变体键钩子（**默认空串**）：用于"同一技能按变体（如武器类型）选不同特效分组"。
## 基类返回 "" → `_play_skill_effect` 走原有 `segment_effects`。子类可覆盖返回变体键，
## 对齐 effect 的 `segment_effects_by_weapon`（如男鬼里·鬼剑术按 `_get_weapon_type()`）。
func _get_skill_effect_variant(_skill: SkillData) -> String:
	return ""


## 技能音效：_skills.json 的 sound 字段（effect 音效 ogg），AudioManager.sfx 事件播放。
## ⚠️ 若该技能配了 `segment_sounds`（按段音效）→ 此处**不播**，改由 `_play_segment_sfx()` 在每段开始时播。
func _play_skill_sfx(skill_key: String) -> void:
	if _skill_uses_frame_audio():
		return
	var entry: Variant = _get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return
	if (entry as Dictionary).has("segment_sounds"):
		return
	var snd: Variant = (entry as Dictionary).get("sound")
	if not (snd is String) or snd == "":
		return
	var base: String = get_script().resource_path.get_base_dir().path_join("sound/effect/")
	_emit_skill_audio(base + snd)


## 技能**分段音效**：`_skills.json` 的 `segment_sounds[]`（每段一个条目，`sound/effect/` 下），
## 由 `_play_skill_effect()` 在**每段开始**时调用（施放=段0 / 连段 / 自动连播 / 收招）；段索引越界取末段。
## 条目可以是**字符串**（固定 ogg）或**字符串数组**（候选池，随机取一，对应 DNF audio.xml 的 `RANDOM` 组）。
## 未配 `segment_sounds` 的技能不播（继续走单曲 `sound`，见 `_play_skill_sfx`）。
func _play_segment_sfx(seg: int) -> void:
	if _skill_uses_frame_audio():
		return
	if current_skill_data == null:
		return
	var entry: Variant = _get_skills_json().get(current_skill_data.skill_id)
	if not (entry is Dictionary):
		return
	var arr: Variant = (entry as Dictionary).get("segment_sounds")
	if not (arr is Array) or (arr as Array).is_empty():
		return
	var pick: Variant = (arr as Array)[clampi(seg, 0, (arr as Array).size() - 1)]
	var name := ""
	if pick is Array:
		var pool: Array = pick
		if not pool.is_empty():
			name = String(pool[randi() % pool.size()])
	elif pick is String:
		name = pick
	if name.is_empty():
		return
	_emit_skill_audio(get_script().resource_path.get_base_dir().path_join("sound/effect/") + name)


## 技能命中音：当前技能 `.atk[*].hit wav`（如 R_SQUARESWDC_HIT）→ config/dnf_audio_map.json → ogg 文件名。
## ⚠️ 单一事实源（2026-10-02 起，2026-10-03 收口为唯一路径）：**不按 res:// 文件是否存在筛候选**
##    （音频数据只认 SoundPacks NPK），返回的路径仅作"文件名载体"，
##    由 `_emit_skill_audio` 经 `sound_stream_any` 遍历三个音效包。
## 无技能 / 技能无 atk / id 未收录 → 返回空（调用方退回本职业武器命中音）。
func _skill_hit_sfx_paths() -> Array[String]:
	var out: Array[String] = []
	if current_skill_data == null:
		return out
	var entry: Variant = _get_skills_json().get(current_skill_data.skill_id)
	var atk_v: Variant = (entry as Dictionary).get("atk", {}) if entry is Dictionary else {}
	if not (atk_v is Dictionary):
		return out
	var smap := _get_audio_map()
	if smap.is_empty():
		return out
	var base_dir: String = get_script().resource_path.get_base_dir()
	for seg: Variant in (atk_v as Dictionary).values():
		if not (seg is Dictionary):
			continue
		var wid := String((seg as Dictionary).get("hit wav", ""))
		if wid.is_empty():
			continue
		for name: Variant in (smap.get(wid, []) as Array):
			var fn := String(name)
			var pr := base_dir.path_join("sound/effect/" + fn)   # 载体路径（目录不参与解析）
			if not out.has(pr):
				out.append(pr)
	return out


## 技能**释放音**：`_skills.json` 的 `cast_sound`（sfx 通道，`sound/effect/`）+ `cast_voice`（voice 通道，`sound/char/`；
## 字符串或候选数组随机取一），于技能施放 / 蓄力开始时各播一次（音量 -8 与普攻喊声一致）。
func _play_skill_cast_sfx(skill_key: String) -> void:
	var entry: Variant = _get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return
	var base: String = get_script().resource_path.get_base_dir()
	var cs: Variant = (entry as Dictionary).get("cast_sound")
	if cs is String and cs != "":
		if not _frame_audio_contains_file(cs):
			_emit_skill_audio(base.path_join("sound/effect/") + cs, 0.0, false)
	var cv: Variant = (entry as Dictionary).get("cast_voice")
	var vname := ""
	if cv is String:
		vname = cv
	elif cv is Array and not (cv as Array).is_empty():
		vname = String((cv as Array)[randi() % (cv as Array).size()])
	if vname != "":
		if not _frame_audio_contains_file(vname):
			_emit_skill_audio(base.path_join("sound/char/") + vname, -8.0, true)


## config/dnf_audio_map.json 懒加载（DNF audio.xml 的 id → 本工程 ogg 文件名）；缺失/坏文件 → 空
func _get_audio_map() -> Dictionary:
	if _audio_map_loaded:
		return _audio_map
	_audio_map_loaded = true
	var d: Dictionary = ConfigStore.read_dict("res://config/dnf_audio_map.json")
	_animation_audio_events = d.get("events", {})
	if d.get("sounds") is Dictionary:
		_audio_map = d.get("sounds")
	return _audio_map


## 只消费逐帧核对过的原生技能音；不按文件名猜测时刻或把别套动画硬贴过来。
func _skill_uses_frame_audio() -> bool:
	if current_skill_data == null:
		return false
	return _anim_clips_data.get(String(animated_sprite.animation), {}).has("sounds")


func _frame_audio_contains_file(file: String) -> bool:
	_get_audio_map()
	for anim: String in _skill_anim_queue:
		var sounds: Dictionary = _anim_clips_data.get(anim, {}).get("sounds", {})
		for ids: Array in sounds.values():
			for id: String in ids:
				for event: Dictionary in _animation_audio_events.get(id, []):
					if event.get("file", "") == file:
						return true
	return false


func _play_skill_frame_audio() -> void:
	if Engine.is_editor_hint() or current_state != State.SkillActive or current_skill_data == null:
		return
	# 尚无原生身体状态的施放占位不能泄漏借用动画的其他技能喊声。
	var fx: Dictionary = _get_skill_effect_cfg(current_skill_data.skill_id)
	var native_path: String = str(fx.get("native_timeline", ""))
	var native: Dictionary = {}
	if not native_path.is_empty():
		native = _native_skill_timeline(native_path).get("skills", {}).get(current_skill_data.skill_id, {})
		if bool(native.get("suppress_body_audio", false)):
			return
	var anim := String(animated_sprite.animation)
	var key := "%s:%s" % [anim, animated_sprite.frame]
	if key == _last_skill_audio_frame:
		return
	_last_skill_audio_frame = key
	var clip: Dictionary = _anim_clips_data.get(anim, {})
	var frame_key := str(animated_sprite.frame)
	_get_audio_map()
	for id: String in clip.get("sounds", {}).get(frame_key, []):
		_emit_skill_audio_id(id)
	# 源 ANI 写入了指令，但当前 audio.xml 没有该 ID。补齐同 ID 后仍在原始帧触发。
	for id: String in clip.get("missing_sounds", {}).get(frame_key, []):
		if not _animation_audio_events.get(id, []).is_empty():
			_emit_skill_audio_id(id)
		elif not _unmapped_audio_warned.has(id):
			_unmapped_audio_warned[id] = true
			push_warning("%s 第 %s 帧的 %s 在源 audio.xml 中无定义，跳过该声部" % [anim, frame_key, id])
	# 程序硬编码的声音与ANI内PLAY SOUND并存，逐身体帧派发，变速/顿帧不靠估算秒数。
	var events: Array = native.get("frame_audio", {}).get(anim, []).duplicate()
	events.append_array(native.get("weapon_frame_audio", {}).get(_get_weapon_type(), {}).get(anim, []))
	for event: Dictionary in events:
		if int(event.frame) == animated_sprite.frame:
			_emit_skill_audio_id(str(event.id))


func _emit_skill_audio_id(id: String, source_root: String = "") -> void:
	_get_audio_map()
	var candidates: Array = _animation_audio_events.get(id, [])
	if candidates.is_empty():
		if not _unmapped_audio_warned.has(id):
			_unmapped_audio_warned[id] = true
			push_warning("技能音效 ID 未解析：%s" % id)
		return
	var total: float = 0.0
	for event: Dictionary in candidates:
		total += float(event.get("weight", 1.0))
	var pick: float = randf() * total
	for event: Dictionary in candidates:
		pick -= float(event.get("weight", 1.0))
		if pick <= 0.0:
			if bool(event.get("silent", false)):
				break
			var voice: bool = event.get("channel", "sfx") == "voice"
			var asset_root: String = source_root if not source_root.is_empty() else str(event.get("source_root", ""))
			_emit_skill_audio(str(event.file), -8.0 if voice else 0.0, voice, str(event.get("npk", "")), asset_root)
			break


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
	_skills_json = ConfigStore.read_dict(json_path)
	return _skills_json


## 读取 {职业}_hotbar.json（技能快捷栏映射：action 名 → skill key），带 BOM 剥离与缓存。
## 文件不存在时返回空字典（该职业尚未配置快捷栏）。
func get_hotbar() -> Dictionary:
	var defaults := _get_default_hotbar()
	var result: Dictionary = _skill_loadout.get_profile(growtype_index, defaults)
	for action: String in result.keys():
		if not is_skill_available(str(result[action])):
			result.erase(action)
	return result


func _get_default_hotbar() -> Dictionary:
	if not _hotbar_json_loaded:
		_hotbar_json_loaded = true
		var json_path: String = get_script().resource_path.get_base_dir().path_join(
			get_script().resource_path.get_file().get_basename() + "_hotbar.json"
		)
		_hotbar_json = ConfigStore.read_dict(json_path)
	# 旧角色仍使用平铺模板。转职模板按当前职业读取，存档中主动清空的槽不回填。
	if _hotbar_json.has("profiles"):
		return _hotbar_json.profiles.get(str(growtype_index), {})
	return _hotbar_json


func has_extended_hotbar() -> bool:
	# 以模板决定列数，拖走末列技能后仍能把它拖回来。
	var defaults := _get_default_hotbar()
	return defaults.has("skill_ctrl") or defaults.has("skill_alt")


## 统一拖放入口；同一技能只占一槽，槽间拖动交换，目录拖入覆盖。
func assign_hotbar_skill(action: String, skill_key: String, source_action: String = "") -> bool:
	if action not in DnfSkillLoadout.ACTIONS and (action not in DnfSkillLoadout.EXTRA_ACTIONS or not has_extended_hotbar()):
		return false
	if not is_skill_available(skill_key):
		return false
	var mapping := get_hotbar()
	if not source_action.is_empty() and mapping.get(source_action, "") != skill_key:
		return false
	if source_action == action:
		return true
	var previous: String = str(mapping.get(action, ""))
	for existing: String in mapping.keys():
		if mapping[existing] == skill_key:
			mapping.erase(existing)
	if not source_action.is_empty() and not previous.is_empty():
		mapping[source_action] = previous
	mapping[action] = skill_key
	_skill_loadout.store(growtype_index, mapping)
	hotbar_changed.emit()
	return true


func clear_hotbar_skill(action: String) -> void:
	var mapping := get_hotbar()
	if not mapping.has(action):
		return
	mapping.erase(action)
	_skill_loadout.store(growtype_index, mapping)
	hotbar_changed.emit()


func clear_hotbar() -> void:
	_skill_loadout.store(growtype_index, {})
	hotbar_changed.emit()


## 接入判断不读人物等级、学习等级或SP；不能把借用的公共身体当完整技能。
## 即发型技能必须有对应控制器和独立对象数据，普通技能仍要求身体动作。
func _instant_job_ready(_key: String) -> bool:
	return false

func is_skill_implemented(skill_key: String) -> bool:
	var entry: Dictionary = _get_skills_json().get(skill_key, {})
	if entry.get("type", "") != "[active]":
		return false
	var animations: Array = entry.get("animation", [])
	if animations.is_empty():
		return _instant_job_ready(skill_key)
	for animation: String in animations:
		var clip: Dictionary = _anim_clips_data.get(animation, {})
		if int(clip.get("count", 0)) <= 0:
			return false
	if skill_key.ends_with("/backstep.skl"):
		return not entry.get("native_backstep", {}).is_empty()
	var timeline: String = str(entry.get("effect", {}).get("native_timeline", ""))
	if timeline.is_empty():
		return false
	return _native_skill_timeline(timeline).get("skills", {}).has(skill_key)


func is_skill_available(skill_key: String) -> bool:
	var entry: Dictionary = _get_skills_json().get(skill_key, {})
	return _skill_in_current_growtype(entry) and is_skill_implemented(skill_key)


## 技能快捷栏施放入口：按当前职业和实际接入状态校验；返回是否已尝试施放。
## 状态/MP/冷却门禁仍由 _try_cast_skill 内部处理（静默失败）。
func try_cast_skill_key(skill_key: String) -> bool:
	if skill_key.is_empty():
		return false
	var entry: Variant = _get_skills_json().get(skill_key)
	if not (entry is Dictionary):
		return false
	if not is_skill_available(skill_key):
		return false
	var skill: SkillData = _build_skill_data(skill_key)
	if skill == null:
		return false
	# 蓄力技能（有 charge 配置，如拔刀斩）：按下进入蓄力，松开由 release_skill_key 续播
	var chg: Variant = (entry as Dictionary).get("charge", {})
	if chg is Dictionary and (chg as Dictionary).has("hold"):
		_start_charge_skill(skill_key, skill, chg as Dictionary)
		return true
	_try_cast_skill(skill)
	return true


## 进入蓄力：校验状态/MP/冷却并扣费，播技能首段动画（_process 会把它停在 hold 帧），
## 同时播放 role="charge" 的特效（聚光，循环）。松开见 release_skill_key。
func _start_charge_skill(skill_key: String, skill: SkillData, chg: Dictionary) -> bool:
	if skill == null:
		return false
	if current_state not in [State.Stay, State.Move]:
		return false
	if stats.mp < skill.mp_cost:
		return false
	var skm := _skill_manager()
	if skm and skm.is_on_cooldown(skill.skill_id):
		return false
	if not _skill_has_body_anim(skill):
		return false
	var old_mp := stats.mp
	stats.mp -= skill.mp_cost
	mp_changed.emit(old_mp, stats.mp, stats.mp_max)
	if skm:
		skm.start_cooldown(skill.skill_id, skill.cooldown)
	current_skill_data = skill
	_skill_anim_queue.clear()
	_skill_anim_queue.assign(skill.animation_names)
	_skill_anim_total = _skill_anim_queue.size()
	_skill_combo_step = 0
	_skill_combo_timer = 0.0
	skill_playing = true
	_charging_skill_key = skill_key
	_charge_hold_frame = int(chg.get("hold", 0))
	_charge_release_from = int(chg.get("release_from", _charge_hold_frame + 1))
	_change_state(State.SkillActive)
	skill_used.emit(skill.skill_id)
	var fx := _get_skill_effect_cfg(skill.skill_id)
	if not fx.is_empty():
		_play_skill_effect(fx, 0, "charge")
	_play_skill_sfx(skill.skill_id)
	_play_skill_cast_sfx(skill.skill_id)
	return true


## 松开蓄力技能：从 release_from 帧继续播身体动画，并切到 role="release" 的特效（拔刀刀身）。
func release_skill_key(skill_key: String) -> bool:
	if _charging_skill_key.is_empty() or skill_key != _charging_skill_key:
		return false
	_charging_skill_key = ""
	_finish_charge_release()
	return true


func _finish_charge_release() -> void:
	_charge_hold_frame = -1
	var from := _charge_release_from
	_charge_release_from = -1
	if is_instance_valid(animated_sprite) and animated_sprite.sprite_frames != null and from >= 0:
		animated_sprite.frame = from
		_refresh_anim_speed()  # 解除蓄力冻结（速度归零），从 release_from 继续
	if current_skill_data != null:
		var fx := _get_skill_effect_cfg(current_skill_data.skill_id)
		if not fx.is_empty():
			_play_skill_effect(fx, _skill_combo_step, "release", _get_skill_effect_variant(current_skill_data))


## 专项原生目录按明确成员门禁；未迁移角色沿用既有growtype规则。
func _skill_in_current_growtype(entry: Dictionary) -> bool:
	var catalog: Dictionary = get_native_skill_catalog()
	if not catalog.is_empty():
		var key: String = str(entry.get("catalog_source", {}).get("pvf_path", ""))
		var owners: Array = catalog.get("skills", {}).get(key, {}).get("professions", [])
		for owner: Variant in owners:
			if int(owner) == growtype_index:
				return true
		return false
	var gv: Variant = entry.get("growtype", [])
	if not (gv is Array):
		return false
	for v in gv:
		if int(v) == growtype_index or int(v) == 0:
			return true
	return false


## 完成专项校正的角色提供独立原生树；无该文件的角色仍使用既有目录。
func get_native_skill_catalog() -> Dictionary:
	if not _native_skill_catalog_loaded:
		_native_skill_catalog_loaded = true
		var script_path: String = get_script().resource_path
		var path: String = script_path.get_base_dir().path_join(script_path.get_file().get_basename() + "_skill_tree.json")
		_native_skill_catalog = ConfigStore.read_dict_optional(path)
	return _native_skill_catalog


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
	sd.mp_cost = int(SkillData.effective_mp_cost(float((entry as Dictionary).get("mp_cost", 0))))
	sd.cooldown = SkillData.effective_cooldown(float((entry as Dictionary).get("cooldown", 0.0)))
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
	is_backstepping = false
	_backstep_landing = false
	_jump_landing = false
	var clip: Dictionary = _anim_clips_data.get("Jump", {})
	_jump_phases = clip.get("jump_phases", {})
	var delays: Array = clip.get("delay", [])
	_jump_prepare_left = float(DnfSpeed.animation_frame_ms(int(delays[0]), 1.0)) * 0.001 if not _jump_phases.is_empty() and not delays.is_empty() else 0.0
	jump_z = 0.0
	var motion: Vector2 = DnfSpeed.jump_motion(get_attr("jump power", 430.0), get_attr("weight", 68000.0), get_attr("jump speed", 95.0))
	jump_velocity = motion.x
	jump_gravity = motion.y
	JUMP_DURATION = -2.0 * jump_velocity / minf(-0.001, jump_gravity)
	JUMP_HEIGHT = jump_velocity * jump_velocity / maxf(0.001, -2.0 * jump_gravity)
	if current_state == State.Jump:
		_play_animation(State.Jump)
	else:
		_change_state(State.Jump)
	if _jump_prepare_left <= 0.0:
		_play_jump_sfx()


## 起跳准备→上升→最高点切下降→落地。hold只等物理事件，绝不压缩整段来匹配腾空时长。
## 普通分支由86男鬼采样核对；三角色阶段索引随各自原生Jump导入，不固定男鬼帧号。
func _advance_normal_jump(delta: float) -> void:
	_jump_air_delta = 0.0
	var left: float = maxf(0.0, delta)
	if _hitstop_scale() == 0.0:
		return
	if _jump_prepare_left > 0.0:
		var preparing: float = minf(left, _jump_prepare_left)
		_advance_body_animation(preparing)
		_jump_prepare_left = maxf(0.0, _jump_prepare_left - preparing)
		left -= preparing
		if _jump_prepare_left > 0.000000001:
			return
		_jump_prepare_left = 0.0
		_play_jump_sfx()
		_set_jump_frame(int(_jump_phases.get("takeoff", 1)))
	while left > 0.000000001 and is_jumping:
		var rising: bool = jump_velocity > 0.000001
		var gravity: float = maxf(0.001, -jump_gravity)
		var boundary: float = jump_velocity / gravity if rising else (jump_velocity + sqrt(maxf(0.0, jump_velocity * jump_velocity + 2.0 * gravity * jump_z))) / gravity
		var step: float = minf(left, maxf(0.0, boundary))
		_advance_body_animation(step)
		_advance_jump(step)
		_jump_air_delta += step
		left = maxf(0.0, left - step)
		if step + 0.000000001 < boundary:
			break
		if rising:
			jump_velocity = 0.0
			_set_jump_frame(int(_jump_phases.get("fall", animated_sprite.frame)))
		else:
			jump_z = 0.0
			jump_velocity = 0.0
			is_jumping = false
			_play_landing_sfx()
			if current_state == State.Jump and not _jump_phases.is_empty():
				_jump_landing = true
				_set_jump_frame(int(_jump_phases.landing))
			elif current_state == State.Jump:
				_change_state(State.Move if _has_move_input() else State.Stay)
	if left > 0.0:
		_advance_body_animation(left)


func _set_jump_frame(frame: int) -> void:
	if current_state == State.Jump and not _jump_phases.is_empty():
		animated_sprite.set_frame_and_progress(frame, 0.0)


func _body_can_advance() -> bool:
	if _hitstop_scale() == 0.0:
		return false
	if not _charging_skill_key.is_empty() and _charge_hold_frame >= 0 and animated_sprite.frame >= _charge_hold_frame:
		return false
	if current_state == State.Jump and is_jumping and not _jump_phases.is_empty():
		return animated_sprite.frame != int(_jump_phases.rise_hold) and animated_sprite.frame != int(_jump_phases.fall_hold)
	if current_state == State.Backstep and is_backstepping and not _backstep_phases.is_empty():
		return animated_sprite.frame != int(_backstep_phases.air_hold)
	return true


func _advance_body_animation(delta: float) -> void:
	if is_instance_valid(animated_sprite) and animated_sprite.sprite_frames != null:
		_body_clock.advance(animated_sprite, delta, _body_can_advance)


## 普通跳跃用恒加速度积分，避免先更新v再更新Z导致跳高随帧率变化。
func _advance_jump(delta: float) -> void:
	jump_z += jump_velocity * delta + 0.5 * jump_gravity * delta * delta
	jump_velocity += jump_gravity * delta


## 后跳：技能169静态力→mass换算(S=100)，世界重力；背向X286×生效移速。
## SKL level info的-600并非本分支位移；不再使用身位宽度/固定高度/固定时长。
func _start_backstep() -> void:
	var key: String = _backstep_skill_key()
	var native: Dictionary = _get_skills_json().get(key, {}).get("native_backstep", {})
	var static_data: Array = native.get("static_data", [])
	_backstep_phases = _anim_clips_data.get("Backstep", {}).get("backstep_phases", {})
	if static_data.is_empty() or _backstep_phases.is_empty():
		push_warning("%s 后跳缺少86原生运动数据/阶段，跳过而不套旧工程参数" % character_id)
		return
	_jump_prepare_left = 0.0
	_jump_landing = false
	_backstep_landing = false
	_jump_phases = _anim_clips_data.get("Jump", {}).get("jump_phases", {})
	_begin_backstep_motion(float(static_data[0]))
	animated_sprite.flip_h = not playable.facing_right
	if current_state == State.Backstep:
		_play_animation(State.Backstep)
	else:
		_change_state(State.Backstep)


## DNF 与 KOF 共用后跳物理，动作帧由各自的时钟推进。
func _begin_backstep_motion(power: float) -> void:
	is_jumping = true
	is_backstepping = true
	_backstep_dir_x = -1.0 if playable.facing_right else 1.0
	jump_z = 0.0
	var motion: Vector2 = DnfSpeed.backstep_motion(power, get_attr("weight", 68000.0))
	jump_velocity = motion.x
	jump_gravity = motion.y
	BACKSTEP_HEIGHT = jump_velocity * jump_velocity / maxf(0.001, -2.0 * jump_gravity)
	BACKSTEP_DURATION = -2.0 * jump_velocity / minf(-0.001, jump_gravity)
	BACKSTEP_DISTANCE = DnfSpeed.backstep_velocity(get_speed_raw("move speed")) * BACKSTEP_DURATION
	_backstep_y0 = position.y
	if playable.running:
		playable.running = false
		run_stopped.emit()
	velocity = Vector2.ZERO


func _backstep_skill_key() -> String:
	if _backstep_key.is_empty():
		for key: String in _get_skills_json():
			if key.ends_with("/backstep.skl"):
				_backstep_key = key
				break
	return _backstep_key


## 只积分仍在空中的时间；碰墙/被场景约束的距离永远不在落地时补偿。
func _advance_backstep(delta: float) -> void:
	if _hitstop_scale() == 0.0:
		return
	var gravity: float = maxf(0.001, -jump_gravity)
	var until_land: float = (jump_velocity + sqrt(maxf(0.0, jump_velocity * jump_velocity + 2.0 * gravity * jump_z))) / gravity
	var step: float = minf(maxf(0.0, delta), maxf(0.0, until_land))
	_advance_backstep_pose(step)
	_advance_jump(step)
	playable.move_backstep(_backstep_dir_x, DnfSpeed.backstep_velocity(get_speed_raw("move speed")) * step)
	position.y = _backstep_y0
	if step + 0.000000001 >= until_land:
		jump_z = 0.0
		jump_velocity = 0.0
		is_jumping = false
		is_backstepping = false
		_land_backstep(delta - step)


func _advance_backstep_pose(step: float) -> void:
	_advance_body_animation(step)


func _land_backstep(remaining: float) -> void:
	_play_landing_sfx()
	if current_state == State.Backstep:
		_backstep_landing = true
		animated_sprite.set_frame_and_progress(int(_backstep_phases.landing), 0.0)
	if remaining > 0.0:
		_advance_body_animation(remaining)


## 是否有任意方向输入（供跳跃落地/空中移动判定）
func _has_move_input() -> bool:
	return _get_move_dir().length() > 0.1


## 方向键输入向量（Playable 每帧 process_input 更新）
func _get_move_dir() -> Vector2:
	return playable.move_dir


## 普通Jump地面投影：委托Playable的原生X/Y分量，宿主同步装备层flip。
func _apply_air_movement(delta: float) -> void:
	playable.move_air(delta)
	animated_sprite.flip_h = not playable.facing_right
	_on_animated_frame_changed()  # 同步装备图层 flip_h


# ============================================================================
# Dash
# ============================================================================

func _start_dash() -> void:
	playable.facing_right = playable.dash_arm_dir.x >= 0.0
	animated_sprite.flip_h = not playable.facing_right
	_on_animated_frame_changed()  # 同步装备图层 flip_h
	_change_state(State.Dash)


## Dash 方向键是否仍按住（保持 Dash 状态的条件；松开则退出）
func _is_dash_dir_held() -> bool:
	return playable.is_dash_dir_held()


# ============================================================================
# State switch
# ============================================================================

func _change_state(new_state: State) -> void:
	var attack_states := _get_attack_states()
	if current_state == new_state and new_state not in attack_states:
		return
	if current_state == State.Damage1:
		_cleanup_damage_state()
	if new_state in [State.Damage1, State.Dead]:
		is_backstepping = false
		_backstep_landing = false
		if _jump_prepare_left > 0.0:
			_jump_prepare_left = 0.0
			is_jumping = false
			jump_velocity = 0.0
		_jump_landing = false
		_charging_skill_key = ""
		_charge_hold_frame = -1
		_charge_release_from = -1
		_effect_cast_id += 1
		_pending_effects.clear()
		if is_instance_valid(_native_effect_player):
			_native_effect_player.stop()
		for effect: AnimatedSprite2D in _effect_nodes:
			if is_instance_valid(effect):
				effect.hide()
				effect.stop()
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

func _has_skill_super_armor() -> bool:
	return false


## 单次免伤仍保留受击硬直，避免发送伤害值为零的扣血事件。
func _consume_damage_protection() -> bool:
	return false


## HurtBox 只在同步发出 damage_received 时保留本次上下文。立即快照，状态切换仍延迟至物理查询后。
func _queue_received_damage(damage: float, knockback: Vector2) -> void:
	var snapshot := _hurt_box_node().current_hit_feedback.duplicate()
	var actor := HitFeedback.source_actor(snapshot) as Node2D
	if is_instance_valid(actor):
		var side := signf(actor.global_position.x - global_position.x)
		snapshot["backstrike_side"] = side if side * _facing_sign() < 0.0 else 0.0
	_on_damage_received.call_deferred(damage, knockback, snapshot)


func _on_damage_received(damage: float, knockback: Vector2, incoming: Dictionary = {}) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if current_state == State.Damage1:
		return
	if current_state == State.Dead:
		return
	apply_hitstop(HitFeedback.stop_ms(incoming, true, HITSTOP_VICTIM_MS))
	# 扣血（受击无敌由 HurtBox.invincible_time 控制，默认 0.5s）
	if stats and not _consume_damage_protection():
		# 伤害直接用原值（2026-09-23 起去掉 armor 减免公式，待后续重定公式）
		var final_damage: float = damage
		var old_hp := stats.hp
		stats.hp = maxf(0.0, stats.hp - final_damage)
		hp_changed.emit(old_hp, stats.hp, stats.hp_max)
		damage_taken.emit(final_damage, HitFeedback.source_actor(incoming))
		if stats.hp <= 0.0:
			_on_died()
			return
	# 霸体只阻止硬直打断，保留扣血、受击反馈和死亡处理。
	if _has_skill_super_armor():
		return
	if playable.running:
		playable.running = false
		run_stopped.emit()
	velocity = Vector2.ZERO  # 打断 dash/移动残留速度，防止滑行
	hit_timer = stats.hit_stun_duration
	_change_state(State.Damage1)
	_start_hurt_effects()


func _start_hurt_effects() -> void:
	var tween := create_tween().set_loops(3)
	tween.tween_property(animated_sprite, "modulate", Color.RED, stats.hit_stun_duration / 6)
	tween.tween_property(animated_sprite, "modulate", Color.WHITE, stats.hit_stun_duration / 6)
	tween.finished.connect(_on_hurt_effects_end.bind(), CONNECT_ONE_SHOT)


func _on_hurt_effects_end() -> void:
	animated_sprite.modulate = Color.WHITE


func _cleanup_damage_state() -> void:
	animated_sprite.modulate = Color.WHITE


# ============================================================================
# Death / Respawn
# ============================================================================

func _on_died() -> void:
	if current_state == State.Dead:
		return
	_change_state(State.Dead)
	velocity = Vector2.ZERO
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

	# 死亡一律返回城镇（Elvengard）；存档恢复的 respawn 路径已取消（2026-10-03）
	_return_to_town()


func _return_to_town() -> void:
	get_tree().change_scene_to_file("res://main/scene/Elvengard/Elvengard.tscn")


# ============================================================================
# Animation playback
# ============================================================================

## 86 SPEED_VALUE_DEFAULT=1000。技能类型只按声明选，不按“魔法技能/名字含cast”猜整段。
## 无原生分支证据的已接入技能保留原有攻速类型；显式speed_type支持定速/施放/分动画。
func _animation_speed_scale(state: State, animation: String = "") -> float:
	if state in [State.Move, State.Dash]:
		return get_speed_rate("move speed")
	if state == State.SkillActive and current_skill_data != null:
		var entry: Dictionary = _get_skills_json().get(current_skill_data.skill_id, {})
		var type: String = str(entry.get("animation_speed_types", {}).get(animation, entry.get("speed_type", "attack speed")))
		if type == "constant":
			return 1.0
		if type in DnfSpeed.KEYS:
			return get_speed_rate(type)
		push_warning("技能速度类型未接入：%s；保留定速" % type)
		return 1.0
	if state in _get_attack_states() or state == State.JumpAttack:
		return get_speed_rate("attack speed")
	return 1.0

# ============================================================================
# Hit stop（卡肉/顿帧）：命中瞬间冻结动画时钟
# ============================================================================

## 冻结本方（攻方/受方）动画时钟 ms 毫秒；多次命中取较晚到期（max 续期）。
## 到期用 Timer 唤醒（墙钟判定，不受节点冻结影响）：不用 _process——子类覆写
## _process 未必调 super（历史上的 DarkSlayer 就是这样，该敌人 2026-10-03 已删），基类 _process 不可依赖；
## 与 BaseEnemy 同一套机制。
func apply_hitstop(ms: float) -> void:
	if ms <= 0.0:
		return
	_hitstop_until_ms = maxi(_hitstop_until_ms, Time.get_ticks_msec() + int(ms))
	if _hitstop_timer == null:
		_hitstop_timer = Timer.new()
		_hitstop_timer.one_shot = true
		_hitstop_timer.timeout.connect(_on_hitstop_timeout)
		add_child(_hitstop_timer)
	_refresh_anim_speed()
	_hitstop_timer.start(maxf(0.001, (_hitstop_until_ms - Time.get_ticks_msec()) * 0.001))


func _on_hitstop_timeout() -> void:
	if Time.get_ticks_msec() < _hitstop_until_ms:
		_hitstop_timer.start(maxf(0.001, (_hitstop_until_ms - Time.get_ticks_msec()) * 0.001))
		return
	_hitstop_until_ms = 0
	_refresh_anim_speed()


## 冻结因子：冻结中 = 0，否则 = 1。
func _hitstop_scale() -> float:
	return 0.0 if Time.get_ticks_msec() < _hitstop_until_ms else 1.0


## 统一写入"正常动画倍速"（触发重算：正常倍速 × 冻结因子）。
func _set_anim_speed(v: float) -> void:
	_anim_speed_normal = v
	_refresh_anim_speed()


## 正常倍速 × 冻结因子 → 本体动画 + 特效节点池。
func _refresh_anim_speed() -> void:
	var scale := _hitstop_scale()
	# 蓄力停帧与hit stop独立；中途改速度不能提前解除hold。
	if not _charging_skill_key.is_empty() and is_instance_valid(animated_sprite) and _charge_hold_frame >= 0 and animated_sprite.frame >= _charge_hold_frame:
		scale = 0.0
	if is_instance_valid(animated_sprite):
		animated_sprite.speed_scale = _anim_speed_normal * scale
		if not Engine.is_editor_hint():
			animated_sprite.set_process_internal(false)
	for n in _effect_nodes:
		if is_instance_valid(n):
			n.speed_scale = _anim_speed_normal * scale


var _melee_play_id: int = 0

func _play_animation(state: State) -> void:
	_melee_play_id += 1
	_last_skill_audio_frame = ""
	# 默认动画名 = 状态名（枚举成员名即动画名）；state_animations 配置可覆盖
	var state_name := _state_name(state)
	var anim_name: String = _state_animations.get(state_name, state_name)
	if state in _get_attack_states():
		anim_name = _normal_attack_animation(state)
	match state:
		State.Move:
			if playable.running:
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
		animated_sprite.set_frame_and_progress(0, 0.0)
	else:
		# 动画名大小写不敏感兜底（clip 键名可能与引用大小写不同，如 Attack1 vs attack1）
		var found := _find_animation_case_insensitive(anim_name)
		if found != "":
			animated_sprite.play(found)
			animated_sprite.set_frame_and_progress(0, 0.0)
			anim_name = found
		# 未找到则跳过播放（保持当前帧，防御空动画）
	_body_clock.restart(animated_sprite)
	# 单帧动作切到下一段第 0 帧时，frame_changed 可能不发出。只补绘图层，
	# 避免重复触发技能帧音、位移和攻击对象。
	if _use_equip and animated_sprite.animation != _last_equipment_animation:
		_sync_equipment_frame()
	if state == State.Jump and is_jumping and _jump_prepare_left <= 0.0:
		_set_jump_frame(int(_jump_phases.get("takeoff", 1)) if jump_velocity > 0.0 else int(_jump_phases.get("fall", 1)))
	if state == State.Backstep and is_backstepping and not _backstep_phases.is_empty():
		animated_sprite.set_frame_and_progress(int(_backstep_phases.air_start), 0.0)
	# 跳跃/后跳轨迹匹配 × 当前动作的原生速度类型。
	_play_skill_frame_audio()  # 同名动画重播首帧可能不触发 frame_changed。
	_play_normal_frame_audio()
	# 经 _set_anim_speed 统一写入：内部再乘 hit stop 冻结因子（冻结期间为 0）
	_set_anim_speed(_animation_speed_scale(state, anim_name))
	_update_attack_hitbox(str(animated_sprite.animation), animated_sprite.frame)
	var attack_states := _get_attack_states()
	if state in attack_states:
		# 新攻击状态开始：重置攻击帧防重（重播同动画同帧也要重新回调 hook）
		_last_attack_frame_key = ""
	if state == State.SkillActive:
		skill_playing = true
	if state == State.Damage1:
		skill_playing = false
	# 非末击进入时开启连击窗口（攻击中按 X 可追加下一击）
	if state in attack_states and _attack_hit < _get_max_combo():
		combo_timer = ATTACK_COMBO_WINDOW


func _on_body_animation_finished() -> void:
	# 只派发当前实际动作；中途受击/换段不遗留旧bind状态的ONE_SHOT连接。
	_on_anim_finished(current_state)


func _on_anim_finished(_state: State) -> void:
	# 保留给显式状态调用的防御检查；运行时只经单一结束信号派发。
	if current_state != _state:
		return
	if _state == State.Backstep:
		if _backstep_landing and not is_jumping:
			_backstep_landing = false
			_change_state(State.Move if _has_move_input() else State.Stay)
		return
	if _state == State.Jump:
		if _jump_landing and not is_jumping:
			_jump_landing = false
			_change_state(State.Move if _has_move_input() else State.Stay)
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
							var cur_seg: int = _skill_anim_total - _skill_anim_queue.size()
							_play_skill_effect(fx, cur_seg, "", _get_skill_effect_variant(current_skill_data))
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

# ============================================================================
# Level up auto-save
# ============================================================================

func _on_level_up(new_level: int) -> void:
	var data := SaveData.new()
	data.current_level = new_level
	data.hp = int(stats.hp)
	data.mp = int(stats.mp)

	var svm := _save_manager()
	if svm:
		svm.save(data)

	var scene: Node = Engine.get_main_loop().current_scene if Engine.get_main_loop() else null
	if scene:
		SaveIndicator.show_save(scene)


# ============================================================================
# Frame sync
# ============================================================================

func _on_animated_frame_changed() -> void:
	_sync_body_shape()
	_update_attack_hitbox(animated_sprite.animation, animated_sprite.frame)
	_sync_equipment_frame()
	_play_skill_frame_audio()
	_play_normal_frame_audio()


func is_weapon_hidden_at(clip: Dictionary, local_frame: int) -> bool:
	# 装备 ANI 中 [IMAGE] 为空的连续区间，起止均为本地帧号且包含端点。
	var hidden: Array = clip.get("hide_weapon_range", [])
	return bool(clip.get("hide_weapon", false)) or (hidden.size() == 2
		and local_frame >= int(hidden[0]) and local_frame <= int(hidden[1]))

func _sync_equipment_frame() -> void:
	var anim_name := animated_sprite.animation
	var local_frame := animated_sprite.frame
	_last_equipment_animation = anim_name
	var start_frame: int = anim_start_frames.get(anim_name, 0)
	# 非连续帧动画：实际 body 帧号从精确序列取（如 113,114,115,116,118...）
	var seq: Array = anim_frame_seq.get(anim_name, [])
	var actual_idx: int = int(seq[local_frame]) if not seq.is_empty() and local_frame < seq.size() else start_frame + local_frame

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
	var _clip_pos: Variant = _clip_image_position(anim_name, local_frame)
	var _stay_pos: Variant = _anim_clips_data.get(_default_anim, {}).get("image_pos", [])
	if _clip_pos is Array and _clip_pos.size() >= 2 and _stay_pos is Array and _stay_pos.size() >= 2:
		_ref_center += Vector2(float(_clip_pos[0]) - float(_stay_pos[0]), float(_clip_pos[1]) - float(_stay_pos[1]))

	# 特效定位基准：DNF坐标 → 本节点坐标平移 k = 当前动画 image_pos + _ref_center。
	# 装备层与本帧渲染共用 _ref_center，故特效帧 node 坐标 = (ani偏移 + 帧画布坐标) − k（权威、无魔数）。
	_fx_dnf_k = _ref_center
	if _clip_pos is Array and _clip_pos.size() >= 2:
		_fx_dnf_k += Vector2(float(_clip_pos[0]), float(_clip_pos[1]))
	for _n in _effect_nodes:
		if is_instance_valid(_n) and _n.visible:
			_apply_effect_offset(_n)  # 身体换帧→特效同步（随武器挥动）

	# Update equipment layers (from config.equipment.*.layers)
	# 原ANI逐帧旋转/缩放用于整套装备合成；所有裁切帧围绕本帧身体图中心变换，
	# 不能只旋转每张裁切图自身中心，否则翻滚时头发、身体、武器会散开。
	var body_clip: Dictionary = _anim_clips_data.get(str(anim_name), {})
	var body_rotations: Array = body_clip.get("image_rotation_frames", [])
	var body_rates: Array = body_clip.get("image_rate_frames", [])
	var body_rotation: float = float(body_rotations[local_frame]) * _facing_sign() if local_frame < body_rotations.size() else 0.0
	var body_rate: Vector2 = Vector2.ONE
	if local_frame < body_rates.size():
		body_rate = Vector2(float(body_rates[local_frame][0]), float(body_rates[local_frame][1]))
	if _use_equip:
		for part_name: String in _equip_layer_sprites.keys():
			var part_sprites: Dictionary = _equip_layer_sprites[part_name]
			var part_coords: Dictionary = _equip_layer_coords.get(part_name, {})
			var part_textures: Dictionary = _equip_layer_textures.get(part_name, {})
			var weapon_part := part_name == "weapon"
			var hide_part := weapon_part and is_weapon_hidden_at(body_clip, local_frame)
			var override_images := weapon_part and body_clip.has("weapon_image_frames")
			for layer_id: String in part_sprites.keys():
				var spr_v: Variant = part_sprites[layer_id]
				if not is_instance_valid(spr_v):
					part_sprites.erase(layer_id)  # 惰性清理 freed 引用（防御，正常路径不应出现）
					continue
				var spr: Sprite2D = spr_v as Sprite2D
				if not is_instance_valid(spr):
					continue
				# 剑阵动作的装备 ANI 全帧为 ?，对应的剑由原生特效轨道绘制。
				if hide_part:
					spr.visible = false
					spr.texture = null
					continue
				var layer_frame := actual_idx
				if override_images:
					# 破军下砸时巨剑 c 层与身体选图不同。保留身体锚点和本地帧的命中判定。
					var layer: Dictionary = _equipment_config.get("weapon", {}).get("layers", {}).get(layer_id, {})
					var model := str(layer.get("img", "")).get_base_dir().get_file() + layer_id
					var picks: Array = body_clip.weapon_image_frames.get(model, [])
					if local_frame < picks.size():
						layer_frame = int(picks[local_frame])
				spr.rotation = body_rotation
				spr.scale = body_rate.abs()
				spr.flip_v = body_rate.y < 0.0
				var coords: Array = part_coords.get(layer_id, [])
				var textures: Dictionary = part_textures.get(layer_id, {})
				if textures.has(layer_frame) and layer_frame < coords.size() and actual_idx < body_coords.size():
					var e: Dictionary = coords[layer_frame] as Dictionary
					var b: Dictionary = body_coords[actual_idx] as Dictionary
					# 1×1 占位帧跳过
					if int(e.get("w", 0)) <= 1 or int(e.get("h", 0)) <= 1:
						spr.visible = false
						spr.texture = null
						spr.position = Vector2.ZERO
						continue
					spr.visible = true
					spr.texture = textures[layer_frame] as Texture2D
					spr.centered = true
					spr.flip_h = animated_sprite.flip_h != (body_rate.x < 0.0)
					var offset_x: float = (float(e.x) - float(b.x)) - float(b.w) / 2.0 + float(e.w) / 2.0
					var offset_y: float = (float(e.y) - float(b.y)) - float(b.h) / 2.0 + float(e.h) / 2.0
					# 锚点修正：每动画参考锚点，保持头部/躯干固定（对应 .ani 的 IMAGE_POS）
					var anchor_x: float = (float(b.x) + float(b.w) / 2.0) - _ref_center.x
					var anchor_y: float = (float(b.y) + float(b.h) / 2.0) - _ref_center.y
					var fx: float = offset_x if not animated_sprite.flip_h else -offset_x
					var ax: float = anchor_x if not animated_sprite.flip_h else -anchor_x
					spr.position = Vector2(ax, anchor_y) + (Vector2(fx, offset_y) * body_rate).rotated(body_rotation)
				else:
					spr.visible = false
					spr.texture = null
					spr.position = Vector2.ZERO


func _draw() -> void:
	pass


## 攻击激活帧回调 hook：attack_frame_config 帧范围内每帧调用（子类可覆盖，
## 如枪手在射击帧发射子弹）。同动画同帧只回调一次由调用侧保证（帧变化才触发）。
func _on_attack_frame(_anim_name: String, _local_frame: int, _facing_sign: float) -> void:
	pass


## 近战判定开关 hook：返回 false 时攻击帧不激活 AttackHitBox（子弹类角色用），默认开启
func _attack_hitbox_enabled(_anim_name: String) -> bool:
	return true


func _normal_attack_uses_segment_ledger(_anim_name: String) -> bool:
	return false


## 各角色从自身实际Stay纹理计算头顶，不使用固定47px或地面坐标。
func buff_head_position() -> Vector2:
	return Vector2(0, animated_sprite.position.y + _buff_head_top)


func buff_head_effect_offset() -> Vector2:
	return Vector2(0, -_buff_body_height)


func _cache_buff_head_geometry() -> void:
	var texture := animated_sprite.sprite_frames.get_frame_texture("Stay", 0)
	var used := texture.get_image().get_used_rect()
	_buff_head_top = float(used.position.y) - texture.get_height() * 0.5
	_buff_body_height = float(used.size.y)


## 攻击命中回调（敌人 HurtBox 命中后回发本盒 hit_landed）：播本职业的命中音效
func _on_attack_contact(_target: Node) -> void:
	pass


func _capture_hit_feedback() -> Dictionary:
	return HitFeedback.for_player(self, str(animated_sprite.animation))


func _on_attack_landed(_target: Node, _damage: float, snapshot: Dictionary = {}) -> void:
	apply_hitstop(HitFeedback.stop_ms(snapshot, false, HITSTOP_ATTACKER_MS))
	# 技能显式禁用音效时跳过命中音。
	var sound_skill: String = str(snapshot.get("skill_key", "")) if bool(snapshot.get("native", false)) else (str(current_skill_data.skill_id) if current_skill_data != null else "")
	if not sound_skill.is_empty() and _skill_sfx_disabled(sound_skill):
		return
	if bool(snapshot.get("native", false)):
		var id: String = str(snapshot.get("hit_audio", ""))
		if not id.is_empty(): _emit_skill_audio_id(id)
		return # 原ATK空声也有效，不退随机通用斩击音。
	var paths: Array[String] = _skill_hit_sfx_paths()   # 技能命中音优先（.atk hit wav → config/dnf_audio_map.json）
	if paths.is_empty():
		paths = _get_attack_hit_sfx_paths()             # 无技能命中音 → 本职业武器命中音
	if paths.is_empty():
		return
	_emit_skill_audio(paths[randi() % paths.size()], 0.0, false)


## 技能是否显式禁用音效：`_skills.json` 条目 `"sfx_disabled": true`。
func _skill_sfx_disabled(skill_key: String) -> bool:
	var entry: Variant = _get_skills_json().get(skill_key)
	if entry is Dictionary:
		return bool((entry as Dictionary).get("sfx_disabled", false))
	return false


## 当前动画 image_pos 相对 Stay 的差值（渲染锚点 _ref_center 按此平移）
func _image_pos_delta(anim_name: String) -> Vector2:
	var clip_pos: Variant = _clip_image_position(anim_name, animated_sprite.frame if is_instance_valid(animated_sprite) and animated_sprite.animation == anim_name else 0)
	var stay_pos: Variant = _anim_clips_data.get(_default_anim, {}).get("image_pos", [])
	if clip_pos is Array and clip_pos.size() >= 2 and stay_pos is Array and stay_pos.size() >= 2:
		return Vector2(float(clip_pos[0]) - float(stay_pos[0]), float(clip_pos[1]) - float(stay_pos[1]))
	return Vector2.ZERO


func _clip_image_position(anim_name: String, frame: int) -> Array:
	var clip: Dictionary = _anim_clips_data.get(anim_name, {})
	var positions: Array = clip.get("image_pos_frames", [])
	return positions[frame] if frame >= 0 and frame < positions.size() else clip.get("image_pos", [])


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
	# 方向边沿已移入 Playable 组件（_process 每帧 process_input 更新）
	return playable.get_just_pressed_dir()


# ============================================================================
# Attack frame config loading
# ============================================================================

func _load_attack_frame_config() -> void:
	# 单一事实源（2026-10-02）：攻击帧窗口只来自角色主 JSON 的内联 `attack_frames` 节。
	# 旧"读文件"分支及其路径常量已删（三个 DNF 角色都走内联；MUGEN 角色不继承本类）。
	attack_frame_config = _attack_frames_data
	if attack_frame_config.is_empty():
		push_warning("攻击帧窗口为空：%s 的主 JSON 缺 attack_frames 节（将只能靠真实 ATTACK_BOX）" % character_id)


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
	# 唯一读取入口（ConfigStore 已负责"缺失/解析失败"的带路径上报）
	var parsed: Dictionary = ConfigStore.read_dict(path)
	if parsed.is_empty():
		return {}
	_equip_db = parsed
	log.info("装备库已加载: {} ({} 个部位)", path, _equip_db.size())
	return _equip_db


## 运行时切换单个装扮部件。
func switch_equip_part(part_name: String, equip_id: String) -> void:
	if not _use_equip:
		return
	if not _get_equip_db().has(part_name):
		push_error("不存在的装扮位: " + part_name)
		return
	if equip_id.is_empty():
		_equip_load_generation += 1
		_equip_loading = false
		_equipment_config.erase(part_name)
		_equip_layer_coords.erase(part_name)
		_equip_layer_textures.erase(part_name)
		_rebuild_equip_nodes()
		_load_equipment_data()
		if animated_sprite:
			_on_animated_frame_changed()
		if _equip_ui and _equip_ui.has_method("refresh"):
			_equip_ui.refresh()
		if _userinfo_ui and _userinfo_ui.has_method("refresh"):
			_userinfo_ui.refresh()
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
	_equip_load_generation += 1
	_equip_loading = false
	_equip_layer_coords.erase(part_name)
	_equip_layer_textures.erase(part_name)
	log.info("切换装扮部件: {}={}  layers=[{}]", part_name, equip_id, ", ".join(equip_data.get("layers", {}).keys()))
	_rebuild_equip_nodes()
	_load_equipment_data()
	if animated_sprite:
		_on_animated_frame_changed()
	if _equip_ui and _equip_ui.has_method("refresh"):
		_equip_ui.refresh()  # 装扮栏同步刷新当前穿戴图标
	if _userinfo_ui and _userinfo_ui.has_method("refresh"):
		_userinfo_ui.refresh()


## 背包装备入口：运行时换装 + 把当前穿戴配置写回 {职业}.json 的 config.equipment 节。
func equip_item_from_bag(part_name: String, equip_id: String) -> void:
	switch_equip_part(part_name, equip_id)
	_persist_equipment_to_json()


## 角色 JSON 是预设唯一来源；时装预设只换装扮，不改独立选择的武器和职业。
func get_equipment_presets() -> Dictionary:
	return (config.get("_presets", {}) as Dictionary).duplicate(true)


func get_equipment_preset_error(preset_name: String) -> String:
	var presets := get_equipment_presets()
	if not presets.get(preset_name) is Dictionary:
		return "预设不存在"
	var db := _get_equip_db()
	for part: String in ["skin", "hair", "cap", "face", "neck", "coat", "belt", "pants", "shoes", "growtype"]:
		var id := str(presets[preset_name].get(part, ""))
		if id.is_empty(): continue
		if not db.get(part, {}).get(id) is Dictionary:
			return "装备库缺少 %s：%s" % [part, id]
		var item: Dictionary = db[part][id]
		for layer: String in item.get("layers", {}):
			var img := str(item.layers[layer].get("img", ""))
			# 旧基础面饰/腰饰条目显式无EQU和IMG，是空外观占位，不能当缺失皮肤。
			if img.is_empty() and str(item.get("equ_path", "")).is_empty() and part not in ["skin", "growtype"]:
				continue
			if img.is_empty(): img = _equip_layer_img_path(part, str(item.get("equ_path", "")), id, layer)
			if not DnfRuntimeAssets.has_img(img, _char_name):
				return "当前素材包缺少：%s" % (img if not img.is_empty() else id)
	return ""


## 手动换装和角色阶段换装都先解析整套，保持当前武器不变。
func _resolve_equipment_preset(preset_name: String) -> Dictionary:
	var presets := get_equipment_presets()
	if not _use_equip or not presets.get(preset_name) is Dictionary:
		return {}
	var error := get_equipment_preset_error(preset_name)
	if not error.is_empty():
		push_warning("装扮预设 %s：%s" % [preset_name, error])
		return {}
	var preset: Dictionary = presets[preset_name]
	var db := _get_equip_db()
	var next := _equipment_config.duplicate(true)
	# 先验证全套再提交，避免一半成功、一半保留旧套装。
	for part: String in ["skin", "hair", "cap", "face", "neck", "coat", "belt", "pants", "shoes", "growtype"]:
		var id := str(preset.get(part, ""))
		if id.is_empty():
			next.erase(part)
		elif db.get(part, {}).get(id) is Dictionary:
			next[part] = db[part][id].duplicate(true)
		else:
			push_warning("装扮预设 %s 的 %s 不存在：%s" % [preset_name, part, id])
			return {}
	return next


func apply_equipment_preset(preset_name: String, persist: bool = true) -> bool:
	var next := _resolve_equipment_preset(preset_name)
	if next.is_empty():
		return false
	_equip_load_generation += 1
	_equip_loading = false
	_equipment_config = next
	_resolve_equipment_ids()
	_equip_layer_coords.clear()
	_equip_layer_textures.clear()
	_rebuild_equip_nodes()
	_load_equipment_data()
	if animated_sprite:
		_on_animated_frame_changed()
	if persist:
		_persist_equipment_to_json()
	if _equip_ui and _equip_ui.has_method("refresh"):
		_equip_ui.refresh()
	if _userinfo_ui and _userinfo_ui.has_method("refresh"):
		_userinfo_ui.refresh()
	return true


func _equipment_for_save() -> Dictionary:
	return _equipment_config


## 把当前穿戴（_equipment_config 的 String id）写回 {职业}.json 的 config.equipment 节。
## 用文本级替换（仅替换 equipment 节整行区域），避免 JSON 全量重写导致格式/浮点差异。
## 缩进动态采样原文件（不写死），结束行整行替换（消除双逗号）。
func _persist_equipment_to_json() -> void:
	if Engine.is_editor_hint():
		return
	var class_json_path: String = get_script().resource_path.get_base_dir().path_join(_char_name + ".json")
	var text: String = ConfigStore.read_text(class_json_path)
	if text.is_empty():
		return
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
	var saved := _equipment_for_save()
	for part_name: String in EQUIP_RENDER_ORDER:
		var v: Variant = saved.get(part_name)
		var equip_id := ""
		if v is Dictionary:
			equip_id = str(v.get("id", ""))
		lines.append("%s\"%s\": \"%s\"," % [key_indent, part_name, equip_id])
	if lines.size() > 1:
		lines[lines.size() - 1] = lines[lines.size() - 1].trim_suffix(",")
	lines.append("%s}," % indent)  # equipment 是 config 中间节，结束带逗号
	# 保持原文件换行风格（CRLF/LF），避免写回后整份行级 diff
	var nl := "\r\n" if text.contains("\r\n") else "\n"
	var new_section := nl.join(lines)
	text = text.substr(0, line_start) + new_section + text.substr(line_end)
	# 事件写入：内容未变则不落盘（无谓重写会丢 BOM/换行、污染 git 工作区）
	if ConfigStore.read_text(class_json_path) == text:
		return
	# 原文件带 BOM 时写回保留（否则编辑器/工具视为不同文件）
	ConfigStore.write_text(class_json_path, text, true)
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
	if is_instance_valid(_normal_attack_afterimage) and _normal_attack_afterimage.get_parent() == equip_root:
		equip_root.move_child(_normal_attack_afterimage, 0)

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
		part_container.set_meta("equipment_part", true)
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
		if child == _normal_attack_afterimage:
			continue  # 换装不删除已冻结的旧姿态，仍按其600ms生命周期清理。
		if not (child is Node2D):
			continue
		var child_name_lower: String = child.name.to_lower()
		if child_name_lower not in EQUIP_RENDER_ORDER and not child.has_meta("equipment_part"):
			continue # 技能播放器/后层刀光等运行节点不属于换装清理范围。
		if not _equipment_config.has(child_name_lower):
			# 整个部件被移除
			equip_root.remove_child(child)
			child.queue_free()
		else:
			# 部件保留，但移除多余的层节点
			var valid_sprites: Array = []
			for layer_id: String in _equip_layer_sprites.get(child_name_lower, {}):
				valid_sprites.append(_equip_layer_sprites[child_name_lower][layer_id])
			for layer_child in child.get_children():
				if layer_child is Sprite2D and layer_child not in valid_sprites:
					child.remove_child(layer_child)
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
			_load_equip_layer(part_name, layer_id, layer_cfg, cfg)


func _load_equip_skin() -> void:
	## 皮肤（addition_skin）优先：若配置了非 base 皮肤（如 sg_body3013），
	## 从皮肤的 layers 配置加载纹理/坐标；否则用基础 body（equip/skin.json 的 body 层）。
	var _skin_part: Variant = _equipment_config.get("skin")
	if _skin_part is Dictionary:
		var _skin_id: String = (_skin_part as Dictionary).get("id", "body")
		if _skin_id != "body":
			var _layer_cfg: Dictionary = (_skin_part as Dictionary).get("layers", {}).get("body", {}) as Dictionary
			if not _layer_cfg.is_empty():
				_load_equip_layer("skin", "body", _layer_cfg, _skin_part)
				return
	if body_coords.is_empty():
		return
	_equip_layer_coords["skin"] = { "body": body_coords }
	_equip_layer_textures["skin"] = { "body": body_texture_cache.duplicate() }


func _load_equip_layer(part_name: String, layer_id: String, layer_cfg: Dictionary, item: Dictionary = {}) -> void:
	if layer_cfg.is_empty():
		return
	# 单一事实源（2026-10-03）：装备层只走 NPK 直读，baked atlas 分支已删。
	# IMG 优先级：① 配置里的 `img`（补数据工具写的，武器/转职靠它）② 按部位推导（avatar/growtype）。
	_load_equip_layer_runtime(part_name, layer_id, item, str(layer_cfg.get("img", "")))


## equ_path → 该层 IMG 的逻辑路径。规则本体在 `DnfRuntimeAssets.equip_layer_img`（单一来源：
## tools/dnf/smoke_runtime_assets.gd 门禁共用），此处只补 PVF 职业码。
func _equip_layer_img_path(part_name: String, equ_path: String, id: String, layer: String) -> String:
	if part_name == "skin":
		var body_img := DnfRuntimeAssets.body_img_path(_char_name)
		return body_img if id == "body" else body_img.get_base_dir().path_join(id + ".img")
	return DnfRuntimeAssets.equip_layer_img(part_name, equ_path, id, layer, _pvf_char_code())


## 装备层 runtime 直读：解码 `{id}{层}.img`（一图 242 帧）→ 逐帧纹理 + 坐标。
## ⚠️ `use_cache=false`：装备有十几层，整张 242 帧常驻内存太贵（建完纹理即可丢）。
func _load_equip_layer_runtime(part_name: String, layer_id: String, item: Dictionary, img_hint: String = "") -> bool:
	# 缺包/坏路径时必须清除上一件装备的纹理，预览窗也读同一份缓存。
	if _equip_layer_coords.has(part_name):
		(_equip_layer_coords[part_name] as Dictionary).erase(layer_id)
	if _equip_layer_textures.has(part_name):
		(_equip_layer_textures[part_name] as Dictionary).erase(layer_id)
	var sprite: Sprite2D = _equip_layer_sprites.get(part_name, {}).get(layer_id) as Sprite2D
	if is_instance_valid(sprite):
		sprite.texture = null
		sprite.visible = false
	var img := img_hint if not img_hint.is_empty() else _equip_layer_img_path(
		part_name, str(item.get("equ_path", "")), str(item.get("id", "")), layer_id)
	if img.is_empty():
		return false
	var frames: Array = DnfRuntimeAssets.img_frames_by_path(img, _char_name, false)
	if frames.is_empty():
		push_warning("%s：装备层 %s/%s runtime 直读失败（%s）" % [character_id, part_name, layer_id, img])
		return false
	var coords: Array[Dictionary] = []
	var textures: Dictionary = {}
	for i in frames.size():
		var fr: Dictionary = frames[i]
		var w := int(fr.get("width", 0))
		var h := int(fr.get("height", 0))
		coords.append({"x": int(fr.get("x", 0)), "y": int(fr.get("y", 0)), "w": w, "h": h})
		if not (_frames_to_load.is_empty() or _frames_to_load.has(i)):
			continue
		if w <= 1 or h <= 1:
			continue
		var im: Variant = fr.get("image")
		if im is Image:
			textures[i] = ImageTexture.create_from_image(im)
	if not _equip_layer_coords.has(part_name):
		_equip_layer_coords[part_name] = {}
	_equip_layer_coords[part_name][layer_id] = coords
	if not _equip_layer_textures.has(part_name):
		_equip_layer_textures[part_name] = {}
	_equip_layer_textures[part_name][layer_id] = textures
	log.info("装备层 {}/{} RUNTIME {} 帧（{}）", part_name, layer_id, textures.size(), img)
	return true


func _start_equip_async_load() -> void:
	if _equip_loading:
		return
	_equip_loading = true
	_equip_load_generation += 1
	log.info("装备异步加载开始 (editor={})", Engine.is_editor_hint())
	_load_equipment_async(_equip_load_generation)


func _load_equipment_async(generation: int) -> void:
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
			if not _equip_loading or generation != _equip_load_generation:
				return
			var layer_cfg: Dictionary = cfg.get("layers", {}).get(layer_id, {}) as Dictionary
			_load_equip_layer(part_name, layer_id, layer_cfg, cfg)
			_on_animated_frame_changed()
	if generation == _equip_load_generation:
		_equip_loading = false
	log.info("装备异步加载完成 耗时{}ms", Time.get_ticks_msec() - t0)



# ============================================================================
# 需加载帧集合（编辑器只加载默认动画帧；运行时加载所有动画用到的帧）
# ============================================================================

## 把一个 clip 覆盖的帧号加入集合：[start, start+count) + 显式 frames 数组。
## ⚠️ frames 可能不连续/越出 [start,count) 区间（技能动画帧序有跳跃、重复），必须并入，
## 否则 _preload_body_textures 的 _frames_to_load 会漏帧、SpriteFrames 静默丢帧。
func _add_clip_frames(clip: Dictionary, frames: Dictionary) -> void:
	var start: int = clip.get("start", 0)
	for i in range(clip.get("count", 0)):
		frames[start + i] = true
	for f in clip.get("frames", []):
		frames[int(f)] = true
	if clip.has("weapon_image_frames"):
		for picks: Array in clip.weapon_image_frames.values():
			for index: Variant in picks:
				frames[int(index)] = true


## 单个动画 clip 覆盖的帧集合
func _collect_frames_for_anim(anim_name: String) -> Dictionary:
	var frames: Dictionary = {}
	if _anim_clips_data.has(anim_name):
		_add_clip_frames(_anim_clips_data[anim_name], frames)
	return frames


## 全部动画 clip 覆盖帧的并集
func _collect_used_frame_indices() -> Dictionary:
	var frames: Dictionary = {}
	for anim_name: String in _anim_clips_data:
		_add_clip_frames(_anim_clips_data[anim_name], frames)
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
	# 单一事实源（2026-10-03）：身体帧只走 NPK 直读，baked body_atlas 分支已删。
	var skin_part: Variant = _equipment_config.get("skin")
	if not (skin_part is Dictionary) or not _load_body_frames_runtime(skin_part as Dictionary):
		push_error("身体帧加载失败（body_frame=runtime：检查角色 npk/ 与 equip/skin.json 的 skin 配置）")


## 身体帧直读：默认皮肤 body 层的 IMG = `sm_body0000.img`（一图 242 帧；
## 2026-10-03 与旧烘焙 body_atlas 逐像素对拍确认一致）。自定义皮肤独立走装备层。
func _load_body_frames_runtime(_skin_part: Dictionary) -> bool:
	## 默认皮肤 body IMG 路径表在 `DnfRuntimeAssets.BODY_IMG`（单一来源：冒烟门禁共用）。
	# 身体动画帧与盒仍以默认身体为基准；自定义皮肤由装备层单独绘制。
	# 不再因已保存的非默认皮肤而跳过基准帧的初始化。
	var img_path := DnfRuntimeAssets.body_img_path(_char_name)
	if img_path.is_empty():
		push_warning("%s：body_frame=runtime 未登记该角色的身体 IMG" % character_id)
		return false
	var frames: Array = DnfRuntimeAssets.img_frames_by_path(img_path, _char_name)
	if frames.is_empty():
		push_warning("%s：身体帧 runtime 直读失败（%s）" % [character_id, img_path])
		return false
	body_texture_cache.clear()
	var coords: Array[Dictionary] = []
	for i in frames.size():
		var fr: Dictionary = frames[i]
		var w := int(fr.get("width", 0))
		var h := int(fr.get("height", 0))
		coords.append({"x": int(fr.get("x", 0)), "y": int(fr.get("y", 0)), "w": w, "h": h})
		if not (_frames_to_load.is_empty() or _frames_to_load.has(i)):
			continue
		if w <= 1 or h <= 1:
			continue
		var im: Variant = fr.get("image")
		if im is Image:
			body_texture_cache[i] = ImageTexture.create_from_image(im)
	body_coords.assign(coords)
	log.info("_preload_body_textures RUNTIME {} 帧（{}）", body_texture_cache.size(), img_path)
	return true


func _build_sprite_frames() -> void:
	# 单一事实源（2026-10-02）：动画帧只来自角色主 JSON 的内联 `anim_clips` 节。
	# 旧"从 ANIM_CLIPS_PATH 读文件"分支及 `_build_sprite_frames_from_file()` 已删
	# （三个 DNF 角色都走内联；MUGEN 角色不继承本类）。
	if _anim_clips_data.is_empty():
		push_error("动画数据为空：%s 的主 JSON 缺 anim_clips 节（角色将无动画）" % character_id)
		return
	_build_sprite_frames_from_inline()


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
		# 逐帧时长（ms，.ani 原样）：有则按 .ani 真实时序播（speed=1.0 + add_frame 带时长），
		# 否则退回 fps 匀速。⚠️ 技能/攻击的起手停顿都靠这个还原（如拔刀斩第 0 帧 500ms）。
		# 转职脚本控制的停留在导入时单列，原始 delay 留给取证和逐帧对比。
		var delays: Array = clip.get("playback_delay", clip.get("delay", []))
		var use_delays: bool = not delays.is_empty()
		var preserve_holds: bool = clip.has("jump_phases") or clip.has("backstep_phases") or clip.has("playback_delay")
		anim_start_frames[anim_name] = start_frame

		if frame_count <= 0:
			continue

		# 全量动画列表：所有动画都建条目（编辑器里只当前动画填了帧，其余为空）
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, 1.0 if use_delays else fps)
		sf.set_animation_loop(anim_name, loop)

		var loaded_count: int = 0
		var frame_seq: Array = clip.get("frames", [])
		if not frame_seq.is_empty():
			# 精确帧号序列（技能动画帧可能不连续，如 113,114,115,116,118...）
			anim_frame_seq[anim_name] = frame_seq
			anim_start_frames[anim_name] = int(frame_seq[0])
			for si in frame_seq.size():
				var frame_idx: int = int(frame_seq[si])
				if body_texture_cache.has(frame_idx):
					sf.add_frame(anim_name, body_texture_cache[frame_idx], _clip_frame_dur(delays, si, preserve_holds))
					loaded_count += 1
		else:
			for i in range(frame_count):
				var frame_idx: int = start_frame + i
				if body_texture_cache.has(frame_idx):
					sf.add_frame(anim_name, body_texture_cache[frame_idx], _clip_frame_dur(delays, i, preserve_holds))
					loaded_count += 1

		if loaded_count == 0 and not Engine.is_editor_hint():
			push_warning("动画 %s: 未加载到任何帧 (start=%d, count=%d)" % [anim_name, start_frame, frame_count])

	log.info("_build_sprite_frames_from_inline DONE  anim_count={}", sf.get_animation_names().size())
	# 编辑器：不覆盖场景里挂的 {职业}_frames.tres —— 编辑器动画列表/原生播放要用那份完整帧表，
	# 编辑器下本函数只负责填 body_texture_cache（供 editor_preview_play 的装备层预览）。
	if Engine.is_editor_hint():
		return
	animated_sprite.sprite_frames = sf
	animated_sprite.animation = _default_anim
	animated_sprite.play()
	_body_clock.restart(animated_sprite)


## 「hold 到脚本/下一次输入」标记帧阈值（ms）。PVF 把这类标记解析成超大毫秒
## （实测 9999/15000），本引擎按字面播放会长时间锁操作（技能段尤其明显）→ 超阈值统一压到 0.5s。
const HOLD_FRAME_THRESHOLD_MS := 3000
const HOLD_FRAME_CAP_SEC := 0.5


## 逐帧时长（秒）：取 clip 的 delay[i]（ms）；无该帧数据则 1.0（退回由 fps 决定）。
## ⚠️ 超大 delay（≥ HOLD_FRAME_THRESHOLD_MS）视为 PVF「hold」标记，压到 HOLD_FRAME_CAP_SEC，
## 避免单帧长时间冻结（正常 delay 不受影响）。
func _clip_frame_dur(delays: Array, i: int, preserve_holds: bool = false) -> float:
	if i < 0 or i >= delays.size():
		return 1.0
	var ms := float(delays[i])
	if not preserve_holds and ms >= float(HOLD_FRAME_THRESHOLD_MS):
		return HOLD_FRAME_CAP_SEC
	return maxf(0.001, ms / 1000.0)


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


## 播放技能特效：anims 中每个子动画一个 AnimatedSprite2D 并行播放，播完停在末帧。
## role 非空时只播 effects.phases 里标记为该角色的子动画（"charge" 蓄力段 / "release" 松开段）。
func _native_skill_timeline(path: String) -> Dictionary:
	if not _native_effect_data.has(path):
		var timeline: Dictionary = ConfigStore.read_dict(path)
		_native_effect_data[path] = timeline
		for source: String in timeline.get("missing_source_animations", []):
			push_warning("86原生技能挂接引用了源客户端缺失的ANI：%s；该层不播放" % source)
	return _native_effect_data[path]


func _play_skill_effect(fx: Dictionary, seg_idx: int = 0, role: String = "", variant: String = "",
		world_tracks_handled: bool = false) -> void:
	_pending_effects.clear()
	if not is_instance_valid(_effect_root):
		_build_effect_root()
	var native_path: String = str(fx.get("native_timeline", ""))
	if not native_path.is_empty():
		_effect_cast_id += 1
		for effect: AnimatedSprite2D in _effect_nodes:
			if is_instance_valid(effect):
				effect.hide()
				effect.stop()
		if not is_instance_valid(_native_effect_player):
			_native_effect_player = (load("res://main/player/NativeSkillEffects.gd") as GDScript).new() as Node2D
			_effect_root.add_child(_native_effect_player)
		var timeline: Dictionary = _native_skill_timeline(native_path)
		# 同一身体可被多个技能复用；技能、武器与蓄力阶段必须先选定，再取身体轨道。
		var skill_key: String = current_skill_data.skill_id if current_skill_data != null else ""
		timeline = timeline.get("skills", {}).get(skill_key, timeline)
		var weapon: String = _get_weapon_type()
		timeline = timeline.get("weapons", {}).get(weapon, timeline)
		if not role.is_empty():
			timeline = timeline.get("phases", {}).get(role, timeline)
		var tracks: Array = []
		var anim := String(animated_sprite.animation)
		var sources: Array = timeline.get("animations", {}).get(anim, [])
		if not variant.is_empty() and timeline.has("variant_animations"):
			sources = sources + timeline.variant_animations.get(variant, {}).get(anim, [])
		for source: Dictionary in sources:
			# 世界对象接管轨道时，从入场前就排除它，避免第0帧已经播放一次。
			if (world_tracks_handled or bool(timeline.get("object_owns_world_tracks", false))) and bool(source.get("world", false)):
				continue
			var track: Dictionary = source.duplicate(true)
			if str(track.get("ani", "")).get_file() in ["buffchargeglow.ani", "buffchargeparticle.ani", "buffstartglow.ani", "buffstartparticle.ani"]:
				track.attachment = "buff_head"
			tracks.append(track)
		var audio: Array = timeline.get("audio", {}).get(String(animated_sprite.animation), []).duplicate()
		# 挥击与技能独立声音分开声明；当前武器没有映射时不冒充其他武器。
		var weapon_audio: Dictionary = timeline.get("weapon_audio", {})
		if not weapon_audio.is_empty():
			if weapon_audio.has(weapon):
				audio.append_array(weapon_audio[weapon].get(String(animated_sprite.animation), []))
			else:
				push_warning("技能 %s：武器类型 '%s' 无原生挥击音映射，跳过挥击声" % [skill_key, weapon])
		# 续按里鬼会打断上一段的收招，刀光与帧音从新段重新计时。独立剑气仍走自己的时钟。
		var append := seg_idx > 0 and role.is_empty() and not (current_skill_data != null and current_skill_data.key_chain)
		_native_effect_player.play_tracks(self, tracks, append, audio)
		return
	if is_instance_valid(_native_effect_player):
		_native_effect_player.stop()
	# 分段音效：本函数是"每段开始"的唯一入口 → 在此按段播音（蓄力 phase 不播，留给 release 段）
	if role != "charge":
		_play_segment_sfx(seg_idx)
	if not is_instance_valid(_effect_root):
		return
	_effect_cast_id += 1  # 本次施放序号：延迟起播的特效据此判断是否已被新施放取代
	# 隐藏上一技能残留的特效节点
	for n in _effect_nodes:
		if is_instance_valid(n):
			n.visible = false
			n.stop()
	# 当前段动画时长：与 _play_animation 相同的段索引逻辑（key_chain 用 _skill_combo_step 推进，自动连播 pop_front 后队首即当前段）
	var seg_anim := ""
	if current_skill_data and not _skill_anim_queue.is_empty():
		seg_anim = _skill_anim_queue[clampi(_skill_combo_step, 0, _skill_anim_queue.size() - 1)]
	var seg_duration := 0.0
	if not seg_anim.is_empty() and animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(seg_anim):
		var seg_fps := animated_sprite.sprite_frames.get_animation_speed(seg_anim)
		if seg_fps > 0.0:
			for frame in animated_sprite.sprite_frames.get_frame_count(seg_anim):
				seg_duration += animated_sprite.sprite_frames.get_frame_duration(seg_anim, frame) / seg_fps
	# 身体逐帧 delay（ms，.ani 原样）：把特效的 phase（身体帧区间）换算成起始延迟/可用时长
	var body_delays: Array = []
	if not seg_anim.is_empty() and _anim_clips_data.has(seg_anim):
		var bd: Variant = (_anim_clips_data[seg_anim] as Dictionary).get("delay", [])
		if bd is Array:
			body_delays = bd
	var anims: Array = fx.get("anims", [])
	var dir: String = fx.get("dir", "")
	var segments: Array = fx.get("segments", [])
	var delays: Array = fx.get("delays", [])          # 每 anim 起始延迟（ms，.ani 前置空白帧之和）
	var frame_delays: Array = fx.get("frame_delays", [])  # 每 anim 逐帧时长（ms，.ani 原样）
	var offsets: Array = fx.get("offsets", [])        # 每 anim 显示偏移 (x,y)（默认不消费，见 EFFECT_USE_ANI_OFFSET）
	var rates: Array = fx.get("rates", [])            # 每 anim 绘制缩放（IMAGE RATE，默认 1.0）
	var phases_r: Array = fx.get("phases", [])        # 每 anim 的角色标签（"charge"/"release"），配合 role 参数过滤
	var offset_overrides: Array = fx.get("offset_overrides", [])  # 每 anim 手工覆盖显示偏移（优先于 .ani offsets；防 effect-anims 重导覆盖）
	var frame_picks: Array = fx.get("frame_picks", [])  # 每 anim 显式帧序号列表（组内相对序号，如 upper.ani=[8,9,9,9]）；优先于 segments
	var seg_picks: Array = fx.get("segment_frame_picks", [])  # 按【段】索引的帧序号：[seg][anim] → [帧号...]（多段技能每段特效帧不同）
	var frame_offsets: Array = fx.get("frame_offsets", [])  # 每 anim 逐帧偏移 [[x,y],...]（.ani 每帧 IMAGE POS 不同时，如收招横向平移）
	var translates: Array = fx.get("translates", [])  # 每 anim 整段平移 [dx,dy]（一遍播完的同时平滑位移）
	var fx_ids: Array = fx.get("ids", [])  # 每轨道节点名（同一 IMG 想出现两个实例时用，如上下两处地火）
	# 武器相关颜色变体：effect.sets{color:{anims,delays,offsets,frame_delays}} + weapon_colors/default_color
	# （如拔刀斩：默认白 / 光剑蓝 / 太刀红）——按当前武器类型选一套
	var sets_v: Variant = fx.get("sets", {})
	if sets_v is Dictionary and not (sets_v as Dictionary).is_empty():
		var wmap: Dictionary = fx.get("weapon_colors", {})
		var color: String = str(wmap.get(_get_weapon_type(), fx.get("default_color", "")))
		var st: Variant = (sets_v as Dictionary).get(color)
		if not (st is Dictionary):
			st = (sets_v as Dictionary).values()[0]
		if st is Dictionary:
			anims = (st as Dictionary).get("anims", anims)
			delays = (st as Dictionary).get("delays", delays)
			frame_delays = (st as Dictionary).get("frame_delays", frame_delays)
			offsets = (st as Dictionary).get("offsets", offsets)
			rates = (st as Dictionary).get("rates", rates)
			phases_r = (st as Dictionary).get("phases", phases_r)
			offset_overrides = (st as Dictionary).get("offset_overrides", offset_overrides)
	# 段专属特效块（多段技能每段可用不同轨道/偏移/时长/帧）：优先于上面的全局值
	var seg_effects: Array = fx.get("segment_effects", [])
	# 按变体分组的段特效（如里·鬼剑术 5 武器）：fx.segment_effects_by_weapon[variant] 覆盖 segment_effects
	if not variant.is_empty():
		var sv: Variant = fx.get("segment_effects_by_weapon", {})
		if sv is Dictionary and (sv as Dictionary).has(variant):
			var vv: Variant = (sv as Dictionary).get(variant)
			if vv is Array:
				seg_effects = vv
	if seg_idx >= 0 and seg_idx < seg_effects.size() and seg_effects[seg_idx] is Dictionary:
		var sd: Dictionary = seg_effects[seg_idx]
		# ⚠️ 段块命中时**严格自包含**：缺的键一律取空，绝不回退顶层扁平数组（跨武器污染 2026-10-01 教训）。
		if variant.is_empty():
			anims = sd.get("anims", anims)
			delays = sd.get("delays", delays)
			frame_delays = sd.get("frame_delays", frame_delays)
			offsets = sd.get("offsets", offsets)
			frame_picks = sd.get("frame_picks", frame_picks)
			frame_offsets = sd.get("frame_offsets", frame_offsets)
			translates = sd.get("translates", translates)
			fx_ids = sd.get("ids", fx_ids)
			offset_overrides = sd.get("offset_overrides", offset_overrides)
		else:
			anims = sd.get("anims", [])
			delays = sd.get("delays", [])
			frame_delays = sd.get("frame_delays", [])
			offsets = sd.get("offsets", [])
			frame_picks = sd.get("frame_picks", [])
			frame_offsets = sd.get("frame_offsets", [])
			translates = sd.get("translates", [])
			fx_ids = sd.get("ids", [])
			offset_overrides = sd.get("offset_overrides", [])
	if dir.is_empty() or anims.is_empty():
		return
	for ai in anims.size():
		var anim_name: String = anims[ai]
		# role 过滤：只播本阶段（charge 蓄力 / release 松开）对应的子动画
		if not role.is_empty() and (ai >= phases_r.size() or str(phases_r[ai]) != role):
			continue
		# 按段裁剪帧范围：segments[seg_idx] = [start, end]；无 segments 配置则播全部帧
		var frame_range: Array = []
		if seg_idx >= 0 and seg_idx < segments.size() and segments[seg_idx] is Array:
			frame_range = segments[seg_idx]
		# 段专属帧序号最优先（多段技能：第几段播 IMG 的哪几帧）
		var applied := false
		if seg_idx >= 0 and seg_idx < seg_picks.size() and seg_picks[seg_idx] is Array:
			var sp: Array = seg_picks[seg_idx]
			if ai < sp.size() and sp[ai] is Array and not (sp[ai] as Array).is_empty():
				frame_range = sp[ai]
				applied = true
		if not applied and ai < frame_picks.size() and frame_picks[ai] is Array and not (frame_picks[ai] as Array).is_empty():
			frame_range = frame_picks[ai]
			applied = true
		var delay_ms := int(delays[ai]) if ai < delays.size() else 0
		# 逐帧时长：优先 .ani 原时序，并把总时长裁到「段时长 − 起始延迟」，与身体动画同时结束。
		# ⚠️ Godot SpriteFrames 无 set_frame_duration，只能在 add_frame 时给时长 → 先算好再加载。
		var fds: Array = frame_delays[ai] if ai < frame_delays.size() else []
		var dur_sec: Array = []
		if not fds.is_empty():
			var total_ms := 0
			for d in fds:
				total_ms += int(d)
			var avail_ms := int(maxf(0.0, seg_duration - float(delay_ms) / 1000.0) * 1000.0)
			var durs: Array = fds.duplicate()
			if seg_duration > 0.0 and avail_ms > 0 and total_ms > avail_ms:
				durs[durs.size() - 1] = maxi(0, int(durs[durs.size() - 1]) - (total_ms - avail_ms))
			for d in durs:
				dur_sec.append(maxf(0.016, int(d) / 1000.0))
		# 显式帧序号（段专属/变体块）：任意长度，避开 frame_range 的 2 项歧义（含占位帧跳过）
		var sf := _load_effect_frames(dir, anim_name, frame_range, dur_sec, applied)
		if sf == null:
			continue
		# 缓存只存素材，不存本次施放的播放速度/loop状态。
		sf = sf.duplicate() as SpriteFrames
		var fx_frames := sf.get_frame_count(anim_name)
		if dur_sec.is_empty() and seg_duration > 0.0 and fx_frames > 0:
			sf.set_animation_speed(anim_name, fx_frames / seg_duration)
		var nid: String = str(fx_ids[ai]) if ai < fx_ids.size() and str(fx_ids[ai]) != "" else anim_name
		var node := _ensure_effect_node(nid)
		node.z_index = EFFECT_Z_INDEX + ai  # 同段内按轨道顺序叠（后面的在上；如地火压在新月之上）
		node.sprite_frames = sf
		if role == "charge":
			sf.set_animation_loop(anim_name, true)  # 蓄力聚光循环播放（.ani [LOOP] 1），按住期间一直亮
		# 偏移：帧左上角 = 角色原点 + .ani 偏移 + 帧画布坐标（随挥砍移动）；无 offsets/**未重打包(无帧坐标)** 的保持居中
		var coords: Array = sf.get_meta("fx_coords", [])
		# 手工覆盖优先（effect.offset_overrides[ai]）——素材作者坐标不在手部时用（防 effect-anims 重导覆盖 offsets）
		var ov: Variant = offset_overrides[ai] if ai < offset_overrides.size() else null
		if ov == null and ai < offsets.size() and offsets[ai] is Array and (offsets[ai] as Array).size() >= 2:
			ov = offsets[ai]  # 段专属块/普通数据都走 offsets；override 优先
		if not coords.is_empty() and ov is Array and (ov as Array).size() >= 2:
			if role == "charge":
				_dbg_charge_base = Vector2(float(ov[0]), float(ov[1]))
				_dbg_charge_base_set = true
				log.info("蓄力微调就绪：蓄力中按方向键调聚光（Shift=每次 5px），当前 offset_overrides = [{}, {}]",
						_dbg_charge_base.x, _dbg_charge_base.y)
			node.set_meta("fx_anchor", Vector2(float(ov[0]), float(ov[1])))
			# 逐帧偏移（.ani 每帧 IMAGE POS 不同时用；如收招 shot-front 的横向平移）
			var fo: Variant = frame_offsets[ai] if ai < frame_offsets.size() else null
			if fo is Array and (fo as Array).size() > 1:
				var arr: Array = []
				for v: Variant in fo:
					arr.append(Vector2(float((v as Array)[0]), float((v as Array)[1])) if v is Array and (v as Array).size() >= 2 else Vector2(float(ov[0]), float(ov[1])))
				node.set_meta("fx_anchors", arr)
			elif node.has_meta("fx_anchors"):
				node.remove_meta("fx_anchors")
			node.set_meta("fx_coords", coords)
		elif EFFECT_USE_ANI_OFFSET and not coords.is_empty() and ai < offsets.size() and offsets[ai] is Array and (offsets[ai] as Array).size() >= 2:
			node.set_meta("fx_anchor", Vector2(float(offsets[ai][0]), float(offsets[ai][1])))
			node.set_meta("fx_coords", coords)
		elif node.has_meta("fx_anchor"):
			node.remove_meta("fx_anchor")
		# IMAGE RATE：帧绘制缩放（默认 1.0；拔刀斩聚光 .ani 为 0.5）
		var rate := Vector2.ONE
		if ai < rates.size() and rates[ai] is Array and (rates[ai] as Array).size() >= 2:
			rate = Vector2(float(rates[ai][0]), float(rates[ai][1]))
		node.set_meta("fx_rate", rate)
		node.position = _skill_effect_offset
		node.flip_h = animated_sprite.flip_h
		node.speed_scale = _anim_speed_normal * _hitstop_scale()
		# 监听播完自动隐藏，防止特效残留在画面上
		if not node.animation_finished.is_connected(_on_effect_finished.bind(node)):
			node.animation_finished.connect(_on_effect_finished.bind(node))
		if delay_ms > 0:
			# 与身体共用攻速/顿帧时钟，墙钟Timer会在hit stop期间提前起播。
			node.visible = false
			node.stop()
			_pending_effects.append({"node": node, "animation": anim_name, "remaining": float(delay_ms) / 1000.0, "cast": _effect_cast_id})
		else:
			node.visible = true
			node.play(anim_name)
			_apply_effect_offset(node)
		# 整段平移：按播放进度线性位移（不建 Tween——延迟起播/隐藏时 Tween 会先跑掉）
		var trv: Variant = translates[ai] if ai < translates.size() else null
		if trv is Array and (trv as Array).size() >= 2:
			node.set_meta("fx_translate", Vector2(float((trv as Array)[0]), float((trv as Array)[1])))
		elif node.has_meta("fx_translate"):
			node.remove_meta("fx_translate")
		_apply_effect_offset(node)


func _advance_pending_effects(delta: float) -> void:
	for i in range(_pending_effects.size() - 1, -1, -1):
		var pending: Dictionary = _pending_effects[i]
		var node: AnimatedSprite2D = pending.node
		if not is_instance_valid(node) or int(pending.cast) != _effect_cast_id:
			_pending_effects.remove_at(i)
			continue
		pending.remaining -= delta * _anim_speed_normal * _hitstop_scale()
		if float(pending.remaining) <= 0.0:
			node.show()
			node.play(str(pending.animation))
			node.speed_scale = _anim_speed_normal * _hitstop_scale()
			_apply_effect_offset(node)
			_pending_effects.remove_at(i)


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
	n.frame_changed.connect(_apply_effect_offset.bind(n))
	_effect_root.add_child(n)
	_effect_nodes.append(n)
	return n


## 按 .ani 偏移 + 帧画布坐标摆放特效帧：帧左上角 = 角色原点 + (ani_x,ani_y) + (帧坐标)，
## 随动画帧移动（对应武器挥砍）；朝向翻转时绕原点水平镜像。无 fx_anchor 则旧居中行为。
func _apply_effect_offset(node: AnimatedSprite2D) -> void:
	if not is_instance_valid(node) or node.sprite_frames == null:
		return
	if not node.has_meta("fx_anchor"):
		node.centered = true
		node.offset = Vector2.ZERO
		node.scale = Vector2.ONE
		return
	var base: Vector2 = node.get_meta("fx_anchor", Vector2.ZERO)
	# 逐帧偏移优先（.ani 每帧 IMAGE POS 不同时）
	var anchors: Array = node.get_meta("fx_anchors", [])
	if not anchors.is_empty() and node.frame >= 0 and node.frame < anchors.size() and anchors[node.frame] is Vector2:
		base = anchors[node.frame]
	var coords: Array = node.get_meta("fx_coords", [])
	var c := Vector2.ZERO
	if node.frame >= 0 and node.frame < coords.size() and coords[node.frame] is Vector2:
		c = coords[node.frame]
	var pos := base + c - _fx_dnf_k  # 帧左上角（本节点坐标）= (ani偏移 + 帧画布坐标) − k
	# 整段平移：按播放进度线性叠加（frame + frame_progress → 0..1），与动画严格同步
	var tr: Vector2 = node.get_meta("fx_translate", Vector2.ZERO)
	if tr != Vector2.ZERO and node.sprite_frames != null:
		var fc := node.sprite_frames.get_frame_count(node.animation)
		if fc > 1:
			pos += tr * clampf((float(node.frame) + node.frame_progress) / float(fc - 1), 0.0, 1.0)
	# IMAGE RATE：整帧缩放（.ani 默认 1.0）。缩放以角色原点为基准（位置随之缩放）——
	# 即"设计尺寸下的坐标 × rate"，故 scale 直接给节点、offset 仍填 pos（Godot 会把 offset 一起缩放）。
	var rate: Vector2 = node.get_meta("fx_rate", Vector2.ONE)
	if rate.x <= 0.0 or rate.y <= 0.0:
		rate = Vector2.ONE
	node.scale = rate
	var tex: Texture2D = node.sprite_frames.get_frame_texture(node.animation, node.frame)
	var w := tex.get_size().x if tex != null else 0.0
	node.centered = false
	node.offset = Vector2((-pos.x - w) if node.flip_h else pos.x, pos.y)


## skill key → PVF 角色代码（"skill/swordman/gorecross.skl" → "swordman"）；解析不出时按角色目录兜底。
func _pvf_char_code() -> String:
	if current_skill_data != null:
		var parts := current_skill_data.skill_id.split("/")
		if parts.size() >= 2 and not parts[1].is_empty():
			return parts[1]
	match _char_name:
		"GhostKnight_male", "GhostKnight_female":
			return "swordman"
		"Gunner_female":
			return "gunner"
	return ""


## 加载特效 SpriteFrames（唯一路径，2026-10-03 起）：NPK → IMG → ImageTexture，
## 按帧选规则与逐帧时长组装 SpriteFrames，并写 fx_coords（帧画布坐标）。
## dir 形如 "assets/dnf/{char}/effect/{skill}/"（末段 = NPK/IMG 里的目录名，即 slug）。
## frame_range：>2 项 = 显式帧序号；2 项 = 区间 [start,end]；空 = 整组。
## frame_durations：逐帧时长（秒，与帧一一对应）；非空时用其驱动（animation_speed 设 1.0），
##   否则退回 EFFECT_FPS 固定帧率。
## 失败（NPK 缺失 / 格式未支持 / 无有效帧）返回 null —— 按单一事实源原则**无任何回落**。
func _load_effect_frames(dir: String, anim_name: String, frame_range: Array = [], frame_durations: Array = [], explicit_picks: bool = false) -> SpriteFrames:
	# slug 取 effect.dir 末段（素材目录名才是 NPK/IMG 里的目录名，比技能名更准）
	var slug := dir.trim_suffix("/").get_file()
	var code := _pvf_char_code()
	if slug.is_empty() or code.is_empty():
		return null
	# 技能声明的额外包（素材跨包复用，如拔刀斩 chargedodge1 在 momentaryslashex 包）
	var extras: Array = []
	if current_skill_data != null:
		extras = DnfRuntimeAssets.extra_npk(current_skill_data.skill_id, slug)
	var key := "%s|%s|%s|%s|%s" % [_char_name, code, slug, anim_name, str(frame_range) + str(frame_durations) + str(extras) + str(explicit_picks)]
	if _runtime_effect_cache.has(key):
		return _runtime_effect_cache[key]
	var frames := DnfRuntimeAssets.img_frames(code, slug, anim_name, _char_name, extras)
	if frames.is_empty():
		return null
	# 帧选取：>2 项=显式帧序号；=2 项=区间；空=全帧（IMG 内相对序号）
	var pick: Array = []
	if explicit_picks or frame_range.size() > 2:
		for v: Variant in frame_range:
			pick.append(int(v))
	elif frame_range.size() > 1:
		for i in range(int(frame_range[0]), int(frame_range[1]) + 1):
			pick.append(i)
	else:
		for i in frames.size():
			pick.append(i)
	var sf := SpriteFrames.new()
	sf.add_animation(anim_name)
	sf.set_animation_speed(anim_name, 1.0 if not frame_durations.is_empty() else EFFECT_FPS)
	sf.set_animation_loop(anim_name, false)
	var frame_coords: Array = []
	# SpriteFrames.duration是相对FPS的权重：默认1帧，显式秒数才配合FPS=1。
	var last_dur := 1.0 if frame_durations.is_empty() else 0.05
	for i: int in pick:
		if i < 0 or i >= frames.size():
			continue
		var fr: Dictionary = frames[i]
		var w := int(fr.get("width", 0))
		var h := int(fr.get("height", 0))
		var tex := DnfRuntimeAssets.frame_texture(code, slug, anim_name, i, _char_name, extras)
		if w <= 1 or h <= 1:
			var blank: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
			blank.fill(Color.TRANSPARENT)
			tex = ImageTexture.create_from_image(blank)  # 空帧仍占时间，不能压短整条轨道。
		if tex == null:
			continue
		var fi := sf.get_frame_count(anim_name)
		var dur := last_dur
		if fi < frame_durations.size():
			dur = maxf(0.016, float(frame_durations[fi]))
			last_dur = dur
		sf.add_frame(anim_name, tex, dur)
		frame_coords.append(Vector2(float(fr.get("x", 0)), float(fr.get("y", 0))))
	if sf.get_frame_count(anim_name) == 0:
		return null
	sf.set_meta("fx_coords", frame_coords)
	_runtime_effect_cache[key] = sf
	log.info("特效运行时直读: {} / {} 帧={}", slug, anim_name, sf.get_frame_count(anim_name))
	return sf


## 技能音频统一出口。**单一事实源（2026-10-02 起，2026-10-03 收口为唯一路径）**：
## 只读 SoundPacks NPK（`sound_stream_any` 按 weapon→effect→char 找），**不回落 res:// ogg**——
## 读不到就是没声音（解码层 push_warning）。is_voice=true 走 voice 通道，否则 sfx。
## res_path 形如 res://main/player/{char}/sound/{char|effect|weapon}/{file}.ogg（仅作"文件名载体"）
func _emit_skill_audio(res_path: String, volume_db: float = 0.0, is_voice: bool = false, pack_name: String = "", source_root: String = "") -> void:
	var bus := get_tree().root.get_node_or_null("EventBus")
	if bus == null or res_path.is_empty():
		return
	var code := _sound_char_code()
	if code.is_empty():
		return
	var asset_root: String = _char_name if source_root.is_empty() else source_root
	var stream: AudioStream = DnfRuntimeAssets.packed_sound_stream(pack_name, res_path.get_file(), asset_root) if not pack_name.is_empty() else DnfRuntimeAssets.sound_stream_any(code, res_path.get_file(), asset_root)
	if stream != null:
		bus.emit_signal("voice_play_stream" if is_voice else "sfx_play_stream", stream, volume_db, 0.0)
	elif res_path.get_file() == "sm_gue_01.ogg":
		# 临时诊断：区分帧事件未派发与项目 NPK 音频流读取失败。
		print("[流心升音频] stream=null file=%s code=%s root=%s pack=%s voice=%s" % [res_path.get_file(), code, asset_root, pack_name, is_voice])
