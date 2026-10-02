@tool
class_name Gunner_female extends BasePlayerCharacter

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"

# 显式 preload（不依赖 class_name 缓存，headless/新文件环境均可用）
const BulletScript := preload("res://main/combat/Bullet.gd")
const ShellScript := preload("res://main/combat/ShellCasing.gd")

static var instance: Gunner_female

static func _initialize(parent: Node) -> void:
	if instance == null:
		instance = Gunner_female.new()
		instance.name = "Gunner_female"
		instance.visible = false
		parent.add_child(instance)
		log.info("Gunner_female 单例初始化完成")

## 总击数 = n + 1（n = a1s 连射次数，见 _attack_states_of_hit；一轮射击 = n 次 a1s + 1 次 a2s）
## 装备栏 UI 节点名（单一事实源，见基类）：女枪尚未接入新装备栏窗口 DnfInventory，沿用旧 EquipPanel
func _equip_ui_node_name() -> String:
	return "EquipPanel"


func _get_max_combo() -> int:
	match _get_weapon_type():
		"revolver":
			return 6  # n=5
		"automatic":
			return 9  # n=8
		"hcannon":
			return 3  # n=2
		"bowgun":
			return 11  # n=10
		"musket":
			return 11  # n=10
	return 2  # 默认

## 连招结构（击模型）：
##   击 1   = [Attack1 起手, attack1shootdown]（起手 + 射击）
##   击 2~n = [attack1shootdown]（纯射击，无起手，连续连射）
##   击 n+1 = [Attack2 起手, attack2shootdown]（收尾）
## 一轮动画 = A1 → a1s×n → A2 → a2s（n = 一轮 a1s 次数，由武器决定）
func _attack_states_of_hit(hit: int, max_hits: int) -> Array:
	if hit >= max_hits:
		return [State.Attack2, State.attack2shootdown]  # 末击收尾
	if hit == 1:
		return [State.Attack1, State.attack1shootdown]  # 起手 + 射击
	return [State.attack1shootdown]  # 中间纯射击（连续连射）


## 女枪攻击状态全集（起手+射击 4 状态；状态名即动画名）
func _get_attack_states() -> Array:
	return [State.Attack1, State.attack1shootdown, State.Attack2, State.attack2shootdown]


## 仅射击段为动作状态（进入时播放枪声）；起手姿态无声
func _is_attack_action_state(state: State) -> bool:
	return state in [State.attack1shootdown, State.attack2shootdown]


## 预输入式连击（段播完切段 + 等待窗口）
func _use_buffered_combo() -> bool:
	return true


## 连击等待窗口放宽到 1.0s（慢速连按 X 也能接上下一击，避免一轮断连）
func _combo_hold_window() -> float:
	return 1.0

## 普攻射击音效：按 audio.xml 组结构分派。
## A 组（G_WREVOLVERA/G_9MILLIA/G_BOWGUNA/G_HDCANNONA/G_MUSKETA）= 普通射击音（2 变体随机）；
## B 组（*_B）= 收尾单音（末击 A2/a2s 使用）。
## 完整序列（见 _play_attack_swing_sfx 覆盖）：0s 枪声 + 0.1s 上膛 + 左轮 0.2s 转轮
func _get_attack_swing_sfx_paths() -> Array[String]:
	var base := "res://main/player/Gunner_female/sound/weapon/"
	# 收尾（B 组）：末击起手/射击用单音；普通击用 A 组双变体
	var is_final := current_state in [State.Attack2, State.attack2shootdown]
	match _get_weapon_type():
		"automatic":
			if is_final:
				return [base + "9millib.ogg"]
			return [base + "9millia_01.ogg", base + "9millia_02.ogg"]
		"bowgun":
			if is_final:
				return [base + "bowgunb.ogg"]
			return [base + "bowguna_01.ogg", base + "bowguna_02.ogg"]
		"hcannon":
			if is_final:
				return [base + "hdcannonb.ogg"]
			return [base + "hdcannona_01.ogg", base + "hdcannona_02.ogg"]
		"musket":
			if is_final:
				return [base + "musketb.ogg"]
			return [base + "musketa_01.ogg", base + "musketa_02.ogg"]
		# revolver / 默认 → 女枪左轮组
		_:
			if is_final:
				return [base + "wrevolverb.ogg"]
			return [base + "wrevolvera_01.ogg", base + "wrevolvera_02.ogg"]

