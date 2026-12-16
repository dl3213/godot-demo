extends Control
## 只读本地素材检视器。独立运行，不登记玩家、不绑定 HUD、不改变角色存档。

const Assets := preload("res://main/player/Kof97/Kof97Assets.gd")
const Playback := preload("res://main/player/Kof97/Kof97Animation.gd")
const SPEEDS := [0.25, 0.5, 1.0, 1.5, 2.0]
const BOX_COLORS: Array[Color] = [Color("ff6b70"), Color("5ec3ff"), Color("5be4a0"), Color("ffca50")]

var assets := Assets.new()
var clock := Playback.new()
var act: Dictionary = {}
var zoom: float = 0.0
var rows: Array[int] = []
var _sound_frames: Dictionary = {}
var _missing_audio: Dictionary = {}

@onready var character: OptionButton = %Character
@onready var search: LineEdit = %Search
@onready var actions: ItemList = %Acts
@onready var stage: Control = %Stage
@onready var origin: Node2D = %Origin
@onready var body: Sprite2D = %Body
@onready var boxes: BoxGroup = %Boxes
@onready var events: ItemList = %Events
@onready var timeline: HSlider = %Timeline
@onready var audio: AudioStreamPlayer = %Audio


func _ready() -> void:
	for id: int in Assets.NAMES:
		character.add_item("%02d   %s" % [id, Assets.NAMES[id]], id)
	for speed: float in SPEEDS:
		%Speed.add_item("%s ×" % speed)
	%Speed.select(2)
	%Speed.item_selected.connect(func(i: int) -> void: clock.speed = SPEEDS[i])
	character.item_selected.connect(_choose_set)
	search.text_changed.connect(_filter)
	search.text_submitted.connect(_submit)
	actions.item_selected.connect(_choose_row)
	events.item_selected.connect(_jump_to_event)
	stage.draw.connect(_draw_stage)
	timeline.value_changed.connect(func(value: float) -> void: _seek(int(value)))
	%Prev.pressed.connect(_step.bind(-1))
	%Next.pressed.connect(_step.bind(1))
	%Play.pressed.connect(_toggle)
	%Replay.pressed.connect(_replay)
	%Loop.toggled.connect(func(value: bool) -> void: clock.looping = value)
	%Flip.toggled.connect(func(_value: bool) -> void: _layout_body())
	%ShowBoxes.toggled.connect(_toggle_boxes)
	%Sound.toggled.connect(func(_value: bool) -> void: audio.stop())
	%Smaller.pressed.connect(_zoom_by.bind(-0.5))
	%Larger.pressed.connect(_zoom_by.bind(0.5))
	%Fit.pressed.connect(_zoom_by.bind(0.0))
	%Exit.pressed.connect(_exit_preview)
	%Trial.pressed.connect(_open_trial)
	clock.entered.connect(_show_frame)
	# 本地独立试听通道，切换或静音时可立即停止，不打断全局音效。
	audio.stream = AudioStreamPolyphonic.new()
	_choose_set(0)


func _exit_preview() -> void:
	get_tree().quit()


func _open_trial() -> void:
	var scene := load("res://main/player/Kof97/Kof97Trial.tscn") as PackedScene
	var trial := scene.instantiate()
	var cid: String = PlayerFactory.KOF_IDS.find_key(assets.set_id)
	trial.get_node("%Fighter").set("profile_path", PlayerFactory.KOF_PROFILE % cid)
	trial.set("return_set", assets.set_id)
	trial.set("return_act", int(act.get("act", 0)))
	get_tree().root.get_node("SceneManager").call("goto", trial, "kof97_trial")


func restore_action(set_id: int, number: int) -> void:
	var row := character.get_item_index(set_id)
	if row < 0:
		return
	if assets.set_id != set_id:
		_choose_set(row)
	if assets.set_id == set_id and number in rows:
		_choose_row(rows.find(number))


func _choose_set(row: int) -> void:
	character.select(row)
	var number := int(act.get("act", 0))
	if not assets.select_set(character.get_item_id(row)):
		if assets.set_id >= 0:
			character.select(character.get_item_index(assets.set_id))
		%Status.text = assets.error
		return
	%Trial.text = "%s试玩" % str(assets.NAMES[assets.set_id]).get_slice("（", 0)
	search.clear()
	_filter("")
	var chosen := rows.find(number)
	_choose_row(maxi(0, chosen))


func _filter(query: String) -> void:
	actions.clear()
	rows.clear()
	var text := query.strip_edges().to_lower()
	for number: int in assets.ids:
		var group := str(assets.groups[number])
		var title := "%03d    %s" % [number, group.get_slice(" ", 0).get_slice("（", 0)]
		if not text.is_empty() and not ("%03d %s" % [number, group]).to_lower().contains(text):
			continue
		rows.append(number)
		var row := actions.add_item(title)
		actions.set_item_tooltip(row, group)
		if number == int(act.get("act", -1)):
			actions.select(row)
	%Results.text = "动作   %d / %d" % [rows.size(), assets.ids.size()]
	if actions.is_anything_selected():
		actions.ensure_current_is_visible()


