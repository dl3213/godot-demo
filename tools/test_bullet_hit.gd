extends SceneTree
## 子弹命中集成测试（headless）：女枪发射子弹 → 命中 Arson → HP 减少
## 运行: Godot --headless --path . --script tools/test_bullet_hit.gd

var _hit_log: Array = []

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var player_scene := load("res://main/player/Gunner_female/Gunner_female.tscn")
	var player: Node = player_scene.instantiate()
	root.add_child(player)
	await process_frame

	var arson_scene := load("res://main/enemy/Arson/Arson.tscn")
	var enemy: Node = arson_scene.instantiate()
	enemy.position = player.position + Vector2(250, 0)
	root.add_child(enemy)
	await process_frame

	print("enemy hp before: ", enemy.stats.hp)
	enemy.hp_changed.connect(func(old, new, maxv): _hit_log.append([old, new, maxv]))

	# 真实攻击链路：模拟按 X（combo_step/_attack_hit）→ 切攻击状态 → 起手 → 自动射击 → 发射
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)

	# 等子弹飞行命中（速度 700，距离 250 → ~0.36s；动画帧推进 ~0.2s 到射击帧）
	await create_timer(1.2).timeout

	print("hp_changed events: ", _hit_log)
	print("enemy hp after: ", enemy.stats.hp)
	print("hit_landed 触发次数: ", _hit_log.size() > 0)

	player.queue_free()
	enemy.queue_free()
	await process_frame
	print("== DONE ==")
	quit()
