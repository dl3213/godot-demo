@tool
class_name Gunner_female extends BasePlayerCharacter

# 显式 preload（不依赖 class_name 缓存，headless/新文件环境均可用）
const BulletScript := preload("res://main/combat/Bullet.gd")

static var instance: Gunner_female

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Gunner_female.new()
		instance.name = "Gunner_female"
		instance.visible = false
		parent.add_child(instance)
		log.info("Gunner_female 单例初始化完成")

# Gunner_female.json 注入到 cfg 的字段列表
const _INJECT_KEYS: Array[String] = [
	"anim_clips", "attack_frames",
]

func _get_class_config() -> Dictionary:
	# 从同目录 Gunner_female.json 读取完整配置（config 节 + 根层级数据注入）
	var json_path: String = get_script().resource_path.get_base_dir().path_join("Gunner_female.json")
	var file: FileAccess = FileAccess.open(json_path, FileAccess.READ)
	var cfg: Dictionary = {}
	if file:
		var json_text: String = file.get_as_text()
		# Strip UTF-8 BOM if present
		if json_text.length() > 0 and json_text.unicode_at(0) == 0xFEFF:
			json_text = json_text.substr(1)
		var json_data: Variant = JSON.parse_string(json_text)
		if json_data is Dictionary:
			# 使用 config 节作为基础配置
			cfg = json_data.get("config", {})
			# 注入根层级的动画/坐标数据（覆盖 config 中同名 key）
			for key: String in _INJECT_KEYS:
				if json_data.has(key):
					cfg[key] = json_data[key]
		file.close()

	return CharacterConfig.to_flat(cfg)

## 普攻段数：女枪一次 X = 一次普攻 = 1 击（Attack1 起手 → attack1shootdown 射击段连发）
func _get_max_combo() -> int:
	return 1

## 普攻一击结构：[Attack1 起手, attack1shootdown 射击]（射击段内连发 burst 发子弹）
func _attack_states_of_hit(_hit: int, _max_hits: int) -> Array:
	return [State.Attack1, State.attack1shootdown]


## 女枪攻击状态全集（起手+射击 4 状态；状态名即动画名）
func _get_attack_states() -> Array:
	return [State.Attack1, State.attack1shootdown, State.Attack2, State.attack2shootdown]


## 仅射击段为动作状态（进入时播放枪声）；起手姿态无声
func _is_attack_action_state(state: State) -> bool:
	return state in [State.attack1shootdown, State.attack2shootdown]


## 自动连段模式（一击即一轮）：一次 X 播完一击自动回待机，无需连按 X
func _use_buffered_combo() -> bool:
	return true

## 普攻射击音效：按当前装备武器类型分派（revolver→wrevolver / automatic→9milli / bowgun→bowgun /
## hcannon→hdcannon / musket→musket），对应 audio.xml 枪手（gunner）GROUP：
## G_WREVOLVERA（女左轮）/ G_9MILLIA / G_BOWGUNA / G_HDCANNONA / G_MUSKETA + B 组单音
func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/Gunner_female/sound/weapon/"
	match _get_weapon_type():
		"automatic":
			return [
				base + "9millia_01.ogg", base + "9millia_02.ogg", base + "9millib.ogg",
			]
		"bowgun":
			return [
				base + "bowguna_01.ogg", base + "bowguna_02.ogg", base + "bowgunb.ogg",
			]
		"hcannon":
			return [
				base + "hdcannona_01.ogg", base + "hdcannona_02.ogg", base + "hdcannonb.ogg",
			]
		"musket":
			return [
				base + "musketa_01.ogg", base + "musketa_02.ogg", base + "musketb.ogg",
			]
		# revolver / 默认 → 女枪左轮 wrevolver 组（w=女枪手，audio.xml G_WREVOLVERA）
		_:
			return [
				base + "wrevolvera_01.ogg", base + "wrevolvera_02.ogg", base + "wrevolverb.ogg",
			]

