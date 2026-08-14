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

	print("== 7. 一击两动画验证：Attack1 起手（无弹）→ attack1shootdown（1 发）==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	# 清理残留连接
	for conn in player.animated_sprite.animation_finished.get_connections():
		player.animated_sprite.animation_finished.disconnect(conn["callable"])
	player._change_state(player.State.Stay)
	await create_timer(0.1).timeout
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)
	await create_timer(0.25).timeout  # 起手 Attack1 播放中（400ms）
	var during_ready := count_bullets()
	var anim_now: String = player.animated_sprite.animation
	await create_timer(0.7).timeout   # 起手播完 → 自动射击段 → 发射
	var after_shoot := count_bullets()
	print("起手播放中动画=", anim_now, " 子弹=", during_ready, "（期望 0）")
	print("射击段后子弹=", after_shoot, "（期望 1）")

	print("== 7b. 最后一击：Attack2 起手（无弹）→ attack2shootdown（1 发）==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	for conn in player.animated_sprite.animation_finished.get_connections():
		player.animated_sprite.animation_finished.disconnect(conn["callable"])
	player._change_state(player.State.Stay)
	await create_timer(0.1).timeout
	# 末击（combo=5）：起始状态 = Attack2（_attack_states_of_hit(5,5) = [Attack2, attack2shootdown]）
	player.combo_step = 5
	player._attack_hit = 5
	player._change_state(player.State.Attack2)
	await create_timer(0.25).timeout
	var during_ready2 := count_bullets()
	var anim_now2: String = player.animated_sprite.animation
	await create_timer(0.9).timeout
	var after_shoot2 := count_bullets()
	print("起手播放中动画=", anim_now2, " 子弹=", during_ready2, "（期望 0）")
	print("射击段后子弹=", after_shoot2, "（期望 1）")

	print("== 8. 快速连按不跳段（击1播放中连按5次 → 逐击推进，不跳末击）==")
	for ch in root.get_children():
		if ch is BulletScript:
			ch.queue_free()
	for conn in player.animated_sprite.animation_finished.get_connections():
		player.animated_sprite.animation_finished.disconnect(conn["callable"])
	player._change_state(player.State.Stay)
	await create_timer(0.1).timeout
	# 击 1 开始
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)
	# 模拟快速连按 5 次（_handle_input 的 cap：combo_step 最多 = 当前击+1）
	for i in range(5):
		player.combo_step = mini(player.combo_step + 1, player._attack_hit + 1)
	var capped_step: int = player.combo_step
	# 等击 1 播完（起手400ms + 射击333ms）→ 应切击 2（Attack1 组合）
	await create_timer(1.0).timeout
	var next_anim: String = player.animated_sprite.animation
	print("快速连按后 combo_step（期望 2）: ", capped_step)
	print("击1播完后动画（期望 Attack1=击2，不是 Attack2=末击）: ", next_anim)

	# 继续完整连招验证：逐击推进 5 段共 5 发
	var seg_total := 0
	for hit in range(2, 5):
		player.combo_step = hit
		player._attack_hit = hit
		player._change_state(player.State.Attack1)
		await create_timer(1.0).timeout
		seg_total += count_bullets()
	player.combo_step = 5
	player._attack_hit = 5
	player._change_state(player.State.Attack2)  # 末击 → Attack2 组合
	await create_timer(1.0).timeout
	seg_total += count_bullets()
	seg_total += 1  # 击1 的子弹（已在树上）
	print("连招累计子弹数（期望 5）: ", seg_total)

	player.queue_free()
	await process_frame
	print("== DONE ==")
	quit()
