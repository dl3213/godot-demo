extends SceneTree
## 只使用.tmp存档；包含一次独立进程退出和重新加载。
const PATH := "res://.tmp/character_selection.json"
var fails := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)
func run() -> void:
	var saves := root.get_node("SaveManager")
	var global := root.get_node("Global")
	check(not saves.get("_character_persistence_enabled"), "script tools do not touch real selection save")
	if OS.get_cmdline_user_args().has("selection-child"):
		saves.load_current_character(PATH)
		global.current_character_id = "f_gunner"
		# 确保退出兜底也会写，而不只测试setter的即时保存。
		DirAccess.remove_absolute(PATH)
		quit()
		return
	DirAccess.make_dir_recursive_absolute("res://.tmp")
	if FileAccess.file_exists(PATH): DirAccess.remove_absolute(PATH)
	saves.load_current_character(PATH)
	check(global.current_character_id == "", "first run has no forced selection")
	for cid: String in ["swordman", "f_swordman", "f_gunner"]:
		global.current_character_id = cid
		check(ConfigStore.read_dict(PATH).get("character_id") == cid, "selection saved " + cid)
		global.current_character_id = ""
		saves.load_current_character(PATH)
		check(PlayerFactory.current_cid() == cid, "factory restores role even before current_scene exists")
		check(global.current_character_id == cid, "selection restored " + cid)
	global.current_character_id = "invalid-character"
	check(ConfigStore.read_dict(PATH).get("character_id") == "f_gunner", "unknown id cannot overwrite last valid selection")
	ConfigStore.write_json(PATH, {"character_id":42})
	global.current_character_id = ""
	saves.load_current_character(PATH)
	check(global.current_character_id == "", "invalid stored type falls back safely")
	var output: Array = []
	var exit_code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tools/dnf/smoke_character_selection.gd", "--", "selection-child"], output, true)
	check(exit_code == 0, "exit subprocess succeeded")
	check(ConfigStore.read_dict(PATH).get("character_id") == "f_gunner", "quit writes cached last character")
	global.current_character_id = ""
	saves.load_current_character(PATH)
	check(global.current_character_id == "f_gunner", "restart restores exited character")
	# 验证常规场景入口无需新建/选择角色即可取回记忆。
	var scene := Node2D.new()
	root.add_child(scene)
	current_scene = scene
	check(PlayerFactory.current_cid() == "f_gunner", "scene factory reads restored character")
	var selection := load("res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn").instantiate() as Control
	scene.add_child(selection)
	check(selection.get("_selected_id") == "f_gunner", "selection screen highlights remembered role")
	var panel := selection.get_node("DnfSelection") as Control
	var backdrop := panel.get_node("Backdrop") as TextureRect
	var reader := panel.get("_reader") as DnfNpkReader
	check(reader != null and reader.path == "res://assets/dnf90us/sprite_interface2_charactercreate.NPK", "界面包从项目内读取")
	check(backdrop.get("asset_root") == "res://assets/dnf90us", "动态立绘从项目内读取")
	check(panel.visible and not selection.get_node("IconColumn").visible, "DNF 与其他角色入口分开")
	check(not panel.get_node("Start").disabled, "允许进入游戏")
	var ids := ["swordman", "f_swordman", "f_gunner"]
	for cid: String in ids:
		panel.get_node("Cards/Next").pressed.emit()
		check(selection.get("_selected_id") == cid, "向右切换 " + cid)
		for other: String in ids:
			check(panel.get_node("Cards/" + other).button_pressed == (cid == other), "头像互斥 " + other)
	panel.get_node("Cards/Previous").pressed.emit()
	selection.get_node("Roster").pressed.emit()
	check(not panel.visible and selection.get_node("IconColumn").visible, "其他角色可进入")
	selection.get_node("Roster").pressed.emit()
	check(panel.visible and selection.get("_selected_id") == "f_swordman", "返回时记住浏览角色")
	var branches := panel.get_node("Branches")
	var description := panel.get_node("Description") as TextureRect
	var status := panel.get_node("Details/Status") as TextureRect
	var base_text := description.texture
	var base_status := status.texture
	check(base_text != null and base_status != null, "基础职业介绍和雷达图")
	check(branches.get_node("Extra").visible, "保留刃影入口")
	var knight := branches.get_node("Second") as TextureButton
	knight.pressed.emit()
	check(knight.tooltip_text == "暗殿骑士" and knight.button_pressed, "女鬼剑按选角顺序预览")
	check(backdrop.get("_active") == "11swordmanF_2.avi", "暗殿骑士立绘")
	check(description.texture != base_text and status.texture != base_status, "转职切换介绍和雷达图")
	knight.pressed.emit()
	check(description.texture == base_text and status.texture == base_status, "再次点击返回基础职业")
	check(backdrop.get("_active") == "11swordmanF.avi", "恢复基础职业立绘")
	check(global.current_character_id == "f_gunner", "浏览不改档")
	if OS.get_cmdline_user_args().has("--motion"):
		var deadline := Time.get_ticks_msec() + 12000
		var bases := ["00SwordmanM.avi", "11swordmanF.avi", "05gunnerF.avi"]
		while not backdrop.get("_clips").has_all(bases) and Time.get_ticks_msec() < deadline:
			await process_frame
		for cid: String in ids:
			panel.get_node("Cards/" + cid).pressed.emit()
			await process_frame
			await process_frame
			var tex := backdrop.texture
			check(tex != null and tex.get_size() == Vector2(800, 600), "左侧背景 " + cid)
			var frame: int = backdrop.get("_frame")
			await create_timer(0.15).timeout
			check(frame != backdrop.get("_frame"), "背景播放 " + cid)
		# 实际跨过片尾，验证末帧没有停住。
		var wrapped := false
		deadline = Time.get_ticks_msec() + 4500
		while Time.get_ticks_msec() < deadline:
			var prev: int = backdrop.get("_frame")
			await process_frame
			if backdrop.get("_frame") < prev:
				wrapped = true
				break
		check(wrapped, "选角视频循环")
		for i in ids.size():
			panel.get_node("Cards/" + ids[i]).pressed.emit()
			check(branches.get_node("Extra").visible == (i == 1), "刃影入口仅女鬼剑显示")
			for j in 4:
				var button := branches.get_child(j) as TextureButton
				button.pressed.emit()
				var file := "%s_%d.avi" % [bases[i].get_basename(), j + 1]
				check(backdrop.get("_active") == file and button.button_pressed, "转职预览 " + file)
				for path: String in ["Title", "Description", "Details/Status", "Details/Difficulty", "Details/WeaponIcon", "Details/DamageIcon"]:
					check(panel.get_node(path).texture != null, file + " " + path)
				deadline = Time.get_ticks_msec() + 4500
				while backdrop.get("_frame") != 29 and Time.get_ticks_msec() < deadline:
					await process_frame
				await create_timer(0.08).timeout
				check(backdrop.texture != null and backdrop.get("_frame") == 29, "转职末帧定格 " + file)
		check(panel.get_node("Details/Damage").text == "物理/魔法", "弹药专家双类型")
		root.get_node("AudioManager").bgm_player.stop()
		await create_timer(0.1).timeout
	await check_the_son(selection)
	if is_instance_valid(selection):
		selection.queue_free()
	saves.set("_character_persistence_enabled", false)
	DirAccess.remove_absolute(PATH)
	print("CHARACTER SELECTION DONE fail=", fails)
	quit(fails)