## 普攻命中音效（通用枪械命中，随机）
func _get_attack_hit_sfx_paths() -> Array[String]:
	return [
		"res://main/player/Gunner_female/sound/weapon/gun_hit_01.ogg",
		"res://main/player/Gunner_female/sound/weapon/gun_hit_02.ogg",
	]


# ============================================================================
# 子弹系统：不同武器发射不同子弹（素材来自 bullet atlas，manifest v3）
# ============================================================================

## 各武器子弹参数：anim=素材名（bullet_atlas.json 的 anims 键）、speed=飞行速度 px/s、
## range=射程 px、scale=视觉缩放、radius=圆形判定半径 px、burst=单次普攻连发数
const BULLET_CFG := {
	"revolver":  {"anim": "pistol",       "speed": 700.0, "range": 900.0,  "scale": 1.6, "radius": 12.0, "burst": 5},
	"automatic": {"anim": "1_tan_normal", "speed": 760.0, "range": 850.0,  "scale": 1.6, "radius": 12.0, "burst": 8},
	"bowgun":    {"anim": "bowgun",       "speed": 950.0, "range": 950.0,  "scale": 1.2, "radius": 13.0, "burst": 10},
	"hcannon":   {"anim": "1_hand_dodge", "speed": 380.0, "range": 700.0,  "scale": 0.9, "radius": 24.0, "burst": 2},
	"musket":    {"anim": "musket",       "speed": 820.0, "range": 1000.0, "scale": 1.6, "radius": 12.0, "burst": 10},
}

## 子弹素材加载目录（_load_effect_frames 前缀推导 → main/player/Gunner_female/effect/bullet/）
const BULLET_DIR := "assets/dnf/Gunner_female/effect/bullet/"

## 枪口位置（相对角色脚底；facing 翻转时 x 取反）。
## y 取 -16 贴近敌人 HurtBox（24×24 中心在脚底）命中带，视觉在腰部高度
const MUZZLE_OFFSET := Vector2(46, -16)

## 调试：绘制枪口水平检测线（子弹飞行路径）与子弹判定圆（Bullet.gd DEBUG_DRAW）
const DEBUG_BULLET_LINE := true

var _bullet_frames_cache: Dictionary = {}

## 连发状态：进入射击段时启动，_process 按间隔依次发射 burst 发子弹
var _burst_total: int = 0
var _burst_count: int = 0
var _burst_timer: float = 0.0
var _burst_interval: float = 0.1


## 近战判定关闭：女枪普攻伤害全部由子弹承担
func _attack_hitbox_enabled(_anim_name: String) -> bool:
	return false


func _ready() -> void:
	super()
	# 发射绑定动画播放：切到射击动画（attack1shootdown/attack2shootdown）时启动连发
	if not Engine.is_editor_hint():
		animated_sprite.animation_changed.connect(_on_shoot_anim_played)


func _process(delta: float) -> void:
	super(delta)
	if DEBUG_BULLET_LINE and not Engine.is_editor_hint():
		queue_redraw()
	# 连发推进：射击段内按间隔发射，发完停止
	if _burst_total > 0 and _burst_count < _burst_total:
		if _burst_timer <= 0.0:
			_spawn_bullet()
			_burst_count += 1
			_burst_timer = _burst_interval
		_burst_timer -= delta
	elif _burst_total > 0:
		_burst_total = 0  # 连发完成


## 射击动画开始播放 → 启动连发（burst 发子弹，间隔按射击段时长均分）
func _on_shoot_anim_played() -> void:
	if Engine.is_editor_hint():
		return
	if animated_sprite.animation in ["attack1shootdown", "attack2shootdown"]:
		var cfg: Dictionary = BULLET_CFG.get(_get_weapon_type(), BULLET_CFG["revolver"])
		_burst_total = int(cfg.get("burst", 1))
		_burst_count = 0
		_burst_timer = 0.0
		# 射击段时长（attack1shootdown 2帧@6fps ≈ 333ms）均分给 burst 发
		var clip: Dictionary = _anim_clips_data.get("attack1shootdown", {}) if _anim_clips_data is Dictionary else {}
		var dur := 0.333
		if clip.get("count", 0) > 0 and clip.get("fps", 0.0) > 0.0:
			dur = float(clip["count"]) / float(clip["fps"])
		_burst_interval = dur / maxf(_burst_total, 1)


