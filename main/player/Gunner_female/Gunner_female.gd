@tool
class_name Gunner_female extends "res://main/player/DnfJobCharacter.gd"

## 来源标记：本角色出自哪条素材链（DNF 原版 = "dnf"；MUGEN 侧角色为 "mugen"）
@export var from: String = "dnf"
const BasicSkills := preload("res://main/player/FemaleBasicSkills.gd")
var _basic_skills: BasicSkills
const JobSkills := preload("res://main/player/Gunner_female/GunnerJobSkills.gd")
var _job_skills: JobSkills
# 复用 GameHUD 的增益条，计时与装填状态仍只由转职控制器持有。
var _buffs: RefCounted:
	get:
		return _job_skills.buffs if _job_skills != null else null
const SkillWarmup := preload("res://main/player/SkillWarmup.gd")
var _skill_warmup: SkillWarmup
const NormalAttack := preload("res://main/player/Gunner_female/GunnerNormalAttack.gd")
var _normal_attack: NormalAttack
const AirAttack := preload("res://main/player/Gunner_female/GunnerAirAttack.gd")
var _air_attack: AirAttack

func _advance_body_animation(delta: float) -> void:
	if _air_attack != null and _air_attack.active:
		_air_attack.advance(delta)
	elif current_state == State.DashAttack and _body_can_advance():
		var left: float = delta
		while left > 0.000000001 and current_state == State.DashAttack and animated_sprite.is_playing():
			var remaining: float = _body_clock.frame_seconds(animated_sprite,animated_sprite.frame) * (1.0-animated_sprite.frame_progress)
			var step: float = minf(left,maxf(0.000000001,remaining))
			# 原滑铲身体/攻击盒；位移先沿项目原Dash速度适配，不伪称原滑铲摩擦曲线。
			var speed: float = absf(DnfSpeed.movement_velocity(Vector2.RIGHT,get_speed_raw("move speed"),true).x)
			playable.move_native_horizontal(_facing_sign(),speed*step)
			_body_clock.advance(animated_sprite,step,_body_can_advance)
			left -= step
		if left > 0.000000001: super._advance_body_animation(left)
	elif _normal_attack != null and _normal_attack.active:
		_normal_attack.advance(delta)
	else:
		super._advance_body_animation(delta)

func _play_animation(state: State) -> void:
	if _normal_attack != null and _normal_attack.active and state in _get_attack_states():
		_normal_attack.play()
		return
	super._play_animation(state)
	if state == State.SkillActive and _skill_uses_segment_ledger():
		_job_skills.start_stage(current_skill_data.skill_id, str(animated_sprite.animation))

func _skill_uses_segment_ledger() -> bool:
	return current_state == State.SkillActive and current_skill_data != null and _job_skills != null and _job_skills.supports(current_skill_data.skill_id)

func _filter_skill_animation_names(skill: SkillData) -> Array:
	if _job_skills != null and _job_skills.supports(skill.skill_id):
		return _job_skills.select(skill)
	return super._filter_skill_animation_names(skill)

func _play_skill_sfx(key: String) -> void:
	if _job_skills == null or not _job_skills.supports(key):
		super._play_skill_sfx(key)

func _on_damage_received(damage: float, knockback: Vector2, incoming: Dictionary = {}) -> void:
	if _job_skills != null and _job_skills.cast_key == "skill/atgunner/bulletguard.skl" and is_zero_approx(float(incoming.get("backstrike_side", 0.0))):
		var levels: Array = _job_skills.definitions[_job_skills.cast_key].level_one
		var magic: bool = incoming.get("visual", {}).get("attack_type") == "[magic]"
		damage *= 1.0 - float(levels[1 if magic else 0]) / 100.0
	super._on_damage_received(damage, knockback, incoming)

func _animation_speed_scale(state: State, animation: String = "") -> float:
	if _normal_attack != null and _normal_attack.active and state in _get_attack_states():
		var rates: Dictionary = _normal_attack.rates()
		if _normal_attack.phase in [0, 2]:
			return float(rates.draw) / 1000.0
		if _normal_attack.phase == 4:
			return float(rates.reload) / 1000.0
		return 1.0
	return super._animation_speed_scale(state, animation)

func _native_skill_active() -> bool:
	return _basic_skills != null and _basic_skills.active

func _process_native_skill(delta: float) -> bool:
	return _basic_skills.process(delta) if _basic_skills != null else false

func is_skill_hotbar_enabled(skill_key: String) -> bool:
	return (_job_skills == null or _job_skills.can_activate(skill_key)) and super.is_skill_hotbar_enabled(skill_key)

