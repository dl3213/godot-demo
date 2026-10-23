extends CanvasLayer
## 静态两项Esc菜单；菜单独占暂停，离场必须归还。
signal return_requested
var _owns_pause := false
var _quitting := false

func _ready() -> void:
	$Center/Buttons/ReturnTown.pressed.connect(_return_town)
	$Center/Buttons/Quit.pressed.connect(_quit_game)
	$Dim.gui_input.connect(_dim_input)
	hide()

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or event.is_echo(): return
	# 换角色等窗口持有暂停时，Esc交给持有者关闭。
	if not visible and get_tree().paused: return
	if visible: close()
	else: open()
	get_viewport().set_input_as_handled()

func open() -> void:
	if visible or get_tree().paused: return
	_owns_pause = true
	get_tree().paused = true
	show()

func close() -> void:
	hide()
	if _owns_pause and get_tree() != null: get_tree().paused = false
	_owns_pause = false

func _dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed: close()

func _return_town() -> void:
	close()
	return_requested.emit()

func _quit_game() -> void:
	if _quitting: return
	_quitting = true
	close()
	set_process_unhandled_input(false)
	var audio: Node = get_tree().root.get_node_or_null("AudioManager")
	if audio != null: audio.call("stop_playlist",0.15)
	await get_tree().create_timer(0.2).timeout
	get_tree().quit()

func _exit_tree() -> void:
	if _owns_pause and get_tree() != null: get_tree().paused = false
