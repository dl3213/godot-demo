class_name EnemyManager

static var instance: EnemyManager = null

var main: Node = null

# 跟踪所有活着的怪物
var _alive_enemies: Array[BaseEnemy] = []


static func _initialize(root: Node) -> void:
	log.info("EnemyManager 初始化完成")
	instance = EnemyManager.new()
	instance.main = root


## 生成一个怪物并跟踪
func spawn(enemy_scene: PackedScene, pos: Vector2) -> BaseEnemy:
	if not enemy_scene:
		push_error("EnemyManager: enemy_scene 为 null")
		return null

	var enemy := enemy_scene.instantiate() as BaseEnemy
	if not enemy:
		push_error("EnemyManager: 场景根节点不是 BaseEnemy")
		return null
	enemy.global_position = pos
	main.add_child(enemy)

	# 连接 died 信号以自动移除跟踪
	enemy.died.connect(_on_enemy_died.bind(enemy))
	_alive_enemies.append(enemy)

	return enemy


## 怪物死亡时自动从跟踪列表移除
func _on_enemy_died(enemy: BaseEnemy) -> void:
	var idx = _alive_enemies.find(enemy)
	if idx >= 0:
		_alive_enemies.remove_at(idx)


## 清除所有活着的怪物
func despawn_all() -> void:
	for enemy in _alive_enemies.duplicate():
		if is_instance_valid(enemy):
			enemy.queue_free()
	_alive_enemies.clear()


## 获取当前活着的怪物数量
func get_alive_count() -> int:
	return _alive_enemies.size()
