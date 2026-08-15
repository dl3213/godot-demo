class_name ShellCasing extends Node2D
## 抛壳：参数取自解包 automaticshell.ptl / gatlingshell.ptl（DNF 客户端粒子配置）：
##   x_axis 初速 -27（向后抛）→ 1s 线性减到 0（move_variable_1 = [v0, 0]）
##   y_axis 初速 30（深度轴，2D 游戏忽略）
##   z_axis 初速 100（向上抛）→ 1s 线性减到 0
##   gravity 500 px/s²、life_time 2000ms、random_range 80（生成位置随机范围 ±40px）
##   landing_type vanish → 落地后躺地面停留至寿命结束再消失（DNF 观感：弹壳落地短暂停留）
## 视觉用 AnimatedSprite2D（automaticshell 6 帧旋转动画，SpriteFrames 由发射方加载注入）。

const GRAVITY := 500.0       # .ptl: gravity
const MAX_LIFE := 2.0        # .ptl: life_time 2000ms
const VEL_X := -27.0         # .ptl: x_axis 初速（向后抛；setup 里乘 dir_sign）
const VEL_Z := 100.0         # .ptl: z_axis 初速（向上抛 → 屏幕 y 负方向）
const DECAY_TIME := 1.0      # .ptl: move_variable_1 = [v0, 0] → 1s 内线性减速到 0
const SPAWN_RANGE := 80.0    # .ptl: random_range（生成位置随机范围，半径 40px）
const SPEED_SCALE := 2.0     # 解包值单位换算校准：px/s 假设下弹道过小（仅 8px 高），×2 使飞行可见

var _sprite: AnimatedSprite2D = null
var _vel: Vector2 = Vector2.ZERO
var _vel0: Vector2 = Vector2.ZERO  # 初始速度（线性衰减基准）
var _ground_y: float = 0.0  # 落地高度（世界坐标）
var _life: float = 0.0
var _rested: bool = false  # 落地停留（躺地面至寿命结束）
var _land_sfx_path: String = ""  # 落地音效路径（非空时落地播放；audio.xml GUN_CARTRIDGE_DROP）
var _land_sfx: AudioStreamPlayer = null
var _delay: float = 0.0  # 延迟激活（秒）：左轮末击依次抛壳用，延迟期间隐藏且不物理


## setup(frames, dir_sign, ground_y, origin, land_sfx_path="", delay=0.0)：
## frames = 弹壳动画（automaticshell），dir_sign = 朝向（1/-1，乘在后抛 x 上），
## ground_y = 落地高度（世界坐标，发射方传入玩家脚底 y），
## origin = 抛壳窗世界坐标（发射点；生成时叠加 random_range 随机偏移），
## land_sfx_path = 弹壳落地音效（GUN_CARTRIDGE_DROP；空串则无声），
## delay = 延迟激活秒数（左轮弹巢依次抛壳：间隔生成→间隔落地→"叮叮叮"串音）
func setup(p_frames: SpriteFrames, dir_sign: float, p_ground_y: float, p_origin: Vector2,
		p_land_sfx_path: String = "", p_delay: float = 0.0) -> void:
	_vel = Vector2(dir_sign * VEL_X * SPEED_SCALE, -VEL_Z * SPEED_SCALE)  # 向后上方（屏幕 y 向上为负）
	_vel0 = _vel
	_ground_y = p_ground_y
	_land_sfx_path = p_land_sfx_path
	_delay = p_delay
	# random_range 是 DNF 3D 创建位置随机（x/y/z）；2D 下只随机水平 x（垂直保持抛壳窗高度，避免生成即落地）
	global_position = p_origin + Vector2(randf_range(-SPAWN_RANGE, SPAWN_RANGE) * 0.5, 0.0)
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Visual"
	_sprite.centered = true
	_sprite.z_index = 250
	_sprite.flip_h = dir_sign < 0.0
	if p_frames and p_frames.get_animation_names().size() > 0:
		_sprite.sprite_frames = p_frames
		_sprite.play(String(p_frames.get_animation_names()[0]))
	add_child(_sprite)
	# 延迟激活：隐藏并停物理，倒计时结束后恢复
	if _delay > 0.0:
		_sprite.visible = false
		_vel = Vector2.ZERO


func _physics_process(delta: float) -> void:
	if _delay > 0.0:
		_delay -= delta
		if _delay > 0.0:
			return
		# 延迟结束：恢复物理与显示
		_vel = _vel0
		if _sprite:
			_sprite.visible = true
	_life += delta
	if _rested:
		# 落地停留：躺地面直到寿命结束
		if _life > MAX_LIFE:
			queue_free()
		return
	# 初速线性衰减（1s 内 v0 → 0，对应 move_variable_1 = [v0, 0]）
	_vel -= _vel0 * (delta / DECAY_TIME)
	_vel.y += GRAVITY * delta
	position += _vel * delta
	if global_position.y >= _ground_y:
		# 落地：躺下，停留至寿命结束
		_rested = true
		global_position.y = _ground_y
		_vel = Vector2.ZERO
		_sprite.rotation = 0.0
		_play_land_sfx()
	elif _life > MAX_LIFE:
		queue_free()


## 落地音效（弹壳落地声，一次性播放）
func _play_land_sfx() -> void:
	if _land_sfx_path.is_empty():
		return
	if _land_sfx == null:
		var stream: AudioStream = load(_land_sfx_path) as AudioStream
		if stream == null:
			return
		_land_sfx = AudioStreamPlayer.new()
		_land_sfx.name = "LandSFX"
		_land_sfx.volume_db = -10.0
		_land_sfx.stream = stream
		add_child(_land_sfx)
	_land_sfx.play()
