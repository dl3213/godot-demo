class_name MugenController
extends RefCounted
## MUGEN 角色预览控制器（组合优于继承，2026-09-02）：KOF 5 角色模板去重。
## 角色 .gd 只保留"常量差异 + 生命周期转发"，加载/状态机/帧推进/输入/音效/调试全内聚本控制器。
##
## host(Node2D) 需提供:
##   - 子节点（tscn 固定名）: Sprite2D / Animation2D / hitbox / debuginfo
##   - make_cfg() 传入角色常量（见 _init cfg 键: character_id/preview_scale/
##     key_attacks/combo_attacks/basic_attacks/action_sound_group/count/
##     attack_sound_group/count）
##   - host.position 位移、host.add_child(音频播放器)、host.playable 字段（回填外露）
## host 用法:
##   _controller = MugenController.new(self, _make_cfg())
##   编辑器: _controller.editor_preview()  运行时: _controller.setup_runtime()
##   _process/_input 转发 _controller.process(delta) / _controller.input(event)
##
## 参考: 原 5 角色模板 518 行/份仅常量不同（extends Node2D 独立预览体系，
## 与 DNF 角色不同继承链）；移动逻辑已组合化（Playable，见 common/Playable.gd）。

## 节点（_init 从 host 取，约定名）
var _sprite: Sprite2D
var _anim_sprite: AnimatedSprite2D
var _hitbox: Node2D
var _debug: Label

# ============ 角色常量（_init 从 cfg 读，host make_cfg 提供） ============
var character_id := ""
var preview_scale := Vector2(3.0, 3.0)
var key_attacks: Dictionary = {}   # 键 → MUGEN 状态（原 .cns 语义）
var combo_attacks: Dictionary = {} # 首段 → 后续段（多段连招）
var basic_attacks: Array = []      # 有音效动作集（基础攻击按 MUGEN 默认播 snd 0,0）
var action_sound_group := 200
var action_sound_count := 3
var attack_sound_group := 500
var attack_sound_count := 5
var debug_hint := "C必杀（连按出第2段）"  # debuginfo 键位提示（角色 C 键语义各异）

## 全角色一致常量（模板确认 5 角色相同，内置；未来差异角色可改字段）
const COMBO_WINDOW := 0.3    # 连段窗口（同 DNF ATTACK_COMBO_WINDOW）
const DODGE_STATE := 4000    # 闪避 anim 号（play_state 后 action_no=4000 时前冲）
const DODGE_SPEED := 5.5     # VelSet x=5.5（前冲，每帧像素）
const DBL_PRESS_WINDOW := 0.3  # 双击窗口（秒）
const RUN_SPEED := 414.0       # run.fwd 6.9/帧 × 60（px/s）
const MOVE_SPEED := 340.0      # 普通移动速度（px/s）

## 方向移动组合组件（Playable；use_physics=false 直接位移，KOF 双击奔跑语义）
const PlayableScript := preload("res://common/Playable.gd")
var playable = null

var host: Node2D

# ============ 数据（原角色模板成员，全量内聚） ============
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
var _facing_right := true

enum State { STAY, MOVE, RUN, ATTACK, SKILL }
var _state := State.STAY
var _lock_movement := false

# 连段
var _combo_actions: Array = []
var _combo_idx := 0
var _combo_timer := 0.0

# 音效
var _sound_map: Dictionary = {}        # "g,s" -> sounds_index 条目
var _sound_cache: Dictionary = {}      # file -> AudioStreamWAV
var _audio: AudioStreamPlayer          # 人物喊声
var _audio_action: AudioStreamPlayer   # 动作音效（挥击）
var _action_sound_idx := 0
var _attack_sound_idx := 0
var _prev_keys: Dictionary = {}        # KEY_* -> bool