## audio.xml 攻击音效序列：枪声（基类 super 播放 A/B 组 + 喊声）后，
## 0.1s 上膛（GUN_RELOAD / BOWGUN_RELOAD）、左轮 0.2s 转轮（PISTON_ROTATE）。
## 弹壳落地声由 ShellCasing 物理落地时播放（gun_cart_drop，比固定 0.7s 更准）。
func _play_attack_swing_sfx() -> void:
	super()  # 0s 枪声（A/B 组）+ 喊声叠加
	_sfx_seq += 1
	var seq := _sfx_seq
	var base := "res://main/player/Gunner_female/sound/weapon/"
	# 0.1s 上膛声（手弩用 BOWGUN_RELOAD）
	var wtype := _get_weapon_type()
	_play_delayed_sfx(seq, 0.1,
		base + ("bowgun_reload.ogg" if wtype == "bowgun" else "gun_reload.ogg"))
	# 左轮 0.2s 转轮声（PISTON_ROTATE）
	if wtype == "revolver":
		_play_delayed_sfx(seq, 0.2, base + "piston_rotate.ogg")

## 攻击音效序列自增号：新攻击打断旧序列的延迟音效，避免连射时堆叠
var _sfx_seq: int = 0


## 延迟播放攻击序列音效（fire-and-forget 协程）；seq 过期（被新攻击打断）或节点失效则丢弃
func _play_delayed_sfx(seq: int, delay: float, path: String) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(delay).timeout
	if not is_instance_valid(self) or seq != _sfx_seq:
		return
	_play_action_sfx(path)

## 普攻命中音效（通用枪械命中，随机）
func _get_attack_hit_sfx_paths() -> Array[String]:
	return [
		"res://main/player/Gunner_female/sound/weapon/gun_hit_01.ogg",
		"res://main/player/Gunner_female/sound/weapon/gun_hit_02.ogg",
	]

## 技能槽位 → 技能 key（槽 0 = 后撩踢 aerialknee：PVF command 字段唯一"操作指令 : Z"的技能）
func _get_skill_key(slot: int) -> String:
	match slot:
		0: return "skill/atgunner/aerialknee.skl"
	return ""

## 转职列表（[0]=基础，[1..4]=转职）
func _get_growtype_names() -> Array:
	return ["神枪手", "漫游枪手", "枪炮师", "机械师", "弹药专家"]

## 攻击喊声：仅最后一发（末击 a2s，所有武器）播 fg_finalshot 收尾喊声（随机之一）；
## 起手/射击段的普攻喊声暂禁用（恢复时参考注释里的三分逻辑：
## 起手 fg_shot/fg_fshot/fg_spgun_01/fg_mvshot_01、射击段 fg_fire/fg_hshot_01/fg_nshot/fg_shot）
func _get_attack_voice_paths() -> Array[String]:
	if current_state != State.attack2shootdown:
		return []
	var base := "res://main/player/Gunner_female/sound/char/"
	return [base + "fg_finalshot_01.ogg", base + "fg_finalshot_02.ogg"]


# ============================================================================
# 子弹系统：不同武器发射不同子弹（素材来自 bullet atlas，manifest v3）
# ============================================================================

## 各武器子弹参数：anim=素材名（bullet_atlas.json 的 anims 键）、speed=飞行速度 px/s、
## range=射程 px、scale=视觉缩放（1.0 = 解包原始尺寸）、radius=圆形判定半径 px、
## spread=散步角度（度，每发随机偏转 ±spread；PVF 无此数据，按 DNF 武器特性：
## 左轮/步枪精准、自动手枪中等、手弩较快、手炮散射大）
## 手炮无独立子弹贴图（downbullethandcannon.ani 无 IMG），用枪口火焰 handcannon001 作炮弹视觉
const BULLET_CFG := {
	"revolver":  {"anim": "pistol",        "speed": 700.0, "range": 900.0,  "scale": 1.0, "radius": 12.0, "spread": 1.0},
	"automatic": {"anim": "1_tan_normal",  "speed": 760.0, "range": 850.0,  "scale": 1.0, "radius": 12.0, "spread": 2.0},
	"bowgun":    {"anim": "bowgun",        "speed": 950.0, "range": 950.0,  "scale": 1.0, "radius": 13.0, "spread": 2.5},
	"hcannon":   {"anim": "handcannon001", "speed": 380.0, "range": 700.0,  "scale": 1.0, "radius": 24.0, "spread": 5.0},
	"musket":    {"anim": "musket",        "speed": 820.0, "range": 1000.0, "scale": 1.0, "radius": 12.0, "spread": 1.0},
}

## 子弹素材加载目录（_load_effect_frames 前缀推导 → main/player/Gunner_female/effect/bullet/）
const BULLET_DIR := "assets/dnf/Gunner_female/effect/bullet/"