func _submit(query: String) -> void:
	if rows.is_empty():
		return
	var text := query.strip_edges()
	var row := rows.find(int(text)) if text.is_valid_int() else 0
	if row < 0:
		%Status.text = "没有该动作编号，列表显示的是部分匹配。"
		return
	search.release_focus()
	_choose_row(row)


func _choose_row(row: int) -> void:
	if row < 0 or row >= rows.size():
		return
	var number := rows[row]
	var texture := assets.sheet(number)
	audio.stop()
	actions.select(row)
	actions.ensure_current_is_visible()
	events.clear()
	_sound_frames.clear()
	if texture == null:
		act = {}
		body.texture = null
		boxes.clear_items()
		clock.start([], false)
		timeline.editable = false
		%Play.text = "播放"
		%ActionTitle.text = "图集不可用"
		%Details.text = ""
		%FrameValue.text = "—"
		%EventTitle.text = "帧事件"
		%Status.text = assets.error
		return
	act = assets.acts[str(number)]
	body.texture = texture
	%ActionTitle.text = "ACT  %03d    %s" % [number, str(assets.groups[number]).get_slice(" ", 0)]
	%Status.text = "%s   /   %s     ·     分组为预览标签，时长采用归档值。" % [assets.directory.get_slice("kof97/", 1).trim_suffix("/"), act.sheet]
	timeline.max_value = maxi(1, act.frame_list.size() - 1)
	timeline.editable = act.frame_list.size() > 1
	_build_events()
	_layout_body()
	clock.start(act.frame_list, true)
	_update_button()


func _change_action(direction: int) -> void:
	if rows.is_empty():
		return
	var pos := rows.find(int(act.get("act", -1)))
	_choose_row(posmod(pos + direction, rows.size()) if pos >= 0 else 0)


func _build_events() -> void:
	for f: Dictionary in act.frame_list:
		var index := int(f.index)
		var sounds := assets.frame_sounds(f)
		_sound_frames[index] = sounds
		var cursor := 0
		for cmd: Dictionary in f.commands:
			match str(cmd.kind):
				"spawn":
					var id := int(cmd.object)
					_add_event(index, "0x%02X   %s" % [id, assets.describe_object(id)])
				"hitbox":
					var type := int(cmd.type)
					var row := events.item_count
					_add_event(index, "盒 %d    参数 %d" % [type, int(cmd.effect)])
					events.set_item_custom_fg_color(row, BOX_COLORS[type])
					events.set_item_tooltip(row, "中心 (%d, %d)    半尺寸 (%d, %d)" % [
						int(cmd.x), int(cmd.y), int(cmd.x2), int(cmd.y2)])
					events.get_item_metadata(row)["box"] = true
				"move":
					_add_event(index, "位移   %d, %d" % [int(cmd.dx), int(cmd.dy)])
				"cmd":
					if int(cmd.code) == 3 and cursor < sounds.size():
						var sound: Dictionary = sounds[cursor]
						_add_event(index, "声音   %s  #%d" % [sound.command, int(sound.id)], sound)
						cursor += 1
	%EventTitle.text = "帧事件   %d" % events.item_count if events.item_count > 0 else "帧事件   ·   无"


func _add_event(index: int, text: String, sound: Dictionary = {}) -> void:
	var row := events.add_item("%02d    %s" % [index, text])
	events.set_item_metadata(row, {"frame": index, "sound": sound})
	events.set_item_tooltip(row, text)
	if not sound.is_empty():
		events.set_item_custom_fg_color(row, Color("60edcc"))


func _jump_to_event(row: int) -> void:
	var event: Dictionary = events.get_item_metadata(row)
	_seek(int(event.frame))
	if event.has("box"):
		%ShowBoxes.button_pressed = true
	if not event.sound.is_empty():
		_listen(event.sound)


func _listen(sound: Dictionary) -> void:
	if not %Sound.button_pressed:
		return
	var path := str(sound.path)
	if path.is_empty() or not ResourceLoader.exists(path, "AudioStream"):
		var sid := int(sound.id)
		%Status.text = "声音 ID %d 无对应音频，保持静音。" % sid
		if not _missing_audio.has(sid):
			_missing_audio[sid] = true
			push_warning(%Status.text)
		return
	var stream := load(path) as AudioStream
	if stream == null:
		return
	if not audio.playing:
		audio.play()
	var mixer := audio.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if mixer != null:
		mixer.play_stream(stream)