func _try_cast_skill(skill: SkillData) -> void:
	if skill != null and _job_skills != null and not _job_skills.can_activate(skill.skill_id):
		return
	if _basic_skills != null and _basic_skills.begin(skill):
		return
	super._try_cast_skill(skill)

func release_skill_key(skill_key: String) -> bool:
	if _basic_skills != null:
		_basic_skills.release(skill_key)
	return super.release_skill_key(skill_key)

func _on_anim_finished(state: State) -> void:
	if _air_attack != null and _air_attack.active and _air_attack.animation_finished(): return
	if _normal_attack != null and _normal_attack.active and state in _get_attack_states():
		return
	if _basic_skills != null and _basic_skills.animation_finished():
		return
	if state == State.SkillActive and _skill_uses_segment_ledger() and _skill_anim_queue.size() == 1:
		_job_skills.complete()
	super._on_anim_finished(state)

func _on_animated_frame_changed() -> void:
	super._on_animated_frame_changed()
	if _basic_skills != null:
		_basic_skills.frame_changed()

func set_growtype(idx: int) -> void:
	if _job_skills != null and idx != growtype_index:
		if _skill_uses_segment_ledger():
			_change_state(State.Stay)
		_job_skills.clear()
		if is_instance_valid(_native_effect_player):
			_native_effect_player.stop()
	if _basic_skills != null:
		_basic_skills.finish()
	super.set_growtype(idx)

# 显式 preload（不依赖 class_name 缓存，headless/新文件环境均可用）
const BulletScript := preload("res://main/player/Gunner_female/GunnerProjectile.gd")
const ShotVisual := preload("res://main/player/Gunner_female/GunnerShotVisual.gd")
const ShellScript := preload("res://main/combat/ShellCasing.gd")

## 原生枪械表决定总击数；无枪械被动加成。

func _get_max_combo() -> int:
	return _normal_attack.max_hits() if _normal_attack != null else 2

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


## 保留公共普攻/取消/HUD的四个状态；实际上/下射击和收枪动画由STATE8控制器选择。
func _get_attack_states() -> Array:
	return [State.Attack1, State.attack1shootdown, State.Attack2, State.attack2shootdown, State.DashAttack]


func _is_attack_action_state(_state: State) -> bool:
	# STATE8在pre_wait到期时派发枪声，不能进射击姿态就抢先发声。
	return false


func _cancel_normal_attack() -> void:
	_sfx_seq += 1  # 旧射击排队的上膛/转轮不再混进新技能。
	_shell_count = 0
	if _normal_attack != null:
		_normal_attack.stop(true)
	super._cancel_normal_attack()

func _queue_attack_combo() -> void:
	if current_state == State.DashAttack: return
	if _normal_attack != null and _normal_attack.active:
		_normal_attack.queue()
		return
	super._queue_attack_combo()


## 公共输入仍允许排入下一枪；实际接段边界由STATE8管理。
func _use_buffered_combo() -> bool:
	return true


## 延迟声音由STATE8控制器按原audio.xml整组排队；取消使整轮失效。
var _sfx_seq: int = 0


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
	return get_native_skill_catalog().get("professions", ["神枪手", "漫游枪手", "枪炮师", "机械师", "弹药专家"])

# ============================================================================
# 子弹系统：不同武器发射不同子弹（素材来自 bullet atlas，manifest v3）
# ============================================================================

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
	if not Engine.is_editor_hint():
		_basic_skills = BasicSkills.new(self)
		_normal_attack = NormalAttack.new(self)
		_air_attack = AirAttack.new(self)
		_skill_warmup = SkillWarmup.new()
		add_child(_skill_warmup)
		_job_skills = JobSkills.new(self, _native_skill_timeline("res://main/player/Gunner_female/native_skill_effects.json").skills)
		_skill_warmup.setup(self, _job_skills.definitions, {})
		# 所有原生普通弹/炮焰在NormalAttack初始化预热；弹壳另存缓存。
		_shell_frames_cache = _bullet_frames("automaticshell")
	_refresh_name_tag()


## 只启用已核对的基础近战盒；普攻/浮空弹交投射物，抓取预览不造伤害。
func _attack_hitbox_enabled(anim_name: String) -> bool:
	if _skill_uses_segment_ledger():
		return bool(_anim_clips_data.get(anim_name, {}).get("native_job_collision", false)) and not anim_name.contains("_pt-15_") and not anim_name.ends_with("_pistolcarbinestart_body")
	return bool(_anim_clips_data.get(anim_name, {}).get("native_basic_collision", {}).get("enabled", false)) or (current_state == State.DashAttack and anim_name == "DashAttack")


