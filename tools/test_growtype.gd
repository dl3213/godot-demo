extends SceneTree
## 转职分组回归测试：
## 1) 每角色 0..4 槽切换后指令表非空
## 2) 数据驱动：取槽内第一个多方向指令技能，喂方向序列+终结键，断言命中
## 3) 回归：男鬼纯 Z（上挑）经指令表命中
func _initialize() -> void:
	call_deferred("_run")

const CHARS := [
	"res://main/player/GhostKnight_male/GhostKnight_male.tscn",
	"res://main/player/GhostKnight_female/GhostKnight_female.tscn",
	"res://main/player/Gunner_female/Gunner_female.tscn",
]

const DIR_VEC := {
	"R": Vector2.RIGHT, "L": Vector2.LEFT,
	"U": Vector2.UP, "D": Vector2.DOWN,
}

var _fail := 0

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS ", msg)
	else:
		_fail += 1
		print("FAIL ", msg)

func _run() -> void:
	for path in CHARS:
		var player: Node = load(path).instantiate()
		root.add_child(player)
		await process_frame
		player._change_state(player.State.Stay)
		await process_frame
		var name := player.name
		print("=== ", name, " ===")
		for slot in range(5):
			player.set_growtype(slot)
			player._build_skill_command_table()  # slot0 时 set_growtype 早退，强制构建
			var tbl: Dictionary = player._skill_command_table
			print("slot", slot, " table=", tbl.size())
			_check(tbl.size() > 0, name + " slot" + str(slot) + " 指令表非空")
			# 数据驱动施放：取第一个方向数>=1 的技能（跟踪完整签名，不用裸键查表）
			var cast_sig := ""
			var cast_key := ""
			var seq := []
			for sig: String in tbl:
				var parts := sig.split(",")
				var k: String = parts[parts.size() - 1]
				var dirs_str := parts.duplicate()
				dirs_str.resize(dirs_str.size() - 1)  # 去掉终结键
				if dirs_str.size() >= 1:
					cast_sig = sig
					cast_key = k
					seq = dirs_str
					break
			if cast_sig == "":
				print("  (槽内无多方向指令技能，跳过施放验证)")
				continue
			var want_skill: String = tbl[cast_sig]
			# 清缓冲 + 重置 MP/冷却，排除资源消耗导致的静默跳过（非本测试目标；
			# MP 给足（部分技能 PVF mp_cost 高于角色 mp_max，如 wavespinarea=400）
			player._skill_input.clear()
			player.stats.mp = maxf(player.stats.mp_max, 9999.0)
			if SkillManager.instance:
				SkillManager._initialize()
			for d in seq:
				player._skill_input.feed(DIR_VEC[d], false, false, false, false)
				await process_frame
			var hit: bool = player._try_cast_by_command(cast_key)
			_check(hit, name + " slot" + str(slot) + " " + cast_sig + " 命中 -> " + want_skill)
			# 真实施放断言：current_skill_data 应为目标技能（_try_cast_skill 静默跳过时不会设置）
			var cast_ok: bool = player.current_skill_data != null \
				and player.current_skill_data.skill_id == want_skill
			_check(cast_ok, name + " slot" + str(slot) + " 实际施放 " + want_skill)
			if not hit or not cast_ok:
				print("  state=", player.current_state, " buffered=", player._skill_input.get_dir_buffer(),
					" cur=", player.current_skill_data.skill_id if player.current_skill_data else "-")
			# 清缓冲 + 回待机，避免状态干扰下一槽
			player._skill_input.clear()
			player._change_state(player.State.Stay)
			await process_frame
		# 回归：男鬼纯 Z 上挑（指令表含 "Z"）
		if name == "GhostKnight_male":
			player.set_growtype(0)
			player._build_skill_command_table()
			var hit: bool = player._try_cast_by_command("Z")
			_check(hit, name + " 纯Z上挑经指令表命中")
		player.queue_free()
		await process_frame
	print("== DONE fail=", _fail, " ==")
	quit()