## 枪口位置（相对角色脚底；facing 翻转时 x 取反）。
## y 取 -16 贴近敌人 HurtBox（24×24 中心在脚底）命中带，视觉在腰部高度
const MUZZLE_OFFSET := Vector2(46, -16)

## 调试：绘制枪口水平检测线（子弹飞行路径）与子弹判定圆（Bullet.gd DEBUG_DRAW）
const DEBUG_BULLET_LINE := true

## 开关：子弹显示 / 弹壳显示（编辑器 Inspector 可调，运行时生效）
@export var show_bullets: bool = true
@export var show_shells: bool = true

var _bullet_frames_cache: Dictionary = {}
var _shell_frames_cache: SpriteFrames = null

## 左轮攒壳计数：一轮内 a1s 射击攒壳，末击 a2s 一次性抛出之前所有弹壳
var _shell_count: int = 0


func _ready() -> void:
	_setup()


## 左轮首尾音播放（事件驱动 → AudioManager.sfx 多声部，与枪声/序列音叠加）。
## EventBus 运行时解析（--script/headless 编译期 autoload 名不可见）
func _play_paning(path: String) -> void:
	var bus := get_tree().root.get_node_or_null("EventBus")
	if bus:
		bus.emit_signal("sfx_play", path, -2.0, 0.0)


## 近战判定关闭：女枪普攻伤害全部由子弹承担
func _attack_hitbox_enabled(_anim_name: String) -> bool:
	return false


func _process(delta: float) -> void:
	super(delta)
	if DEBUG_BULLET_LINE and not Engine.is_editor_hint():
		queue_redraw()


## 进入射击状态（attack1shootdown/attack2shootdown）→ 发射一发 + 抛壳。
## 用状态切换而非 animation_changed：连续同名动画（中间连射 a1s×n）不触发动画切换信号，
## 但每次 _change_state 都会进入射击状态。
## 抛壳规则：左轮攒壳（a1s 攒、末击 a2s 全抛）；自动手枪/步枪每射抛 1；手弩/手炮无壳
func _change_state(new_state: State) -> void:
	if new_state == State.Attack1:
		_shell_count = 0  # 新一轮起手：弹巢清零（防连招中断残留导致第一发不播 paning_01）
	super(new_state)
	if Engine.is_editor_hint():
		return
	if new_state in [State.attack1shootdown, State.attack2shootdown]:
		if show_bullets:
			_spawn_bullet()
		var wtype := _get_weapon_type()
		if wtype == "revolver":
			var wbase := "res://main/player/Gunner_female/sound/weapon/"
			if new_state == State.attack2shootdown:
				# 最后一发：paning_02 收尾音（独立播放器）
				_play_paning(wbase + "paning_02.ogg")
				if show_shells:
					_eject_shells(_shell_count)  # 末击抛出之前所有弹壳
				_shell_count = 0
			else:
				# 第一发（弹巢空）时播 paning_01 起手音（独立播放器）
				if _shell_count == 0:
					_play_paning(wbase + "paning_01.ogg")
				_shell_count += 1  # 前段射击攒壳（弹巢）
		elif wtype in ["automatic", "musket"]:
			if show_shells:
				_eject_shells(1)  # 每次射击抛 1 个
		# bowgun/hcannon：无弹壳


## 抛壳窗相对武器层中心的偏移（贴图局部坐标；抛壳窗在枪身中后部上方）
const EJECT_OFFSET := Vector2(-4.0, -8.0)

## 抛出 count 个弹壳。发射点 = 武器层 sprite 当前位置（解包 IMG 坐标驱动，随动画帧变化）
## + 抛壳窗偏移；方向/速度/寿命/散布全部取解包 automaticshell.ptl 参数（见 ShellCasing.gd）
func _eject_shells(count: int) -> void:
	if count <= 0:
		return
	if _shell_frames_cache == null:
		_shell_frames_cache = _bullet_frames("automaticshell")
	if _shell_frames_cache == null:
		return
	var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
	var ground_y: float = _feet_y()  # 落地高度 = 角色视觉脚底（世界坐标）
	var origin := _eject_origin(facing_sign)
	var wtype := _get_weapon_type()
	# 弹壳落地声（audio.xml GUN_CARTRIDGE_DROP）；左轮打完一轮弹巢全抛
	var land_sfx := "res://main/player/Gunner_female/sound/weapon/gun_cart_drop.ogg"
	var stagger := 0.0
	if wtype == "revolver":
		# 左轮末击：弹巢 5 壳依次抛出（间隔 0.09s）→ 依次落地 → "叮叮叮"弹链串音
		stagger = 0.09
	for i in count:
		var shell = ShellScript.new()
		shell.name = "Shell"
		# 弹壳抛向角色身后（-facing：与子弹飞行方向相反，从抛壳窗飞出）
		shell.setup(_shell_frames_cache, -facing_sign, ground_y, origin, land_sfx, i * stagger)
		get_parent().add_child(shell)


