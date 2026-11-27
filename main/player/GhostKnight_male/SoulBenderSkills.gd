extends "res://main/player/SkillControllerBase.gd"
## 鬼泣（Soul Bender）控制器 —— 第一版：幽魂降临 : 布雷德（swordman_bladephantomex，技能 240）。
##
## 证据（`sqr/character/swordman/5_ghostsword/bladephantomex.nut`，神迹新生明文）：
##  - `.skl [static data] = [170, 100, 170]`
##    `intData(240,0)=170` = 跳跃高度；`intData(240,1)=100` = 水平偏移
##  - 子状态 0=起手(anim156) → 结束按左右方向取 **±100** 偏移 → 1=跳跃(157)：
##    `sq_findNearLinearMovableXPos` 把 X 直接挪到目标点、Z 设为 170（瞬时）
##    → 2=斩击(158，生成地裂对象) → `STATE_JUMP` 落回地面
## 未接：地裂被动对象（24370）、瞬移拖影的旋转/缩放、黑闪与镜头。

const PREFIX := "skill/swordman/"
const BLADEPHantom := PREFIX + "swordman_bladephantomex.skl"
const KALLA := PREFIX + "kalla.skl"
const TOMBSTONESWAMP := PREFIX + "swordman_tombstoneswamp.skl"
const EFFECTS_PATH := "res://main/player/GhostKnight_male/native_skill_effects.json"

const SUPPORTED: Array[String] = [BLADEPHantom, KALLA, TOMBSTONESWAMP]

func _init(owner_player: BasePlayerCharacter) -> void:
	super._init(owner_player)
	prewarm_first_segments(EFFECTS_PATH, SUPPORTED)

## 卡洛：召唤后按 X 的三段终结斩；等待窗口 2s（工程参数）
const KALLA_READY_MS := 2000.0
const KALLA_INPUT_GUARD_MS := 80.0

## 源 static data
const JUMP_HEIGHT := 170.0
const JUMP_OFFSET := 100.0
## 落地用项目世界重力（与 backstep/jump 同一套 -1500）
const FALL_GRAVITY := 1500.0

enum Phase {
	BP_CAST,
	BP_JUMP,
	BP_SLASH,
	BP_FALL,
	K_CAST,
	K_READY,
	K_HIT1,
	K_HIT2,
	K_HIT3,
	TB_CAST,
}

var phase: int = Phase.BP_CAST
var _fall_vy: float = 0.0
var _ready_ms: float = 0.0
var _armed_frame: int = -1

func supports(skill_key: String) -> bool:
	return SUPPORTED.has(skill_key)

func begin(skill: SkillData) -> bool:
	if skill == null or not supports(skill.skill_id):
		return false
	if active:
		return true
	var cancel_attack: bool = player._can_cancel_normal_attack(skill.skill_id)
	if player.current_state not in [player.State.Stay, player.State.Move] and not cancel_attack:
		push_warning("鬼泣控制器：%s 未施放（当前状态 %d 不是待机/移动）" % [skill.skill_id, player.current_state])
		return true
	if not _check_and_pay(skill, true):
		return true
	if cancel_attack:
		player._cancel_normal_attack()
	player.velocity = Vector2.ZERO
	_fall_vy = 0.0
	_ready_ms = 0.0
	_armed_frame = Engine.get_process_frames()
	_enter_skill_active(skill)
	_enter_phase(_initial_phase(skill.skill_id), true)
	player.skill_used.emit(key)
	return true

func _initial_phase(skill_key: String) -> int:
	if skill_key == KALLA:
		return Phase.K_CAST
	return Phase.TB_CAST if skill_key == TOMBSTONESWAMP else Phase.BP_CAST

func phase_name() -> String:
	match phase:
		Phase.BP_CAST: return "BP_CAST"
		Phase.BP_JUMP: return "BP_JUMP"
		Phase.BP_SLASH: return "BP_SLASH"
		Phase.BP_FALL: return "BP_FALL"
		Phase.K_CAST: return "K_CAST"
		Phase.K_READY: return "K_READY"
		Phase.K_HIT1: return "K_HIT1"
		Phase.K_HIT2: return "K_HIT2"
		Phase.K_HIT3: return "K_HIT3"
		Phase.TB_CAST: return "TB_CAST"
	return "NONE"

func process(delta: float) -> bool:
	if not active:
		return false
	if player._hitstop_scale() <= 0.0:
		return true
	elapsed_ms += delta * 1000.0
	match phase:
		Phase.BP_FALL:
			_fall_vy += FALL_GRAVITY * delta
			player.jump_z = maxf(0.0, player.jump_z - _fall_vy * delta)
			_apply_visual()
			if player.jump_z <= 0.0:
				player.jump_z = 0.0
				player.is_jumping = false
				finish()
			return true
		Phase.K_READY:
			_ready_ms += delta * 1000.0
			_advance_body(delta)
			if _armed():
				if Input.is_action_just_pressed("attack") or Input.is_action_just_pressed("jump"):
					_enter_phase(Phase.K_HIT1)
					return true
			if _ready_ms >= KALLA_READY_MS:
				finish()
			return true
		Phase.K_HIT1, Phase.K_HIT2:
			_advance_body(delta)
			if _armed() and Input.is_action_just_pressed("attack"):
				queued = true
			return true
		_:
			_advance_body(delta)
			return true

