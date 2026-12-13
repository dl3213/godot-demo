extends "res://main/player/SkillControllerBase.gd"
## 阿修罗刻印、条件施放与阶段机。离体攻击、持续状态和觉醒由各控制器维护独立时钟。
##
## 波动刻印由 native_wavemark.json 原首级表驱动：常驻、首印、10秒生成、逐印30秒、上限5。
## 当前源用户实测不能手关；SQR关闭分支与throw重挂关系未闭合，不据此臆造开关。
## 绕头摆位/重复施放保留计时/MP维护tick相位为工程映射；未接边界保留在数据limits。
##
## 邪光斩与波动爆发由 AsuraWaves 按原生对象驱动。
## 无双波由杀意波动与受击挫折意志共同解锁。按原地下城表限制最短启动时间。
## 施放位置、吸附轨迹、强弱分支与声音触发时点仍属工程映射，尚未取得可触发的实机命中样本。
## 不动明王阵按实际印数驱动独立焰珠与爆炸。详见 AsuraSpin。
##
const Waves := preload("res://main/player/GhostKnight_male/AsuraWaves.gd")
var waves: Waves
const Elements := preload("res://main/player/GhostKnight_male/AsuraElements.gd")
var elements: Elements
const Shock := preload("res://main/player/GhostKnight_male/AsuraShock.gd")
var shock: Shock
const Thunder := preload("res://main/player/GhostKnight_male/AsuraThunder.gd")
var thunder: Thunder
const Vajra := preload("res://main/player/GhostKnight_male/AsuraVajra.gd")
var vajra: Vajra
const Judgment := preload("res://main/player/GhostKnight_male/AsuraJudgment.gd")
var judgment: Judgment
const Eye := preload("res://main/player/GhostKnight_male/AsuraEye.gd")
var eye: Eye
var _cutin: Node2D
const Aura := preload("res://main/player/GhostKnight_male/AsuraAura.gd")
var aura: Aura
const Spin := preload("res://main/player/GhostKnight_male/AsuraSpin.gd")
var spin: Spin
const PREFIX := "skill/swordman/"
const WAVEMARK := PREFIX + "wavemark.skl"
const ORB := PREFIX + "reflectguard.skl"
const GRANDWAVE := PREFIX + "grandwave.skl"
const STANDALONEWAVE := PREFIX + "standalonewave.skl"
const WAVESPINAREA := PREFIX + "wavespinarea.skl"
const RELEASEWAVE := PREFIX + "releasewave.skl"

const SUPPORTED: Array[String] = [Aura.DOT, ORB, WAVEMARK, GRANDWAVE, STANDALONEWAVE, WAVESPINAREA, RELEASEWAVE,
	Elements.ICE, Elements.FIRE, Elements.ICE_EX, Elements.FIRE_EX, Shock.SKILL, Thunder.NET, Vajra.SKILL, Judgment.SKILL, Eye.SKILL]
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"

