extends SceneTree
## 状态机重构回归测试：男鬼（3段）/女鬼（4段）近战连招仍按原行为推进
## 运行: Godot --headless --path . --script tools/test_combo_regression.gd


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var results := []

	# 男鬼 3 段
	var male_scene := load("res://main/player/GhostKnight_male/GhostKnight_male.tscn")
	var male: Node = male_scene.instantiate()
	root.add_child(male)
	await process_frame
	var male_anims: Array = []
	male.combo_step = 1
	male._attack_hit = 1
	male._change_state(male.State.Attack1)
	await process_frame
	male_anims.append(String(male.animated_sprite.animation))
	male.combo_step = 2
	male._attack_hit = 2
	male._change_state(male.State.Attack2)
	await process_frame
	male_anims.append(String(male.animated_sprite.animation))
	male.combo_step = 3
	male._attack_hit = 3
	male._change_state(male.State.Attack3)
	await process_frame
	male_anims.append(String(male.animated_sprite.animation))
	print("男鬼连段动画: ", male_anims, "（期望 [Attack1, Attack2, Attack3]）")
	results.append(male_anims == ["Attack1", "Attack2", "Attack3"])
	male.queue_free()

	# 女鬼 4 段
	var female_scene := load("res://main/player/GhostKnight_female/GhostKnight_female.tscn")
	var female: Node = female_scene.instantiate()
	root.add_child(female)
	await process_frame
	var female_anims: Array = []
	var female_states := [female.State.Attack1, female.State.Attack2, female.State.Attack3, female.State.Attack4]
	for hit in range(1, 5):
		female.combo_step = hit
		female._attack_hit = hit
		female._change_state(female_states[hit - 1])
		await process_frame
		female_anims.append(String(female.animated_sprite.animation))
	print("女鬼连段动画: ", female_anims, "（期望 [Attack1, Attack2, Attack3, Attack4]）")
	results.append(female_anims == ["Attack1", "Attack2", "Attack3", "Attack4"])
	female.queue_free()

	print("回归结果: ", results)
	print("== DONE ==")
	quit()
