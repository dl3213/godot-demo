extends "res://main/player/SkillControllerBase.gd"
## 鬼泣：布雷德、冥祭之沼、死亡墓碑、墓碑三绝阵及卡洛持续附身。
##
## 证据（神迹新生当前 Script.pvf 明文 `sqr/character/swordman/bladephantomex/bladephantomex.nut`）：
##  - `.skl [static data] = [170, 100, 170]`
##    `intData(240,0)=170` = 跳跃高度；`intData(240,1)=100` = 水平偏移
##  - 子状态 0=起手(anim156) → 结束按左右方向取 **±100** 偏移 → 1=跳跃(157)：
##    `sq_findNearLinearMovableXPos` 把 X 直接挪到目标点、Z 设为 170（瞬时）
##    → 2=斩击(158，生成地裂对象) → `STATE_JUMP` 落回地面
## 原 OBJ/ANI/ATK 与来源哈希见 native_soulbender_objects.json。
## 原24370程序控制见 sqr/common_object/share_obj/swordman/{setcustomdata,setstate,else,procappend}.nut。
## 工程边界：无等级系统固定读取原PVE等级1；卡洛发射绑普攻首攻击帧、再次施放进终结。
## 上述卡洛输入触发、冥祭吸附步长的60Hz换算不是原机逐帧采样结果；未伪造空缺素材。

const PREFIX := "skill/swordman/"
const DESCENT := PREFIX + "swordman_bladephantomex.skl"
const PHANTOM := PREFIX + "swordman_bladephantom.skl"
const PhantomField := preload("res://main/player/GhostKnight_male/BladePhantomField.gd")
const Zig := preload("res://main/player/GhostKnight_male/ZigAdvent.gd")
const ZIG := PREFIX + "swordman_zigadvent.skl"
const BLACHE := PREFIX + "blache.skl"
const Hell := preload("res://main/player/GhostKnight_male/SlashOfHell.gd")
var hell: Hell
var _blache: Dictionary
var _blache_cast_ms: float
var zig: Zig
var field: PhantomField
const KALLA := PREFIX + "kalla.skl"
const TOMBSTONESWAMP := PREFIX + "swordman_tombstoneswamp.skl"
const TRIANGLE := PREFIX + "tombstonerainex.skl"
const RAIN := PREFIX + "tombstonerain.skl"
const BOOM := PREFIX + "swordman_slashofboom.skl"
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"
const OBJECTS_PATH := "res://main/player/GhostKnight_male/native_soulbender_objects.json"
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const EffectRenderer := preload("res://main/player/NativeSkillEffects.gd")

const GhostField := preload("res://main/player/GhostKnight_male/GhostField.gd")
const Wards := preload("res://main/player/GhostKnight_male/GhostWards.gd")
const SAYA := PREFIX + "saya.skl"
const ICE := PREFIX + "sayaex.skl"
const RASA := PREFIX + "epidemicrasa.skl"
const BREMEN := PREFIX + "bremen.skl"
const DARK_SLASH := PREFIX + "mingyanjian.skl"
const HERO := PREFIX + "ghost/hero.skl"
const SUPPORTED: Array[String] = [DARK_SLASH, HERO, SAYA, ICE, RASA, BREMEN, Wards.MOON, Wards.KEIGA,
	Hell.SKILL, BLACHE, ZIG, PHANTOM, DESCENT, KALLA, TOMBSTONESWAMP, TRIANGLE, RAIN, BOOM]
var fields: Dictionary[String, GhostField] = {}
var wards: Wards
var _cast_sources: Dictionary
var _summon_ms: float
var _slash: Dictionary
var _hero: Dictionary
var _spirit := ""

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	_object_data = ConfigStore.read_dict(OBJECTS_PATH)
	var skills: Dictionary = player._native_skill_timeline(EFFECTS_PATH).get("skills", {})
	wards = Wards.new(player, skills)
	_slash = skills.get(DARK_SLASH, {}).get("slash", {})
	_hero = skills.get(HERO, {}).get("hero", {})
	_cast_sources = wards.sources.duplicate()
	for id: String in [SAYA, ICE, RASA, BREMEN]:
		_cast_sources[id] = skills.get(id, {}).get("field", {})
		fields[id] = GhostField.new(player, id, _cast_sources[id])
	field = PhantomField.new(player, skills.get(PHANTOM, {}).get("field", {}))
	zig = Zig.new(player, skills.get(ZIG, {}).get("zig", {}))
	_blache = skills.get(BLACHE, {}).get("blache", {})
	hell = Hell.new(player, skills.get(Hell.SKILL, {}).get("hell", {}))
	_triangle = skills.get(TRIANGLE, {}).get("tombs", {})
	_rain = skills.get(RAIN, {}).get("rain", {})
	_flame = skills.get(KALLA, {}).get("flame", {})
	_explosion = skills.get(BOOM, {}).get("explosion", {})
	_descent = skills.get(DESCENT, {}).get("descent", {})
	_swamp_tracks = skills.get(TOMBSTONESWAMP, {}).get("object_tracks", [])
	owner_player._attack_box_node().hit_resolved.connect(_melee_flame)
	owner_player.tree_exiting.connect(clear_flames)
	owner_player.tree_exiting.connect(_stop_rain_loop)
	prepare_tombstones()
	prewarm_first_segments(EFFECTS_PATH, SUPPORTED)
	var buffs: RefCounted = owner_player.get("_buffs")
	if buffs != null:
		buffs.connect("removed", _on_buff_removed)

## 卡洛召唤后自由行动，持续时间取原 SKL 等级1；再次施放进入终结。

## 落地用项目世界重力（与 backstep/jump 同一套 -1500）
const FALL_GRAVITY := 1500.0

enum Phase {
	DARK_READY,
	DARK_ONE,
	DARK_TWO,
	DARK_THREE,
	DARK_END,
	HERO_PREPARE,
	HERO_RELEASE,
	SUMMON_CAST,
	SUMMON_RELEASE,
	HELL_CAST,
	BLACHE_CAST,
	BLACHE_SMASH,
	ZIG_CAST,
	FIELD_CAST,
	BP_CAST,
	BP_JUMP,
	BP_SLASH,
	BP_FALL,
	K_CAST,
	K_RELEASE,
	K_READY,
	K_HIT1,
	K_HIT2,
	K_HIT3,
	TB_CAST,
	TRIANGLE_CAST,
	RAIN_CAST,
	RAIN_CHANNEL,
	BOOM_READY,
	BOOM_ATTACK,
}