const WAVEMARK_DATA := "res://main/player/GhostKnight_male/native_wavemark.json"
const WAVEMARK_SPEED_SOURCE := "asura_wavemark"
## 无双波：蓄力门槛/上限（工程参数；540 = charge2 光效开始，1260 = charge2 结束）。
const SW_STRONG_CHARGE_MS := 540.0
const SW_MAX_CHARGE_MS := 1260.0
## 爆炸波生成点：身前 120px（工程摆位；源对象位置由 SQR 创建参数决定，未解密）。
const SW_SPAWN_X := 120.0
## 吸附：半径取 dungeon static[0]=300，不能取 PVP 表的 500；吸附时长为工程参数。
const SW_PULL_RADIUS := 300.0
const SW_PULL_MS_BASIC := 400.0
const SW_PULL_MS_STRONG := 360.0
const SW_PULL_SIDE_OFFSET := 20.0
const Attack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	var skills: Dictionary = player._native_skill_timeline(EFFECTS_PATH).skills
	_vortex = skills[STANDALONEWAVE].vortex
	aura = Aura.new(owner_player, skills)
	waves = Waves.new(owner_player, skills)
	elements = Elements.new(owner_player, skills)
	shock = Shock.new(owner_player, skills[Shock.SKILL].field)
	thunder = Thunder.new(owner_player, skills, aura.data.shock)
	vajra = Vajra.new(owner_player, skills[Vajra.SKILL].thunder, thunder)
	judgment = Judgment.new(owner_player, skills[Judgment.SKILL].thunder, thunder)
	eye = Eye.new(owner_player, skills[Eye.SKILL].eye)
	spin = Spin.new(owner_player, skills[WAVESPINAREA])
	prewarm_first_segments(EFFECTS_PATH, SUPPORTED)
	# 无双波的释放段（basic/strong）不在首段里，单独预热，避免松手瞬间才解 IMG。
	prewarm_skill_animations(EFFECTS_PATH, STANDALONEWAVE, 120)
	owner_player.tree_exiting.connect(_release_pull)
	owner_player.tree_exiting.connect(clear_world_objects)
	_wm_data = ConfigStore.read_dict(WAVEMARK_DATA)
	if is_instance_valid(owner_player._native_effect_player):
		var glyph_tracks: Array = skills[WAVEMARK].cutin.duplicate()
		for seal: Dictionary in _wm_data.get("seals", []):
			glyph_tracks.append(seal.add)
			glyph_tracks.append(seal.remove)
		owner_player._native_effect_player.call("prepare_tracks", owner_player, glyph_tracks)
	owner_player.tree_exiting.connect(clear_wavemark)
	owner_player.died.connect(clear_wavemark)
	owner_player.skills_changed.connect(_wavemark_profession_changed)
	owner_player.skill_used.connect(_wavemark_skill_used)
	var buffs: RefCounted = owner_player.get("_buffs")
	if buffs != null and buffs.has_signal("removed"):
		buffs.connect("removed", _wavemark_buff_removed)

enum Phase {
	EYE_CAST,
	EYE_START,
	EYE_ALTER,
	DOT_CAST,
	ORB_CAST,
	WM_CAST,
	GW_CAST,
	SW_READY,
	SW_BASIC,
	SW_STRONG,
	WS_CAST,
	RW_CAST,
	ELEMENT_CAST,
	VAJRA_CAST,
	VAJRA_END,
	GOD_CAST,
	NET_CAST,
	SHOCK_CAST,
	SHOCK_SMASH,
}

var phase: int = Phase.WM_CAST
## 无双波：蓄力与爆炸波
var _hold_action: String = "skill_z"
var _released: bool = false
var _charge_ms: float = 0.0
var _blast: Attack
var _vortex: Dictionary
## 无双波：吸附
var _pull_targets: Array[Dictionary] = []
var _pulling: bool = false
var _pull_elapsed_ms: float = 0.0
var _pull_duration_ms: float = 400.0
## 独立于施放动作的逐印实时时钟。普通收招/受击不清除常驻刻印。
var _wm_data: Dictionary = {}
var _wm_enabled: bool = false
var _wm_clock_ms: float = 0.0
var _wm_next_generation_ms: float = 0.0
var _wm_seals: Array[Dictionary] = []
var _wm_serial: int = 0
var _wm_mp_spent: float = 0.0
var _wm_speed_count: int = -1

func apply_attrs(attrs: Dictionary) -> void:
	aura.apply_attrs(attrs)
	if active and key == STANDALONEWAVE:
		var tp := clampi(int(player.config.get("passive_levels", {}).get("standalonewaveex", 0)), 0, int(_vortex.tp_max))
		var defense := float(_vortex.row[3]) * (1.0 + tp * float(_vortex.tp) / 100.0)
		attrs["equipment physical defense"] = float(attrs.get("equipment physical defense", 0.0)) + defense
	if _wm_enabled:
		attrs["magical attack"] = float(attrs.get("magical attack", 0.0)) + _wm_seals.size() * float(_wm_data.intelligence_per_seal)

