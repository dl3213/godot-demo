extends SceneTree
## MUGEN 加载器 headless 冒烟测试
## 运行: Godot --headless --path . --script tools/test_mugen_loader.gd

const MugenCharacterScript := preload("res://main/mugen/MugenCharacter.gd")
const MugenCommandInputScript := preload("res://main/mugen/MugenCommandInput.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var failed := 0

	# 测试 1: Mai Shiranui（SFF v1）
	var c = MugenCharacterScript.new()
	var ok: bool = c.load_character("Mai Shiranui", Vector2(3.0, 3.0))
	print("[test] Mai load: ", ok, " anims=", c.anims.size(),
		  " sprites=", c.sprites_index.size())
	if not ok or c.anims.size() != 263:
		failed += 1
		print("  FAIL: 期望 263 动作")
	if c.sprites_index.size() != 1275:
		failed += 1
		print("  FAIL: 期望 1275 精灵")

	c.play_action(0)
	var tex_before: Texture2D = c._sprite.texture
	for i in range(120):
		c._process(1.0 / 60.0)
	print("[test] Mai action0 播放 120 帧: frame=", c.frame_index,
		  " tex=", tex_before != null, " tex_now=", c._sprite.texture != null)
	if tex_before == null:
		failed += 1
		print("  FAIL: 精灵纹理未加载")

	# 测试 3: play_name + 循环
	if not c.play_name("WalkF"):
		failed += 1
		print("  FAIL: play_name(WalkF) 失败")

	# 测试 4: 预览场景可加载
	var ps: PackedScene = load("res://main/player/Mai Shiranui/Mai Shiranui.tscn")
	print("[test] preview scene: ", ps != null)
	if ps == null:
		failed += 1
		print("  FAIL: Mai Shiranui.tscn 加载失败")

	# 测试 5: MugenCommandInput 序列解析 + 匹配
	var cmd_input = MugenCommandInputScript.new()
	var tokens := MugenCommandInputScript.parse_sequence("~D,DF,F,b")
	print("[test] parse_sequence(~D,DF,F,b): ", tokens.size(), " tokens")
	if tokens.size() != 4 or tokens[0].get("dir") != "D" or \
			tokens[3].get("key") != "b":
		failed += 1
		print("  FAIL: 序列解析错误")

	# 方向码
	if MugenCommandInputScript.dir_code(-1.0, 0.0) != "B" or \
			MugenCommandInputScript.dir_code(1.0, 1.0) != "DF" or \
			MugenCommandInputScript.dir_code(0.0, 0.0) != "N":
		failed += 1
		print("  FAIL: dir_code 错误")

	# 匹配: 喂 D → DF → F → 按下 b
	cmd_input.feed("D")
	cmd_input.feed("DF")
	cmd_input.feed("F")
	cmd_input.feed("N", ["b"])
	var matched: bool = cmd_input.match_command("~D,DF,F,b", 15)
	print("[test] match ~D,DF,F,b: ", matched)
	if not matched:
		failed += 1
		print("  FAIL: 命令序列匹配失败")

	# 不匹配: 只按 b 无方向
	var cmd2 = MugenCommandInputScript.new()
	cmd2.feed("N", ["b"])
	if cmd2.match_command("~D,DF,F,b", 15):
		failed += 1
		print("  FAIL: 无方向序列不应匹配")

	# 测试 6: play_state + skills + Clsn
	var skills: Dictionary = c.skills
	print("[test] Mai skills by_command: ", skills.size())
	if skills.size() < 50:
		failed += 1
		print("  FAIL: 期望 50+ 技能命令")
	c.play_state(3800)
	print("[test] play_state(3800): action=", c.action_no)
	if c.action_no != 3800:
		failed += 1
		print("  FAIL: play_state 未切到 3800")
	var clsn: Dictionary = c.get_current_clsn()
	print("[test] 动作", c.action_no, " Clsn: A", clsn.get("clsn1", []).size(),
		  " D", clsn.get("clsn2", []).size())
	# 站姿应至少有 Clsn2
	c.play_action(0)
	if c.get_current_clsn().get("clsn2", []).is_empty():
		failed += 1
		print("  FAIL: 站姿应有 Clsn2 受击盒")

	print(failed == 0 and "[test] ALL PASS" or "[test] FAILED: %d" % failed)
	quit(failed)
