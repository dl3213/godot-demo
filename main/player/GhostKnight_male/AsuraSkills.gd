extends "res://main/player/SkillControllerBase.gd"
## 阿修罗（Asura）控制器 —— 波动刻印（wavemark）+ 邪光斩（grandwave）+ 无双波（standalonewave）。
##
## 波动刻印证据：`.skl [static data] = [500, 30000, 5, 10000]`
##  - 第二项 **30000 = 持续时间 30s**
##  - 第三项 5 = 层数上限（本项目暂不建模层数）
##  - 其余两项是等级表相关数值，未解密
## 实现：起手（`wave` 动画）→ 挂 `wavemark` 增益 30 秒；增益本身不改属性。
## 未接：层数、印记增伤、生成"刻印"对象。
##
## 邪光斩证据：`.skl [static data] = [350]`、MP 65 / CD 8s、命令 →→+Z；
## 特效轨道 `grandwave.ani`（6 帧 400ms）在导入期标注 `world`，是飞出去的剑气本体。
## `.skl grandwavecharge`（无 MP/CD）与 `grandwavefullcharge*/oncharge*` 轨道说明源技能有蓄力变体，
## **本版不做蓄力**（只做点击施放的单发剑气）。
## 剑气：射程 350px / 400ms（= 轨道 lifetime），命中每个目标一次；伤害沿用 stats.attack。
##
## 无双波证据：`.skl [static data] = [500, 100, 20, 300, 5, 2, 2, 3, 3, 3, 480, 100, 60, 200, 2, 0]`、
## MP 140 / CD 20s、命令 ↓↑+Z。身体动画 `standalonewaveready`（1 帧 3000ms 控制帧，蓄力站姿）→
## `standalonewavebasic`（760ms）/ `standalonewavestrong`（1030ms）；`charge1/charge2` 是蓄力光效
## （0 / 540ms），`blast2.ani`（9 帧 810ms，mu-asura-explode.img）在导入期标注 `world`，作为爆炸波本体。
## 实现：按住蓄力，松手或到上限释放；充能 ≥540ms（= charge2 开始时刻）为强版，否则普通版。
## **吸附**（源 explain："在自身周围生成强力的吸附波吸附周围的敌人"）：释放瞬间把半径 **500**（static[0]）
## 内的敌人拉向爆炸中心，basic/strong 分别用 400/360ms 的 ease-out；推拉期间暂停目标 physics/AI，
## 结束/受击/死亡恢复。爆炸波是**定点**（源 passiveobject 的 ANI 位置固定，不是飞行体），每个目标只吃一次。
## 未接：源 passiveobject 20021 的生成/销毁时序、`.atk` 的 push 500 / lift 200、原生对象盒、
## [杀意波动]/[挫折意志] 前置状态（这两个技能尚未接入）。
##
## 不动明王阵证据：`.skl [static data] = [4000, 900, 7, 170, 350, 300]`、MP 400 / CD 45s、命令 ↑↓↑+Z；
## 源 explain 明确"只有在波动印出现后才能施放"。身体 `wavespinareabomb`（15 帧 1230ms），
## 特效 18 条轨道（circle/create/hold 三组，0..6600ms）；被动对象 `wavespinarea.obj` 名为"不動明王"，
## 焰珠 ANI 1 帧 60ms 带判定盒，`.atk` lift 250 / `R_DARK_KNIGHT_HIT`，终爆 `wavespinareabomb.atk`
## push 300 / lift 300 / `FLAMES_HIT`。
## 实现：施放需 `wavemark` 增益；整组 world 轨道摘成定点 `SkillObject`，从施放起 **4000ms** 内每
## **500ms** 结算一次范围伤害（半径 350），第 4000ms 追加一次 ×2 的终爆后收招。
## 未接：焰珠数量/轨道旋转、敌人浮空（lift）、阵体分前后层 z 序、被动对象时序。
##
## 波动爆发证据：`.skl [static data] = [800]`、MP 65 / CD 25s、命令 ↑↑+Z；身体复用 `wave`，
## 特效 `releasewave1/2`（0 / 490ms）。源 explain：将体内波动之力瞬间爆发，把周围敌人朝施放者
## 面对方向击飞。实现：起手后 490ms 对身前半径 300 内的目标结算一次伤害，并在 200ms 内朝面向
## 方向推开 200px（工程参数）；敌人侧无原生击退公式，这里是明确的位移适配。