func _init(p_host: Node2D, cfg: Dictionary) -> void:
	host = p_host
	character_id = cfg.get("character_id", "")
	preview_scale = cfg.get("preview_scale", preview_scale)
	key_attacks = cfg.get("key_attacks", {})
	combo_attacks = cfg.get("combo_attacks", {})
	basic_attacks = cfg.get("basic_attacks", [])
	action_sound_group = cfg.get("action_sound_group", action_sound_group)
	action_sound_count = cfg.get("action_sound_count", action_sound_count)
	attack_sound_group = cfg.get("attack_sound_group", attack_sound_group)
	attack_sound_count = cfg.get("attack_sound_count", attack_sound_count)
	debug_hint = cfg.get("debug_hint", debug_hint)
	_sprite = host.get_node_or_null("Sprite2D") as Sprite2D
	_anim_sprite = host.get_node_or_null("Animation2D") as AnimatedSprite2D
	_hitbox = host.get_node_or_null("hitbox") as Node2D
	_debug = host.get_node_or_null("debuginfo") as Label


## 运行时初始化（host._ready 非编辑器分支调用）
func setup_runtime() -> void:
	_audio = AudioStreamPlayer.new()
	host.add_child(_audio)
	_audio_action = AudioStreamPlayer.new()
	host.add_child(_audio_action)
	# 方向移动组合组件（直接位移模式，无物理/边界；KOF 双击奔跑语义）
	playable = PlayableScript.new(host)
	playable.use_physics = false
	playable.use_physical_keys = true
	playable.speed = MOVE_SPEED
	playable.run_speed = RUN_SPEED
	playable.double_tap_window = DBL_PRESS_WINDOW
	playable.run_stop_delay = 0.0
	playable.run_stop_on_reverse = true
	host.playable = playable  # 回填宿主声明字段（供外部查看）
	if _load_character():
		actions = get_action_names()
		action_anim_name.clear()
		for ano: int in actions:
			action_anim_name[ano] = "%04d_%s" % [ano, anims[str(ano)].get("name", "")]
		play_action(actions[0])


## 编辑器预览：加载数据 + 播放待机（Sprite2D 同步显示）
func editor_preview() -> void:
	_load_character()
	var sf: SpriteFrames = _anim_sprite.sprite_frames if _anim_sprite else null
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
	if _debug:
		_debug.text = "[MUGEN] %s 编辑器预览 (%d 动画)" % [character_id, names.size()]


func _load_character() -> bool:
	var dir := "res://main/player/%s" % character_id
	var manifest_path := "%s/%s.json" % [dir, character_id]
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


## 状态音效：PlaySnd（snd group,sample）；基础攻击 → 动作音效 + 人物喊声轮播
func _play_state_sound(sd: Dictionary, anim_no: int) -> void:
	var snds: Array = sd.get("sounds", [])
	if not snds.is_empty():
		var first: Array = snds[0]
		_play_sound(int(first[0]), int(first[1]))
	elif anim_no in basic_attacks:
		# 动作音效（挥击）：snd group,0~n 轮播
		_play_sound(action_sound_group, _action_sound_idx, _audio_action)
		_action_sound_idx = (_action_sound_idx + 1) % action_sound_count
		# 人物音效（喊声）：snd group,0~n 轮播
		_play_sound(attack_sound_group, _attack_sound_idx, _audio)
		_attack_sound_idx = (_attack_sound_idx + 1) % attack_sound_count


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
		var path := "res://main/player/%s/sounds/%s" % [character_id, file]
		if not FileAccess.file_exists(path):
			return
		_sound_cache[file] = load(path)
	var stream: AudioStream = _sound_cache.get(file)
	if stream == null:
		return
	player.stream = stream
	player.play()