var phase: int = Phase.BP_CAST
var _object_data: Dictionary = {}
var _triangle: Dictionary = {}
var _stones: Array[Node2D] = []
var _rain: Dictionary = {}
var _explosion: Dictionary = {}
var _descent: Dictionary
var _swamp_tracks: Array
var _swamp_shaken := false
var _air_cast := false
var _takeoff_x := 0.0
var _shade: Polygon2D
var _flash: Polygon2D
var _crack: Node2D
var _blast_ms := -1.0
var _rain_cast_ms: float
var _rain_origin: Vector2
var _rain_tp: int
var _rain_count: int
var _rain_sound: int = -1
var _spawned_for_phase: bool = false
var _kalla_aura: Node2D
var _kalla_attack_animation: String = ""
var _kalla_attack_frame: int = -1
var _kalla_shot: bool = false
var _flame: Dictionary
var _fire: Array[Dictionary] = []
var _kalla_cast_ms: float
var _advance_left: float

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key)

func prepare_tombstones() -> void:
	if player.growtype_index != 2 or not is_instance_valid(player._native_effect_player):
		return
	if not _explosion.is_empty():
		player._native_effect_player.prepare_tracks(player, _explosion.tracks)
	field.prepare()
	zig.prepare()
	hell.prepare()
	for data: Dictionary in _cast_sources.values():
		for part: String in ["appear", "ghost", "moon", "ready", "startup"]:
			if data.has(part):
				player._native_effect_player.prepare_tracks(player, data[part])
	if not _blache.is_empty():
		for tracks: Array in [_blache.cutin, _blache.start, _blache.floor, _blache.splash, _blache.monster.tracks]:
			player._native_effect_player.prepare_tracks(player, tracks)
	# 同一角色的纹理缓存上限为512，优先准备起手与首轮循环，避免换职时将前面刚预热的层挤掉。
	for part: String in ["floor", "dust", "trail", "ghost"]:
		player._native_effect_player.prepare_tracks(player, _descent.get(part, []))
	for track: Dictionary in _swamp_tracks:
		if float(track.start_ms) < 1000.0:
			player._native_effect_player.prepare_tracks(player, [track])
	for source: Dictionary in [_rain.get("stone", {}), _triangle.get("fall", {}), _triangle.get("blast", {})]:
		player._native_effect_player.prepare_tracks(player, source.get("tracks", []))

func descent_ready() -> bool:
	return not _descent.is_empty() and (player.current_state != player.State.Jump or
		(player.jump_z > 0.0 and player.jump_z <= float(_descent.max_z)))

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if skill.skill_id == ZIG and zig.recast():
		return true
	if skill.skill_id == PHANTOM:
		if field.data.is_empty():
			push_warning("幽魂之布雷德缺少原阵体数据")
			return true
		if field.recast():
			return true
		# 239 允许在指定其他技能动作中直接放阵。这里只开放已核对的 237 和 240。
		if active and key in [BOOM, DESCENT] and _check_and_pay(skill):
			field.summon()
			player._emit_skill_audio_id("SM_PHANTOMBLADE")
			player.skill_used.emit(PHANTOM)
			return true
	if active:
		return true
	if _cast_sources.has(skill.skill_id) and _cast_sources[skill.skill_id].is_empty():
		push_warning("缺少鬼神原生召唤数据：" + skill.skill_id)
		return true
	if (skill.skill_id == DARK_SLASH and _slash.is_empty()) or (skill.skill_id == HERO and _hero.is_empty()):
		push_warning("缺少鬼泣子状态数据：" + skill.skill_id)
		return true
	if skill.skill_id == Hell.SKILL and hell.data.is_empty():
		push_warning("鬼斩炼狱缺少 24370 原生数据")
		return true
	if skill.skill_id == BLACHE and _blache.is_empty():
		push_warning("怖拉修缺少原生沼泽和本体数据")
		return true
	if skill.skill_id == BOOM and _explosion.is_empty():
		push_warning("鬼斩·狂怒缺少原生爆炸对象")
		return true
	if skill.skill_id == RAIN and _rain.is_empty():
		push_warning("死亡墓碑缺少原生对象数据")
		return true
	if skill.skill_id == DESCENT and _descent.is_empty():
		push_warning("幽魂降临·式缺少原生跳跃数据")
		return true
	var air := skill.skill_id == DESCENT and player.current_state == player.State.Jump and player.jump_z > 0.0
	if skill.skill_id == DESCENT and not descent_ready():
		return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack and not air:
		push_warning("鬼泣控制器：%s 未施放（当前状态 %d 不是待机/移动）" % [skill.skill_id, player.current_state])
		return true
	if skill.skill_id == TRIANGLE:
		if _triangle.is_empty():
			push_warning("墓碑三绝阵缺少原生对象数据")
			return true
		if _try_detonate_triangle():
			return true
	var finishing_kalla: bool = skill.skill_id == KALLA and _kalla_active()
	if not finishing_kalla and not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	player.velocity = Vector2.ZERO
	_air_cast = air
	if air:
		var air_skill := skill.duplicate() as SkillData
		air_skill.animation_names = ["bladephantomex_jump_body"]
		_enter_skill_active(air_skill)
		_enter_phase(Phase.BP_JUMP, true)
	elif finishing_kalla:
		_end_kalla()
		# 不先播放 kallaland 再切准备，避免再次施放时重复召唤动作与帧0喊声。
		var finish_skill := skill.duplicate() as SkillData
		finish_skill.animation_names = ["kallafinishready"]
		_enter_skill_active(finish_skill)
		_enter_phase(Phase.K_READY, true)
	else:
		_enter_skill_active(skill)
		_enter_phase(_initial_phase(skill.skill_id), true)
	player.skill_used.emit(key)
	return true