## 角色视觉脚底 y（世界坐标）：玩家节点原点 + body 贴图半高。
## 装备层身体 sprite 中心对齐节点原点（锚点修正后 position≈0），脚底 = 原点 + h/2；
## 节点原点本身约在腰部，不能直接用 global_position.y
func _feet_y() -> float:
	var body_frames: Array = body_coords
	var h: float = 120.0
	var stay_clip: Variant = _anim_clips_data.get(_default_anim, {})
	var start: int = int((stay_clip as Dictionary).get("start", 0)) if stay_clip is Dictionary else 0
	if start >= 0 and start < body_frames.size() and body_frames[start] is Dictionary:
		h = float((body_frames[start] as Dictionary).get("h", 120.0))
	return global_position.y + h * 0.5


## 抛壳窗世界坐标：武器层 b sprite 的全局位置 + 抛壳窗偏移。
## 武器 sprite 位置来自解包 IMG 坐标差值（BasePlayerCharacter._update_equip_frame），
## 每帧随动画真实变化；武器层未就绪时兜底用枪口常量。
func _eject_origin(facing_sign: float) -> Vector2:
	var weapon_layers: Dictionary = _equip_layer_sprites.get("weapon", {})
	if weapon_layers.has("b"):
		var spr: Sprite2D = weapon_layers["b"] as Sprite2D
		if is_instance_valid(spr) and spr.texture != null and spr.visible:
			return spr.global_position + EJECT_OFFSET
	return global_position + Vector2(MUZZLE_OFFSET.x * facing_sign, MUZZLE_OFFSET.y)


## 从枪口发射当前武器子弹（带散步：PVF 无散布数据（客户端硬编码），
## 按 DNF 武器特性设定——枪类准、手炮散步大）
## 当前武器的子弹配置。**单一事实源（2026-10-02）**：`BULLET_CFG` 是唯一来源；
## 未知武器**不冒充左轮**，报出 warning 并返回空（调用方跳过本次开火）。
func _bullet_cfg() -> Dictionary:
	var wt := _get_weapon_type()
	if BULLET_CFG.has(wt):
		return BULLET_CFG[wt]
	push_warning("Gunner_female：未知武器类型 '%s'（不在 BULLET_CFG）→ 本次不开火" % wt)
	return {}


func _spawn_bullet() -> void:
	var facing_sign: float = 1.0 if not animated_sprite.flip_h else -1.0
	var cfg := _bullet_cfg()
	if cfg.is_empty():
		return   # 未知武器：报过 warning 了，不冒充左轮参数
	var frames := _bullet_frames(cfg["anim"])
	if frames == null:
		log.error("子弹发射失败：{} 帧加载失败（检查 bullet atlas 是否打包）", cfg["anim"])
		return
	# 散步：方向在 facing 基础上随机偏转 ±spread 度（每发独立）
	var spread_deg: float = float(cfg.get("spread", 0.0))
	var dir := Vector2(facing_sign, 0.0).rotated(deg_to_rad(randf_range(-spread_deg, spread_deg)))
	var bullet = BulletScript.new()
	bullet.name = "Bullet"
	bullet.damage = stats.attack  # 力量（PVF [physical attack]=力量）同步到子弹（HitBox 伤害用）
	bullet.setup(
		self, dir,
		cfg["speed"], cfg["range"], cfg["scale"], cfg["radius"],
		frames, cfg["anim"], _bullet_boxes(cfg["anim"])
	)
	bullet.global_position = global_position + Vector2(MUZZLE_OFFSET.x * facing_sign, MUZZLE_OFFSET.y)
	if not bullet.hit_landed.is_connected(_on_bullet_hit):
		bullet.hit_landed.connect(_on_bullet_hit)
	get_parent().add_child(bullet)
	log.info("子弹发射: anim={} weapon={} speed={} range={} pos={}",
		cfg["anim"], _get_weapon_type(), cfg["speed"], cfg["range"], bullet.global_position)


## 子弹命中：播放武器命中音效（视觉命中特效后续可加）
func _on_bullet_hit(_target: Node, _dmg: float) -> void:
	_play_attack_hit_sfx()