func check_the_son(selection: Control) -> void:
	var cid := PlayerFactory.THE_SON
	var buttons: Dictionary = selection.get("_icon_buttons")
	check(buttons.has(cid), "太子选角入口")
	if not buttons.has(cid):
		return
	var button: TextureButton = buttons[cid]
	if not PlayerFactory.world_assets_ready(cid):
		check(button.disabled, "缺少本地素材时禁选太子")
		return
	check(not button.disabled and button.texture_normal is AtlasTexture, "太子头像就绪")
	if button.disabled:
		return
	var previous := PlayerFactory.current_cid()
	selection.get_node("Roster").pressed.emit()
	button.pressed.emit()
	check(selection.get("_selected_id") == cid and PlayerFactory.current_cid() == previous, "浏览太子不改存档")
	check(selection.get_node("KofCard/Title").text == "太子", "太子选角卡")
	selection.get_node("BottomBar/StartBtn").pressed.emit()
	await process_frame
	await process_frame
	check(current_scene.scene_file_path.ends_with("/Elvengard.tscn"), "太子直接进艾尔文防线")
	var player := current_scene.get("_player_instance") as BasePlayerCharacter
	check(player != null and player.character_id == cid and player.is_visible_in_tree(), "太子城镇显示")
	if player != null and player.character_id == cid:
		var body := player.get_node("Body") as AnimatedSprite2D
		var initial := player.position
		var front := body.get_node("FrontArm") as Sprite2D
		var rear := body.get_node("RearArm") as Sprite2D
		var frames := body.sprite_frames
		check(body.animation == &"base" and body.is_playing(), "太子共用待机底模")
		check(frames.get_animation_loop(&"base") and frames.get_animation_speed(&"base") == 10, "底模循环帧率")
		check(front.texture == frames.get_frame_texture(&"bodyguard", body.frame), "太子进城默认太刀")
		check(body.offset == Vector2(-32,-106) and front.offset == body.offset and rear.offset == body.offset, "换装各层脚底对齐")
		# 第二轮呼吸中途换装，确保不会跳回首帧，且指虎手臂与底模共用时间轴。
		body.set_frame_and_progress(31, 0.5)
		var keys := [KEY_2, KEY_3, KEY_KP_2, KEY_1]
		var clips := [&"dirty_hands", &"bloodline", &"dirty_hands", &"bodyguard"]
		for i in keys.size():
			var key := InputEventKey.new()
			key.keycode = keys[i]
			key.pressed = true
			root.push_input(key)
			var clip: StringName = clips[i]
			check(body.animation == &"base" and body.frame == 31 and body.frame_progress == 0.5 and body.is_playing(), "换装不中断待机 " + clip)
			check(front.texture == frames.get_frame_texture(clip, 31) and rear.texture == frames.get_frame_texture(clip + "_rear", 31), "前后装备同步 " + clip)
			check(front.texture.get_size() == Vector2(64,106) and player.position == initial, "太子换装不移位")
		check(root.get_node("GameHUD").get("_player") == player, "太子绑定 HUD")
		check(ConfigStore.read_dict(PATH).get("character_id") == cid, "开始后保存太子")
		await check_town_motion(player, body)