func _process(delta: float) -> void:
	if _job_skills != null:
		_job_skills.tick(delta)
	if _normal_attack != null and not _normal_attack.active:
		_normal_attack.advance_audio(delta)
	super(delta)
	if _air_attack != null:
		if not is_jumping and _air_attack.active:
			_air_attack.stop()
			if current_state == State.JumpAttack: _change_state(State.Stay)
		elif _air_attack.active and Engine.get_process_frames() > _air_attack.started_frame and Input.is_action_just_pressed("attack"):
			_air_attack.queue()
	if DEBUG_BULLET_LINE and not Engine.is_editor_hint():
		queue_redraw()


## 进入射击状态（attack1shootdown/attack2shootdown）→ 发射一发 + 抛壳。
## 用状态切换而非 animation_changed：连续同名动画（中间连射 a1s×n）不触发动画切换信号，
## 但每次 _change_state 都会进入射击状态。
## 抛壳规则：左轮攒壳（a1s 攒、末击 a2s 全抛）；自动手枪/步枪每射抛 1；手弩/手炮无壳
func _change_state(new_state: State) -> void:
	if _job_skills != null and new_state != State.SkillActive and _skill_uses_segment_ledger():
		_job_skills.finish(true)
		_skill_anim_queue.clear()
		skill_playing = false
		current_skill_data = null
	if new_state == State.Dead and _job_skills != null:
		_job_skills.clear()
	if _air_attack != null and new_state != State.JumpAttack: _air_attack.stop()
	if _basic_skills != null and new_state in [State.Damage1, State.Dead, State.Down]:
		_basic_skills.finish(false)
	if _normal_attack != null:
		if new_state == State.Attack1:
			_normal_attack.begin()
			if not _normal_attack.active:
				combo_step = 0
				_attack_hit = 0
				super._change_state(State.Stay)
				return
		elif new_state not in _get_attack_states():
			_normal_attack.stop(new_state in [State.Damage1, State.Dead, State.Down])
	super(new_state)
	if new_state == State.JumpAttack and _air_attack != null:
		if not _air_attack.begin(): _change_state(State.Jump if is_jumping else State.Stay)

func _start_jump() -> void:
	var was_jumping: bool = is_jumping
	super._start_jump()
	if not was_jumping and is_jumping and _air_attack != null: _air_attack.reset_jump()

func _advance_normal_jump(delta: float) -> void:
	super._advance_normal_jump(delta)
	if not is_jumping and _air_attack != null and current_state == State.JumpAttack:
		_air_attack.stop()
		_change_state(State.Stay)

func _try_start_dash_attack() -> bool:
	combo_step = 0
	_attack_hit = 0
	_change_state(State.DashAttack)
	return true

func switch_equip_part(part: String, item_id: String) -> void:
	super.switch_equip_part(part, item_id)
	if part == "weapon" and _normal_attack != null: _normal_attack.pending_audio.clear()
	if part == "weapon" and _air_attack != null:
		_air_attack.stop()
		# 同一次腾空换枪也不刷新空射额度。
		if current_state == State.JumpAttack: _change_state(State.Jump if is_jumping else State.Stay)
	if part == "weapon" and _normal_attack != null and _normal_attack.active:
		_normal_attack.stop(true)
		combo_step = 0
		_attack_hit = 0
		_change_state(State.Stay)

## 子弹/弹壳现有表现保留；仅将实际生成点移到原程序射击等待结束。
func _fire_normal_shot(final: bool) -> void:
	if show_bullets:
		_spawn_bullet(final)
	var wtype := _get_weapon_type()
	if wtype == "revolver":
		if final:
			if show_shells:
				_eject_shells(_shell_count)
			_shell_count = 0
		else:
			_shell_count += 1
	elif wtype in ["automatic", "musket"] and show_shells:
		_eject_shells(1)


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
	# 原枪声GROUP自带抛壳/落地声；不再同时叠加工程弹壳的第二次落地声。
	var land_sfx := ""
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


## 原生PTL/OBJ/ANI及枪口位置；二维碰撞带与视觉Z投影分开。
func _native_shot_point(value: Array, final_offset: Array, final: bool) -> Vector2:
	var facing: float = 1.0 if not animated_sprite.flip_h else -1.0
	var x: float = float(value[0]) + (float(final_offset[0]) if final else 0.0)
	var z: float = float(value[2]) + (float(final_offset[1]) if final else 0.0)
	return Vector2(global_position.x + x * facing, _feet_y() + float(value[1]) - z)

