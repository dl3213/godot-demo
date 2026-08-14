extends SceneTree
## 女枪子弹系统冒烟测试（headless）
## 运行: Godot --headless --path . --script tools/test_bullets.gd

const BulletScript := preload("res://main/combat/Bullet.gd")


func count_bullets() -> int:
	var n := 0
	for ch in root.get_children():
		if ch is BulletScript and not ch.is_queued_for_deletion():
			n += 1
	return n


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("== 1. Bullet 类 ==")
	var b = BulletScript.new()
	b.setup(null, Vector2.RIGHT, 100.0, 500.0, 1.0, 5.0, null, "")
	print("instance ok: ", b != null)
	b.free()

	print("== 2. Gunner_female 场景 ==")
	var scene := load("res://main/player/Gunner_female/Gunner_female.tscn")
	print("scene loaded: ", scene != null)
	var player: Node = scene.instantiate()
	root.add_child(player)
	await process_frame
	print("player ready, state=", player.current_state)

	print("== 3. 子弹 SpriteFrames（bullet atlas manifest）==")
	for anim in ["pistol", "1_tan_normal", "bowgun", "1_hand_dodge", "musket"]:
		var sf: SpriteFrames = player._bullet_frames(anim)
		var n: int = sf.get_frame_count(anim) if sf else -1
		print("  ", anim, " -> ", n, " 帧")

	print("== 3b. 攻击判定盒（ATTACK_BOX）==")
	for anim in ["pistol", "1_tan_normal", "bowgun", "1_hand_dodge", "musket"]:
		var boxes: Array = player._bullet_boxes(anim)
		var desc: String = "无(圆形fallback)"
		if not boxes.is_empty():
			desc = ""
			for i in boxes.size():
				desc += " 帧%d:%d盒" % [i, (boxes[i] as Array).size()]
		print("  ", anim, " -> ", desc)

	print("== 4. 武器类型 ==")
	print("weapon_type: ", player._get_weapon_type())

	print("== 5. 发射函数直调 ==")
	player._spawn_bullet()
	await process_frame
	var bullets := 0
	for ch in root.get_children():
		if ch is BulletScript:
			bullets += 1
			print("  bullet spawned: dir=", ch.direction, " speed=", ch.speed, " pos=", ch.global_position)
	print("bullets in tree: ", bullets)

	print("== 6. 真实攻击链路（切状态 → 动画帧变化 → 发射）==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	await process_frame
	print("attack_frame_config: ", player.attack_frame_config)
	print("anim_clips Attack1: ", player._anim_clips_data.get("Attack1", {}))
	player._change_state(player.State.Attack1)
	var spawned := 0
	for i in range(90):  # ~1.5s 足够播完 Attack1
		await process_frame
		if i % 10 == 0:
			print("  t=", i, " anim=", player.animated_sprite.animation, " frame=", player.animated_sprite.frame,
				" playing=", player.animated_sprite.is_playing(), " state=", player.current_state)
		for ch in root.get_children():
			if ch is BulletScript and not ch.is_queued_for_deletion():
				spawned += 1
				print("  [真实链路] bullet: anim=", ch._anim_name, " dir=", ch.direction, " pos=", ch.global_position)
				ch.queue_free()
				break
		if spawned > 0:
			break
	print("真实链路发射数: ", spawned)

	player._burst_total = 0  # 重置上一节残留连发`n	player._burst_count = 0`n	print("== 7. 一击两动画验证：Attack1 起手（无弹）→ attack1shootdown（1 发）==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	# 清理残留连接
	for conn in player.animated_sprite.animation_finished.get_connections():
		player.animated_sprite.animation_finished.disconnect(conn["callable"])
	player._change_state(player.State.Stay)
	await create_timer(0.1).timeout
	player.combo_step = 1
	player._change_state(player.State.Attack1)
	await create_timer(0.25).timeout  # 起手 Attack1 播放中（400ms）
	var during_ready := count_bullets()
	var anim_now: String = player.animated_sprite.animation
	await create_timer(0.7).timeout   # 起手播完 → 自动射击段 → 发射
	var after_shoot := count_bullets()
	print("起手播放中动画=", anim_now, " 子弹=", during_ready, "（期望 0）")
	print("射击段后子弹=", after_shoot, "（期望 1）")

	print("== 7b. 单次普攻连发：一次 X（一击）= 5 发子弹 ==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	for conn in player.animated_sprite.animation_finished.get_connections():
		player.animated_sprite.animation_finished.disconnect(conn["callable"])
	player._change_state(player.State.Stay)
	await create_timer(0.1).timeout
	var burst_counter: Array = [0]
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is BulletScript:
			burst_counter[0] += 1
	)
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)
	await create_timer(0.5).timeout
	var during_shoot: int = burst_counter[0]
	await create_timer(1.0).timeout
	print("射击段期间发射数（期望 5）: ", during_shoot)
	print("普攻结束总发射数（期望 5）: ", burst_counter[0], "  最终状态: ", player.current_state, "（期望 Stay）")

	print("== 8. 连续两次普攻（每次 X 一次普攻 5 发）==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	for conn in player.animated_sprite.animation_finished.get_connections():
		player.animated_sprite.animation_finished.disconnect(conn["callable"])
	player._change_state(player.State.Stay)
	await create_timer(0.1).timeout
	var round_counter: Array = [0]
	root.child_entered_tree.connect(func(n: Node) -> void:
		if n is BulletScript:
			round_counter[0] += 1
	)
	# 第 1 次普攻（一击播完自动回待机）
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)
	await create_timer(1.2).timeout
	var after_first: int = round_counter[0]
	var state_after_first: int = int(player.current_state)
	# 第 2 次普攻
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)
	await create_timer(1.2).timeout
	print("第 1 次普攻发射（期望 5）: ", after_first, "  播完状态: ", state_after_first, "（期望 Stay）")
	print("两次普攻总发射（期望 10）: ", round_counter[0])

	player.queue_free()
	await process_frame
	print("== DONE ==")
	quit()