func _initial_phase(skill_key: String) -> int:
	if skill_key == DARK_SLASH:
		return Phase.DARK_READY
	if skill_key == HERO:
		return Phase.HERO_PREPARE
	if _cast_sources.has(skill_key):
		return Phase.SUMMON_CAST
	if skill_key == Hell.SKILL:
		return Phase.HELL_CAST
	if skill_key == BLACHE:
		return Phase.BLACHE_CAST
	if skill_key == ZIG:
		return Phase.ZIG_CAST
	if skill_key == PHANTOM:
		return Phase.FIELD_CAST
	if skill_key == BOOM:
		return Phase.BOOM_READY
	if skill_key == RAIN:
		return Phase.RAIN_CAST
	if skill_key == TRIANGLE:
		return Phase.TRIANGLE_CAST
	if skill_key == KALLA:
		return Phase.K_CAST
	return Phase.TB_CAST if skill_key == TOMBSTONESWAMP else Phase.BP_CAST

func phase_name() -> String:
	match phase:
		Phase.DARK_READY, Phase.DARK_ONE, Phase.DARK_TWO, Phase.DARK_THREE, Phase.DARK_END, Phase.HERO_PREPARE, Phase.HERO_RELEASE:
			return Phase.keys()[phase]
		Phase.HELL_CAST: return "HELL_CAST"
		Phase.SUMMON_CAST: return "SUMMON_CAST"
		Phase.SUMMON_RELEASE: return "SUMMON_RELEASE"
		Phase.BLACHE_CAST: return "BLACHE_CAST"
		Phase.BLACHE_SMASH: return "BLACHE_SMASH"
		Phase.ZIG_CAST: return "ZIG_CAST"
		Phase.FIELD_CAST: return "FIELD_CAST"
		Phase.BOOM_READY: return "BOOM_READY"
		Phase.BOOM_ATTACK: return "BOOM_ATTACK"
		Phase.BP_CAST: return "BP_CAST"
		Phase.BP_JUMP: return "BP_JUMP"
		Phase.BP_SLASH: return "BP_SLASH"
		Phase.BP_FALL: return "BP_FALL"
		Phase.K_CAST: return "K_CAST"
		Phase.K_RELEASE: return "K_RELEASE"
		Phase.K_READY: return "K_READY"
		Phase.K_HIT1: return "K_HIT1"
		Phase.K_HIT2: return "K_HIT2"
		Phase.K_HIT3: return "K_HIT3"
		Phase.TB_CAST: return "TB_CAST"
		Phase.TRIANGLE_CAST: return "TRIANGLE_CAST"
		Phase.RAIN_CAST: return "RAIN_CAST"
		Phase.RAIN_CHANNEL: return "RAIN_CHANNEL"
	return "NONE"

func process(delta: float) -> bool:
	if is_instance_valid(_kalla_aura) and (not _kalla_active() or player.growtype_index != 2):
		_end_kalla()
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	elapsed_ms += delta * 1000.0
	match phase:
		Phase.SUMMON_CAST:
			player._buff_cast_indicator.update_cast(elapsed_ms, _summon_ms)
			_advance_body(delta)
			if elapsed_ms + 0.00001 >= _summon_ms:
				player._buff_cast_indicator.complete()
				_enter_phase(Phase.SUMMON_RELEASE)
			return true
		Phase.BLACHE_CAST:
			player._buff_cast_indicator.update_cast(elapsed_ms, _blache_cast_ms)
			_advance_body(delta)
			if elapsed_ms >= _blache_cast_ms:
				player._buff_cast_indicator.complete()
				_enter_phase(Phase.BLACHE_SMASH)
			return true
		Phase.FIELD_CAST:
			if not _spawned_for_phase:
				player._buff_cast_indicator.update_cast(elapsed_ms * player._anim_speed_normal, float(field.data.cast_ms))
			_advance_body(delta)
			return true
		Phase.RAIN_CAST:
			player._buff_cast_indicator.update_cast(elapsed_ms, _rain_cast_ms)
			_advance_body(delta)
			if elapsed_ms >= _rain_cast_ms:
				var remaining := elapsed_ms - _rain_cast_ms
				player._buff_cast_indicator.complete()
				_enter_phase(Phase.RAIN_CHANNEL)
				elapsed_ms = remaining
				_drop_rain()
			return true
		Phase.RAIN_CHANNEL:
			_advance_body(delta)
			_drop_rain()
			if elapsed_ms >= float(_rain.duration_ms):
				finish()
			return true
		Phase.K_CAST:
			player._buff_cast_indicator.update_cast(elapsed_ms, _kalla_cast_ms)
			_advance_body(delta)
			if elapsed_ms >= _kalla_cast_ms:
				player._buff_cast_indicator.complete()
				_start_kalla()
				_enter_phase(Phase.K_RELEASE)
			return true
		Phase.K_HIT1, Phase.K_HIT2, Phase.K_HIT3:
			# 神迹新生实测第二次 Shift 不按 X 也打满三段，前进总步幅按录像映射约 50px。
			var step := minf(_advance_left, delta * 200.0 * player._anim_speed_normal)
			player.playable.move_native_horizontal(player._facing_sign(), step)
			_advance_left -= step
			_advance_body(delta)
			return true
		_:
			_advance_body(delta)
			return true

func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	_spawned_for_phase = false
	player._skill_anim_queue.assign(_phase_anim(target))
	player._skill_anim_total = 1
	player._skill_combo_step = 0
	if not first:
		player._play_animation(player.State.SkillActive)
	var fx: Dictionary = player._get_skill_effect_cfg(key)
	if not fx.is_empty() and key not in [TOMBSTONESWAMP, TRIANGLE, RAIN, PHANTOM]:
		player._play_skill_effect(fx, 0, "", player._get_skill_effect_variant(player.current_skill_data))
	_on_phase_started(target)