const PREFIX := "skill/swordman/"
const WAVEMARK := PREFIX + "wavemark.skl"
const GRANDWAVE := PREFIX + "grandwave.skl"
const STANDALONEWAVE := PREFIX + "standalonewave.skl"
const WAVESPINAREA := PREFIX + "wavespinarea.skl"
const RELEASEWAVE := PREFIX + "releasewave.skl"

const SUPPORTED: Array[String] = [WAVEMARK, GRANDWAVE, STANDALONEWAVE, WAVESPINAREA, RELEASEWAVE]
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"

const WAVEMARK_BUFF_MS := 30000.0
## .skl static[0] = 350（射程）；grandwave.ani 世界轨道 400ms。
const GW_RANGE := 350.0
const GW_TRAVEL_MS := 400.0
## 剑气判定盒：工程矩形（源 passiveobject 的 ATTACK BOX 是对象局部坐标，对象层尚未导入）。
const GW_HIT_SIZE := Vector2(140.0, 90.0)

## 无双波：蓄力门槛/上限（工程参数；540 = charge2 光效开始，1260 = charge2 结束）。
const SW_STRONG_CHARGE_MS := 540.0
const SW_MAX_CHARGE_MS := 1260.0
## 爆炸波生成点：身前 120px（工程摆位；源对象位置由 SQR 创建参数决定，未解密）。
const SW_SPAWN_X := 120.0
## 吸附：半径取 static[0]=500；吸附时长按 basic/strong 的前摇（400/360ms，工程参数）。
const SW_PULL_RADIUS := 500.0
const SW_PULL_MS_BASIC := 400.0
const SW_PULL_MS_STRONG := 360.0
const SW_PULL_SIDE_OFFSET := 20.0
## 源 standalonewave.ani 帧 1..5 有攻击盒（每帧 90ms）；世界轨道里再加上 start_ms。
const SW_ACTIVE_FROM_MS := 90.0
const SW_ACTIVE_TO_MS := 540.0
const SW_BASIC_BOX := Vector2(140.0, 80.0)
const SW_STRONG_BOX := Vector2(220.0, 110.0)
const SW_STRONG_DAMAGE_MULT := 1.5
const SW_BASIC_VISUAL_SCALE := 0.75

## 不动明王阵：static[0]=4000ms 作为阵持续时间；500ms 一次阵体伤害，4000ms 终爆。
const WS_FIELD_MS := 4000.0
const WS_TICK_MS := 500.0
## 阵体半径：static 里的 350（工程选值，未逐项解密）。
const WS_RADIUS := 350.0
const WS_FINAL_DAMAGE_MULT := 2.0

## 波动爆发：范围/击飞距离/击飞时长（工程参数；static[0]=800 未逐项解密）。
const RW_RADIUS := 300.0
const RW_PUSH := 200.0
const RW_PUSH_MS := 200.0
## releasewave2 光效在 490ms 开始，作为爆发时点。
const RW_HIT_MS := 490.0

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	prewarm_first_segments(EFFECTS_PATH, SUPPORTED)
	# 无双波的释放段（basic/strong）不在首段里，单独预热，避免松手瞬间才解 IMG。
	prewarm_skill_animations(EFFECTS_PATH, STANDALONEWAVE, 120)
	owner_player.tree_exiting.connect(_release_push)
	owner_player.tree_exiting.connect(_release_pull)

enum Phase {
	WM_CAST,
	GW_CAST,
	SW_READY,
	SW_BASIC,
	SW_STRONG,
	WS_CAST,
	RW_CAST,
}

