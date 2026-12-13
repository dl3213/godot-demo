class_name Playable
extends RefCounted
const DnfSpeed := preload("res://common/DnfSpeed.gd")
## 方向移动组合组件(组合优于继承)。
##
## 角色持有 playable 字段获得方向移动能力,而非通过继承共享移动代码。
## 职责:方向键读取 → 双击冲刺/奔跑检测 → 速度/位移计算与应用。
##
## 宿主差异通过 use_physics 适配:
##   - true  (CharacterBody2D,如 DNF 角色):驱动 host.velocity + host.move_and_slide(),
##     带视口边界 clamp,配合冲刺/空中移动状态机
##   - false (Node2D,如 KOF 预览角色):直接 host.position += 位移,无物理
##
## 使用方式(宿主在"允许移动"的状态每帧):
##   playable.process_input(delta)          # 更新方向/边沿
##   var tap := playable.poll_double_tap()  # 双击方向(ZERO=无)
##   playable.move(delta)                   # 地面移动(更新 facing,宿主自行同步 flip)
##   playable.move_dash(delta)              # 冲刺保持(返回 false=松开退出)
##   playable.move_air(delta)               # 空中水平移动
##   playable.update_running(delta)         # 奔跑自动停止(返回 true=刚结束)

# ============ 宿主与配置 ============
var host: Node2D
## true=物理移动(velocity+move_and_slide);false=直接位移(position +=)
var use_physics: bool = true
## 视口边界 clamp(仅 use_physics 生效;宿主可动态关闭,如用物理墙场景)
var viewport_clamp: bool = true

var speed: float = 340.0              # 地面移动速度(px/s)
var run_speed_multiplier: float = 1.6 # 奔跑倍率(use_physics 模式,running 时 speed 乘此)
var run_speed: float = 414.0          # 奔跑速度(直接位移模式)
var dash_speed: float = 620.0         # 冲刺速度
var double_tap_window: float = 0.25   # 双击判定窗口(秒)
var air_control_multiplier: float = 0.65  # 空中水平速度倍率
var run_stop_delay: float = 0.1       # 松开方向后奔跑自动停止延迟(秒)
## 反向输入时立即退出奔跑(默认 false;KOF 双击奔跑语义:按住同向保持,反向/松开退出)
var run_stop_on_reverse: bool = false
## DNF基类显式启用；MUGEN继续使用自己的速度/输入模型。
var dnf_movement: bool = false
var dnf_move_raw: float = 1000.0

# ============ 状态 ============
## 当前方向输入(每帧读键结果;宿主可查询,如跳跃落地/硬直后状态判定)
var move_dir: Vector2 = Vector2.ZERO
var facing_right: bool = true
## 奔跑中(双击进入;松开方向经 run_stop_delay 自动退出)
var running: bool = false
## 奔跑方向(±1;宿主双击进入时设置;run_stop_on_reverse 用)
var run_dir: float = 0.0
## 左右双击方向(冲刺方向;宿主进入 Dash 状态后每帧调 move_dash)
var dash_arm_dir: Vector2 = Vector2.ZERO

# 双击/奔跑内部状态
var _last_dir_press_time: float = 0.0
var _last_dir_pressed: Vector2 = Vector2.ZERO
var _run_stop_timer: float = 0.0

# 方向键边沿(每帧 process_input 更新,供双击判定/技能输入取用)
var _key_just_left := false
var _key_just_right := false
var _key_just_up := false
var _key_just_down := false


func _init(p_host: Node2D) -> void:
	host = p_host


## 应用配置(宿主初始化时调用;也可直接对字段赋值)
func setup(cfg: Dictionary = {}) -> void:
	speed = cfg.get("speed", speed)
	run_speed_multiplier = cfg.get("run_speed_multiplier", run_speed_multiplier)
	run_speed = cfg.get("run_speed", run_speed)
	dash_speed = cfg.get("dash_speed", dash_speed)
	double_tap_window = cfg.get("double_tap_window", double_tap_window)
	air_control_multiplier = cfg.get("air_control_multiplier", air_control_multiplier)
	run_stop_delay = cfg.get("run_stop_delay", run_stop_delay)
	use_physics = cfg.get("use_physics", use_physics)
	viewport_clamp = cfg.get("viewport_clamp", viewport_clamp)
	run_stop_on_reverse = cfg.get("run_stop_on_reverse", run_stop_on_reverse)


## 每帧更新:方向键边沿 + 当前方向输入(宿主在允许移动的状态调用)。
## **输入源 = InputMap 动作** left/right/up/down（2026-10-04 统一：原来直接轮询 `KEY_*`，
## 与 attack/jump/skill_* 的 action 读取并存两套口径，且物理/虚拟键由 `use_physical_keys` 开关决定；
## 现全项目输入一律走 InputMap → 可重绑定、语义一致，物理键语义由动作绑定本身决定）。
func process_input(_delta: float) -> void:
	_key_just_left = Input.is_action_just_pressed("left")
	_key_just_right = Input.is_action_just_pressed("right")
	_key_just_up = Input.is_action_just_pressed("up")
	_key_just_down = Input.is_action_just_pressed("down")
	move_dir = Vector2(
		Input.get_axis("left", "right"),
		Input.get_axis("up", "down")
	)


## 本帧按下的方向边沿(无则 ZERO)。供宿主喂 DNF 指令输入等使用。
func get_just_pressed_dir() -> Vector2:
	if _key_just_left:
		return Vector2.LEFT
	if _key_just_right:
		return Vector2.RIGHT
	if _key_just_up:
		return Vector2.UP
	if _key_just_down:
		return Vector2.DOWN
	return Vector2.ZERO


