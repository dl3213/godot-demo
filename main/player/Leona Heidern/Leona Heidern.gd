@tool
extends Node2D
## MUGEN 角色预览 —— Sprite2D(素材显示+位置) + Animation2D(AnimatedSprite2D 动画帧) + hitbox + debuginfo。
## 参照 DNF 三角色：Animation2D 驱动动画帧，Sprite2D 显示当前帧素材 + offset 定位。
## SpriteFrames 由 tools/mugen/build_mugen_spriteframes.gd 预生成（.tres，263 动画，帧时长 ticks/60）。
## 编辑器/运行时统一用 _advance_frame 手动推进（编辑器 _process 运行，动画实时预览）。
##
## 基本招式（asd zxc）:
##   A 轻拳(200)  S 轻腿(210)  D 重拳(220)
##   Z 重腿(230)  X 闪避(700)  C 重拳2(250)
##   方向键 ←→ 移动  ↑↓ y 轴
##   音效按原 .cns 的 PlaySnd（snd group,sample → sounds_index.json → sounds/*.wav）；
##   基础攻击无 PlaySnd，按 MUGEN 引擎默认播 snd 0,0。
## 编辑器: Q/E 切动作  数字键跳动作  空格暂停  F 切换 hitbox

const CHARACTER_ID := "Leona Heidern"
const PREVIEW_SCALE := Vector2(3.0, 3.0)
const ANIM_SPEED := 1.0              # 动画速度倍率（1.0 = MUGEN 官方 60 ticks/秒）
## asd zxc 键 → MUGEN 状态（原 .cns 语义）:
##   Z 轻拳(200)  X 重拳(210)  A 轻脚(220)  S 重脚(230)  C 闪避(Statedef 4000, anim 4000)
##   连段（DNF 式：窗口内连按进下一段）: 轻拳 200→250 / 重拳 210→260 / 轻脚 220→270 / 重脚 230→280
const KEY_ATTACKS := {
	KEY_Z: 200,  # 轻拳
	KEY_X: 210,  # 重拳
	KEY_A: 220,  # 轻脚
	KEY_S: 230,  # 重脚
	KEY_C: 4000, # 闪避（Statedef 4000 → anim 4000）
}
## 多段连招：首段 → 后续段（近/远攻击，Leona cns 语义: 250/260/270/280 为远距离变体）
const COMBO_ATTACKS := {
	200: [200, 250],  # 轻拳 → 远轻拳
	210: [210, 260],  # 重拳 → 远重拳
	220: [220, 270],  # 轻脚 → 远轻脚
	230: [230, 280],  # 重脚 → 远重脚
}
const COMBO_WINDOW := 0.3   # 连段窗口（同 DNF ATTACK_COMBO_WINDOW）
var _combo_actions: Array = []
var _combo_idx := 0
var _combo_timer := 0.0
## 闪避：Statedef 4000 → anim 4000（前冲位移，VelSet x=5.5）
const DODGE_STATE := 4000   # anim 号（play_state(4000) 后 action_no=4000）
const DODGE_SPEED := 5.5    # VelSet x=5.5（前冲，每帧像素）
## 基础攻击音效（原 .snd，Leona 攻击状态自带 PlaySnd 400/401 挥击 + 600 命中，不走轮播）：
##   动作音效（挥击）: snd 200,0~200,1（0200_0000.wav ~ 0200_0001.wav，PlaySnd 缺失时兜底）
##   人物音效（喊声）: snd 5000,0~5000,3 轮播（5000_0000.wav ~ 5000_0003.wav）
const BASIC_ATTACKS := [200, 210, 220, 230, 250, 260, 270, 280]
const ACTION_SOUND_GROUP := 200
const ACTION_SOUND_COUNT := 2
const ATTACK_SOUND_GROUP := 5000
const ATTACK_SOUND_COUNT := 4
var _action_sound_idx := 0
var _attack_sound_idx := 0

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _anim_sprite: AnimatedSprite2D = $Animation2D
@onready var _hitbox: Node2D = $hitbox
@onready var _debug: Label = $debuginfo

var anims: Dictionary = {}
var sprite_map: Dictionary = {}
var texture_cache: Dictionary = {}
var cns_data: Dictionary = {}
var actions: Array = []
var action_anim_name: Dictionary = {}   # 动作号 → SpriteFrames 动画名（"0000_Stand"）
var action_idx := 0
var action_no := -1
var frame_index := 0
var _frame_timer := 0.0
var playing := false
var paused := false
var show_clsn := true
var move_input := 0.0
var move_input_v := 0.0
var move_speed := 340.0
var _facing_right := true

