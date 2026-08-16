extends SceneTree
## 三角色技能系统测试：指令匹配 → 技能触发（动画/特效/音效）
## 运行: Godot --headless --path . --script tools/test_skill_system.gd

var _sfx_count: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _feed_dirs(player: Node, dirs: Array) -> void:
	for d in dirs:
		player._skill_input.feed(d, false, false, false, false)
		await process_frame


func _check(player: Node, label: String, dirs: Array, key: String, expect_anim: String,
		expect_mp_cost: int = -1, growtype: int = 0) -> void:
	if growtype > 0:
		player.set_growtype(growtype)
		player._build_skill_command_table()
	var before: int = player.current_state
	var hit: bool = await _try_cast(player, dirs, key)
	await create_timer(0.2).timeout
	var state_ok: bool = player.current_state == player.State.SkillActive or not hit
	var anim: String = player.animated_sprite.animation if player.animated_sprite else "-"
	var mp_ok: bool = expect_mp_cost < 0 or player.stats.mp >= 0.0
	print("  [%s] 命中=%s 动画=%s（期望 %s）状态=%s MP检查=%s"
		% [label, hit, anim, expect_anim, player.current_state, mp_ok])


func _try_cast(player: Node, dirs: Array, key: String) -> bool:
	await _feed_dirs(player, dirs)
	return player._try_cast_by_command(key)


func _run() -> void:
	var bus := root.get_node_or_null("EventBus")
	bus.sfx_play.connect(func(_p, _v, _pan): _sfx_count += 1)

	var cases := [
		["GhostKnight_male", [Vector2.RIGHT, Vector2.RIGHT], "Z", "grandwave", "邪光斩"],
		["GhostKnight_male", [], "Z", "Up_Attack", "上挑"],
		["GhostKnight_female", [Vector2.DOWN, Vector2.RIGHT], "Z", "siryun", "波动斩"],
		["GhostKnight_female", [], "Z", "liftslash", "浮空击"],
		["Gunner_female", [Vector2.RIGHT, Vector2.RIGHT], "Z", "multiheadshotready", "爆头一击", -1, 1],
		["Gunner_female", [], "Z", "aerialknee", "后撩踢"],
	]
	for c in cases:
		var scene := load("res://main/player/%s/%s.tscn" % [c[0], c[0]])
		var player: Node = scene.instantiate()
		root.add_child(player)
		await process_frame
		player._change_state(player.State.Stay)
		await process_frame
		print("=== ", c[0], " -> ", c[4], " (", c[3], ")")
		await _check(player, c[4], c[1], c[2], c[3], c[5] if c.size() > 5 else -1,
			c[6] if c.size() > 6 else 0)
		player.queue_free()
		await process_frame

	print("技能音效事件数（期望 >0）: ", _sfx_count)
	print("== DONE ==")
	quit()