func check_town_motion(player: BasePlayerCharacter, body: AnimatedSprite2D) -> void:
	var rear := body.get_node("RearArm") as Sprite2D
	var front := body.get_node("FrontArm") as Sprite2D
	var shape := player.get_node("BodyShape") as CollisionShape2D
	check(shape.visible == (OS.is_debug_build() and debug_collisions_hint), "太子物理箱跟随调试开关")
	if shape.visible:
		var toggle := InputEventKey.new()
		toggle.pressed = true
		toggle.keycode = CharacterDebug.TOGGLE_KEY
		root.push_input(toggle)
		check(not shape.visible and not player.debug_node.visible and not shape.disabled, "F3 隐藏调试图层不关闭物理判定")
		root.push_input(toggle)
		check(shape.visible and player.debug_node.visible, "F3 恢复碰撞箱和调试面板")
	var start := player.position
	await physics_frame
	Input.action_press("left")
	await physics_frame
	await physics_frame
	check(player.position.x < start.x and player.current_state == BasePlayerCharacter.State.Move, "方向键行走")
	check(body.flip_h and rear.flip_h and front.flip_h and body.offset == Vector2(-44, -110), "行走向左三层同步")
	Input.action_release("left")
	await physics_frame
	Input.action_press("left")
	await physics_frame
	await physics_frame
	check(player.current_state == BasePlayerCharacter.State.Dash and body.offset == Vector2(-56, -110), "双击左键奔跑")
	Input.action_press("up")
	await physics_frame
	await physics_frame
	check(player.velocity.x < 0 and player.velocity.y < 0, "跑动时调整纵深")
	var frame := body.frame
	var key := InputEventKey.new()
	key.keycode = KEY_3
	key.pressed = true
	root.push_input(key)
	check(body.frame == frame and front.texture == body.sprite_frames.get_frame_texture(&"bloodline", frame), "奔跑换装保持步相")
	Input.action_release("left")
	Input.action_release("up")
	await physics_frame
	await physics_frame
	check(player.velocity.is_zero_approx() and player.current_state == BasePlayerCharacter.State.Stay, "松键回待机")
	check(body.flip_h and body.offset == Vector2(-32, -106) and rear.texture == body.sprite_frames.get_frame_texture(&"bloodline_rear", body.frame), "停步保留方向和装备")
