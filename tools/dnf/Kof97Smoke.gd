extends SceneTree
## 控制和战斗专项共用同一时钟、按键注入时机和退出清理。
var fps: int = 60
var fail: int = 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		fps = int(args[0])
	if fps not in [30, 60, 144]:
		quit(2)
		return
	Engine.physics_ticks_per_second = fps
	call_deferred("_run")


func _ticks(count: int) -> void:
	for i in range(count):
		await physics_frame
	# 在物理回调结束后注入下一次输入，避免按住状态和按下边沿错开一帧。
	await process_frame


func _tap(action: String) -> void:
	Input.action_press(action)
	await _ticks(1)
	Input.action_release(action)
	await _ticks(1)


func _tap_key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		root.push_input(event)
		await _ticks(1)


func _finish(suite: String) -> void:
	current_scene.queue_free()
	await process_frame
	for player: Node in root.get_node("AudioManager").find_children("*", "", true, false):
		if player is AudioStreamPlayer or player is AudioStreamPlayer2D:
			player.stop()
			player.stream = null
	# 固定帧率会加速游戏时钟，音频线程仍按真实时间释放刚才的试听流。
	await process_frame
	OS.delay_msec(100)
	await process_frame
	print("KOF97 %s fps=%d DONE fail=%d" % [suite, fps, fail])
	quit(1 if fail else 0)
