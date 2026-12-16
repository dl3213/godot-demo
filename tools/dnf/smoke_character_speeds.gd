extends SceneTree
## 原始CHR/工程控制分层、真实位移和动画时长、独立三速、中途变速/冻结与文件不变。
const Speed := preload("res://common/DnfSpeed.gd")
const Movement := preload("res://common/Playable.gd")
var fails: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func displacement_vector(player: Node2D, direction: Vector2, mode: String = "move") -> Vector2:
	var start: Vector2 = player.position
	var movement: RefCounted = player.get("playable")
	movement.set("move_dir", direction)
	if mode == "dash":
		movement.set("dash_arm_dir", Vector2.RIGHT)
		movement.set("facing_right", true)
		Input.action_press("right")
		if direction.y > 0.0:
			Input.action_press("down")
	for i in 12:
		await physics_frame
		movement.call("move_dash" if mode == "dash" else ("move_air" if mode == "air" else "move"), 1.0 / 60.0)
	movement.set("move_dir", Vector2.ZERO)
	Input.action_release("right")
	Input.action_release("down")
	return player.position - start

func displacement(player: Node2D) -> float:
	return (await displacement_vector(player, Vector2.RIGHT)).x

func check_jump(player: Node2D, role: String, native_velocity: float, native_gravity: float) -> void:
	player.call("_start_jump")
	check(absf(float(player.get("jump_velocity")) - native_velocity) < 0.02, role + " native force/weight/jump speed gives v0")
	check(float(player.get("jump_gravity")) == native_gravity, role + " jump speed scales object gravity")
	var expected: float = native_velocity * 0.25 + 0.5 * native_gravity * 0.25 * 0.25
	for steps in [15, 36]:
		player.call("_start_jump")
		for i in steps:
			player.call("_advance_jump", 0.25 / float(steps))
		check(absf(float(player.get("jump_z")) - expected) < 0.02, role + " jump Z at 250ms independent of 60/144fps")
	player.set("is_jumping", false)
	player.set("jump_z", 0.0)
	player.call("_change_state", player.State.Stay)

func check_melee_combo(player: Node2D, role: String) -> void:
	if player.call("_use_buffered_combo"):
		return
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	player.set("combo_step", 1)
	player.set("_attack_hit", 1)
	player.call("_change_state", player.State.Attack1)
	animator.set_frame_and_progress(0, 0.0)
	player.call("_queue_attack_combo")
	player.call("_queue_attack_combo")
	check(player.get("current_state") == player.State.Attack1 and player.get("combo_step") == 2, role + " rapid input queues one hit without skipping windup")
	var active: Array = player.get("_attack_frames_data")[String(animator.animation)]
	var boundary: int = int(player.get("_normal_presentation").next_after_frame) if role == "GhostKnight_female" else int(active[1])
	animator.set_frame_and_progress(boundary, 0.9)
	player.call("_try_advance_attack_combo")
	check(player.get("current_state") == player.State.Attack1, role + " queued combo keeps full active frames")
	player.set("_hitstop_until_ms", Time.get_ticks_msec() + 10000)
	animator.set_frame_and_progress(boundary + 1, 0.0)
	player.call("_try_advance_attack_combo")
	check(player.get("current_state") == player.State.Attack1, role + " queued combo cannot cancel hit stop")
	player.set("_hitstop_until_ms", 0)
	player.call("_try_advance_attack_combo")
	check(player.get("current_state") == player.State.Attack2, role + " queued input advances after active frames without pressing again")
	check(animator.frame == 0 and player.get("_attack_hit") == 2, role + " next hit begins from first frame")
	player.set("combo_step", 0)
	player.call("_change_state", player.State.Stay)