func wavemark_state() -> Dictionary:
	return {"enabled": _wm_enabled, "count": _wm_seals.size(), "clock_ms": _wm_clock_ms,
		"seal_birth_ms": _wm_seals.map(func(seal: Dictionary) -> float: return float(seal.born_ms)),
		"intelligence_bonus": _wm_seals.size() * float(_wm_data.get("intelligence_per_seal", 0)),
		"cast_speed_percent": _wm_seals.size() * float(_wm_data.get("cast_speed_percent_per_seal", 0)),
		"mp_spent": _wm_mp_spent}

func _wavemark_profession_changed() -> void:
	if player.growtype_index != 4:
		clear_wavemark()

func _wavemark_buff_removed(buff_id: String) -> void:
	if buff_id == "wavemark" and _wm_enabled:
		clear_wavemark()

func _wavemark_skill_used(skill_key: String) -> void:
	if _wm_enabled and skill_key in _wm_data.get("confirmed_generation_skills", []):
		_add_wavemark_seal()

func _activate_wavemark() -> void:
	# 源客户端不能手关；重复起手既不关闭，也不重置旧印年龄/10秒周期。
	if _wm_enabled:
		return
	var buffs: RefCounted = player.get("_buffs")
	if buffs == null or _wm_data.is_empty():
		return
	_wm_enabled = true
	_wm_clock_ms = 0.0
	_wm_next_generation_ms = float(_wm_data.generation_interval_ms)
	_wm_mp_spent = 0.0
	buffs.call("apply", "wavemark", 0.0, 1.0, 0.0, WAVEMARK, true)
	for _i in int(_wm_data.get("initial_seals", 1)):
		_add_wavemark_seal()

func _add_wavemark_seal() -> void:
	if not _wm_enabled or _wm_seals.size() >= int(_wm_data.get("max_seals", 5)):
		return
	var used: Array[int] = []
	for seal: Dictionary in _wm_seals:
		used.append(int(seal.glyph))
	var glyph: int = 0
	while used.has(glyph):
		glyph += 1
	var visual: Node2D = load("res://main/player/NativeSkillEffects.gd").new()
	visual.name = "WaveMarkSeal%d" % _wm_serial
	_wm_serial += 1
	player.add_child(visual)
	visual.set("follow_owner_clock", false)
	if is_instance_valid(player._native_effect_player):
		visual.call("use_texture_cache", player._native_effect_player.get("_cache"))
	var definition: Dictionary = _wm_data.seals[glyph].add.duplicate(true)
	# 出现两帧后保持源最后一帧；保持和绕头椭圆均为工程表现映射。
	var frames: Array = definition.frames
	var hold: Dictionary = frames.back().duplicate(true)
	hold.delay = float(_wm_data.seal_lifetime_ms)
	frames.append(hold)
	visual.call("play_tracks", player, [definition])
	visual.set_process(false)
	_wm_seals.append({"born_ms": _wm_clock_ms, "glyph": glyph, "visual": visual})
	_sync_wavemark_speed()
	_update_wavemark_visuals()

func _sync_wavemark_speed() -> void:
	if _wm_speed_count == _wm_seals.size():
		return
	_wm_speed_count = _wm_seals.size()
	if _wm_seals.is_empty():
		player.remove_speed_bonus(WAVEMARK_SPEED_SOURCE)
	else:
		player.set_speed_bonus_percent(WAVEMARK_SPEED_SOURCE,
			{"cast speed": _wm_seals.size() * float(_wm_data.cast_speed_percent_per_seal)})

func _update_wavemark_visuals() -> void:
	for i in _wm_seals.size():
		var seal: Dictionary = _wm_seals[i]
		var visual: Node2D = seal.visual
		if not is_instance_valid(visual):
			continue
		var angle: float = _wm_clock_ms / 1800.0 + TAU * float(i) / float(_wm_seals.size())
		visual.position = player.buff_head_position() + Vector2(cos(angle) * 30.0, sin(angle) * 9.0 - 12.0)
		visual.call("update_at", _wm_clock_ms - float(seal.born_ms))