var phase: int = Phase.WM_CAST
## 邪光斩：世界剑气
var _wave: Node2D = null
var _wave_hit: HitBox = null
var _wave_origin: Vector2 = Vector2.ZERO
var _wave_facing: float = 1.0
var _wave_elapsed_ms: float = 0.0
## 无双波：蓄力与爆炸波
var _hold_action: String = "skill_z"
var _released: bool = false
var _charge_ms: float = 0.0
var _blast: Node2D = null
var _blast_hit: HitBox = null
var _blast_shape: CollisionShape2D = null
var _blast_elapsed_ms: float = 0.0
var _blast_active_from: float = 0.0
var _blast_active_to: float = 0.0
## 无双波：吸附
var _pull_targets: Array[Dictionary] = []
var _pulling: bool = false
var _pull_elapsed_ms: float = 0.0
var _pull_duration_ms: float = 400.0
## 不动明王阵：定点阵体与周期伤害
var _field: Node2D = null
var _field_hit: HitBox = null
var _field_shape: CollisionShape2D = null
var _next_tick_ms: float = 0.0
var _final_done: bool = false
## 波动爆发：击飞
var _rw_done: bool = false
var _push: Array[Dictionary] = []
var _pushing: bool = false
var _push_elapsed_ms: float = 0.0

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key)

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		push_warning("阿修罗控制器：%s 未施放（当前状态 %d 不是待机/移动）" % [skill.skill_id, player.current_state])
		return true
	if skill.skill_id == WAVESPINAREA:
		# 源 explain：只有在波动印出现后才能施放。
		var buffs: RefCounted = player.get("_buffs")
		if buffs == null or not bool(buffs.call("has", "wavemark")):
			push_warning("不动明王阵：需要先施放波动刻印")
			return true
	if not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	_clear_objects()
	_release_push()
	_release_pull()
	_released = false
	_charge_ms = 0.0
	_hold_action = _find_hold_action(skill.skill_id)
	_rw_done = false
	_push_elapsed_ms = 0.0
	player.velocity = Vector2.ZERO
	_enter_skill_active(skill)
	var initial := Phase.WM_CAST
	if skill.skill_id == GRANDWAVE:
		initial = Phase.GW_CAST
	elif skill.skill_id == STANDALONEWAVE:
		initial = Phase.SW_READY
	elif skill.skill_id == WAVESPINAREA:
		initial = Phase.WS_CAST
	elif skill.skill_id == RELEASEWAVE:
		initial = Phase.RW_CAST
	_enter_phase(initial, true)
	player.skill_used.emit(key)
	return true

## 清掉上一轮遗留的世界对象（剑气/爆炸波都在自己寿命结束后自毁，这里只处理重复施放）。
func _clear_objects() -> void:
	if is_instance_valid(_wave):
		_wave.queue_free()
	_wave = null
	_wave_hit = null
	_wave_elapsed_ms = 0.0
	if is_instance_valid(_blast):
		_blast.queue_free()
	_blast = null
	_blast_hit = null
	_blast_shape = null
	_blast_elapsed_ms = 0.0

func phase_name() -> String:
	match phase:
		Phase.WM_CAST: return "WM_CAST"
		Phase.GW_CAST: return "GW_CAST"
		Phase.SW_READY: return "SW_READY"
		Phase.SW_BASIC: return "SW_BASIC"
		Phase.SW_STRONG: return "SW_STRONG"
		Phase.WS_CAST: return "WS_CAST"
		Phase.RW_CAST: return "RW_CAST"
	return "NONE"

func process(delta: float) -> bool:
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	var dt_ms: float = delta * 1000.0
	elapsed_ms += dt_ms
	match phase:
		Phase.GW_CAST:
			_advance_grandwave(delta)
			_advance_body(delta)
		Phase.SW_READY:
			_charge_ms += dt_ms
			_advance_body(delta)
			var held: bool = Input.is_action_pressed(_hold_action) or Input.is_action_pressed("skill_z")
			if _released or not held or _charge_ms >= SW_MAX_CHARGE_MS:
				_enter_phase(Phase.SW_STRONG if _charge_ms >= SW_STRONG_CHARGE_MS else Phase.SW_BASIC)
		Phase.SW_BASIC, Phase.SW_STRONG:
			_advance_standalonewave(delta)
			_advance_body(delta)
		Phase.WS_CAST:
			_advance_wavespinarea()
			if active:
				_advance_body(delta)
		Phase.RW_CAST:
			_advance_body(delta)
			if not active:
				return true
			if not _rw_done and elapsed_ms >= RW_HIT_MS:
				_rw_done = true
				_release_wave_burst()
			if _pushing:
				_advance_push(delta)
			elif _rw_done:
				finish()
		_:
			_advance_body(delta)
	return true

func release(skill_key: String) -> void:
	if active and skill_key == key:
		_released = true