## 从枪口发射当前武器子弹
func _spawn_bullet() -> void:
	var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
	var wtype := _get_weapon_type()
	var cfg: Dictionary = BULLET_CFG.get(wtype, BULLET_CFG["revolver"])
	var frames := _bullet_frames(cfg["anim"])
	if frames == null:
		log.error("子弹发射失败：{} 帧加载失败（检查 bullet atlas 是否打包）", cfg["anim"])
		return
	var bullet = BulletScript.new()
	bullet.name = "Bullet"
	bullet.damage = stats.attack  # 同步玩家攻击力（HitBox 伤害公式用）
	bullet.setup(
		self, Vector2(facing_sign, 0.0),
		cfg["speed"], cfg["range"], cfg["scale"], cfg["radius"],
		frames, cfg["anim"], _bullet_boxes(cfg["anim"])
	)
	bullet.global_position = global_position + Vector2(MUZZLE_OFFSET.x * facing_sign, MUZZLE_OFFSET.y)
	if not bullet.hit_landed.is_connected(_on_bullet_hit):
		bullet.hit_landed.connect(_on_bullet_hit)
	get_parent().add_child(bullet)
	log.info("子弹发射: anim={} weapon={} speed={} range={} pos={}",
		cfg["anim"], wtype, cfg["speed"], cfg["range"], bullet.global_position)


## 子弹命中：播放武器命中音效（视觉命中特效后续可加）
func _on_bullet_hit(_target: Node, _dmg: float) -> void:
	_play_attack_hit_sfx()


## 懒加载子弹 SpriteFrames（缓存，复用基类特效 manifest 加载）
func _bullet_frames(anim: String) -> SpriteFrames:
	if _bullet_frames_cache.has(anim):
		return _bullet_frames_cache[anim]
	var sf := _load_effect_frames(BULLET_DIR, anim)
	if sf:
		_bullet_frames_cache[anim] = sf
	return sf


var _bullet_boxes_cache: Dictionary = {}


## 子弹攻击判定盒（manifest boxes 字段，.ani ATTACK_BOX 提取）：素材名 → 每帧盒列表。
## 无盒数据返回空数组（Bullet fallback 圆形判定）
func _bullet_boxes(anim: String) -> Array:
	if _bullet_boxes_cache.has(anim):
		return _bullet_boxes_cache[anim]
	var manifest_path := "res://main/player/Gunner_female/effect/bullet/bullet_atlas.json"
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	var boxes: Array = []
	if f:
		var data: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if data is Dictionary and (data as Dictionary).has("boxes"):
			var all_boxes: Dictionary = (data as Dictionary)["boxes"]
			if all_boxes.has(anim) and all_boxes[anim] is Array:
				boxes = all_boxes[anim]
	_bullet_boxes_cache[anim] = boxes
	return boxes


# ============================================================================
# 调试可视化
# ============================================================================

func _draw() -> void:
	if Engine.is_editor_hint():
		super()  # 编辑器保留基类攻击箱绘制
		return
	if not DEBUG_BULLET_LINE:
		return
	# 枪口水平检测线：从枪口到射程末端，显示子弹飞行路径高度
	var facing: float = 1.0 if not animated_sprite.flip_h else -1.0
	var cfg: Dictionary = BULLET_CFG.get(_get_weapon_type(), BULLET_CFG["revolver"])
	var muzzle := Vector2(MUZZLE_OFFSET.x * facing, MUZZLE_OFFSET.y)
	var end := Vector2(muzzle.x + float(cfg["range"]) * facing, muzzle.y)
	draw_line(muzzle, end, Color(1, 1, 0, 0.6), 1.0)
	draw_circle(muzzle, 4.0, Color(1, 1, 0, 0.9))
	draw_string(
		ThemeDB.fallback_font, muzzle + Vector2(0, -14),
		"muzzle y=%d range=%d" % [int(muzzle.y), int(cfg["range"])],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 0, 0.9)
	)