func _tick_wavemark(delta: float) -> void:
	if not _wm_enabled:
		return
	var buffs: RefCounted = player.get("_buffs")
	if player.growtype_index != 4 or buffs == null or not bool(buffs.call("has", "wavemark")):
		clear_wavemark()
		return
	if player.stats == null:
		clear_wavemark()
		return
	var cost: float = maxf(0.0, delta) * SkillData.effective_mp_cost(float(_wm_data.get("maintain_mp_per_second", 0)))
	if cost > 0.0:
		var old_mp: float = player.stats.mp
		player.stats.mp = maxf(0.0, old_mp - cost)
		_wm_mp_spent += old_mp - player.stats.mp
		if int(old_mp) != int(player.stats.mp):
			player.mp_changed.emit(old_mp, player.stats.mp, player.stats.mp_max)
		if is_zero_approx(player.stats.mp):
			clear_wavemark()
			return
	var target_ms: float = _wm_clock_ms + maxf(0.0, delta) * 1000.0
	# 按事件时间先到期再生成，避免不同FPS在30秒边界短暂堆出第4印。
	while _wm_clock_ms < target_ms - 0.000001:
		var event_ms: float = minf(target_ms, _wm_next_generation_ms)
		for seal: Dictionary in _wm_seals:
			event_ms = minf(event_ms, float(seal.born_ms) + float(_wm_data.seal_lifetime_ms))
		_wm_clock_ms = event_ms
		for i in range(_wm_seals.size() - 1, -1, -1):
			if _wm_clock_ms - float(_wm_seals[i].born_ms) >= float(_wm_data.seal_lifetime_ms) - 0.000001:
				var visual: Node2D = _wm_seals[i].visual
				if is_instance_valid(visual):
					visual.queue_free()
				_wm_seals.remove_at(i)
		if _wm_clock_ms >= _wm_next_generation_ms - 0.000001:
			_wm_next_generation_ms += float(_wm_data.generation_interval_ms)
			_add_wavemark_seal()
	_sync_wavemark_speed()
	_update_wavemark_visuals()

func clear_wavemark() -> void:
	_wm_enabled = false
	for seal: Dictionary in _wm_seals:
		var visual: Node2D = seal.visual
		if is_instance_valid(visual):
			visual.queue_free()
	_wm_seals.clear()
	_wm_speed_count = -1
	player.remove_speed_bonus(WAVEMARK_SPEED_SOURCE)
	var buffs: RefCounted = player.get("_buffs")
	if buffs != null and bool(buffs.call("has", "wavemark")):
		buffs.call("remove", "wavemark")

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key) or (eye.enabled and Eye.ALTER.has(skill_key))