func _phase_anim(target: int) -> Array:
	match target:
		Phase.DARK_READY, Phase.DARK_ONE, Phase.DARK_TWO, Phase.DARK_THREE, Phase.DARK_END:
			return [_slash.order[target - Phase.DARK_READY]]
		Phase.HERO_PREPARE: return ["basic_throw1"]
		Phase.HERO_RELEASE: return ["basic_throw2"]
		Phase.SUMMON_CAST: return ["basic_throw1"]
		Phase.SUMMON_RELEASE: return ["basic_throw2"]
		Phase.HELL_CAST: return ["slashofhell"]
		Phase.BLACHE_CAST: return ["blachecast"]
		Phase.BLACHE_SMASH: return ["blachesmash"]
		Phase.ZIG_CAST: return ["zigadvent_new"]
		Phase.FIELD_CAST: return ["grab"]
		Phase.BOOM_READY: return ["slashofboom_ready"]
		Phase.BOOM_ATTACK: return ["slashofboom_attack"]
		Phase.BP_CAST: return ["bladephantomex_cast_body"]
		Phase.BP_JUMP: return ["bladephantomex_jump_body"]
		Phase.BP_SLASH: return ["bladephantomex_slash_body"]
		Phase.BP_FALL: return ["Jump"]
		Phase.K_CAST: return ["basic_throw1"]
		Phase.K_RELEASE: return ["basic_throw2"]
		Phase.K_READY: return ["kallafinishready"]
		Phase.K_HIT1: return ["kallafinish1"]
		Phase.K_HIT2: return ["kallafinish2"]
		Phase.K_HIT3: return ["kallafinish3"]
		Phase.TB_CAST: return ["tombstoneswamp_body"]
		Phase.TRIANGLE_CAST: return ["tombstoneex"]
		Phase.RAIN_CAST: return ["basic_summon1"]
		Phase.RAIN_CHANNEL: return ["basic_throw1"]
	return ["bladephantomex_cast_body"]

func _on_phase_started(target: int) -> void:
	elapsed_ms = 0.0
	match target:
		Phase.DARK_END:
			CombatCamera.request(player, "mingyanjian_end")
		Phase.HERO_PREPARE:
			_spirit = _consume_field()
		Phase.HERO_RELEASE:
			spawn_skill_object(_hero.summons[_spirit], player.global_position + Vector2(0, 48), player._facing_sign())
			if _spirit == "bremen":
				push_warning("普戾蒙降灵：原 passiveobject.lst 缺少 12275，未挂接命中追击")
			# 同一降灵刷新，异种对应独立 appendage。HUD 沿用职业图标。
			wards.buffs.call("apply", "hero_" + _spirit, _hero.duration_ms, 1.0, 0.0, PREFIX + _spirit + ".skl")
		Phase.SUMMON_CAST:
			_summon_ms = float(_cast_sources[key].cast_ms) / maxf(0.01, player.get_speed_rate("cast speed"))
			player._buff_cast_indicator.begin(key)
		Phase.SUMMON_RELEASE:
			if fields.has(key):
				fields[key].summon()
			else:
				wards.cast(key)
		Phase.HELL_CAST:
			hell.begin_cast()
		Phase.BLACHE_CAST:
			_blache_cast_ms = float(_blache.cast_ms) / maxf(0.01, player.get_speed_rate("cast speed"))
			player._buff_cast_indicator.begin(key)
			var bottom := player.get_canvas_transform().affine_inverse() * Vector2(0, player.get_viewport_rect().size.y)
			spawn_skill_object(_blache.cutin, bottom)
		Phase.BLACHE_SMASH:
			_summon_blache()
		Phase.ZIG_CAST:
			zig.cutin()
		Phase.FIELD_CAST:
			player._buff_cast_indicator.begin(key)
		Phase.BOOM_ATTACK:
			# 原状态 237 子状态 1 创建独立对象，爆炸留在原地，收招后仍播到 ANI 结束。
			var facing := player._facing_sign()
			var source := _explosion.duplicate(true)
			var attack: Dictionary = source.attacks[0]
			attack.knockback = Vector2(float(attack.push) * 0.5 * facing, -float(attack.lift) * 0.2)
			_spawn_attack_object(source, player.global_position + Vector2(float(source.forward) * facing, 47.0), facing)
			CombatCamera.request(player, "slashofboom")
		Phase.K_CAST:
			_kalla_cast_ms = float(_flame.cast_ms) / maxf(0.01, player.get_speed_rate("cast speed"))
			player._buff_cast_indicator.begin(key)
		Phase.K_HIT1, Phase.K_HIT2, Phase.K_HIT3:
			_advance_left = 20.0 if target == Phase.K_HIT1 else 15.0
		Phase.RAIN_CAST:
			_rain_cast_ms = float(_rain.cast_ms) / maxf(0.01, player.get_speed_rate("cast speed"))
			player._buff_cast_indicator.begin(key)
			player._emit_skill_audio_id("SM_TOMBSTONE")
		Phase.RAIN_CHANNEL:
			_rain_origin = player.global_position + Vector2(0.0, 47.0)
			_rain_count = 0
			_rain_tp = clampi(int(player.config.get("passive_levels", {}).get("tombstonerainexp", 0)), 0, int(_rain.tp_max))
			_rain_sound = AttackObject.play_loop(player, "P_TOMBSTONE_LOOP")
		Phase.TB_CAST:
			_swamp_shaken = false
		Phase.BP_CAST:
			_spawn_floor(_descent.floor)
		Phase.BP_JUMP:
			_start_jump()
		_:
			pass

## 冥祭之沼：身体flag1出生，世界轨道按原对象状态10→11→12→13独立播放。
## 原地板与墓碑全部锁出生点，收招、移动及再次施法不把旧对象移回施法者身上。
func _spawn_tombstones() -> void:
	if _swamp_tracks.is_empty():
		push_warning("冥祭之沼：缺少源 24370 状态10..13的 object_tracks")
		return
	var source: Dictionary = _object_data.get("tombstoneswamp", {}).duplicate(true)
	var offset: float = 0.0
	var direction: float = Input.get_axis("left", "right") * player._facing_sign()
	if direction > 0.5:
		offset = float(source.get("forward_offset", 0.0))
	elif direction < -0.5:
		offset = float(source.get("backward_offset", 0.0))
	var point: Vector2 = player.global_position + Vector2(offset * player._facing_sign(), 47.0)
	spawn_skill_object(_swamp_tracks, point, player._facing_sign())
	# SQR: state10/11吸附至ObjectTime=levelData[1]，state12原ANI360ms后进state13爆炸。
	var duration: float = float(source.get("duration_ms", 0.0))
	source["pull"] = {"duration_ms": duration, "range": source.get("adsorb_range", 0.0),
		"step_px": source.get("adsorb_level", 0.0)}
	source["tracks"] = [] # 视觉已由上方同点出生的原生对象轨道接管，不能重复播放终爆。
	source.attack_origin_y = 0
	source.frames[0].camera_event = "tombstoneswamp_blast"
	# 世界轨道已经按原爆炸 ANI 播放 P_TOMBSTONE_EXP。
	for frame: Dictionary in source.frames:
		frame.sounds = []
	_spawn_attack_object(source, point, player._facing_sign(), duration + float(source.get("end_ms", 0.0)))