## 每帧统一入口（host._process 转发；内部按编辑器/运行时分支）
func process(delta: float) -> void:
	if Engine.is_editor_hint():
		if _anim_sprite == null:
			return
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
	# 方向输入（Playable 组合组件）：方向采集 + 双击奔跑 + 位移应用
	playable.process_input(delta)
	move_input = playable.move_dir.x
	move_input_v = playable.move_dir.y
	if not _lock_movement:
		# 双击左右 → 进入奔跑（Playable 检测；奔跑方向 = 双击方向）
		var tap: Vector2 = playable.poll_double_tap()
		if tap.x != 0.0:
			playable.running = true
			playable.run_dir = tap.x
		# 奔跑自动停止（松开/反向退出 → 回移动/待机）
		if playable.update_running(delta):
			if _state == State.RUN:
				change_state(State.MOVE if move_input != 0.0 else State.STAY,
						20 if move_input > 0.0 else (21 if move_input < 0.0 else 0))
		# 位移（Playable 直接 position +=，含 y 轴；running 用 run_speed）
		playable.move(delta)
		_facing_right = playable.facing_right
		# 状态机调度
		if playable.running:
			if _state != State.RUN:
				_facing_right = playable.run_dir > 0.0  # 先更新朝向（flip 同步用，避免首帧未翻转）
				change_state(State.RUN, 100)  # 统一 RunF，左右跑靠 flip 镜像
				# 奔跑动画从 loopstart 帧开始（全程跳过起跑过渡帧）
				var sf: SpriteFrames = _anim_sprite.sprite_frames
				var run_anim: String = _anim_sprite.animation
				if sf != null and sf.has_animation(run_anim):
					var run_total: int = sf.get_frame_count(run_anim)
					frame_index = _loopstart_frame(run_anim, run_total)
					_anim_sprite.frame = frame_index
					_update_frame_meta()  # 立即同步 Sprite2D 到 loopstart 帧（含正确翻转）
		elif move_input != 0.0:
			if _state != State.MOVE:
				change_state(State.MOVE, 20 if move_input > 0.0 else 21)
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
		host.position.x += DODGE_SPEED * (1.0 if _facing_right else -1.0)
	# 基本招式输入（asd zxc）
	_try_basic_attack()


## asd zxc 按键（按下沿）→ 基础招式；同键连段窗口内再按 → 下一段（DNF 式多段）
func _try_basic_attack() -> void:
	for key: Key in key_attacks:
		var down := Input.is_physical_key_pressed(key)
		var prev: bool = _prev_keys.get(key, false)
		_prev_keys[key] = down
		if down and not prev:
			var st: int = key_attacks[key]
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
			if combo_attacks.has(st):
				_combo_actions = combo_attacks[st]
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
	if _sprite == null:
		return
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
	var sf: SpriteFrames = _anim_sprite.sprite_frames if _anim_sprite else null
	var anim_name: String = _anim_sprite.animation if _anim_sprite else ""
	if sf != null and sf.has_animation(anim_name):
		_sprite.texture = sf.get_frame_texture(anim_name, fi)
	var axis: Vector2 = _get_axis(spr_key)
	var offset := Vector2(float(fr["offset"][0]), float(fr["offset"][1]))
	_sprite.position = (offset - axis) * preview_scale
	_sprite.scale = preview_scale
	var flip: String = str(fr.get("flip", ""))
	_sprite.flip_h = flip.contains("H")
	if not _facing_right:
		_sprite.flip_h = not _sprite.flip_h
	_sprite.flip_v = flip.contains("V")
	# hitbox
	if _hitbox:
		if show_clsn:
			_hitbox.set_clsn(fr.get("clsn1", []), fr.get("clsn2", []), preview_scale)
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
	if _debug == null:
		return
	var act: Dictionary = anims.get(str(action_no), {})
	var frames: Array = act.get("frames", [])
	_debug.text = (
		"[MUGEN] %s  状态 %d (%s)  帧 %d/%d  总 %d\n"
		+ "Z轻拳 X重拳 A轻脚 S重脚 %s\n"
		+ "双击方向奔跑 空格暂停 F盒"
	) % [
		character_id, action_no, act.get("name", ""),
		frame_index, frames.size(), actions.size(), debug_hint,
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


## 调试键/切动作（host._input 转发）
func input(event: InputEvent) -> void:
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
