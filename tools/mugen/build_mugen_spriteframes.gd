extends SceneTree
## MUGEN 角色 SpriteFrames 预生成工具
## 读 main/player/{角色}/ 的 anims.json + atlas_manifest.json → 生成 {角色}.spriteframes 资源
## tscn 引用该资源（编辑器打开直接加载，不做 @tool 实时构建）
## 运行: Godot --headless --path . --script tools/mugen/build_mugen_spriteframes.gd <角色ID>

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var char_id := "Mai Shiranui"
	if OS.get_cmdline_user_args().size() > 0:
		char_id = OS.get_cmdline_user_args()[0]
	var dir := "res://main/player/%s" % char_id

	# 读 anims.json（动作 → 帧）
	var anims: Dictionary = {}
	var anims_path := "%s/anims.json" % dir
	if FileAccess.file_exists(anims_path):
		anims = JSON.parse_string(FileAccess.get_file_as_string(anims_path))
	if anims.is_empty():
		print("FAIL: 无 anims.json")
		quit(1)
		return

	# 读 atlas_manifest.json（帧 → 图集 region）
	var atlas_tex: Texture2D = null
	var atlas_map: Dictionary = {}
	var man_path := "%s/atlas_manifest.json" % dir
	if FileAccess.file_exists(man_path):
		var man: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(man_path))
		var files: Array = man.get("atlas_files", [])
		if not files.is_empty():
			atlas_tex = load("%s/atlas/%s" % [dir, files[0]])
		for f: Dictionary in man.get("frames", []):
			atlas_map["%d,%d" % [f["group"], f["image"]]] = f
	if atlas_tex == null:
		print("FAIL: 无 atlas 图集")
		quit(1)
		return

	# 构建 SpriteFrames（263 动画，帧 = AtlasTexture）
	# 动画顺序 = anims.json 键序（= AIR 文件 [Begin Action] 书写顺序，与 FF 一致）
	var sf := SpriteFrames.new()
	var added := 0
	for anim_key: String in anims:
		var ano := int(anim_key)
		var act: Dictionary = anims[anim_key]
		# 动画名零填充 %04d → SpriteFrames 字典序 = 数字升序 = AIR/FF 顺序
		var anim_name := "%04d_%s" % [ano, act.get("name", "")]
		sf.add_animation(anim_name)
		# loop: MUGEN Loopstart > 0，或基础动作(<200: 站/走/跳/转身等)强制循环
		# （MUGEN 中基础动作由状态系统反复重播，无 Loopstart 也持续显示）
		var loop: bool = act.get("loopstart", -1) >= 0 or ano < 200
		sf.set_animation_loop(anim_name, loop)
		for fr: Dictionary in act.get("frames", []):
			var key := "%d,%d" % [fr["sprite"][0], fr["sprite"][1]]
			if not atlas_map.has(key):
				continue
			var f: Dictionary = atlas_map[key]
			var at := AtlasTexture.new()
			at.atlas = atlas_tex
			at.region = Rect2(f["x"], f["y"], f["w"], f["h"])
			var dur := float(fr.get("ticks", 1)) / 60.0
			if dur <= 0.0:
				dur = 0.05
			sf.add_frame(anim_name, at, dur)
		added += 1

	var out_path := "%s/%s_spriteframes.tres" % [dir, char_id.replace(" ", "_")]
	var err := ResourceSaver.save(sf, out_path)
	if err == OK:
		print("OK: %s_spriteframes.tres 生成（%d 动画, %s）" % [char_id, added, out_path])
	else:
		print("FAIL: 保存失败 err=%d" % err)
		quit(1)
		return
	quit(0)