## 工程映射：按道场观察把施法范围投影为椭圆，随机落点不保证命中。
## 按累计时间补齐落碑事件，不能按渲染帧数或沙包连击数生成。
func _drop_rain() -> void:
	var rate := int(_rain.per_second) + _rain_tp * int(_rain.tp_count)
	var radius := float(_rain.radius) + _rain_tp * float(_rain.tp_radius)
	var until := minf(elapsed_ms, float(_rain.duration_ms))
	while _rain_count * 1000.0 < float(_rain.duration_ms) * rate and _rain_count * 1000.0 <= until * rate:
		var offset := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * radius
		offset.y *= 0.4
		var stone: Dictionary = _rain.stone.duplicate()
		stone.damage_multipliers = [1.0 + _rain_tp * float(_rain.tp_damage) * 0.01]
		_spawn_attack_object(stone, _rain_origin + offset, 1.0)
		player._emit_skill_audio_id("P_TOMBSTONE")
		_rain_count += 1

func _stop_rain_loop() -> void:
	if _rain_sound >= 0:
		var manager := player._audio_manager()
		if is_instance_valid(manager):
			manager.stop_scoped_sfx(_rain_sound)
		_rain_sound = -1

## 落点以相同的脚底锚点加原 SKL 偏移。每座碑单独结算，不继承后续角色转身及位移。
func _spawn_triangle() -> void:
	_stones.clear()
	var origin := player.global_position + Vector2(0.0, 47.0)
	var facing: float = player._facing_sign()
	for offset: Array in _triangle.offsets:
		var point := origin + Vector2(float(offset[0]) * facing, float(offset[1]))
		var stone := _spawn_attack_object(_triangle.fall, point, facing)
		if is_instance_valid(stone):
			_stones.append(stone)
			stone.connect("expired", _explode_stone.bind(stone), CONNECT_ONE_SHOT)

func _explode_stone(stone: Node2D) -> void:
	if player.growtype_index == 2 and player.is_inside_tree() and not player.is_queued_for_deletion():
		_spawn_attack_object(_triangle.blast, stone.global_position, float(stone.get("facing")))

func _try_detonate_triangle() -> bool:
	var exists := false
	for stone: Node2D in _stones:
		if not is_instance_valid(stone) or stone.is_queued_for_deletion() or stone.get("finished"):
			continue
		exists = true
		# 只在驻留阶段允许手动引爆，落碑时的连按不重召、不跳过首次命中。
		if float(stone.get("age_ms")) < float(_triangle.fall_ms):
			continue
		stone.call("stop")
		_explode_stone(stone)
		stone.queue_free()
	return exists

## 神迹新生道场未开其他鬼神也可召唤。沼泽分块、扩散步幅与水线为工程映射。
## 地面只有表现，两个攻击窗口均来自 Body1，不能给每张沼泽或本体分片各算一次攻击。
func _summon_blache() -> void:
	var facing := player._facing_sign()
	var point := player.global_position + Vector2(float(_blache.forward) * facing, 47.0)
	var pool: Array = _blache.start.duplicate(true)
	# 先在中央铺出较大的圆，再扩展到四角，最后补齐四边。
	for row in range(-1, 2):
		for col in range(-1, 2):
			var patch: Dictionary = _blache.floor[0].duplicate()
			patch.offset = [col * (310 if row == 0 else 210), row * 96]
			if row == 0 and col == 0:
				patch = patch.duplicate(true)
				for frame: Dictionary in patch.frames:
					frame.rate = [1.4, 1.4]
			else:
				patch.start_ms = 300 if row * col != 0 else 520
			pool.append(patch)
	for col in 4:
		var splash: Dictionary = _blache.splash[0].duplicate()
		splash.offset = [-285 + 75 * col, 0]
		splash.start_ms = 350 + col * 145
		pool.append(splash)
	spawn_skill_object(pool, point, facing)
	var source: Dictionary = _blache.monster.duplicate(true)
	for attack: Dictionary in source.attacks:
		attack.knockback = Vector2(float(attack.push) * 0.5 * facing, -float(attack.lift) * 0.2)
	_spawn_attack_object(source, point, facing, float(_blache.delay_ms))

func _spawn_attack_object(source: Dictionary, point: Vector2, direction: float, delay: float = 0.0) -> Node2D:
	if source.get("frames", []).is_empty():
		push_warning("鬼泣原生攻击对象缺原 ANI 帧；未生成替代盒")
		return null
	var object: Node2D = AttackObject.new()
	player.add_child(object)
	if source.get("kalla_shadow", false):
		object.connect("struck", _shadow_hit.bind(object), CONNECT_ONE_SHOT)
	object.call("setup", player, source, point, direction, delay)
	return object