## 双击检测:本帧按下方向且与前一次同向且在窗口内 → 返回该方向(宿主决定进冲刺/奔跑);
## 无则 ZERO。每次按下都会更新记录(供下次判定)。
func poll_double_tap() -> Vector2:
	var d := get_just_pressed_dir()
	if d == Vector2.ZERO:
		return Vector2.ZERO
	var now := Time.get_ticks_msec() / 1000.0
	var hit := d == _last_dir_pressed and (now - _last_dir_press_time) <= double_tap_window
	_last_dir_press_time = now
	_last_dir_pressed = d
	return d if hit else Vector2.ZERO


## 地面移动:按 move_dir 计算速度/位移并应用;更新 facing。
## 宿主在调用后自行同步 flip_h 与装备层(如 _on_animated_frame_changed())。
func move(delta: float) -> void:
	if move_dir.length() > 0.1:
		if use_physics:
			var body := host as CharacterBody2D
			body.velocity = DnfSpeed.movement_velocity(move_dir, dnf_move_raw, running) if dnf_movement else move_dir * (speed * (run_speed_multiplier if running else 1.0))
		else:
			host.position += move_dir * (run_speed if running else speed) * delta
		if move_dir.x != 0.0:
			facing_right = move_dir.x >= 0.0
	else:
		if use_physics:
			var body := host as CharacterBody2D
			body.velocity = Vector2.ZERO
	if use_physics:
		(host as CharacterBody2D).move_and_slide()
		_apply_viewport_clamp()


## 冲刺保持(宿主 Dash 状态每帧调用):按住冲刺方向保持速度,可上下移动。
## 返回 false = 冲刺方向已松开,宿主应退出冲刺状态。
func move_dash(_delta: float) -> bool:
	if not is_dash_dir_held():
		return false
	var body := host as CharacterBody2D
	var vy := Input.get_axis("up", "down")
	var direction := Vector2(1.0 if facing_right else -1.0, vy)
	body.velocity = DnfSpeed.movement_velocity(direction, dnf_move_raw, true) if dnf_movement else Vector2(dash_speed * direction.x, vy * speed)
	body.move_and_slide()
	_apply_viewport_clamp()
	return true


## 空中地面投影：DNF按原生X/Y分量；其他物理宿主保留锁Y/减速语义。
func move_air(delta: float) -> void:
	var body := host as CharacterBody2D
	if dnf_movement:
		body.velocity = DnfSpeed.movement_velocity(move_dir, dnf_move_raw, false, true)
		if not is_zero_approx(move_dir.x):
			facing_right = move_dir.x > 0.0
		body.move_and_slide()
		_apply_viewport_clamp()
		return
	body.velocity.y = 0.0  # 清除地面残留 Y 速度
	if move_dir.x != 0.0:
		body.velocity.x = move_dir.x * speed * air_control_multiplier
		facing_right = move_dir.x >= 0.0
	else:
		body.velocity.x = move_toward(body.velocity.x, 0.0, speed * 2.0 * delta)
	body.move_and_slide()
	_apply_viewport_clamp()


## 后跳水平位移：按宿主给的"本帧距离"推进（显式向量 `move_and_collide` → 落点确定，
## 不受物理步长影响；带碰撞与视口 clamp）。Z 轴起落视觉由宿主负责。
func move_backstep(dir_x: float, step: float) -> void:
	move_native_horizontal(dir_x, step)

## 技能提供本帧水平距离；共用碰撞/视口约束，不修改走跑速度或在碰墙后补距。
func move_native_horizontal(dir_x: float, step: float) -> void:
	move_native_step(Vector2(dir_x * maxf(0.0, step), 0.0))


## 技能的地面位移。纵深和水平分别处理，碰到边界后仍可沿另一轴前进。
func move_native_step(step: Vector2) -> void:
	var body := host as CharacterBody2D
	body.velocity = Vector2.ZERO
	if not is_zero_approx(step.x):
		body.move_and_collide(Vector2(step.x, 0.0))
	if not is_zero_approx(step.y):
		body.move_and_collide(Vector2(0.0, step.y))
	_apply_viewport_clamp()


## 冲刺方向是否仍按住(松开退出冲刺)
func is_dash_dir_held() -> bool:
	if dash_arm_dir.x < 0.0:
		return Input.is_action_pressed("left")
	elif dash_arm_dir.x > 0.0:
		return Input.is_action_pressed("right")
	return false


## 奔跑自动停止检测:松开方向并经过 run_stop_delay → running=false;
## run_stop_on_reverse 时反向输入立即退出。
## 返回 true = 本帧刚退出奔跑(宿主应发 run_stopped 信号并处理状态)。
func update_running(delta: float) -> bool:
	if not running:
		return false
	# 反向输入(仅 run_stop_on_reverse 语义):立即退出奔跑
	if run_stop_on_reverse and run_dir != 0.0 and move_dir.x != 0.0 \
			and signf(move_dir.x) != signf(run_dir):
		running = false
		_run_stop_timer = 0.0
		return true
	if move_dir.length() <= 0.1:
		_run_stop_timer += delta
		if _run_stop_timer >= run_stop_delay:
			running = false
			_run_stop_timer = 0.0
			return true
	else:
		_run_stop_timer = 0.0
	return false


func _apply_viewport_clamp() -> void:
	if not viewport_clamp or host == null:
		return
	var vp := host.get_viewport_rect().size
	if vp.x > 0.0 and vp.y > 0.0:
		host.position = host.position.clamp(Vector2(40, 40), vp - Vector2(40, 40))
