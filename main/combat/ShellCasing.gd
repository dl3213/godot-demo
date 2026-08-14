class_name ShellCasing extends Node2D
## 抛壳：从枪口抛出，抛物线飞行 + 旋转，落地后消失。
## 视觉用 AnimatedSprite2D（automaticshell 6 帧弹壳动画，SpriteFrames 由发射方加载注入）。

const GRAVITY := 1300.0
const MAX_LIFE := 1.5

var _sprite: AnimatedSprite2D = null
var _vel: Vector2 = Vector2.ZERO
var _spin: float = 0.0
var _ground_y: float = 0.0  # 落地高度（世界坐标）
var _life: float = 0.0
var _rested: bool = false
var _rest_timer: float = 0.0  # 落地停留时间
const REST_TIME := 0.4

## 弹壳抛射参数（按 .ptl 粒子量级校准）：
## 速度 400~500、向上角度 50~70°、落地后停留 0.4s、总存在 1.5s
const SPEED_MIN := 400.0
const SPEED_MAX := 500.0
const ANGLE_MIN_DEG := 50.0
const ANGLE_MAX_DEG := 70.0


## 初始化：frames = 弹壳动画（automaticshell），dir_sign = 朝向（1/-1），
## ground_y = 落地高度（世界坐标，由发射方传入玩家脚底 y）
func setup(p_frames: SpriteFrames, dir_sign: float, p_ground_y: float) -> void:
	var angle := deg_to_rad(randf_range(ANGLE_MIN_DEG, ANGLE_MAX_DEG))
	var speed := randf_range(SPEED_MIN, SPEED_MAX)
	_vel = Vector2(dir_sign * speed * cos(angle), -speed * sin(angle))
	_spin = dir_sign * randf_range(10.0, 20.0)
	_ground_y = p_ground_y
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Visual"
	_sprite.centered = true
	_sprite.z_index = 250
	_sprite.flip_h = dir_sign < 0.0
	if p_frames and p_frames.get_animation_names().size() > 0:
		_sprite.sprite_frames = p_frames
		_sprite.play(String(p_frames.get_animation_names()[0]))
	add_child(_sprite)


func _physics_process(delta: float) -> void:
	if _rested:
		_rest_timer -= delta
		if _rest_timer <= 0.0:
			queue_free()
		return
	_vel.y += GRAVITY * delta
	position += _vel * delta
	_sprite.rotation += _spin * delta
	_life += delta
	if global_position.y >= _ground_y or _life > MAX_LIFE:
		# 落地停住（短暂保留后消失）
		_rested = true
		global_position.y = _ground_y
		_vel = Vector2.ZERO
		_spin = 0.0
		_sprite.rotation = 0.0
		_rest_timer = REST_TIME
