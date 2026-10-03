class_name LevelManager
extends Node2D


signal level_completed

# ⚠️ 2026-10-03：原波次内容只有 Arson / Dark Slayer（两个敌人已删除）→ 本管理器现在**没有任何波次**。
# 另外全项目没有场景/代码实例化 `LevelManager`（无 .tscn 实例、无消费者）＝**死代码**：要么补新敌人，要么整个删掉这个文件。
const WAVE_DELAY: float = 2.0

const WAVES: Array[Array] = []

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
