extends SceneTree
## 兼容原命令名。全量验证九人归档及真实场景交互，缺少本机素材时明确失败。

const Assets := preload("res://main/player/Kof97/Kof97Assets.gd")
const Playback := preload("res://main/player/Kof97/Kof97Animation.gd")
const Preview := preload("res://main/player/Kof97/Kof97Preview.gd")
const SCENE := preload("res://main/player/Kof97/Kof97Preview.tscn")
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		if fails <= 20:
			print("FAIL ", message)


func _test_clock() -> void:
	var clock := Playback.new()
	var visited: Array[int] = []
	clock.entered.connect(func(i: int, audible: bool) -> void:
		if audible:
			visited.append(i))
	clock.start([{"duration_ms": 30}, {"duration_ms": 40}, {"duration_ms": 20}], true)
	clock.advance(0.125)
	check(visited == [0, 1, 2, 0, 1] and is_equal_approx(clock.elapsed_ms, 5.0), "循环跨帧不漏事件")
	clock.seek(1)
	clock.advance(1.0)
	check(not clock.playing and visited.size() == 5, "手动定位暂停且不重放声音")
	clock.looping = false
	clock.speed = 0.5
	clock.toggle()
	clock.advance(0.120)
	check(clock.index == 2 and clock.ended and not clock.playing, "半速播放停在末帧")
	clock.toggle()
	check(clock.index == 0 and clock.playing and not clock.ended, "末帧重新启动")


func _test_archive() -> void:
	var data := Assets.new()
	var total := 0
	var frame_count := 0
	var spawn_count := 0
	var sound_count := 0
	var loaded := 0
	check(not data.sounds.is_empty(), "声音索引")
	for id: int in Assets.NAMES:
		if not data.select_set(id):
			check(false, data.error)
			continue
		loaded += 1
		check(data.ids.has(0) and data.ids.has(385), "角色 %02d 缺少基础动作或 385" % id)
		for number: int in data.ids:
			var texture := data.sheet(number)
			var label := "%02d / %03d" % [id, number]
			if not texture:
				check(false, data.error)
				continue
			total += 1
			var act: Dictionary = data.acts[str(number)]
			var duration := 0
			var n := 0
			var objects := 0
			for f: Dictionary in act.frame_list:
				check(int(f.index) == n, label + " 帧号连续")
				n += 1
				duration += int(f.duration_ms)
				for cmd: Dictionary in f.commands:
					if cmd.kind == "spawn":
						objects += 1
						check(data.describe_object(int(cmd.object)) != "未映射", label + " 对象有记录")
				for sound: Dictionary in data.frame_sounds(f):
					if sound.path.is_empty():
						check(id == 29 and number in [206, 214] and int(sound.id) == 497, label + " 未知空命令")
					else:
						check(ResourceLoader.exists(sound.path, "AudioStream"), label + " 声音资源")
						sound_count += 1
			check(objects == act.spawns.size(), label + " 对象数量")
			check(duration == int(act.duration_ms), label + " 动作总时长")
			frame_count += n
			spawn_count += objects
	print("KOF97 sets=%d acts=%d frames=%d objects=%d sound_events=%d" % [
		loaded, total, frame_count, spawn_count, sound_count])
	check(loaded == 9 and total == 3920 and frame_count == 16773 and spawn_count == 836, "九人归档完整")


func _test_scene() -> void:
	var global := root.get_node("Global")
	var saved := str(global.get("current_character_id"))
	var view := SCENE.instantiate() as Preview
	root.add_child(view)
	view.set_process(false)
	check(view.character.item_count == 9 and view.body.texture != null, "九人预览入口")
	view._seek(0)
	view._jump_to_event(0)
	check(view.boxes.visible and view.boxes.items.size() == 2, "待机两条原始盒")
	view._step(1)
	check(view.boxes.items.is_empty(), "没有写入的帧不继承调试盒")
	view.get_node("%Flip").button_pressed = true
	check(view.origin.scale.x < 0.0 and view.boxes.get_parent() == view.body.get_parent(), "盒与精灵一起镜像")
	view._choose_set(view.character.get_item_index(12))
	view._filter("111")
	view._submit("111")
	check(int(view.act.act) == 111 and view._sound_frames[14].size() == 2, "定位雅典娜 111 同帧双音")
	view._seek(13)
	view._toggle()
	view.clock.advance(float(view.clock.frames[13].duration_ms) / 1000.0 + 0.001)
	check(view.clock.index == 14 and view.audio.playing, "推进至声音帧并启动试听")
	view.get_node("%Sound").button_pressed = false
	check(not view.audio.playing, "静音停止播放")
	view._filter("385")
	view._submit("385")
	check(view.act.spawns.size() == 15 and view.events.item_count >= 15, "385 保留同帧重复对象")
	view._filter("不存在")
	view._change_action(1)
	check(view.rows.is_empty() and int(view.act.act) == 385, "空搜索结果保留当前动作")
	view.free()
	check(str(global.get("current_character_id")) == saved, "不修改游戏角色")


func _run() -> void:
	_test_clock()
	_test_archive()
	if fails == 0:
		await process_frame
		_test_scene()
		# 全量读取会拉长首帧，游戏计时器可能当帧超时。等播放器停止后给混音线程真实时间。
		await process_frame
		OS.delay_msec(120)
		await process_frame
	print("KOF97 PREVIEW DONE fail=", fails)
	quit(0 if fails == 0 else 1)