func ready_for(id: String) -> bool:
	if id == Eye.SKILL:
		return aura.buffs.has("dotarea") and not eye.enabled
	if id == Vajra.SKILL:
		return vajra.mode in [Vajra.Mode.NONE, Vajra.Mode.FOLLOW]
	if id == STANDALONEWAVE:
		return aura.ready_for_blast()
	if id == WAVESPINAREA:
		return _wm_enabled and not _wm_seals.is_empty()
	return true

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		push_warning("阿修罗控制器：%s 未施放（当前状态 %d 不是待机/移动）" % [skill.skill_id, player.current_state])
		return true
	if not ready_for(skill.skill_id):
		return true
	if skill.skill_id == Thunder.NET and thunder.net_active():
		thunder.detonate()
		return true
	if skill.skill_id == Vajra.SKILL and vajra.mode == Vajra.Mode.FOLLOW:
		if cancel_attack:
			player._cancel_normal_attack()
		player.velocity = Vector2.ZERO
		# 直接用终结动作进入状态，避免首帧重新派发召唤喊声。
		var finish_skill := skill.duplicate() as SkillData
		finish_skill.animation_name = "vajrafinish"
		finish_skill.animation_names.assign(["vajrafinish"])
		_enter_skill_active(finish_skill)
		_enter_phase(Phase.VAJRA_END, true)
		return true
	if not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	_release_pull()
	_released = false
	_charge_ms = 0.0
	_hold_action = _find_hold_action(skill.skill_id)
	player.velocity = Vector2.ZERO
	if skill.skill_id == Aura.DOT and aura.buffs.has("dotarea"):
		aura.toggle()
		player.skill_used.emit(Aura.DOT)
		return true
	if eye.enabled and Eye.ALTER.has(skill.skill_id):
		var altered := skill.duplicate() as SkillData
		altered.animation_name = Eye.ALTER[skill.skill_id]
		altered.animation_names.assign([altered.animation_name])
		_enter_skill_active(altered)
		_enter_phase(Phase.EYE_ALTER, true)
		player.skill_used.emit(key)
		return true
	_enter_skill_active(skill)
	var initial := Phase.WM_CAST
	if skill.skill_id == Aura.DOT:
		initial = Phase.DOT_CAST
		player._emit_skill_audio_id("SM_KILL_WAVE")
	elif skill.skill_id == ORB:
		initial = Phase.ORB_CAST
	elif skill.skill_id == GRANDWAVE:
		initial = Phase.GW_CAST
	elif skill.skill_id == STANDALONEWAVE:
		initial = Phase.SW_READY
	elif skill.skill_id == WAVESPINAREA:
		initial = Phase.WS_CAST
	elif skill.skill_id == RELEASEWAVE:
		initial = Phase.RW_CAST
	elif elements.data.has(skill.skill_id):
		initial = Phase.ELEMENT_CAST
	elif skill.skill_id == Shock.SKILL:
		initial = Phase.SHOCK_CAST
	elif skill.skill_id == Thunder.NET:
		initial = Phase.NET_CAST
	elif skill.skill_id == Vajra.SKILL:
		initial = Phase.VAJRA_CAST
	elif skill.skill_id == Judgment.SKILL:
		initial = Phase.GOD_CAST
	elif skill.skill_id == Eye.SKILL:
		initial = Phase.EYE_CAST
	_enter_phase(initial, true)
	player.skill_used.emit(key)
	return true

## 已发出的攻击独立运行。死亡、换职和离树时立即撤判定，并回收对象。
func clear_world_objects() -> void:
	aura.clear()
	waves.clear()
	elements.clear()
	shock.clear()
	thunder.clear()
	vajra.clear()
	judgment.clear()
	eye.clear()
	_clear_standalonewave()
	spin.stop()

func _clear_standalonewave() -> void:
	if is_instance_valid(_blast):
		_blast.stop()
		_blast.queue_free()
	_blast = null

func phase_name() -> String:
	match phase:
		Phase.EYE_CAST: return "EYE_CAST"
		Phase.EYE_START: return "EYE_START"
		Phase.EYE_ALTER: return "EYE_ALTER"
		Phase.DOT_CAST: return "DOT_CAST"
		Phase.VAJRA_CAST: return "VAJRA_CAST"
		Phase.VAJRA_END: return "VAJRA_END"
		Phase.GOD_CAST: return "GOD_CAST"
		Phase.NET_CAST: return "NET_CAST"
		Phase.SHOCK_CAST: return "SHOCK_CAST"
		Phase.SHOCK_SMASH: return "SHOCK_SMASH"
		Phase.ELEMENT_CAST: return "ELEMENT_CAST"
		Phase.ORB_CAST: return "ORB_CAST"
		Phase.WM_CAST: return "WM_CAST"
		Phase.GW_CAST: return "GW_CAST"
		Phase.SW_READY: return "SW_READY"
		Phase.SW_BASIC: return "SW_BASIC"
		Phase.SW_STRONG: return "SW_STRONG"
		Phase.WS_CAST: return "WS_CAST"
		Phase.RW_CAST: return "RW_CAST"
	return "NONE"