enum State { STAY, MOVE, RUN, ATTACK, SKILL }
var _state := State.STAY
var _lock_movement := false

## 双击奔跑（DNF 式冲刺：连按两次方向键，第二次按住进入奔跑）
const DBL_PRESS_WINDOW := 0.3    # 双击窗口（秒，同 DNF ATTACK_COMBO_WINDOW）
const RUN_SPEED := 414.0         # run.fwd 6.9/帧 × 60（px/s）
var _last_dir_press: Dictionary = {}   # KEY -> 上次按下时间
var _prev_dir_pressed: Dictionary = {} # KEY -> 上一帧按住状态
var _running := false
var _run_dir := 0

var _sound_map: Dictionary = {}        # "g,s" -> sounds_index 条目
var _sound_cache: Dictionary = {}      # file -> AudioStreamWAV
var _audio: AudioStreamPlayer          # 人物喊声
var _audio_action: AudioStreamPlayer   # 动作音效（挥击）
var _prev_keys: Dictionary = {}        # KEY_* -> bool


func _ready() -> void:
	if Engine.is_editor_hint():
		_editor_preview()
		return
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	_audio_action = AudioStreamPlayer.new()
	add_child(_audio_action)
	if _load_character(CHARACTER_ID):
		actions = get_action_names()
		action_anim_name.clear()
		for ano: int in actions:
			action_anim_name[ano] = "%04d_%s" % [ano, anims[str(ano)].get("name", "")]
		play_action(actions[0])


## 编辑器预览：加载数据 + 播放待机（Sprite2D 同步显示）
func _editor_preview() -> void:
	_load_character(CHARACTER_ID)
	var sf: SpriteFrames = _anim_sprite.sprite_frames
	if sf == null:
		return
	var names: PackedStringArray = sf.get_animation_names()
	var anim := "0000_Stand"
	if not names.has(anim):
		anim = names[0] if not names.is_empty() else ""
	if anim.is_empty():
		return
	actions = get_action_names()
	action_anim_name.clear()
	for ano: int in actions:
		action_anim_name[ano] = "%04d_%s" % [ano, anims[str(ano)].get("name", "")]
	play_action(0)
	_debug.text = "[MUGEN] %s 编辑器预览 (%d 动画)" % [CHARACTER_ID, names.size()]


func _load_character(id: String) -> bool:
	var dir := "res://main/player/%s" % id
	var manifest_path := "%s/%s.json" % [dir, id]
	if not FileAccess.file_exists(manifest_path):
		push_error("[mugen] 找不到主清单: %s" % manifest_path)
		return false
	var anims_path := "%s/anims.json" % dir
	if FileAccess.file_exists(anims_path):
		anims = JSON.parse_string(FileAccess.get_file_as_string(anims_path))
	var idx_path := "%s/sprites_index.json" % dir
	if FileAccess.file_exists(idx_path):
		for sp: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(idx_path)):
			sprite_map["%d,%d" % [sp["group"], sp["image"]]] = sp
	var cns_path := "%s/cns.json" % dir
	if FileAccess.file_exists(cns_path):
		cns_data = JSON.parse_string(FileAccess.get_file_as_string(cns_path))
	var sounds_path := "%s/sounds_index.json" % dir
	if FileAccess.file_exists(sounds_path):
		for e: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(sounds_path)):
			_sound_map["%d,%d" % [e["group"], e["sample"]]] = e
	return true


func get_action_names() -> Array:
	var keys: Array = []
	for k: String in anims:
		keys.append(int(k))
	return keys


func play_action(action: int) -> void:
	if not anims.has(str(action)):
		return
	action_no = action
	frame_index = 0
	_frame_timer = 0.0
	_anim_sprite.animation = action_anim_name.get(action, str(action))
	_anim_sprite.frame = 0
	playing = true
	_update_frame_meta()


## 状态机切换（攻击/技能锁定移动）
func change_state(new_state: int, action: int) -> void:
	_state = new_state
	_lock_movement = (new_state == State.ATTACK or new_state == State.SKILL)
	play_action(action)


