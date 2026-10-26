extends Node2D
## 施放时钟由技能控制器驱动；完成图标的短暂停留仅为录屏表现适配。
var player: BasePlayerCharacter
var _icon_remaining := 0.0
var _icon_duration := 0.6
var casting := false
var _icons: Dictionary = {}
var _data: Dictionary
var _audio_streams: Dictionary = {}
var _skill_key := ""

func setup(owner_player: BasePlayerCharacter) -> void:
	player = owner_player
	_data = ConfigStore.read_dict("res://config/buff_cast_ui.json")
	$Under.texture = _frame("under_frame")
	$Decoration.texture = _frame("decoration_frame")
	$Bar.texture_progress = _frame("progress_frame")
	$Cap.texture = _frame("cap_frame")
	$Bar.max_value = float(_data.fill_pixels)
	_icon_duration = float(_data.completed_icon_ms) / 1000.0
	var events: Dictionary = ConfigStore.read_dict("res://config/dnf_audio_map.json").events
	var ids: Array = _data.completion_audio.duplicate()
	ids.append_array(_data.casting_audio)
	for group: Array in _data.skill_release_audio.values(): ids.append_array(group)
	for id: String in ids:
		var event: Dictionary = events[id][0]
		_audio_streams[id] = DnfRuntimeAssets.packed_sound_stream(event.npk,event.file,str(_data.audio_root))
	hide()

func _frame(field: String) -> Texture2D:
	return DnfRuntimeAssets.packed_img_frame_texture(_data.npk,_data.img,int(_data[field]),"CastingUI")

func _gauge_visible(value: bool) -> void:
	for node: CanvasItem in [$Under,$Decoration,$Bar,$Cap]: node.visible = value

func begin(skill_key: String) -> void:
	_icon_remaining = 0.0
	casting = true
	_skill_key = skill_key
	$Bar.value = 0.0
	$Cap.position = Vector2(-25,0)
	_gauge_visible(true)
	$Icon.hide()
	prepare_icon(skill_key)
	$Icon.texture = _icons.get(skill_key)
	_update_position()
	show()
	# State 17在进入施放/开始读条时发一次；不是完成音，也不按进度帧循环。
	for id: String in _data.casting_audio:
		if _audio_streams.get(id) != null: player._emit_skill_audio_id(id,str(_data.audio_root))

func prepare_icon(skill_key: String) -> void:
	if _icons.has(skill_key): return
	var skill: Dictionary = player._get_skills_json().get(skill_key, {})
	_icons[skill_key] = DnfRuntimeAssets.img_frame_texture(str(skill.get("icon_img", "")), int(skill.get("icon_index", 0)), player._char_name)

func update_cast(elapsed_ms: float, duration_ms: float) -> void:
	if not casting: return
	# 原程序裁切50像素填条，再在整数末端画1px高光；不拉伸纹理。
	$Bar.value = floorf(clampf(elapsed_ms / maxf(duration_ms,1.0),0.0,1.0) * float(_data.fill_pixels))
	$Cap.position.x = -25.0 + $Bar.value
	_update_position()

func complete() -> void:
	if not casting: return
	casting = false
	_gauge_visible(false)
	$Icon.visible = $Icon.texture != null
	_icon_remaining = _icon_duration
	var ids: Array = _data.completion_audio.duplicate()
	ids.append_array(_data.skill_release_audio.get(_skill_key.get_file().get_basename(),[]))
	for id: String in ids:
		if _audio_streams.get(id) != null: player._emit_skill_audio_id(id,str(_data.audio_root))

func cancel() -> void:
	casting = false
	_icon_remaining = 0.0
	_skill_key = ""
	hide()

func _process(delta: float) -> void:
	if not visible or not is_instance_valid(player): return
	_update_position()
	if not casting:
		_icon_remaining -= delta
		if _icon_remaining <= 0.0: hide()

func _update_position() -> void:
	position = player.buff_head_position() + Vector2(0,float(_data.head_offset_y))