func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	var names: Array = ["wave"]
	match target:
		Phase.SW_READY: names = ["standalonewaveready"]
		Phase.SW_BASIC: names = ["standalonewavebasic"]
		Phase.SW_STRONG: names = ["standalonewavestrong"]
		Phase.WS_CAST: names = ["wavespinareabomb"]
	player._skill_anim_queue.assign(names)
	player._skill_anim_total = names.size()
	player._skill_combo_step = 0
	if not first:
		player._play_animation(player.State.SkillActive)
	_skip_leading_hold()
	var fx: Dictionary = player._get_skill_effect_cfg(key)
	if not fx.is_empty():
		player._play_skill_effect(fx, 0, "", player._get_skill_effect_variant(player.current_skill_data))
	match target:
		Phase.GW_CAST:
			_spawn_grandwave()
		Phase.SW_BASIC:
			_spawn_standalonewave(false)
			_start_standalonewave_pull(false)
		Phase.SW_STRONG:
			_spawn_standalonewave(true)
			_start_standalonewave_pull(true)
		Phase.WS_CAST:
			_spawn_wavespinarea()

## `wave` 首帧是 10000ms 控制帧（等状态切换），不是真实时长；直接跳到第 1 帧。
## `standalonewaveready` 只有 1 帧 3000ms，是真正的蓄力站姿，不跳。
func _skip_leading_hold() -> void:
	var anim := str(player.animated_sprite.animation)
	var delay: Array = player._anim_clips_data.get(anim, {}).get("delay", [])
	if delay.size() < 2 or float(delay[0]) < 3000.0:
		return
	player.animated_sprite.set_frame_and_progress(1, 0.0)
	player._body_clock.restart(player.animated_sprite)

# ============================================================================
# 邪光斩
# ============================================================================

## 把 grandwave.ani（导入期 world 标注）从身体挂接里摘出来，作为世界剑气生成；
## 其余充能轨道仍留在身上。剑气本身按 350px / 400ms 前进。
func _spawn_grandwave() -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(GRANDWAVE, {})
	var tracks: Array = node.get("animations", {}).get("wave", [])
	var detached: Array = []
	var paths: Array[String] = []
	for track: Dictionary in tracks:
		if bool(track.get("world", false)):
			detached.append(track)
			paths.append(str(track.get("ani", "")))
	if detached.is_empty():
		push_warning("邪光斩：没有 world 标注轨道，未生成剑气")
		return
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("remove_animation_tracks", paths)
	_wave_facing = player._facing_sign()
	_wave_origin = player.global_position
	_wave_elapsed_ms = 0.0
	_wave = spawn_skill_object(detached, _wave_origin, _wave_facing)
	if _wave == null:
		return
	_attach_grandwave_hit(_wave)

## 剑气判定：跟随世界对象的 HitBox，每个目标只吃一次（segment_ledger）。
## damage 取 stats.attack、反馈提供者取玩家当前技能快照（命中音效/hitstop 走正常链路）。
func _attach_grandwave_hit(wave_node: Node2D) -> void:
	var hit := HitBox.new()
	hit.damage = player.stats.attack if player.stats != null else 10.0
	hit.feedback_provider = player._capture_hit_feedback
	hit.segment_ledger = true
	hit.set_attack_segment(true, "grandwave")
	hit.collision_layer = CombatLayers.PLAYER_ATTACK
	hit.collision_mask = CombatLayers.ENEMY_HURT
	hit.monitoring = true
	hit.hit_resolved.connect(player._on_attack_landed)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = GW_HIT_SIZE
	shape.shape = rect
	shape.position = Vector2(0.0, -GW_HIT_SIZE.y * 0.5)
	hit.add_child(shape)
	wave_node.add_child(hit)
	_wave_hit = hit

func _advance_grandwave(delta: float) -> void:
	if not is_instance_valid(_wave):
		return
	_wave_elapsed_ms += delta * 1000.0
	var ratio: float = clampf(_wave_elapsed_ms / GW_TRAVEL_MS, 0.0, 1.0)
	_wave.global_position = _wave_origin + Vector2(_wave_facing * GW_RANGE * ratio, 0.0)
	# 与原生基础碰撞同一做法：按当前真实形状直接查询，不依赖延迟一帧的 Area overlap 缓存。
	if is_instance_valid(_wave_hit):
		_wave_hit.sample_attack_segment()

# ============================================================================
# 无双波
# ============================================================================