func run() -> void:
	root.size = Vector2i(1119, 600)
	var legacy_host := Node2D.new()
	var legacy: RefCounted = Movement.new(legacy_host)
	legacy.setup({"use_physics": false, "speed": 340.0})
	legacy.move_dir = Vector2(1, 1)
	legacy.move(0.2)
	check(legacy_host.position.is_equal_approx(Vector2(68, 68)), "shared Playable keeps MUGEN movement model")
	legacy_host.free()
	check(is_equal_approx(Speed.rate(850), 0.85), "1000 neutral, not 850")
	check(is_equal_approx(Speed.duration(1.0, 1250), 0.8), "inverse duration law")
	check(is_equal_approx(Speed.effective_raw(850, 20), 1020), "bonus multiplies base, not add 20 to raw")
	check(Speed.effective_raw(850, 25) == 1062.0, "native getters truncate fractional raw after aggregation")
	check(Speed.effective_raw(850, -200) == 1.0, "86 ordinary speed getters clamp to1")
	check(is_finite(Speed.duration(1.0, -10)), "nonpositive rate cannot divide by zero")
	var holder: Node2D = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	var roles: Array[String] = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]
	for role: String in roles:
		var path: String = "res://main/player/%s/%s.json" % [role, role]
		var before: String = ConfigStore.read_text(path).sha256_text()
		var config: Dictionary = ConfigStore.read_dict(path)
		var initial: Dictionary = config.chr_attributes.initial_value
		check(config.chr_attributes.growtypes.size() == 6, role + " six native growth groups retained")
		check(not initial.has("dash_speed") and not initial.has("backstep_distance"), "controller params not native attrs")
		check(float(initial["jump speed"]) >= 80, "native jump speed not duration in seconds")
		var player: Node2D = (load("res://main/player/%s/%s.tscn" % [role, role]) as PackedScene).instantiate()
		holder.add_child(player)
		for i in 80:
			await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		player.set("_use_viewport_clamp", false)
		player.call("_sync_playable")
		player.position = Vector2(250, 350)
		var animator: AnimatedSprite2D = player.get("animated_sprite")
		var move_rate: float = float(initial["move speed"]) / 1000.0
		check(is_equal_approx(float(player.get("SPEED")), 143.0 * move_rate), role + " native absolute walk speed")
		check(not config.config.controller.has("walk_pixels_at_1000") and not config.config.controller.has("jump_duration"), "obsolete engineering motion calibration removed")
		var jump_v: float = 604.54949 if role == "GhostKnight_male" else (672.82529 if role == "GhostKnight_female" else 650.64695)
		check_jump(player, role, jump_v, -1200.0 if role == "Gunner_female" else -1425.0)
		check(is_equal_approx(player.call("get_speed_rate", "attack speed"), float(initial["attack speed"]) / 1000.0), "native attack rate " + role)
		check(is_equal_approx(player.call("get_speed_rate", "cast speed"), float(initial["cast speed"]) / 1000.0), "native casting rate " + role)
		var copy: Dictionary = player.call("get_attrs")
		copy["attack speed"] = 12345
		check(float(player.call("get_attr", "attack speed")) == float(initial["attack speed"]), "returned attrs cannot mutate source")
		var original_attributes: String = JSON.stringify(player.call("get_chr_attributes"))
		var walked: float = await displacement(player)
		check(absf(walked - 28.6 * move_rate) < 0.1, "real 12-frame walk " + role + " actual=" + str(walked))
		var diagonal: Vector2 = await displacement_vector(player, Vector2(1, 1))
		check(diagonal.distance_to(Vector2(23.8, 19.0) * move_rate) < 0.15, role + " native diagonal walk X/Y")
		var vertical: Vector2 = await displacement_vector(player, Vector2.DOWN)
		check(vertical.distance_to(Vector2(0, 22.8) * move_rate) < 0.15, role + " native vertical walk")
		var dashed: Vector2 = await displacement_vector(player, Vector2.RIGHT, "dash")
		check(dashed.distance_to(Vector2(57.2, 0) * move_rate) < 0.15, role + " real Dash uses286")
		var diagonal_dash: Vector2 = await displacement_vector(player, Vector2(1, 1), "dash")
		check(diagonal_dash.distance_to(Vector2(47.6, 22.8) * move_rate) < 0.15, role + " Dash uses238/114, no uniform2x")
		var air_walk: Vector2 = await displacement_vector(player, Vector2(1, 1), "air")
		check(air_walk.distance_to(Vector2(23.8, 9.4) * move_rate) < 0.15, role + " air Y halves integer95 to47")
		player.call("set_speed_bonus_percent", "equipment_test", {"move speed": 25.0, "attack speed": 20.0})
		var buffed_move: float = float(int(float(initial["move speed"]) * 1.25)) / 1000.0
		check(is_equal_approx(float(player.get("DASH_SPEED")), 286.0 * buffed_move), "dash follows integer native move getter")
		var faster_walk: float = await displacement(player)
		check(absf(faster_walk - 28.6 * buffed_move) < 0.1, "real 12-frame buffed walk " + role + " actual=" + str(faster_walk))
		check(is_equal_approx(player.call("get_speed_rate", "cast speed"), float(initial["cast speed"]) / 1000.0), "attack bonus never changes casting speed")
		player.call("set_speed_bonus_percent", "equipment_test", {"move speed": 25.0, "attack speed": 20.0})
		check(is_equal_approx(player.call("get_speed_bonus_percent", "attack speed"), 20.0), "same source replaces, no accumulation")
		player.call("set_speed_bonus_percent", "buff_test", {"attack speed": 10.0, "cast speed": 50.0})
		check(is_equal_approx(player.call("get_speed_raw", "attack speed"), float(initial["attack speed"]) * 1.3), "independent sources add percent before multiplying")
		player.call("remove_speed_bonus", "equipment_test")
		player.call("remove_speed_bonus", "buff_test")
		check_melee_combo(player, role)
		# 真正推进AnimatedSprite2D，核对单帧驻留进度；跨变长帧的引擎边界误差另记。
		animator.stop()
		player.call("_change_state", player.State.Attack1)
		var animation: String = String(animator.animation)
		# 隔离连招状态机；4.7的跨帧循环首次使用旧帧速率，不能把该误差混成速度单位。
		var clock: AnimatedSprite2D = AnimatedSprite2D.new()
		clock.sprite_frames = animator.sprite_frames.duplicate() as SpriteFrames
		clock.sprite_frames.set_animation_loop(animation, false)
		clock.speed_scale = animator.speed_scale
		holder.add_child(clock)
		clock.play(animation)
		var longest: int = 0
		for frame_index in clock.sprite_frames.get_frame_count(animation):
			if clock.sprite_frames.get_frame_duration(animation, frame_index) > clock.sprite_frames.get_frame_duration(animation, longest):
				longest = frame_index
		clock.set_frame_and_progress(longest, 0.1)
		# 对齐到下一个process信号再取锚点，避开创建当帧的内部处理顺序。
		await process_frame
		var progress_start: float = clock.frame_progress
		var observed: float = 0.0
		for i in 4:
			# process_frame 在动画更新前发出，当前 delta 对应下一次信号前推进的进度。
			observed += clock.get_process_delta_time()
			await process_frame
		var frame_seconds: float = clock.sprite_frames.get_frame_duration(animation, longest) / clock.sprite_frames.get_animation_speed(animation)
		# 女鬼首段1.8与女枪draw1.1分别有源控制，不能再用裸攻速替代当前动作实际速率。
		var expected_progress: float = observed * clock.speed_scale / frame_seconds
		check(clock.frame == longest and absf(clock.frame_progress - progress_start - expected_progress) < 0.001, "actual per-frame residence follows native attack rate " + role)
		clock.queue_free()
		player.call("_change_state", player.State.Stay)
		# 活动技能按声明走cast；不以技能名字/伤害类别猜速度类型。
		var key: String = "skill/swordman/gorecross.skl" if role == "GhostKnight_male" else ("skill/atswordman/liftslash.skl" if role == "GhostKnight_female" else "skill/atgunner/fastknee.skl")
		var data: Dictionary = player.call("_get_skills_json")
		var had_type: bool = data[key].has("speed_type")
		var previous_type: Variant = data[key].get("speed_type")
		data[key]["speed_type"] = "cast speed"
		player.call("_try_cast_skill", player.call("_build_skill_data", key))
		check(player.get("current_state") == player.State.SkillActive, "real cast enters SkillActive")
		check(is_equal_approx(float(player.get("_anim_speed_normal")), float(initial["cast speed"]) / 1000.0), "declared cast profile applies")
		var renderer: Node2D = player.get("_native_effect_player")
		renderer.set_process(false)
		var start: float = renderer.get("elapsed_ms")
		renderer.call("_process", 0.01)
		check(is_equal_approx(float(renderer.get("elapsed_ms")) - start, 10.0 * float(initial["cast speed"]) / 1000.0), "native effects use casting clock")
		var frame: int = animator.frame
		var progress: float = animator.frame_progress
		var old_time: float = renderer.get("elapsed_ms")
		player.call("set_speed_bonus_percent", "casting_test", {"cast speed": 50.0})
		check(animator.frame == frame and is_equal_approx(animator.frame_progress, progress), "mid-animation speed change preserves frame and phase")
		check(is_equal_approx(float(renderer.get("elapsed_ms")), old_time), "rate change never resets effect clock")
		renderer.call("_process", 0.01)
		check(is_equal_approx(float(renderer.get("elapsed_ms")) - old_time, 15.0 * float(initial["cast speed"]) / 1000.0), "effect clock follows new speed immediately")
		player.set("_hitstop_until_ms", Time.get_ticks_msec() + 10000)
		player.call("set_speed_bonus_percent", "casting_test", {"cast speed": 100.0})
		old_time = renderer.get("elapsed_ms")
		renderer.call("_process", 1.0)
		check(animator.speed_scale == 0.0 and float(renderer.get("elapsed_ms")) == old_time, "buff change cannot release hit stop")
		player.set("_hitstop_until_ms", 0)
		player.set("_charging_skill_key", key)
		player.set("_charge_hold_frame", animator.frame)
		player.call("remove_speed_bonus", "casting_test")
		renderer.call("_process", 1.0)
		check(animator.speed_scale == 0.0 and float(renderer.get("elapsed_ms")) > old_time, "buff preserves body hold while charge effects keep their clock")
		player.call("_change_state", player.State.Damage1)
		check(renderer.get("tracks").is_empty(), "damage clears native effects")
		if had_type:
			data[key]["speed_type"] = previous_type
		else:
			data[key].erase("speed_type")
		check(JSON.stringify(player.call("get_chr_attributes")) == original_attributes, "runtime bonuses never modify native growth or base")
		check(ConfigStore.read_text(path).sha256_text() == before, "runtime test never persists character configuration")
		print("SPEED VERIFIED ", role, " attack=", float(initial["attack speed"]) / 1000.0, " cast=", float(initial["cast speed"]) / 1000.0)
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	print("CHARACTER SPEEDS DONE fail=", fails)
	quit(fails)