## 懒加载子弹 SpriteFrames（缓存，复用基类特效 manifest 加载）
func _bullet_frames(anim: String) -> SpriteFrames:
	if _bullet_frames_cache.has(anim):
		return _bullet_frames_cache[anim]
	# 素材来源（单一事实源，2026-10-03）：categories.bullet_atlas=runtime → 直读客户端 NPK；
	# 否则读烘焙 atlas（**注意烘焙产物已随其它素材一起移出项目**，见归档 README）。
	var sf: SpriteFrames = null
	if DnfRuntimeAssets.category_mode("bullet_atlas", _char_name) == "runtime":
		sf = _bullet_frames_runtime(anim)
	else:
		sf = _load_effect_frames(BULLET_DIR, anim)
	if sf:
		_bullet_frames_cache[anim] = sf
	return sf


## 子弹/弹壳 runtime 直读：客户端 `sprite/character/gunner/effect/bullet/{anim}.img`
## （帧组装口径与 `_load_effect_frames` 一致：全帧、EFFECT_FPS、不循环、跳过 ≤1px 占位帧）。
func _bullet_frames_runtime(anim: String) -> SpriteFrames:
	# 子弹动画分散在三个子目录（2026-10-03 实测）：bullet/（pistol·bowgun·musket·1_tan_normal）、
	# shooteffect/（handcannon001）、effect/ 根（automaticshell）。
	var img := ""
	var frames: Array = []
	for cand: String in ["bullet", "shooteffect", ""]:
		img = "sprite/character/gunner/effect/%s%s.img" % ["%s/" % cand if not cand.is_empty() else "", anim]
		frames = DnfRuntimeAssets.img_frames_by_path(img, _char_name)
		if not frames.is_empty():
			break
	if frames.is_empty():
		push_warning("Gunner_female：子弹 runtime 直读失败（%s，已试 bullet/shooteffect/effect 三处）" % anim)
		return null
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	sf.add_animation(anim)
	sf.set_animation_speed(anim, EFFECT_FPS)
	sf.set_animation_loop(anim, false)
	for i in frames.size():
		var fr: Dictionary = frames[i]
		if int(fr.get("width", 0)) <= 1 or int(fr.get("height", 0)) <= 1:
			continue
		var tex: Texture2D = DnfRuntimeAssets.img_frame_texture(img, i, _char_name)
		if tex != null:
			sf.add_frame(anim, tex)
	if sf.get_frame_count(anim) == 0:
		return null
	return sf


var _bullet_boxes_cache: Dictionary = {}


## 子弹攻击判定盒（manifest boxes 字段，.ani ATTACK_BOX 提取）：素材名 → 每帧盒列表。
## 无盒数据返回空数组（Bullet fallback 圆形判定）
func _bullet_boxes(anim: String) -> Array:
	if _bullet_boxes_cache.has(anim):
		return _bullet_boxes_cache[anim]
	# 盒数据是**元数据**（非素材），随 2026-10-03 素材移出而改为项目内独立 JSON（内容 = 原 manifest 的 boxes 字段）
	var manifest_path := "res://main/player/Gunner_female/bullet_boxes.json"
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	var boxes: Array = []
	if f:
		var data: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if data is Dictionary and (data as Dictionary).has(anim) and (data as Dictionary)[anim] is Array:
			boxes = (data as Dictionary)[anim]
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
	# 枪口水平检测线：从枪口到射程末端，显示子弹飞行路径高度 + 散布扇形
	var facing: float = 1.0 if not animated_sprite.flip_h else -1.0
	var cfg := _bullet_cfg()
	if cfg.is_empty():
		return
	var muzzle := Vector2(MUZZLE_OFFSET.x * facing, MUZZLE_OFFSET.y)
	var end := Vector2(muzzle.x + float(cfg["range"]) * facing, muzzle.y)
	draw_line(muzzle, end, Color(1, 1, 0, 0.6), 1.0)
	# 散布扇形（±spread 度，射程末端偏移）
	var spread_deg: float = float(cfg.get("spread", 0.0))
	if spread_deg > 0.0:
		var center := Vector2(facing, 0.0)
		var edge_a := center.rotated(deg_to_rad(-spread_deg)) * float(cfg["range"])
		var edge_b := center.rotated(deg_to_rad(spread_deg)) * float(cfg["range"])
		draw_line(muzzle, muzzle + edge_a, Color(1, 0.6, 0, 0.5), 1.0)
		draw_line(muzzle, muzzle + edge_b, Color(1, 0.6, 0, 0.5), 1.0)
	draw_circle(muzzle, 4.0, Color(1, 1, 0, 0.9))
	draw_string(
		ThemeDB.fallback_font, muzzle + Vector2(0, -14),
		"muzzle y=%d range=%d" % [int(muzzle.y), int(cfg["range"])],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 0, 0.9)
	)