func frame_changed() -> void:
	if active:
		if phase == Phase.HELL_CAST and not _spawned_for_phase and player.animated_sprite.frame >= int(hell.data.spawn_frame):
			_spawned_for_phase = true
			hell.spawn_wave()
		if phase == Phase.ZIG_CAST and not _spawned_for_phase and player.animated_sprite.frame >= int(zig.data.spawn_frame):
			_spawned_for_phase = true
			zig.summon()
		if phase == Phase.FIELD_CAST and not _spawned_for_phase and player.animated_sprite.frame >= int(field.data.spawn_frame):
			_spawned_for_phase = true
			player._buff_cast_indicator.complete()
			field.summon()
		if phase == Phase.TB_CAST and not _swamp_shaken and player.animated_sprite.frame >= 6:
			_swamp_shaken = true
			CombatCamera.request(player, "tombstoneswamp_cast")
		if not _spawned_for_phase and phase == Phase.BP_SLASH and player.animated_sprite.frame >= int(_object_data.bladephantomex.spawn_body_frame):
			_spawned_for_phase = true
			_spawn_crack()
		elif not _spawned_for_phase and phase == Phase.TB_CAST and player.animated_sprite.frame >= int(_object_data.tombstoneswamp.spawn_body_frame):
			_spawned_for_phase = true
			_spawn_tombstones()
		elif not _spawned_for_phase and phase == Phase.TRIANGLE_CAST and player.animated_sprite.frame >= int(_triangle.spawn_frame):
			_spawned_for_phase = true
			_spawn_triangle()
		return
	if not _kalla_active():
		return
	# 原卡洛召唤/分身发射在客户端原生状态44，不在现存 SQR 中。
	# 工程绑定：普通攻击首次出现攻击盒的身体帧发射原 shadow OBJ，速度/盒/寿命取原件。
	var animation: String = str(player.animated_sprite.animation)
	var frame: int = player.animated_sprite.frame
	if animation != _kalla_attack_animation or frame < _kalla_attack_frame:
		_kalla_shot = false
	_kalla_attack_animation = animation
	_kalla_attack_frame = frame
	if player.current_state not in player._get_attack_states() and player.current_state != player.State.JumpAttack:
		_kalla_shot = false
		return
	if _kalla_shot or player.box_painter == null:
		return
	if player.box_painter.attack_boxes_raw(animation, frame).is_empty() and player.box_painter.weapon_boxes_raw(animation, frame).is_empty():
		return
	_kalla_shot = true
	var data: Dictionary = _object_data.kalla
	var airborne: bool = player.is_jumping
	var source: Dictionary = data.shadow["air" if airborne else "land"].duplicate(true)
	source.kalla_shadow = true
	# level property 的分身栏为固定魔攻，三斩才是武器百分比。
	source.fixed_damage = float(_flame.shadow_damage)
	var cast_layers: Array = player._native_skill_timeline(EFFECTS_PATH).skills[KALLA].animations["kallaair" if airborne else "kallaland"]
	if not animation.begins_with("spirit"):
		spawn_skill_object(cast_layers, player.global_position + Vector2(0, 47.0 - player.jump_z), player._facing_sign())
	source["motion_velocity"] = [float(data.shadow_velocity), 0.0]
	source["life_ms"] = float(data.shadow_air_life_ms if airborne else data.shadow_life_ms)
	_spawn_attack_object(source, player.global_position + Vector2(0.0, -player.jump_z), player._facing_sign())

func _kalla_tp() -> int:
	return clampi(int(player.config.get("passive_levels", {}).get("kallaex", 0)), 0, int(_flame.tp_max))

func _consume_field() -> String:
	# hero.nut onProc：20011、20012、20013、20040。冰晶萨亚不在吸收名单。
	if player.get("_basic_skills").consume_khazan():
		return "khazan"
	for slug: String in _hero.order:
		var id := PREFIX + slug + ".skl"
		if fields.has(id) and fields[id].active and fields[id].elapsed_ms < fields[id].duration_ms:
			fields[id].clear_field()
			return slug
	return "khazan"

func hero_attack() -> float:
	return float(_hero.attack) if wards.buffs.has("hero_khazan") else 0.0

func hero_attrs(attrs: Dictionary) -> void:
	for stat: String in ["physical attack", "magical attack"]:
		attrs[stat] = float(attrs.get(stat, 0)) + hero_attack()
	if wards.buffs.has("hero_saya"):
		attrs["water attack"] = float(attrs.get("water attack", 0)) + float(_hero.water)

func dark_attack(anim: String) -> Dictionary:
	var index: int = _slash.order.find(anim) - 1
	return _slash.attacks[index] if index >= 0 else {}

func before_dark_hit(anim: String) -> void:
	var strike := dark_attack(anim)
	if strike.is_empty():
		return
	var area := player._attack_box_node()
	area.damage *= float(_slash.multiplier)
	area.knockback = Vector2(player._facing_sign() * float(strike.push) * 0.5, -float(strike.lift) * 0.2)

func before_kalla_hit() -> void:
	var index := phase - Phase.K_HIT1
	if index >= 0 and index < 3:
		var area := player._attack_box_node()
		area.damage *= float(_object_data.kalla.damage_multipliers[index + 1]) * (1.0 + _kalla_tp() * float(_flame.tp_damage[index]) * 0.01)

func kalla_feedback() -> Dictionary:
	var index := phase - Phase.K_HIT1
	if index < 0 or index >= 3:
		return {}
	return HitFeedback.for_player(player, str(player.animated_sprite.animation), str(_flame.attacks[index]), true)

func _melee_flame(target: Node, _damage: float, _feedback: Dictionary) -> void:
	var actor := target.get_parent() as BaseEnemy
	if actor != null and actor.stats.hp > 0:
		if wards.buffs.has("hero_saya") and randf() * 100.0 < float(_hero.freeze[0]):
			fields[SAYA].freeze_target(actor, _hero.freeze[1], _hero.freeze[2])
		if wards.buffs.has("hero_epidemicrasa"):
			for status: Dictionary in fields[RASA].data.ailments:
				if status.kind == "blind":
					continue
				var values: Array = _hero[status.kind]
				if randf() * 100.0 < float(values[0]):
					var fx := _attach_status(actor.hurt_box, status.tracks, status.kind)
					actor.ailments.apply(status.kind, values[1], values[2], values[3], player, fx, 500)
	if (key == KALLA and phase in [Phase.K_HIT1, Phase.K_HIT2, Phase.K_HIT3]) \
			or (_kalla_active() and str(player.animated_sprite.animation).begins_with("spirit")):
		_ignite(target as HurtBox)

func _shadow_hit(target: Node, shadow: Node2D) -> void:
	# 分身原 OBJ 穿刺力为 0，首个目标即终止飞行。命中回调可能发生在物理刷新期间。
	shadow.stop()
	shadow.queue_free()
	_ignite(target as HurtBox)
	spawn_skill_object(_flame.burst, target.global_position, player._facing_sign())