## 播放 MUGEN 状态对应动画（查 cns statedefs 的 anim）+ 状态音效（PlaySnd / 基础攻击 snd 0,0）。
func play_state(state_no: int) -> bool:
	var anim_no := state_no
	var sd: Dictionary = {}
	for s: Dictionary in cns_data.get("statedefs", []):
		if int(s.get("id", -1)) == state_no:
			sd = s
			if s.has("anim"):
				anim_no = int(s["anim"])
			break
	if not anims.has(str(anim_no)):
		return false
	if anim_no < 1000:
		change_state(State.ATTACK, anim_no)
	else:
		change_state(State.SKILL, anim_no)
	_play_state_sound(sd, anim_no)
	return true


## 状态音效：PlaySnd（snd group,sample）；基础攻击 → 动作音效 snd 200,0~2（_audio_action）+ 人物喊声 snd 500,0~4（_audio）轮播
func _play_state_sound(sd: Dictionary, anim_no: int) -> void:
	var snds: Array = sd.get("sounds", [])
	if not snds.is_empty():
		var first: Array = snds[0]
		_play_sound(int(first[0]), int(first[1]))
	elif anim_no in BASIC_ATTACKS:
		# 动作音效（挥击）：snd 200,0~200,2 轮播
		_play_sound(ACTION_SOUND_GROUP, _action_sound_idx, _audio_action)
		_action_sound_idx = (_action_sound_idx + 1) % ACTION_SOUND_COUNT
		# 人物音效（喊声）：snd 500,0~500,4 轮播
		_play_sound(ATTACK_SOUND_GROUP, _attack_sound_idx, _audio)
		_attack_sound_idx = (_attack_sound_idx + 1) % ATTACK_SOUND_COUNT


func _play_sound(group: int, sample: int, player: AudioStreamPlayer = null) -> void:
	if player == null:
		player = _audio
	if player == null:
		return
	var entry: Dictionary = _sound_map.get("%d,%d" % [group, sample], {})
	if entry.is_empty():
		return
	var file: String = entry.get("file", "")
	if file.is_empty():
		return
	if not _sound_cache.has(file):
		var path := "res://main/player/%s/sounds/%s" % [CHARACTER_ID, file]
		if not FileAccess.file_exists(path):
			return
		_sound_cache[file] = load(path)
	var stream: AudioStream = _sound_cache.get(file)
	if stream == null:
		return
	player.stream = stream
	player.play()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		# 编辑器：跟随 SpriteFrames 面板当前动画（前缀动作号）→ 同步动作数据
		var ano := _anim_name_to_action(_anim_sprite.animation)
		if ano >= 0 and not anims.has(str(ano)):
			ano = -1
		if ano != action_no:
			if ano >= 0:
				action_no = ano
				frame_index = clampi(_anim_sprite.frame, 0, 0xFFFF)
				_frame_timer = 0.0
		# 推进动画 + 同步显示（不处理输入/移动）
		if playing and not paused:
			_advance_frame(delta)
			_update_frame_meta()
		return
	# 方向键采集（←→ 移动 / ↑↓ y 轴）
	var h := 0.0
	if Input.is_physical_key_pressed(KEY_RIGHT):
		h += 1.0
	if Input.is_physical_key_pressed(KEY_LEFT):
		h -= 1.0
	var v := 0.0
	if Input.is_physical_key_pressed(KEY_DOWN):
		v += 1.0
	if Input.is_physical_key_pressed(KEY_UP):
		v -= 1.0
	move_input = h
	move_input_v = v
	# 状态机调度
	if not _lock_movement:
		# 双击方向键检测（第二次按下沿 → 进入奔跑）
		var now := Time.get_ticks_msec() / 1000.0
		if Input.is_physical_key_pressed(KEY_RIGHT) and not _prev_dir_pressed.get(KEY_RIGHT, false):
			if now - _last_dir_press.get(KEY_RIGHT, -10.0) <= DBL_PRESS_WINDOW:
				_running = true
				_run_dir = 1
			_last_dir_press[KEY_RIGHT] = now
		if Input.is_physical_key_pressed(KEY_LEFT) and not _prev_dir_pressed.get(KEY_LEFT, false):
			if now - _last_dir_press.get(KEY_LEFT, -10.0) <= DBL_PRESS_WINDOW:
				_running = true
				_run_dir = -1
			_last_dir_press[KEY_LEFT] = now
		_prev_dir_pressed[KEY_RIGHT] = Input.is_physical_key_pressed(KEY_RIGHT)
		_prev_dir_pressed[KEY_LEFT] = Input.is_physical_key_pressed(KEY_LEFT)
		# 奔跑（DNF 式：按住保持，松开/反向退出）
		if _running:
			var held: bool = (_run_dir > 0 and h > 0.0) or (_run_dir < 0 and h < 0.0)
			if held:
				if _state != State.RUN:
					_facing_right = _run_dir > 0  # 先更新朝向（flip 同步用，避免首帧未翻转）
					change_state(State.RUN, 100)  # 统一 RunF，左右跑靠 flip 镜像
					# 奔跑动画从 loopstart 帧开始（全程跳过起跑过渡帧）
					var sf: SpriteFrames = _anim_sprite.sprite_frames
					var run_anim: String = _anim_sprite.animation
					if sf != null and sf.has_animation(run_anim):
						var run_total: int = sf.get_frame_count(run_anim)
						frame_index = _loopstart_frame(run_anim, run_total)
						_anim_sprite.frame = frame_index
						_update_frame_meta()  # 立即同步 Sprite2D 到 loopstart 帧（含正确翻转）
				_facing_right = _run_dir > 0
				position.x += _run_dir * RUN_SPEED * delta
				if move_input_v != 0.0:  # 奔跑中可上下移动
					position.y += move_input_v * move_speed * delta
			else:
				_running = false
				if _state == State.RUN:
					change_state(State.MOVE if h != 0.0 else State.STAY,
							20 if h > 0.0 else (21 if h < 0.0 else 0))
		else:
			if move_input_v != 0.0:
				position.y += move_input_v * move_speed * delta
			if move_input != 0.0:
				if _state != State.MOVE:
					change_state(State.MOVE, 20 if move_input > 0.0 else 21)
				_facing_right = move_input > 0.0
				position.x += move_input * move_speed * delta
			elif _state == State.MOVE:
				change_state(State.STAY, 0)
	# 攻击/闪避播完 → 回状态
	if (_state == State.ATTACK or _state == State.SKILL) and playing and not paused:
		var finished := _advance_frame(delta)
		_update_frame_meta()
		if finished:
			if move_input != 0.0:
				change_state(State.MOVE, 20 if move_input > 0.0 else 21)
			else:
				change_state(State.STAY, 0)
	else:
		# 待机/移动动画推进
		if playing and not paused:
			_advance_frame(delta)
			_update_frame_meta()
	# 连段窗口递减
	if _combo_timer > 0.0:
		_combo_timer -= delta
	# 闪避：前冲位移（VelSet x=5.5）
	if action_no == DODGE_STATE and playing and not paused:
		position.x += DODGE_SPEED * (1.0 if _facing_right else -1.0)
	# 基本招式输入（asd zxc）
	_try_basic_attack()