func _armed() -> bool:
	return Engine.get_process_frames() > _armed_frame and elapsed_ms >= KALLA_INPUT_GUARD_MS

func _enter_phase(target: int, first: bool = false) -> void:
	phase = target
	elapsed_ms = 0.0
	stage = 0
	queued = false
	player._skill_anim_queue.assign(_phase_anim(target))
	player._skill_anim_total = 1
	player._skill_combo_step = 0
	if not first:
		player._play_animation(player.State.SkillActive)
	var fx: Dictionary = player._get_skill_effect_cfg(key)
	if not fx.is_empty():
		player._play_skill_effect(fx, 0, "", player._get_skill_effect_variant(player.current_skill_data))
	_on_phase_started(target)

func _phase_anim(target: int) -> Array:
	match target:
		Phase.BP_CAST: return ["bladephantomex_cast_body"]
		Phase.BP_JUMP: return ["bladephantomex_jump_body"]
		Phase.BP_SLASH: return ["bladephantomex_slash_body"]
		Phase.K_CAST: return ["kallaland"]
		Phase.K_READY: return ["kallafinishready"]
		Phase.K_HIT1: return ["kallafinish1"]
		Phase.K_HIT2: return ["kallafinish2"]
		Phase.K_HIT3: return ["kallafinish3"]
		Phase.TB_CAST: return ["tombstoneswamp_body"]
	return ["bladephantomex_cast_body"]

func _on_phase_started(target: int) -> void:
	_armed_frame = Engine.get_process_frames()
	elapsed_ms = 0.0
	match target:
		Phase.BP_JUMP:
			_start_jump()
		Phase.BP_FALL:
			_fall_vy = 0.0
		Phase.K_READY:
			_ready_ms = 0.0
		Phase.TB_CAST:
			_spawn_tombstones()

## 冥祭之沼：把导入期标注为 world 的墓碑轨道从施法者身上摘下来，按世界坐标放到地面；
## 其余（地面裂纹/法阵）仍跟随身体。标注见 dnf_tools 的 WORLD_TRACK_PREFIXES（工程标注）。
func _spawn_tombstones() -> void:
	var timeline: Dictionary = player._native_skill_timeline(EFFECTS_PATH)
	var node: Dictionary = timeline.get("skills", {}).get(TOMBSTONESWAMP, {})
	var tracks: Array = node.get("animations", {}).get("tombstoneswamp_body", [])
	var detached: Array = []
	var paths: Array[String] = []
	for track: Dictionary in tracks:
		if bool(track.get("world", false)):
			detached.append(track)
			paths.append(str(track.get("ani", "")))
	if detached.is_empty():
		push_warning("冥祭之沼：没有 world 标注轨道，未生成世界对象（检查导入期标注）")
		return
	if is_instance_valid(player._native_effect_player):
		player._native_effect_player.call("remove_animation_tracks", paths)
	spawn_skill_object(detached, player.global_position, player._facing_sign())

## 源：起手结束时读左右方向，前/后各 100，随后 X 瞬移、Z=170。
func _start_jump() -> void:
	var direction: float = Input.get_axis("left", "right")
	var offset: float = 0.0
	if direction * player._facing_sign() > 0.5:
		offset = JUMP_OFFSET
	elif direction * player._facing_sign() < -0.5:
		offset = -JUMP_OFFSET
	if not is_zero_approx(offset):
		var sign: float = player._facing_sign() * signf(offset)
		player.playable.move_native_horizontal(sign, absf(offset))
	player.is_jumping = true
	player.jump_z = JUMP_HEIGHT
	_apply_visual()

func _apply_visual() -> void:
	player.animated_sprite.position.y = -player.jump_z
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = -player.jump_z

func animation_finished() -> bool:
	if not active:
		return false
	match phase:
		Phase.BP_CAST:
			_enter_phase(Phase.BP_JUMP)
		Phase.BP_JUMP:
			_enter_phase(Phase.BP_SLASH)
		Phase.BP_SLASH:
			_enter_phase(Phase.BP_FALL)
		Phase.BP_FALL:
			pass
		Phase.K_CAST:
			_enter_phase(Phase.K_READY)
		Phase.K_READY:
			pass
		Phase.K_HIT1:
			if queued:
				_enter_phase(Phase.K_HIT2)
			else:
				finish()
		Phase.K_HIT2:
			if queued:
				_enter_phase(Phase.K_HIT3)
			else:
				finish()
		Phase.K_HIT3:
			finish()
		Phase.TB_CAST:
			finish()
	return true

func finish(change_state: bool = true) -> void:
	if not active:
		return
	player.jump_z = 0.0
	player.is_jumping = false
	player.animated_sprite.position.y = 0.0
	if is_instance_valid(player.visual_root) and player.visual_root != player.animated_sprite:
		player.visual_root.position.y = 0.0
	super.finish(change_state)
