class_name LevelManager
extends Node2D

## 关卡 01 管理器
## 管理 3 波怪物刷出 + 通关判定

signal level_completed

const ARSON := preload("res://main/enemy/Arson/Arson.tscn")
const DARK_SLAYER := preload("res://main/enemy/Dark Slayer/DarkSlayer.tscn")

## 波次间隔（秒）
const WAVE_DELAY: float = 2.0

## 波次定义：每波 3 Arson + 1 DarkSlayer
const WAVES: Array[Array] = [
	# ── 第 1 波：左 2 Arson + 右 1 Arson + 1 DarkSlayer ──
	[
		{ "scene": ARSON, "pos": Vector2(400, 500) },
		{ "scene": ARSON, "pos": Vector2(650, 500) },
		{ "scene": ARSON, "pos": Vector2(1350, 500) },
		{ "scene": DARK_SLAYER, "pos": Vector2(1550, 500) },
	],
	# ── 第 2 波：左 1 Arson + 右 2 Arson + 左 DarkSlayer ──
	[
		{ "scene": ARSON, "pos": Vector2(350, 500) },
		{ "scene": ARSON, "pos": Vector2(1250, 500) },
		{ "scene": ARSON, "pos": Vector2(1500, 500) },
		{ "scene": DARK_SLAYER, "pos": Vector2(450, 500) },
	],
	# ── 第 3 波：混合分布 + DarkSlayer 中路 ──
	[
		{ "scene": ARSON, "pos": Vector2(300, 500) },
		{ "scene": ARSON, "pos": Vector2(700, 500) },
		{ "scene": ARSON, "pos": Vector2(1200, 500) },
		{ "scene": DARK_SLAYER, "pos": Vector2(950, 500) },
	],
]

var _current_wave: int = -1
var _wave_active: bool = false
var _enemies_in_wave: int = 0
var _enemies_killed: int = 0

@onready var _wave_label: Label = $HUD/WaveLabel
@onready var _victory_label: Label = $HUD/VictoryLabel


func _ready() -> void:
	# 初始化 EnemyManager（如果尚未初始化）
	if not EnemyManager.instance:
		EnemyManager._initialize(self)

	_start_level()


func _start_level() -> void:
	_current_wave = -1
	_next_wave()


func _next_wave() -> void:
	_current_wave += 1

	# 所有波次已完成 → 通关
	if _current_wave >= WAVES.size():
		_on_level_completed()
		return

	_wave_active = true
	_enemies_killed = 0
	_enemies_in_wave = WAVES[_current_wave].size()

	_wave_label.text = "第 %d / %d 波" % [_current_wave + 1, WAVES.size()]

	# 生成当前波次所有怪物
	for entry in WAVES[_current_wave]:
		var enemy = EnemyManager.instance.spawn(entry.scene, entry.pos)
		if enemy:
			enemy.died.connect(_on_enemy_died.bind(enemy))


func _on_enemy_died(_enemy: BaseEnemy) -> void:
	_enemies_killed += 1

	# 当前波次怪物全部死亡 → 进入下一波
	if _enemies_killed >= _enemies_in_wave:
		_wave_active = false
		_wave_label.text = "第 %d 波 清除！" % [_current_wave + 1]
		await get_tree().create_timer(WAVE_DELAY).timeout
		_next_wave()


func _on_level_completed() -> void:
	_victory_label.visible = true
	_wave_label.text = "全部通关！"
	level_completed.emit()