## asd zxc 按键（按下沿）→ 基础招式；同键连段窗口内再按 → 下一段（DNF 式多段）
func _try_basic_attack() -> void:
	for key: Key in KEY_ATTACKS:
		var down := Input.is_physical_key_pressed(key)
		var prev: bool = _prev_keys.get(key, false)
		_prev_keys[key] = down
		if down and not prev:
			var st: int = KEY_ATTACKS[key]
			# 多段：同键攻击窗口内连按 → 进下一段
			if _state == State.ATTACK and _combo_timer > 0.0 \
					and not _combo_actions.is_empty() \
					and _combo_actions[0] == st \
					and _combo_idx < _combo_actions.size() - 1:
				_combo_idx += 1
				_combo_timer = COMBO_WINDOW
				play_state(_combo_actions[_combo_idx])
				return
			# 新攻击：重置连段
			if COMBO_ATTACKS.has(st):
				_combo_actions = COMBO_ATTACKS[st]
			else:
				_combo_actions = []
			_combo_idx = 0
			_combo_timer = COMBO_WINDOW
			play_state(st)
			return


## 手动帧推进（编辑器/运行时统一，按 .tres 帧时长 = ticks/60）。返回 true = 非循环播完。
func _advance_frame(delta: float) -> bool:
	var sf: SpriteFrames = _anim_sprite.sprite_frames
	var anim_name: String = _anim_sprite.animation
	if sf == null or anim_name.is_empty():
		return false
	var total: int = sf.get_frame_count(anim_name)
	if total <= 0:
		return false
	var dur: float = sf.get_frame_duration(anim_name, frame_index)
	if dur <= 0.0:
		dur = 0.05
	_frame_timer += delta
	var finished := false
	while _frame_timer >= dur:
		_frame_timer -= dur
		if sf.get_animation_loop(anim_name):
			if frame_index >= total - 1:
				# 循环回 loopstart（MUGEN Loopstart：跳过起跑过渡帧，如 RunF 第 0 帧）
				frame_index = _loopstart_frame(anim_name, total)
			else:
				frame_index += 1
		elif frame_index < total - 1:
			frame_index += 1
		else:
			finished = true
			break
	_anim_sprite.frame = frame_index
	return finished