func _ignite(victim: HurtBox) -> void:
	if not is_instance_valid(victim):
		return
	# 原说明上限三层。每层独立计时，满层刷新最早的一层和附身点是工程映射。
	var matching: Array[int] = []
	for i in _fire.size():
		if _fire[i].target == victim:
			matching.append(i)
	var slot := matching.size()
	if slot >= 3:
		slot = int(_fire[matching[0]].slot)
		_retire_flame(matching[0])
	var tracks: Array = _flame.tracks.duplicate(true)
	for layer: Dictionary in tracks:
		layer.lifetime_ms = float(_flame.interval_ms) * float(_flame.ticks)
	var sprite := spawn_skill_object(tracks, victim.global_position)
	if is_instance_valid(sprite):
		sprite.reparent(victim.get_parent(), false)
		sprite.top_level = false
		sprite.position = victim.position + Vector2((slot - 1) * 13.0, -20.0 - slot * 9.0)
	_fire.append({"target": victim, "sprite": sprite, "slot": slot, "left": int(_flame.ticks), "ms": 0.0})

func _retire_flame(index: int) -> void:
	var entry: Dictionary = _fire.pop_at(index)
	if is_instance_valid(entry.sprite):
		entry.sprite.retire()

func clear_flames() -> void:
	for summon: GhostField in fields.values():
		summon.clear_field()
	hell.clear()
	zig.clear()
	field.clear_field()
	_clear_descent_light()
	while not _fire.is_empty():
		_retire_flame(_fire.size() - 1)

func tick_fire(delta: float) -> void:
	for summon: GhostField in fields.values():
		if summon.active:
			summon.tick(delta)
	hell.tick(delta)
	zig.tick(delta)
	field.tick(delta)
	if is_instance_valid(_shade):
		_update_descent_light()
	if _fire.is_empty():
		return
	for index in range(_fire.size() - 1, -1, -1):
		if index >= _fire.size():
			continue
		var entry := _fire[index]
		if not is_instance_valid(entry.target):
			_retire_flame(index)
			continue
		var target: HurtBox = entry.target
		if not target.is_inside_tree() or target.get_parent().is_queued_for_deletion() \
				or (target.owner_stats != null and target.owner_stats.hp <= 0.0):
			_retire_flame(index)
			continue
		entry.ms += delta * 1000.0
		while entry.left > 0 and entry.ms + 0.00001 >= float(_flame.interval_ms):
			entry.ms -= float(_flame.interval_ms)
			entry.left -= 1
			var hit := HitBox.new()
			hit.collision_layer = 0
			hit.collision_mask = 0
			player.add_child(hit)
			hit.damage = float(_flame.fire_damage)
			hit.knockback = Vector2.ZERO
			hit.feedback_snapshot = HitFeedback.for_player(player, "", _flame.fire_atk, true)
			hit.feedback_snapshot.skill_key = KALLA
			hit.hit_resolved.connect(_fire_sound)
			target.receive_hit(hit, true)
			hit.queue_free()
			if not is_instance_valid(target) or index >= _fire.size():
				break
		if entry.left == 0 and index < _fire.size():
			_retire_flame(index)

func _fire_sound(_target: Node, _damage: float, feedback: Dictionary) -> void:
	# 冥炎只送达目标，不打断施法者当前动作。
	if not str(feedback.get("hit_audio", "")).is_empty():
		player._emit_skill_audio_id(feedback.hit_audio)

func _kalla_active() -> bool:
	var buffs: RefCounted = player.get("_buffs")
	return buffs != null and bool(buffs.call("has", "kalla"))

func _start_kalla() -> void:
	var data: Dictionary = _object_data.get("kalla", {})
	var duration: float = float(data.get("duration_ms", 0.0)) * (1.0 + _kalla_tp() * float(_flame.tp_duration) * 0.01)
	var buffs: RefCounted = player.get("_buffs")
	if buffs == null or duration <= 0.0:
		return
	buffs.call("apply", "kalla", duration, 1.0, 0.0, KALLA)
	var tracks: Array = data.get("aura_tracks", []).duplicate(true)
	tracks.append_array(data.get("appearance_tracks", []).duplicate(true))
	for track: Dictionary in tracks:
		track["object_space"] = false
		if str(track.get("ani", "")).get_file().begins_with("kallastay"):
			track["loop"] = true
			track["lifetime_ms"] = duration
	_kalla_aura = EffectRenderer.new()
	player.add_child(_kalla_aura)
	if is_instance_valid(player._native_effect_player):
		_kalla_aura.call("use_texture_cache", player._native_effect_player.get("_cache"))
	_kalla_aura.set("follow_owner_clock", false)
	_kalla_aura.call("play_tracks", player, tracks)
	_kalla_shot = false

func _end_kalla() -> void:
	var buffs: RefCounted = player.get("_buffs")
	if buffs != null:
		buffs.call("remove", "kalla")
	_clear_kalla_aura()

func _on_buff_removed(buff_id: String) -> void:
	if buff_id == "kalla":
		_clear_kalla_aura()

func _clear_kalla_aura() -> void:
	if is_instance_valid(_kalla_aura):
		_kalla_aura.call("stop")
		_kalla_aura.queue_free()
	_kalla_aura = null
	_kalla_shot = false

## 源：起手结束时读左右方向，前/后各 100，随后 X 瞬移、Z=170。
func _spawn_floor(tracks: Array) -> void:
	var floor_fx := spawn_skill_object(tracks, player.global_position + Vector2(0, 47), player._facing_sign())
	if is_instance_valid(floor_fx):
		floor_fx.z_index = -1

