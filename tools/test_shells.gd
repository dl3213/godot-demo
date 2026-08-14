extends SceneTree
## 弹壳抛壳测试：自动手枪每射抛1个；左轮攒壳末击全抛
## 运行: Godot --headless --path . --script tools/test_shells.gd

const ShellScript := preload("res://main/combat/ShellCasing.gd")
var _shell_counter: Array = [0]

func _initialize() -> void:
	call_deferred("_run")


func _count_shells() -> int:
	var n := 0
	for ch in root.get_children():
		if ch is ShellScript and not ch.is_queued_for_deletion():
			n += 1
	return n


func _set_weapon(player: Node, type_dir: String) -> void:
	player._equipment_config["weapon"]["equ_path"] = "equipment/character/gunner/weapon/%s/xxx.equ" % type_dir


func _run() -> void:
	var scene := load("res://main/player/Gunner_female/Gunner_female.tscn")
	var player: Node = scene.instantiate()
	root.add_child(player)
	await process_frame

	# 自动手枪：每次射击抛 1 个壳
	_set_weapon(player, "automatic")
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.attack1shootdown)
	await process_frame
	var auto_shells := _count_shells()
	player._change_state(player.State.attack1shootdown)
	await process_frame
	var auto_shells2 := _count_shells()
	print("自动手枪：1 次射击壳数（期望 1）: ", auto_shells, "  2 次后（期望 2）: ", auto_shells2)

	# 清场
	for ch in root.get_children():
		if ch is ShellScript:
			ch.queue_free()
	await process_frame

	# 左轮：a1s×5 攒壳不抛，末击 a2s 抛 5 个
	_set_weapon(player, "revolver")
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is ShellScript:
			_shell_counter[0] += 1
	)
	for i in range(5):
		player.combo_step = i + 1
		player._attack_hit = i + 1
		player._change_state(player.State.attack1shootdown)
	await process_frame
	var rev_before_final := _count_shells()
	player.combo_step = 6
	player._attack_hit = 6
	player._change_state(player.State.attack2shootdown)
	await process_frame
	var rev_after_final := _count_shells()
	print("左轮：末击前树上壳数（期望 0，攒壳不抛）: ", rev_before_final)
	print("左轮：末击后总抛壳（期望 5）: ", _shell_counter[0], "  树上（期望 5）: ", rev_after_final)

	player.queue_free()
	await process_frame
	print("== DONE ==")
	quit()