## 循环起始帧（anims.json 的 loopstart；默认 0 从头循环）
func _loopstart_frame(anim_name: String, total: int) -> int:
	var ano := _anim_name_to_action(anim_name)
	if ano >= 0 and anims.has(str(ano)):
		var ls: int = int(anims[str(ano)].get("loopstart", -1))
		if ls > 0 and ls < total:
			return ls
	return 0


## Sprite2D 显示当前帧素材 + 位置（offset - axis）；hitbox Clsn 同步
func _update_frame_meta() -> void:
	if action_no < 0 or not anims.has(str(action_no)):
		return
	var act: Dictionary = anims[str(action_no)]
	var frames: Array = act.get("frames", [])
	if frames.is_empty():
		return
	var fi: int = clampi(frame_index, 0, frames.size() - 1)
	var fr: Dictionary = frames[fi]
	var spr_key := "%d,%d" % [fr["sprite"][0], fr["sprite"][1]]
	# Sprite2D 素材显示 + 位置（纹理取 Animation2D 当前动画名，编辑器切动画即生效）
	var sf: SpriteFrames = _anim_sprite.sprite_frames
	var anim_name: String = _anim_sprite.animation
	if sf != null and sf.has_animation(anim_name):
		_sprite.texture = sf.get_frame_texture(anim_name, fi)
	var axis: Vector2 = _get_axis(spr_key)
	var offset := Vector2(float(fr["offset"][0]), float(fr["offset"][1]))
	_sprite.position = (offset - axis) * PREVIEW_SCALE
	_sprite.scale = PREVIEW_SCALE
	var flip: String = str(fr.get("flip", ""))
	_sprite.flip_h = flip.contains("H")
	if not _facing_right:
		_sprite.flip_h = not _sprite.flip_h
	_sprite.flip_v = flip.contains("V")
	# hitbox
	if _hitbox:
		if show_clsn:
			_hitbox.set_clsn(fr.get("clsn1", []), fr.get("clsn2", []), PREVIEW_SCALE)
			_hitbox.visible = true
		else:
			_hitbox.visible = false
	_refresh_debug()


func _get_axis(key: String) -> Vector2:
	var sp: Dictionary = sprite_map.get(key, {})
	if sp.is_empty():
		return Vector2.ZERO
	return Vector2(float(sp.get("axis_x", 0)), float(sp.get("axis_y", 0)))


## "0000_Stand" → 0；非 4 位数字前缀返回 -1
func _anim_name_to_action(anim_name: String) -> int:
	if anim_name.length() < 4:
		return -1
	var prefix: String = anim_name.substr(0, 4)
	if not prefix.is_valid_int():
		return -1
	return int(prefix)


func _refresh_debug() -> void:
	var act: Dictionary = anims.get(str(action_no), {})
	var frames: Array = act.get("frames", [])
	var clsn := get_current_clsn()
	_debug.text = (
		"[MUGEN] %s  状态 %d (%s)  帧 %d/%d  总 %d\n"
		+ "Z轻拳 X重拳 A轻脚 S重脚 C闪避（连按出第2段）\n"
		+ "双击方向奔跑 空格暂停 F盒"
	) % [
		CHARACTER_ID, action_no, act.get("name", ""),
		frame_index, frames.size(), actions.size(),
	]


func get_current_clsn() -> Dictionary:
	if action_no < 0 or not anims.has(str(action_no)):
		return {}
	var frames: Array = anims[str(action_no)].get("frames", [])
	if frames.is_empty():
		return {}
	var fi: int = clampi(frame_index, 0, frames.size() - 1)
	return {
		"clsn1": frames[fi].get("clsn1", []),
		"clsn2": frames[fi].get("clsn2", []),
	}


func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if not (event is InputEventKey and event.pressed):
		return
	var k: Key = event.keycode
	match k:
		KEY_E:
			step(1)
		KEY_Q:
			step(-1)
		KEY_SPACE:
			paused = not paused
		KEY_F:
			show_clsn = not show_clsn
		KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			var target: int = int(k) - int(KEY_0)
			if target < actions.size():
				action_idx = target
				_lock_movement = false
				_state = State.STAY
				play_action(actions[action_idx])


func step(d: int) -> void:
	action_idx = wrapi(action_idx + d, 0, actions.size())
	_lock_movement = false
	_state = State.STAY
	play_action(actions[action_idx])