func _show_frame(index: int, audible: bool) -> void:
	var f: Dictionary = clock.frames[index]
	body.region_rect = Assets.frame_rect(f)
	body.position = Vector2(f.offset[0], f.offset[1])
	timeline.set_value_no_signal(index)
	%FrameValue.text = "%02d  /  %02d" % [index + 1, clock.frames.size()]
	%Details.text = "索引  %02d     ·     原始帧  %d\n时长  %d ms    /    %d ms\nlapse  %d     ·     图块  %d\n偏移  %d, %d\n画布  %d × %d" % [
		index, int(f.stepframe), int(f.duration_ms), int(act.duration_ms), int(f.lapse), int(f.sprites),
		int(f.offset[0]), int(f.offset[1]), int(act.canvas[0]), int(act.canvas[1])]
	_refresh_boxes()
	if audible:
		for sound: Dictionary in _sound_frames[index]:
			_listen(sound)


func _toggle_boxes(value: bool) -> void:
	boxes.visible = value
	_refresh_boxes()


func _refresh_boxes() -> void:
	if act.is_empty():
		return
	if boxes.visible:
		BoxPainter.preview_boxes(boxes, act.hitboxes, clock.index, BOX_COLORS)
		%Legend.text = "本帧写入  %d     ·     0 红     1 蓝     2 绿     3 黄" % boxes.items.size()
	else:
		%Legend.text = "F  判定盒    ·    H  镜像    ·    M  声音    ·    R  重播"


func _layout_body() -> void:
	if act.is_empty():
		return
	var canvas := Vector2(act.canvas[0], act.canvas[1])
	var offset := Vector2(act.offset[0], act.offset[1])
	var factor := zoom
	if factor == 0.0:
		var fit := minf((stage.size.x - 28.0) / canvas.x, (stage.size.y - 98.0) / canvas.y)
		factor = clampf(floorf(fit), 1.0, 4.0)
		if fit < 1.0:
			factor = fit
	var direction := -1.0 if %Flip.button_pressed else 1.0
	origin.scale = Vector2(direction, 1) * factor
	# 画布整体居中，精灵与盒共用脚底原点；不再次累加已烘进帧图的位移。
	origin.position = (stage.size * 0.5 - (offset + canvas * 0.5) * origin.scale).round()
	%ZoomText.text = "%.2f ×" % factor
	stage.queue_redraw()


func _zoom_by(amount: float) -> void:
	zoom = 0.0 if amount == 0.0 else clampf(absf(origin.scale.x) + amount, 0.5, 6.0)
	_layout_body()


func _draw_stage() -> void:
	var size_px := stage.size
	var anchor := origin.position
	stage.draw_rect(Rect2(Vector2.ZERO, size_px), Color("151f2b"))
	for x: int in range(posmod(int(anchor.x), 32), int(size_px.x), 32):
		stage.draw_line(Vector2(x, 0), Vector2(x, size_px.y), Color("1e2c3a"))
	for y: int in range(posmod(int(anchor.y), 32), int(size_px.y), 32):
		stage.draw_line(Vector2(0, y), Vector2(size_px.x, y), Color("1e2c3a"))
	stage.draw_line(Vector2(0, anchor.y), Vector2(size_px.x, anchor.y), Color("426057"))
	stage.draw_line(Vector2(anchor.x, 0), Vector2(anchor.x, size_px.y), Color("324655"))
	stage.draw_circle(anchor, 3, Color("60edcc"))


func _update_button() -> void:
	%Play.text = "暂停" if clock.playing else ("重播" if clock.ended else "播放")


func _seek(index: int) -> void:
	audio.stop()
	clock.seek(index)
	_update_button()


func _step(direction: int) -> void:
	if not clock.frames.is_empty():
		_seek(posmod(clock.index + direction, clock.frames.size()))


func _replay() -> void:
	audio.stop()
	clock.start(clock.frames, true)
	_update_button()


func _toggle() -> void:
	clock.toggle()
	if not clock.playing:
		audio.stop()
	_update_button()


func _process(delta: float) -> void:
	if clock.playing:
		clock.advance(delta)
		if not clock.playing:
			_update_button()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	if search.has_focus():
		if event.keycode == KEY_ESCAPE:
			search.release_focus()
			get_viewport().set_input_as_handled()
		return
	if event.echo and event.keycode not in [KEY_LEFT, KEY_RIGHT]:
		return
	match event.keycode:
		KEY_ESCAPE: _exit_preview()
		KEY_SPACE: _toggle()
		KEY_LEFT: _step(-1)
		KEY_RIGHT: _step(1)
		KEY_A: _choose_set(posmod(character.selected - 1, character.item_count))
		KEY_D: _choose_set(posmod(character.selected + 1, character.item_count))
		KEY_Q: _change_action(-1)
		KEY_E: _change_action(1)
		KEY_R: _replay()
		KEY_F: %ShowBoxes.button_pressed = not %ShowBoxes.button_pressed
		KEY_H: %Flip.button_pressed = not %Flip.button_pressed
		KEY_M: %Sound.button_pressed = not %Sound.button_pressed
		_: return
	get_viewport().set_input_as_handled()
