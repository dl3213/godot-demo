extends SceneTree
## 真实三角色身体时钟、变长帧边界、顿帧/变速、起跳/顶点/落地与空中攻击回归。
const Speed := preload("res://common/DnfSpeed.gd")
var fails: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func reset_player(player: Node2D) -> void:
	player.set("_hitstop_until_ms", 0)
	player.set("is_jumping", false)
	player.set("is_backstepping", false)
	player.set("_jump_landing", false)
	player.set("_jump_prepare_left", 0.0)
	player.set("jump_z", 0.0)
	player.set("combo_step", 0)
	player.set("_attack_hit", 0)
	player.call("_change_state", player.State.Stay)
	player.call("_refresh_anim_speed")

func attack_clock(player: Node2D, role: String) -> void:
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	for fps in [30, 60, 144]:
		reset_player(player)
		player.call("_change_state", player.State.Attack1)
		var anim: StringName = sprite.animation
		var count: int = sprite.sprite_frames.get_frame_count(anim)
		if role == "Gunner_female":
			# STATE8抵达拔枪末控制帧即转射击，不能将10000ms hold当普通帧等待。
			count -= 1
		var lengths: Array[float] = []
		var total: float = 0.0
		for i in count:
			var original: int = roundi(1000.0 * sprite.sprite_frames.get_frame_duration(anim, i) / sprite.sprite_frames.get_animation_speed(anim))
			var seconds: float = float(Speed.animation_frame_ms(original, sprite.get_playing_speed())) * 0.001
			lengths.append(seconds)
			total += seconds
		var elapsed: float = 0.0
		while elapsed < total - 0.0001:
			var dt: float = minf(1.0 / float(fps), total - elapsed - 0.00001)
			if dt <= 0.0:
				break
			player.call("_advance_body_animation", dt)
			elapsed += dt
			if elapsed >= total - 0.0001:
				break
			var expected: int = 0
			var before: float = 0.0
			while expected + 1 < count and elapsed >= before + lengths[expected] - 0.0000001:
				before += lengths[expected]
				expected += 1
			check(sprite.animation == anim and sprite.frame == expected, "%s/%d exact variable frame at %f" % [role, fps, elapsed])
			check(absf(sprite.frame_progress - (elapsed - before) / lengths[expected]) < 0.0001, role + " weighted frame progress")
		player.call("_advance_body_animation", 0.00002)
		check(sprite.animation != anim, role + " animation_finished dispatches at sum of integer frame ms")
	# 使用取证给定的824测试完整三击；不写死角色默认属性或修改JSON。
	if role == "GhostKnight_male":
		player.call("set_speed_bonus_percent", "sample_only", {"attack speed": -3.0})
		for pair in [[player.State.Attack1, 0.722], [player.State.Attack2, 0.782], [player.State.Attack3, 0.662]]:
			reset_player(player)
			player.call("_change_state", pair[0])
			var anim: StringName = sprite.animation
			player.call("_advance_body_animation", float(pair[1]) - 0.00001)
			check(sprite.animation == anim and sprite.frame == sprite.sprite_frames.get_frame_count(anim) - 1, "824 sample full clip remains until last microseconds")
			player.call("_advance_body_animation", 0.00002)
			check(sprite.animation != anim, "824 sample full clip 722/782/662ms")
		player.call("remove_speed_bonus", "sample_only")
	reset_player(player)
	player.call("_change_state", player.State.Attack1)
	player.call("_advance_body_animation", 0.02)
	var frame: int = sprite.frame
	var progress: float = sprite.frame_progress
	player.call("set_speed_bonus_percent", "mid_frame", {"attack speed": 25.0})
	check(sprite.frame == frame and is_equal_approx(sprite.frame_progress, progress), "rate change retains frame phase")
	player.set("_hitstop_until_ms", Time.get_ticks_msec() + 10000)
	player.call("_advance_body_animation", 2.0)
	check(sprite.frame == frame and is_equal_approx(sprite.frame_progress, progress), "hitstop cannot advance or finish")
	player.set("_hitstop_until_ms", 0)
	player.call("remove_speed_bonus", "mid_frame")
	# 未进入Base._process时，引擎也不得自己重复推进身体。
	frame = sprite.frame
	progress = sprite.frame_progress
	for i in 4:
		await process_frame
	check(sprite.frame == frame and is_equal_approx(sprite.frame_progress, progress), "native body clock owns animation exclusively")