## 把 blast2.ani（导入期 world 标注，强版爆炸波）摘出来作为定点世界对象。
## 普通版复用同一轨道但去掉 360ms 前摇并缩小视觉/判定；强版保持原时序。
func _spawn_standalonewave(strong: bool) -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(STANDALONEWAVE, {})
	var tracks: Array = node.get("animations", {}).get("standalonewavestrong", [])
	var detached: Array = []
	var paths: Array[String] = []
	for track: Dictionary in tracks:
		if not bool(track.get("world", false)):
			continue
		var copy: Dictionary = track.duplicate(true)
		if not strong:
			copy["start_ms"] = 0.0
			_scale_track(copy, SW_BASIC_VISUAL_SCALE)
		detached.append(copy)
		if strong:
			paths.append(str(track.get("ani", "")))
	if detached.is_empty():
		push_warning("无双波：没有 world 标注轨道，未生成爆炸波")
		return
	if strong and is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("remove_animation_tracks", paths)
	var facing: float = player._facing_sign()
	var point: Vector2 = player.global_position + Vector2(facing * SW_SPAWN_X, 0.0)
	_blast = spawn_skill_object(detached, point, facing)
	if _blast == null:
		return
	var start: float = float(detached[0].get("start_ms", 0.0))
	_blast_elapsed_ms = 0.0
	_blast_active_from = start + SW_ACTIVE_FROM_MS
	_blast_active_to = start + SW_ACTIVE_TO_MS
	_attach_standalonewave_hit(_blast, strong)

## 无双波的吸附：释放瞬间把周围敌人拉向爆炸中心，basic/strong 分别用 400/360ms。
## 源 explain 的"在自身周围生成强力的吸附波吸附周围的敌人"——这里是工程位移，不含原生力场。
func _start_standalonewave_pull(strong: bool) -> void:
	_release_pull()
	var facing: float = player._facing_sign()
	var center: Vector2 = player.global_position + Vector2(facing * SW_SPAWN_X, 0.0)
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		if not node is Node2D or not is_instance_valid(node):
			continue
		var target := node as Node2D
		if target.is_in_group("training_targets"):
			continue
		var delta: Vector2 = target.global_position - player.global_position
		if delta.length() > SW_PULL_RADIUS or absf(delta.y) > 160.0:
			continue
		var side: float = signf(target.global_position.x - center.x)
		var entry := {
			"node": target,
			"from": target.global_position,
			"to": Vector2(center.x + side * SW_PULL_SIDE_OFFSET, target.global_position.y),
			"physics": false,
			"ai": false,
			"actor": null,
		}
		if target is BaseEnemy:
			var actor := target as BaseEnemy
			entry.actor = actor
			entry.physics = actor.is_physics_processing()
			entry.ai = actor.ai_state_machine.is_processing() if actor.ai_state_machine != null else false
			actor.set_physics_process(false)
			if actor.ai_state_machine != null:
				actor.ai_state_machine.set_process(false)
		_pull_targets.append(entry)
	_pull_elapsed_ms = 0.0
	_pull_duration_ms = SW_PULL_MS_STRONG if strong else SW_PULL_MS_BASIC
	_pulling = not _pull_targets.is_empty()

func _advance_standalonewave_pull(delta: float) -> void:
	_pull_elapsed_ms += delta * 1000.0
	var t: float = clampf(_pull_elapsed_ms / _pull_duration_ms, 0.0, 1.0)
	var eased: float = 1.0 - pow(1.0 - t, 2.0)
	for entry: Dictionary in _pull_targets:
		var node: Node2D = entry.get("node")
		if not is_instance_valid(node):
			continue
		var from: Vector2 = entry.get("from", Vector2.ZERO)
		var to: Vector2 = entry.get("to", Vector2.ZERO)
		node.global_position = from.lerp(to, eased)
	if t >= 1.0:
		_release_pull()

func _release_pull() -> void:
	for entry: Dictionary in _pull_targets:
		var actor = entry.get("actor")
		if actor != null and is_instance_valid(actor):
			actor.set_physics_process(bool(entry.get("physics", false)))
			if is_instance_valid(actor.ai_state_machine):
				actor.ai_state_machine.set_process(bool(entry.get("ai", false)))
	_pull_targets.clear()
	_pulling = false
	_pull_elapsed_ms = 0.0