func process(delta: float) -> bool:
	_tick_wavemark(delta)
	if _pulling and player._hitstop_scale() > 0.0:
		_advance_standalonewave_pull(delta)
	if is_instance_valid(_blast) and not _blast.finished:
		_blast.advance(delta)
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	var dt_ms: float = delta * 1000.0
	elapsed_ms += dt_ms
	match phase:
		Phase.EYE_CAST:
			if elapsed_ms >= float(eye.data.cast_ms):
				_enter_phase(Phase.EYE_START)
			elif player.animated_sprite.frame < 5:
				_advance_body(delta)
		Phase.ORB_CAST:
			_advance_body(delta)
		Phase.WM_CAST:
			# 施放控制帧与举臂动作分开计时，投印后还原待机姿势。
			if elapsed_ms >= float(_wm_data.cast_ms) and not _wm_enabled:
				_activate_wavemark()
			_advance_body(delta)
		Phase.DOT_CAST:
			if elapsed_ms >= float(aura.data.cast_ms):
				aura.toggle()
				finish()
			elif player.animated_sprite.frame < 3:
				_advance_body(delta)
		Phase.SW_READY:
			_charge_ms += dt_ms
			_advance_body(delta)
			var held: bool = Input.is_action_pressed(_hold_action) or Input.is_action_pressed("skill_z")
			if _charge_ms + 0.0001 >= float(_vortex.static[0]) and (_released or not held or _charge_ms >= SW_MAX_CHARGE_MS):
				_enter_phase(Phase.SW_STRONG if _charge_ms >= SW_STRONG_CHARGE_MS else Phase.SW_BASIC)
		Phase.WS_CAST:
			if spin.tick(delta):
				finish()
			elif active and (player.animated_sprite.frame < 3 or spin.exploded):
				_advance_body(delta)
		Phase.GW_CAST:
			if waves.cast_tick(delta, _add_wavemark_seal):
				_advance_body(delta)
		Phase.RW_CAST:
			if elapsed_ms >= 490.0:
				finish()
			elif player.animated_sprite.frame < 3:
				_advance_body(delta)
		_:
			_advance_body(delta)
	return true

func release(skill_key: String) -> void:
	if active and skill_key == key:
		_released = true
		if key == GRANDWAVE:
			waves.release_cast()

func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	var names: Array = ["wave"]
	match target:
		Phase.DOT_CAST, Phase.RW_CAST, Phase.WM_CAST: names = ["basic_throw1"]
		Phase.EYE_CAST: names = ["waveeyecast"]
		Phase.EYE_START: names = ["waveeyestart"]
		Phase.EYE_ALTER: names = [Eye.ALTER[key]]
		Phase.VAJRA_CAST: names = ["vajracast"]
		Phase.VAJRA_END: names = ["vajrafinish"]
		Phase.GOD_CAST: names = ["lightninggod"]
		Phase.NET_CAST: names = ["indaramang"]
		Phase.SHOCK_CAST: names = ["shockwaveareacast"]
		Phase.SHOCK_SMASH: names = ["shockwaveareasmash"]
		Phase.ORB_CAST: names = ["reflectguard"]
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
	if target != Phase.EYE_ALTER and not fx.is_empty():
		var has_world_renderer: bool = target in [Phase.RW_CAST, Phase.GW_CAST, Phase.SW_BASIC, Phase.SW_STRONG, Phase.WS_CAST]
		player._play_skill_effect(fx, 0, "", player._get_skill_effect_variant(player.current_skill_data), has_world_renderer)
	match target:
		Phase.EYE_START:
			eye.activate()
		Phase.EYE_ALTER:
			eye.alter(key)
		Phase.VAJRA_CAST:
			vajra.summon()
		Phase.VAJRA_END:
			vajra.finish_cloud(true)
		Phase.GOD_CAST:
			judgment.summon()
		Phase.SHOCK_SMASH:
			shock.slam()
		Phase.GW_CAST:
			waves.prepare(_hold_action)
		Phase.RW_CAST:
			waves.burst()
		Phase.WM_CAST:
			if is_instance_valid(_cutin):
				_cutin.call("retire")
			var top := player.get_canvas_transform().affine_inverse() * Vector2.ZERO
			var tracks: Array = player._native_skill_timeline(EFFECTS_PATH).skills[WAVEMARK].cutin
			_cutin = spawn_skill_object(tracks, Vector2(player.global_position.x, top.y), 1.0)
			player._emit_skill_audio_id("SM_WAVE_CARVING")
			player._emit_skill_audio_id("WAVE_CARVING")
		Phase.SW_READY:
			player._emit_skill_audio_id("SM_MUSSANG_START")
			player._emit_skill_audio_id("MUSSANG_START")
		Phase.SW_BASIC, Phase.SW_STRONG:
			var strong := target == Phase.SW_STRONG
			player._emit_skill_audio_id("SM_MUSSANG_STRONG" if strong else "SM_MUSSANG_WEAK")
			player._emit_skill_audio_id("MUSSANG_ATK_02" if strong else "MUSSANG_ATK_01")
			_start_standalonewave_pull(strong)
			_spawn_standalonewave(strong)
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
# 无双波
# ============================================================================