func jump_action(player: Node2D, role: String) -> void:
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	var clip: Dictionary = player.get("_anim_clips_data").Jump
	var count := 17 if role == "GhostKnight_female" else 16
	check(sprite.sprite_frames.get_frame_count("Jump") == count, role + " 跳跃完整帧数")
	check(clip.frames.size() == count and clip.damage_box.size() == count, role + " 跳跃重复帧保留独立时长与受击框")
	if role == "GhostKnight_female":
		var back: Dictionary = player.get("_anim_clips_data").Backstep
		check(clip.frames == back.frames and clip.delay == back.delay and clip.damage_box == back.damage_box, "90us 后跳复用跳跃原帧")
		check(clip.jump_phases.fall_hold == 15 and clip.jump_phases.landing == 16 and clip.delay[15] == 10000
			and back.backstep_phases.air_hold == 15 and back.backstep_phases.landing == 16, "90us 落地必须越过第 15 帧停留")
	for fps in [30, 60, 144]:
		reset_player(player)
		player.call("_start_jump")
		check(is_equal_approx(float(player.get("_anim_speed_normal")), 1.0), "Jump never count/fps stretches source timeline")
		player.call("_advance_normal_jump", 0.05)
		check(float(player.get("jump_z")) == 0.0 and sprite.frame == 0, "prepare pose remains grounded")
		var expected_height: float = player.get("JUMP_HEIGHT")
		var peak: float = 0.0
		var saw_fall: bool = false
		var saw_land: bool = false
		var elapsed: float = 0.05
		for i in 400:
			player.call("_process", 1.0 / float(fps))
			elapsed += 1.0 / float(fps)
			peak = maxf(peak, float(player.get("jump_z")))
			if player.get("is_jumping") and float(player.get("jump_velocity")) < 0.0:
				saw_fall = true
				check(sprite.frame >= int(clip.jump_phases.fall) and sprite.frame <= int(clip.jump_phases.fall_hold), "descending pose follows apex")
			if player.get("_jump_landing"):
				saw_land = true
				check(not player.get("is_jumping") and float(player.get("jump_z")) == 0.0 and sprite.frame >= int(clip.jump_phases.landing), "landing pose is on ground after airborne holds")
			if player.get("current_state") == player.State.Stay:
				break
		check(saw_fall and saw_land, role + " fall and landing phases observed")
		check(peak <= expected_height + 0.01 and peak > expected_height - 0.4, role + " peak height independent of phase animation and frame rate")
		check(elapsed < 1.6 and player.get("current_state") == player.State.Stay, "%s/%d no stuck Jump: elapsed=%f state=%s frame=%d playing=%s landing=%s" % [role, fps, elapsed, player.get("current_state"), sprite.frame, sprite.is_playing(), player.get("_jump_landing")])
	# 两个停留帧在短跳中会被跳过；高跳则必须真正停住等待最高点/落地。
	reset_player(player)
	player.call("_start_jump")
	var flight: float = player.get("JUMP_DURATION")
	player.set("jump_velocity", float(player.get("jump_velocity")) * 2.0)
	player.call("_advance_normal_jump", float(player.get("_jump_prepare_left")) + flight * 0.9)
	check(player.get("is_jumping") and sprite.frame == int(clip.jump_phases.rise_hold), "long ascent waits on native hold")
	player.call("_advance_normal_jump", flight)
	check(player.get("is_jumping") and sprite.frame == int(clip.jump_phases.fall_hold), "long descent waits on native hold")
	player.call("_advance_normal_jump", 2.0)
	check(not player.get("is_jumping"), "physical landing releases long descent hold")
	# 后跳改为原生力/重量/移速模型后，仍检查自由路径的派生距离与正常收势。
	reset_player(player)
	var start: Vector2 = player.position
	player.call("_start_backstep")
	for i in 120:
		player.call("_process", 1.0 / 144.0)
	check(not player.get("is_jumping") and player.get("current_state") == player.State.Stay, "backstep completes after clock replacement")
	check(absf(absf(player.position.x - start.x) - float(player.get("BACKSTEP_DISTANCE"))) < 0.05, "native backstep distance follows actual airtime")
	# 空中攻击结束返回下降姿态，不能回到准备动作再起跳。
	reset_player(player)
	player.call("_start_jump")
	player.call("_advance_normal_jump", 0.5)
	player.call("_change_state", player.State.JumpAttack)
	player.call("_advance_normal_jump", 0.18)
	if role == "Gunner_female":
		# 空射现在是Ready/等待/Shoot/End，推进真实阶段而不是伪造一次结束信号。
		player.call("_advance_body_animation", 0.7)
	else:
		player.call("_on_anim_finished", player.State.JumpAttack)
	check(player.get("current_state") == player.State.Jump and sprite.frame >= int(clip.jump_phases.fall), "air attack returns to current fall phase")
	player.call("_advance_normal_jump", 2.0)
	check(not player.get("is_jumping"), "air attack still lands")
	# 准备阶段受击必须取消起跳，不能稍后从受击状态隐形起飞。
	reset_player(player)
	player.call("_start_jump")
	player.call("_change_state", player.State.Damage1)
	check(not player.get("is_jumping") and float(player.get("_jump_prepare_left")) == 0.0, "damage cancels grounded preparation")
	reset_player(player)

func run() -> void:
	check(Speed.animation_frame_ms(50, 0.824) == 60 and Speed.animation_frame_ms(150, 0.824) == 182, "native 824 frame evidence")
	check(Speed.animation_frame_ms(100, 1.0) == 99, "native float32 neutral percent evidence")
	var sample: Vector2 = Speed.jump_motion(430, 72420, 95)
	check(absf(sample.x * sample.x / (-2.0 * sample.y) - 123.3099974) < 0.001, "sample effective attributes reproduce measured peak")
	var holder := Node2D.new()
	root.add_child(holder)
	current_scene = holder
	for role in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var path: String = "res://main/player/%s/%s.json" % [role, role]
		var before: String = ConfigStore.read_text(path).sha256_text()
		var player: Node2D = (load("res://main/player/%s/%s.tscn" % [role, role]) as PackedScene).instantiate()
		holder.add_child(player)
		for i in 80:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		player.set("_use_viewport_clamp", false)
		await attack_clock(player, role)
		jump_action(player, role)
		check(ConfigStore.read_text(path).sha256_text() == before, "test never persists player configuration")
		print("ATTACK JUMP VERIFIED ", role)
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("ATTACK JUMP DONE fail=", fails)
	quit(fails)