func _scale_track(track: Dictionary, scale: float) -> void:
	for frame: Dictionary in track.get("frames", []):
		var rate: Array = frame.get("rate", [1.0, 1.0])
		frame["rate"] = [float(rate[0]) * scale, float(rate[1]) * scale]

func _attach_standalonewave_hit(blast_node: Node2D, strong: bool) -> void:
	var hit := HitBox.new()
	var attack: float = player.stats.attack if player.stats != null else 10.0
	hit.damage = attack * (SW_STRONG_DAMAGE_MULT if strong else 1.0)
	hit.feedback_provider = player._capture_hit_feedback
	hit.segment_ledger = true
	hit.set_attack_segment(true, "standalonewave:%s" % ("strong" if strong else "basic"))
	hit.collision_layer = CombatLayers.PLAYER_ATTACK
	hit.collision_mask = CombatLayers.ENEMY_HURT
	hit.monitoring = true
	hit.hit_resolved.connect(player._on_attack_landed)
	var box: Vector2 = SW_STRONG_BOX if strong else SW_BASIC_BOX
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = box
	shape.shape = rect
	shape.position = Vector2(0.0, -box.y * 0.5)
	shape.disabled = true
	hit.add_child(shape)
	blast_node.add_child(hit)
	_blast_hit = hit
	_blast_shape = shape

## 爆炸波定点，不跟随玩家；只在源帧 1..5（相对轨道起点 90..540ms）开启判定。
func _advance_standalonewave(delta: float) -> void:
	if _pulling:
		_advance_standalonewave_pull(delta)
	if not is_instance_valid(_blast):
		return
	_blast_elapsed_ms += delta * 1000.0
	var active: bool = _blast_elapsed_ms >= _blast_active_from and _blast_elapsed_ms <= _blast_active_to
	if is_instance_valid(_blast_shape):
		_blast_shape.disabled = not active
	if active and is_instance_valid(_blast_hit):
		_blast_hit.sample_attack_segment()

# ============================================================================
# 不动明王阵
# ============================================================================

## 把 circle/create/hold 三组 world 轨道整组摘成定点阵体；从施放起按 500ms 周期结算。
func _spawn_wavespinarea() -> void:
	if is_instance_valid(_field):
		_field.queue_free()
	_field = null
	_field_hit = null
	_field_shape = null
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(WAVESPINAREA, {})
	var tracks: Array = node.get("animations", {}).get("wavespinareabomb", [])
	var detached: Array = []
	var paths: Array[String] = []
	for track: Dictionary in tracks:
		if bool(track.get("world", false)):
			detached.append(track)
			paths.append(str(track.get("ani", "")))
	if detached.is_empty():
		push_warning("不动明王阵：没有 world 标注轨道，未生成阵体")
		return
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("remove_animation_tracks", paths)
	_field = spawn_skill_object(detached, player.global_position, player._facing_sign())
	if _field == null:
		return
	_attach_wavespinarea_hit(_field)
	_next_tick_ms = WS_TICK_MS
	_final_done = false
	_tick_wavespinarea(1.0, false)

func _attach_wavespinarea_hit(field_node: Node2D) -> void:
	var hit := HitBox.new()
	hit.damage = player.stats.attack if player.stats != null else 10.0
	hit.feedback_provider = player._capture_hit_feedback
	hit.segment_ledger = true
	hit.set_attack_segment(true, "wavespinarea:0")
	hit.collision_layer = CombatLayers.PLAYER_ATTACK
	hit.collision_mask = CombatLayers.ENEMY_HURT
	hit.monitoring = true
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = WS_RADIUS
	shape.shape = circle
	shape.position = Vector2(0.0, -40.0)
	hit.add_child(shape)
	field_node.add_child(hit)
	_field_hit = hit
	_field_shape = shape

## 阵体持续 WS_FIELD_MS；每 WS_TICK_MS 结算一次全阵伤害，结束时追加一次终爆。
func _advance_wavespinarea() -> void:
	if not _final_done and elapsed_ms >= WS_FIELD_MS:
		_final_done = true
		_tick_wavespinarea(WS_FINAL_DAMAGE_MULT, true)
		finish()
		return
	if elapsed_ms >= _next_tick_ms:
		_tick_wavespinarea(1.0, false)
		_next_tick_ms += WS_TICK_MS