func _start_jump() -> void:
	_clear_descent_light()
	var facing := player._facing_sign()
	_takeoff_x = player.global_position.x
	if not _air_cast:
		var foot := player.global_position + Vector2(0.0, 47.0)
		spawn_skill_object(_descent.dust, foot, facing)
		var trail := spawn_skill_object(_descent.trail, foot, facing)
		var direction := Input.get_axis("left", "right")
		if absf(direction) > 0.5:
			player.playable.move_native_horizontal(signf(direction), float(_descent.step))
		player.jump_z = float(_descent.height)
		if is_instance_valid(trail):
			# 工程坐标 Y 轴向下，按实际可移动距离向落点倾斜。
			trail.rotation = atan2(player.global_position.x - _takeoff_x, player.jump_z)
	player.is_jumping = true
	_apply_visual()
	spawn_skill_object(_descent.ghost, player.global_position + Vector2(0, 47.0 - player.jump_z), facing)
	_shade = _new_stage_tint("BladePhantomShade")
	_flash = _new_stage_tint("BladePhantomFlash")
	_update_descent_light()

func camera_offset_x() -> float:
	if active and phase == Phase.HELL_CAST:
		var scroll := clampf(elapsed_ms * player._anim_speed_normal / float(hell.data.camera_ms), 0.0, 1.0)
		return 300.0 * scroll * scroll * player._facing_sign()
	if not active or phase not in [Phase.BP_JUMP, Phase.BP_SLASH] or _air_cast:
		return 0.0
	# getScrollBasisPos 从起跳 X 在 200ms 内移到身前 300px，空中直接施放没有起跳向量。
	var weight := clampf(elapsed_ms * player._anim_speed_normal / 200.0, 0.0, 1.0) if phase == Phase.BP_JUMP else 1.0
	return lerpf(_takeoff_x - player.global_position.x, 300.0 * player._facing_sign(), weight)

func _spawn_crack() -> void:
	var source: Dictionary = _object_data.bladephantomex.duplicate(true)
	source.ground_anchored = true
	source.attack_origin_y = 0
	source.frames[0].camera_event = "bladephantomex_crack"
	var start_ms := 0.0
	for frame: Dictionary in source.frames:
		if frame.flags.has(source.attack_switch_flag):
			frame.camera_event = "bladephantomex_blast"
			_blast_ms = start_ms
			break
		start_ms += float(frame.delay)
	_spawn_floor(_descent.fissure)
	_crack = _spawn_attack_object(source, player.global_position + Vector2(0, 47), player._facing_sign())

func _clear_descent_light() -> void:
	for layer: Polygon2D in [_shade, _flash]:
		if is_instance_valid(layer):
			layer.hide()
			layer.queue_free()
	_shade = null
	_flash = null
	_crack = null
	_blast_ms = -1.0

func _update_descent_light() -> void:
	# 24370 接管角色的暗幕。按地裂对象的实际时钟换色，落地、转身不改变终爆时刻。
	var dark := 120.0
	var white := 0.0
	if is_instance_valid(_crack) and _blast_ms >= 0.0:
		var age := float(_crack.get("age_ms"))
		var blast := age - _blast_ms
		if blast >= 800.0:
			_clear_descent_light()
			return
		if blast >= 0.0:
			dark = 170.0 * clampf((800.0 - blast) / 400.0, 0.0, 1.0)
			white = 180.0 * clampf(minf(blast, 200.0 - blast) / 50.0, 0.0, 1.0)
		else:
			white = 100.0 * clampf((150.0 - age) / 50.0, 0.0, 1.0)
	elif active and phase == Phase.BP_JUMP:
		dark *= clampf(elapsed_ms * player._anim_speed_normal / float(_descent.jump_ms), 0.0, 1.0)
	elif not active or phase != Phase.BP_SLASH:
		_clear_descent_light()
		return
	_shade.global_transform = player.get_canvas_transform().affine_inverse()
	_flash.global_transform = _shade.global_transform
	_shade.color = Color(Color.BLACK, dark / 255.0)
	_flash.color = Color(Color.WHITE, white / 255.0)

func _apply_visual() -> void:
	player.animated_sprite.position.y = -player.jump_z
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = -player.jump_z

func animation_finished() -> bool:
	if not active:
		return false
	match phase:
		Phase.HERO_PREPARE:
			_enter_phase(Phase.HERO_RELEASE)
		Phase.DARK_READY, Phase.DARK_ONE, Phase.DARK_TWO, Phase.DARK_THREE:
			_enter_phase(phase + 1)
		Phase.DARK_END, Phase.HERO_RELEASE:
			finish()
		Phase.BOOM_READY:
			_enter_phase(Phase.BOOM_ATTACK)
		Phase.BOOM_ATTACK:
			finish()
		Phase.BP_CAST:
			_enter_phase(Phase.BP_JUMP)
		Phase.BP_JUMP:
			_enter_phase(Phase.BP_SLASH)
		Phase.BP_SLASH:
			# 源 onEndCurrentAni case2 转 STATE_JUMP。保留当前高度并交回公共原生下降阶段。
			phase = Phase.BP_FALL
			player.jump_velocity = 0.0
			player.jump_gravity = -FALL_GRAVITY
			player._jump_prepare_left = 0.0
			player._jump_landing = false
			player._jump_phases = player._anim_clips_data.get("Jump", {}).get("jump_phases", {})
			super.finish()
		Phase.K_RELEASE, Phase.SUMMON_RELEASE:
			finish()
		Phase.K_READY:
			_enter_phase(Phase.K_HIT1)
		Phase.K_HIT1:
			_enter_phase(Phase.K_HIT2)
		Phase.K_HIT2:
			_enter_phase(Phase.K_HIT3)
		Phase.K_HIT3:
			finish()
		Phase.TB_CAST, Phase.TRIANGLE_CAST, Phase.FIELD_CAST, Phase.ZIG_CAST, Phase.BLACHE_SMASH, Phase.HELL_CAST:
			finish()
	return true

func finish(change_state: bool = true) -> void:
	if not active:
		return
	if key == DESCENT and not is_instance_valid(_crack):
		_clear_descent_light()
	if phase in [Phase.RAIN_CAST, Phase.K_CAST, Phase.BLACHE_CAST, Phase.SUMMON_CAST] or (phase == Phase.FIELD_CAST and not _spawned_for_phase):
		player._buff_cast_indicator.cancel()
	_stop_rain_loop()
	player.jump_z = 0.0
	player.is_jumping = false
	player.animated_sprite.position.y = 0.0
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = 0.0
	super.finish(change_state)