func _spawn_bullet(final: bool = false, airborne: bool = false) -> void:
	var weapon: String = _get_weapon_type()
	var aim: String = "jump" if airborne else ("down" if str(animated_sprite.animation).ends_with("down") else "up")
	var cfg: Dictionary = _normal_attack.config.projectiles.get(weapon, {}).get(aim, {})
	if cfg.is_empty():
		push_warning("女枪缺少原生普通弹配置 " + weapon + "/" + aim)
		return
	var assets: Dictionary = _normal_attack.projectile_assets[weapon + "/" + aim]
	var facing: float = 1.0 if not animated_sprite.flip_h else -1.0
	var origin: Vector2 = _native_shot_point(cfg.projectile_origin, cfg.final_muzzle_offset, final)
	if airborne: origin.y -= jump_z
	# 碰撞根沿项目已有地面带，不将视觉枪口高度当地图深度。
	var collision_origin := Vector2(origin.x, global_position.y + MUZZLE_OFFSET.y - (jump_z if airborne else 0.0))
	var bullet = BulletScript.new()
	bullet.name = "Bullet"
	bullet.damage = normal_attack_damage("Bullet")
	if _job_skills != null:
		_job_skills.apply_ammo(bullet)
	bullet.setup_native(self, facing, cfg, assets.bullet, origin-collision_origin,
		float(cfg.projectile_origin[2]) + (float(cfg.final_muzzle_offset[1]) if final else 0.0) + (jump_z if airborne else 0.0), airborne)
	bullet.hit_resolved.connect(_on_bullet_resolved)
	get_parent().add_child(bullet)
	bullet.global_position = collision_origin
	var flash := ShotVisual.new()
	flash.name = "GunMuzzleFlash"
	flash.prepared = assets.flash
	flash.facing = facing
	get_parent().add_child(flash)
	flash.global_position = _native_shot_point(cfg.muzzle, cfg.final_muzzle_offset, final)
	if airborne: flash.global_position.y -= jump_z


## 子弹命中音效；原视觉由HurtBox同次反馈快照交CombatImpact派发。
func _on_bullet_resolved(target: Node, amount: float, feedback: Dictionary) -> void:
	if bool(feedback.get("native", false)):
		var id: String = str(feedback.get("hit_audio", ""))
		if not id.is_empty(): _emit_skill_audio_id(id)
		return
	_on_bullet_hit(target, amount)

func _on_bullet_hit(_target: Node, _dmg: float) -> void:
	# 已发子弹可在滑铲期间命中；不能误用当前身体的滑铲命中声。
	var paths: Array[String] = _get_attack_hit_sfx_paths()
	if not paths.is_empty(): _play_action_sfx(paths[randi()%paths.size()])


## 懒加载子弹 SpriteFrames（缓存）。单一事实源（2026-10-03）：只走 NPK 直读，无 baked 回落。
func _bullet_frames(anim: String) -> SpriteFrames:
	if _bullet_frames_cache.has(anim):
		return _bullet_frames_cache[anim]
	var sf := _bullet_frames_runtime(anim)
	if sf:
		_bullet_frames_cache[anim] = sf
	return sf


## 子弹/弹壳 runtime 直读：客户端 `sprite/character/gunner/effect/bullet/{anim}.img`
## （帧组装口径与 `_load_effect_frames` 一致：全帧、EFFECT_FPS、不循环、跳过 ≤1px 占位帧）。
func _bullet_frames_runtime(anim: String) -> SpriteFrames:
	# 子弹动画分散在三个子目录（2026-10-03 实测）——候选顺序在 DnfRuntimeAssets（单一来源：冒烟门禁共用）。
	var frames: Array = []
	var img := ""
	for cand: String in DnfRuntimeAssets.bullet_img_candidates(_char_name, anim):
		img = cand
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


# ============================================================================
# 调试可视化
# ============================================================================

func _draw() -> void:
	if Engine.is_editor_hint():
		super()  # 编辑器保留基类攻击箱绘制
		return
	if not DEBUG_BULLET_LINE:
		return
	if _normal_attack == null:
		return
	var cfg: Dictionary = _normal_attack.config.projectiles.get(_get_weapon_type(), {}).get("up", {})
	if cfg.is_empty():
		return
	var facing: float = 1.0 if not animated_sprite.flip_h else -1.0
	var origin := Vector2(float(cfg.projectile_origin[0])*facing, MUZZLE_OFFSET.y)
	var distance: float = float(cfg.x_speed) * float(cfg.life_ms) * 0.001
	draw_line(origin, origin + Vector2(distance*facing,0), Color(1,1,0,0.6),1.0)
	draw_circle(origin,4.0,Color(1,1,0,0.9))