func _tick_wavespinarea(mult: float, final: bool) -> void:
	if not is_instance_valid(_field_hit):
		return
	var base: float = player.stats.attack if player.stats != null else 10.0
	_field_hit.damage = base * mult
	# 每个 tick 换一个段 key，段账本随之清空 → 同一目标每 tick 只吃一次。
	_field_hit.set_attack_segment(true, "wavespinarea:%s" % ("final" if final else str(int(elapsed_ms))))
	if final and not _field_hit.hit_resolved.is_connected(player._on_attack_landed):
		_field_hit.hit_resolved.connect(player._on_attack_landed)
	_field_hit.sample_attack_segment()

# ============================================================================
# 波动爆发
# ============================================================================

## 起手 490ms：对身前半径 300 内的敌人结算一次伤害，并在 200ms 内朝面向方向推开 200px。
func _release_wave_burst() -> void:
	var area: HitBox = player._attack_box_node()
	var facing: float = player._facing_sign()
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		if not node is Node2D or not is_instance_valid(node):
			continue
		var target := node as Node2D
		if target.is_in_group("training_targets"):
			continue
		var delta: Vector2 = target.global_position - player.global_position
		if absf(delta.x) > RW_RADIUS or absf(delta.y) > 140.0:
			continue
		var entry := {
			"node": target,
			"from": target.global_position,
			"to": target.global_position + Vector2(facing * RW_PUSH, 0.0),
			"physics": false,
			"ai": false,
			"actor": null,
		}
		if target is BaseEnemy:
			var actor := target as BaseEnemy
			entry.actor = actor
			entry.physics = actor.is_physics_processing()
			entry.ai = actor.ai_state_machine.is_processing() if actor.ai_state_machine != null else false
			actor.set_physics_process(false)
			if actor.ai_state_machine != null:
				actor.ai_state_machine.set_process(false)
			if area != null and is_instance_valid(actor.hurt_box):
				actor.hurt_box.receive_hit(area, true)
		_push.append(entry)
	_pushing = not _push.is_empty()
	_push_elapsed_ms = 0.0

func _advance_push(delta: float) -> void:
	_push_elapsed_ms += delta * 1000.0
	var t: float = clampf(_push_elapsed_ms / RW_PUSH_MS, 0.0, 1.0)
	for entry: Dictionary in _push:
		var node: Node2D = entry.get("node")
		if not is_instance_valid(node):
			continue
		var from: Vector2 = entry.get("from", Vector2.ZERO)
		var to: Vector2 = entry.get("to", Vector2.ZERO)
		node.global_position = from.lerp(to, t)
	if t >= 1.0:
		_release_push()
		finish()

func _release_push() -> void:
	for entry: Dictionary in _push:
		var actor = entry.get("actor")
		if actor != null and is_instance_valid(actor):
			actor.set_physics_process(bool(entry.get("physics", false)))
			if is_instance_valid(actor.ai_state_machine):
				actor.ai_state_machine.set_process(bool(entry.get("ai", false)))
	_push.clear()
	_pushing = false
	_push_elapsed_ms = 0.0

## 收招/中断时立刻停掉阵体判定；视觉对象自己按寿命播完（不跟随玩家）。
func finish(change_state: bool = true) -> void:
	if is_instance_valid(_field_hit):
		_field_hit.set_attack_segment(false, "")
	if is_instance_valid(_field_shape):
		_field_shape.disabled = true
	_release_push()
	_release_pull()
	super.finish(change_state)

func animation_finished() -> bool:
	if not active:
		return false
	match phase:
		Phase.WM_CAST:
			var buffs: RefCounted = player.get("_buffs")
			if buffs != null:
				buffs.call("apply", "wavemark", WAVEMARK_BUFF_MS, 1.0, 0.0, WAVEMARK)
			finish()
		Phase.SW_READY:
			# 3000ms 蓄力帧会被项目的 hold 压缩到 0.5s；动画播完不代表蓄力结束，
			# 由 process 按按键 / 上限决定释放，这里不切换阶段。
			pass
		Phase.WS_CAST:
			# 身体动画 1.23s 先播完，阵体继续到 4000ms；由 process 收招。
			pass
		Phase.RW_CAST:
			# 爆发/击飞由 process 按 490ms 时点推进，动画结束不在这里收招。
			pass
		_:
			finish()
	return true
