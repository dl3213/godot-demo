class_name ShellCasing extends Node2D
## 抛壳：从枪口抛出，抛物线飞行 + 旋转，落地后消失。
## 视觉用 AnimatedSprite2D（automaticshell 6 帧弹壳动画，SpriteFrames 由发射方加载注入）。

const GRAVITY := 750.0
const MAX_LIFE := 2.5

var _sprite: AnimatedSprite2D = null
var _vel: Vector2 = Vector2.ZERO
var _spin: float = 0.0
var _ground_y: float = 0.0  # 落地高度（世界坐标）
var _life: float = 0.0
var _rested: bool = false


## 初始化：frames = 弹壳动画（automaticshell），dir_sign = 朝向（1/-1），
## ground_y = 落地高度（世界坐标，由发射方传入玩家脚底 y）
func setup(p_frames: SpriteFrames, dir_sign: float, p_ground_y: float) -> void:
	_vel = Vector2(dir_sign * randf_range(70.0, 150.0), randf_range(-280.0, -200.0))
	_spin = dir_sign * randf_range(6.0, 14.0)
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
		var t := create_timer(1.2)
		t.timeout.connect(queue_free, CONNECT_ONE_SHOT)


func create_timer(time: float) -> SceneTreeTimer:
	return get_tree().create_timer(time)
