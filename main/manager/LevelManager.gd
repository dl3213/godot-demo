class_name LevelManager
extends Node2D


signal level_completed

const ARSON := preload("res://main/enemy/Arson/Arson.tscn")
const DARK_SLAYER := preload("res://main/enemy/Dark Slayer/DarkSlayer.tscn")

const WAVE_DELAY: float = 2.0

const WAVES: Array[Array] = [
	[
		{ "scene": ARSON, "pos": Vector2(400, 500) },
		{ "scene": ARSON, "pos": Vector2(650, 500) },
		{ "scene": ARSON, "pos": Vector2(1350, 500) },
		{ "scene": DARK_SLAYER, "pos": Vector2(1550, 500) },
	],
	[
		{ "scene": ARSON, "pos": Vector2(350, 500) },
		{ "scene": ARSON, "pos": Vector2(1250, 500) },
		{ "scene": ARSON, "pos": Vector2(1500, 500) },
		{ "scene": DARK_SLAYER, "pos": Vector2(450, 500) },
	],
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
	if not EnemyManager.instance:
		EnemyManager._initialize(self)

	_start_level()


func _start_level() -> void:
	_current_wave = -1
	_next_wave()


func _next_wave() -> void:
	_current_wave += 1

	if _current_wave >= WAVES.size():
		_on_level_completed()
		return

	_wave_active = true
	_enemies_killed = 0
	_enemies_in_wave = WAVES[_current_wave].size()

	_wave_label.text = "第 %d / %d 波" % [_current_wave + 1, WAVES.size()]

	for entry in WAVES[_current_wave]:
		var enemy = EnemyManager.instance.spawn(entry.scene, entry.pos)
		if enemy:
			enemy.died.connect(_on_enemy_died.bind(enemy))


func _on_enemy_died(_enemy: BaseEnemy) -> void:
	_enemies_killed += 1

	if _enemies_killed >= _enemies_in_wave:
		_wave_active = false
		_wave_label.text = "第 %d 波 清除！" % [_current_wave + 1]
		await get_tree().create_timer(WAVE_DELAY).timeout
		_next_wave()


func _on_level_completed() -> void:
	_victory_label.visible = true
	_wave_label.text = "全部通关！"
	level_completed.emit()