func _spawn_standalonewave(strong: bool) -> void:
	_clear_standalonewave()
	# 固定沙包可被冲击波命中，不能像普通敌人一样改变其位置。
	var count := _pull_targets.size()
	for n: Node in player.get_tree().get_nodes_in_group("training_targets"):
		if n is BaseEnemy and player.global_position.distance_to(n.global_position) <= SW_PULL_RADIUS:
			count += 1
	if count <= 0:
		return
	var row: Array = _vortex.row
	var extra := mini(count, int(_vortex.static[4]))
	var source: Dictionary = _vortex.wave.duplicate(true)
	source.damage_multipliers = [(float(row[1]) + extra * float(row[2])) / 100.0]
	var facing := player._facing_sign()
	source.attacks[0].knockback = Vector2(facing * 250, -40)
	var point := player.global_position + Vector2(facing * SW_SPAWN_X, 0)
	_blast = Attack.new()
	player.add_child(_blast)
	_blast.set_process(false)
	_blast.setup(player, source, point, facing, 360.0 if strong else 0.0)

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

# ============================================================================
# 不动明王阵
# ============================================================================

func normal_attack_frame_changed() -> void:
	eye.normal_frame()

func frame_changed() -> void:
	if active and phase == Phase.NET_CAST and not queued and player.animated_sprite.animation == &"indaramang" and player.animated_sprite.frame >= int(thunder.net.frame):
		queued = true
		thunder.cast_net()
	if active and phase == Phase.ELEMENT_CAST and not queued and player.animated_sprite.animation == &"wave" and player.animated_sprite.frame >= int(elements.data[key].send_frame):
		queued = true
		elements.send(key)
	if active and phase == Phase.ORB_CAST and key == ORB and not queued and player.animated_sprite.animation == &"reflectguard" and player.animated_sprite.frame >= 8:
		# reflectguard.ani 第8帧标记65534。无印时也可按快捷栏直接发射。
		queued = true
		waves.send_orb(_wm_seals.size())
		_consume_seals()

func _spawn_wavespinarea() -> void:
	spin.start(_wm_seals.size())
	_consume_seals()

func _consume_seals() -> void:
	# 发动时消费现有印，常驻生成时钟独立保留。
	for seal: Dictionary in _wm_seals:
		if is_instance_valid(seal.visual):
			seal.visual.queue_free()
	_wm_seals.clear()
	_sync_wavemark_speed()

# ============================================================================
## 引导阵体和吸附随中断关闭，已发出的独立攻击继续推进。
func finish(change_state: bool = true) -> void:
	waves.end_charge()
	spin.stop()
	_release_pull()
	super.finish(change_state)

func animation_finished() -> bool:
	if not active:
		return false
	match phase:
		Phase.EYE_CAST:
			pass # 原动作短于施放时间，最后一帧保持至读条完成。
		Phase.SHOCK_CAST:
			_enter_phase(Phase.SHOCK_SMASH)
		Phase.DOT_CAST:
			pass # 由地下城施放时间收招。
		Phase.WM_CAST:
			_activate_wavemark()
			finish()
		Phase.SW_READY:
			# 3000ms 蓄力帧会被项目的 hold 压缩到 0.5s；动画播完不代表蓄力结束，
			# 由 process 按按键 / 上限决定释放，这里不切换阶段。
			pass
		Phase.WS_CAST:
			# 爆炸尾帧由阵体独立驱动。
			pass
		Phase.RW_CAST:
			pass
		_:
			finish()
	return true
