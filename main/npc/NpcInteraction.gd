extends CanvasLayer
## 共享NPC服务菜单与立绘对话。台词/立绘/语音映射来自86，布局依用户示例。
var player: Node2D
var scene: Node2D
var catalog: Dictionary = {}
var npcs: Array[Node2D] = []
var opened: bool = false
var current_npc: Node2D
var _record: Dictionary = {}
var _rect_cache: Dictionary = {}
var _next_voice: Dictionary = {}
var _clock: float = 0.0
var _voice_busy: float = 0.0
var _opened_at: Vector2
var _pages: Array[String] = []
var _page: int = 0
var _travel: Callable
var _missing_warned: Dictionary = {}
@onready var panel: Control = $Panel


func _ready() -> void:
	add_to_group("npc_dialogues")
	catalog = ConfigStore.read_dict("res://config/npc_interactions.json")
	$Panel/Close.pressed.connect(close_dialogue)
	$Panel/Talk.pressed.connect(_next_page)
	$Menu/Options/Talk.pressed.connect(_show_dialogue)
	$Menu/Options/Travel.pressed.connect(_take_travel)
	$Menu/Options/Close.pressed.connect(close_dialogue)
	get_viewport().size_changed.connect(_resize)
	hide()


func bind_player(value: Node) -> void:
	clear_player()
	if not value is Node2D:
		return
	player = value as Node2D
	var parent: Node = player.get_parent()
	while parent != null:
		if parent is Node2D and parent.has_node("NpcContainer"):
			scene = parent as Node2D
			break
		parent = parent.get_parent()
	if scene == null:
		player = null
		return
	for npc: Node in scene.get_node("NpcContainer").get_children():
		var id: String = str(int(float(npc.get_meta("npc_id", -1))))
		if npc is Node2D and catalog.npcs.has(id):
			npcs.append(npc as Node2D)
			var sprite: Node2D = npc.get_node_or_null("Sprite")
			if sprite != null:
				_visible_rect(sprite)
	$Panel/Background.texture = DnfRuntimeAssets.img_frame_texture(catalog.ui.img, int(catalog.ui.frame), "Npc")


func clear_player() -> void:
	close_dialogue(false)
	_stop_voice()
	player = null
	scene = null
	npcs.clear()
	_next_voice.clear()
	_rect_cache.clear()
	_clock = 0.0
	_voice_busy = 0.0


func _event_bus() -> Node:
	return get_tree().root.get_node_or_null("EventBus")


func _stop_voice() -> void:
	var bus: Node = _event_bus()
	if bus != null:
		bus.emit_signal("npc_voice_stop")


func _process(delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(scene):
		return
	_clock += delta
	_voice_busy = maxf(0.0, _voice_busy - delta)
	if opened:
		if _blocked_by_ui():
			close_dialogue(false)
		elif not is_instance_valid(current_npc) or player.global_position.distance_to(_opened_at) > float(catalog.interaction.move_close_distance):
			close_dialogue()
		return
	if get_window().has_focus() and not get_tree().paused:
		poll_nearby()


## 每次进入接近椭圆单次发声；继续停留按XML重复间隔调度，离开重入仍守冷却。
func poll_nearby() -> void:
	if _voice_busy > 0.0:
		return
	var radius: Array = catalog.interaction.approach_radius
	var closest: Node2D
	var closest_distance: float = INF
	for npc: Node2D in npcs:
		if not is_instance_valid(npc) or not npc.is_visible_in_tree():
			continue
		var id: String = str(int(float(npc.get_meta("npc_id", -1))))
		var distance: Vector2 = player.global_position - _npc_anchor(npc)
		var normalized: float = pow(distance.x / float(radius[0]), 2) + pow(distance.y / float(radius[1]), 2)
		if normalized > 1.0 or _clock < float(_next_voice.get(id, 0.0)):
			continue
		var record: Dictionary = catalog.npcs[id]
		var ids: Array = record.field_voice
		if ids.is_empty():
			continue
		if normalized < closest_distance:
			closest = npc
			closest_distance = normalized
	if closest != null:
		var id: String = str(int(float(closest.get_meta("npc_id"))))
		var ids: Array = catalog.npcs[id].field_voice
		var ident: String = str(ids.pick_random())
		var timing: Dictionary = catalog.timing.get(ident, {})
		var interval: float = float(timing.get("LOOP_DELAY", 25.0)) + randf_range(0.0, float(timing.get("LOOP_DELAY_RANGE", 0.0)))
		_next_voice[id] = _clock + maxf(float(catalog.interaction.reenter_cooldown), interval)
		_play_voice(ident, closest)


func _play_voice(ident: String, npc: Node2D) -> void:
	var events: Array = catalog.events.get(ident, [])
	if events.is_empty():
		if not ident.is_empty() and not _missing_warned.has(ident):
			_missing_warned[ident] = true
			push_warning("86 NPC源中找不到语音ID："+ident)
		return
	var total: float = 0.0
	for event: Dictionary in events:
		total += float(event.weight)
	var roll: float = randf() * total
	for event: Dictionary in events:
		roll -= float(event.weight)
		if roll > 0.0:
			continue
		if bool(event.get("silent", false)):
			return
		if bool(event.get("missing_source", false)):
			if not _missing_warned.has(ident):
				_missing_warned[ident] = true
				push_warning("86 NPC源包缺少语音：%s / %s" % [ident,event.file])
			return
		var stream: AudioStream = DnfRuntimeAssets.packed_sound_stream(str(event.npk), str(event.file), "Npc")
		if stream == null:
			return
		var pan: float = clampf((_npc_anchor(npc).x-player.global_position.x) / 700.0, -0.7, 0.7)
		var bus: Node = _event_bus()
		if bus != null:
			bus.emit_signal("npc_voice_play_stream", stream, -5.0, pan)
		_voice_busy = stream.get_length() + float(catalog.interaction.voice_gap)
		return


func _texture(sprite: Node2D) -> Texture2D:
	if sprite is Sprite2D:
		return (sprite as Sprite2D).texture
	if sprite is AnimatedSprite2D:
		var animated: AnimatedSprite2D = sprite as AnimatedSprite2D
		return animated.sprite_frames.get_frame_texture(animated.animation, animated.frame)
	return null


func _visible_rect(sprite: Node2D) -> Rect2:
	var texture: Texture2D = _texture(sprite)
	if texture == null:
		return Rect2()
	var key: int = texture.get_instance_id()
	if not _rect_cache.has(key):
		_rect_cache[key] = Rect2(texture.get_image().get_used_rect())
		if _rect_cache.size() > 256:
			_rect_cache.erase(_rect_cache.keys()[0])
	var rect: Rect2 = _rect_cache[key]
	if sprite.get("flip_h"):
		rect.position.x = texture.get_width() - rect.end.x
	if sprite.get("flip_v"):
		rect.position.y = texture.get_height() - rect.end.y
	rect.position += sprite.get("offset")
	if sprite.get("centered"):
		rect.position -= texture.get_size() * 0.5
	return rect


func _npc_anchor(npc: Node2D) -> Vector2:
	var sprite: Node2D = npc.get_node_or_null("Sprite")
	if sprite == null:
		return npc.global_position
	var rect: Rect2 = _visible_rect(sprite)
	return sprite.to_global(Vector2(rect.get_center().x, rect.end.y))


func _blocked_by_ui() -> bool:
	for group: String in ["inventory_windows", "userinfo_windows", "skillshop_windows", "town_maps"]:
		for window: Node in get_tree().get_nodes_in_group(group):
			if (window is Control and window.is_visible_in_tree()) or (window is CanvasLayer and window.get("_is_open") == true):
				return true
	return false


func _input(event: InputEvent) -> void:
	if not is_instance_valid(player):
		return
	if opened and event.is_action_pressed("ui_cancel"):
		close_dialogue()
		get_viewport().set_input_as_handled()
		return
	if opened and panel.visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_next_page()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT or _blocked_by_ui():
		return
	if opened and (($Menu.visible and $Menu.get_global_rect().has_point(event.position)) or (panel.visible and (panel.get_global_rect().has_point(event.position) or ($Panel/Portrait.visible and $Panel/Portrait.get_global_rect().has_point(event.position))))):
		return
	var hovered: Control = get_viewport().gui_get_hovered_control()
	if hovered != null and hovered.name != "TravelInteraction":
		return
	for npc: Node2D in npcs:
		if not is_instance_valid(npc) or not npc.is_visible_in_tree():
			continue
		var sprite: Node2D = npc.get_node_or_null("Sprite")
		if sprite == null:
			continue
		var local: Vector2 = sprite.get_global_transform_with_canvas().affine_inverse() * event.position
		if _visible_rect(sprite).has_point(local):
			open_menu(npc)
			get_viewport().set_input_as_handled()  # 距离不足也不穿透旧TravelInteraction。
			return
	if opened:
		close_dialogue()


func open_menu(npc: Node2D) -> bool:
	if not is_instance_valid(player) or not is_instance_valid(npc) or not npcs.has(npc) or scene.get("_transitioning") == true:
		return false
	var radius: Array = catalog.interaction.click_radius
	var difference: Vector2 = player.global_position - _npc_anchor(npc)
	if absf(difference.x) > float(radius[0]) or absf(difference.y) > float(radius[1]):
		return false
	close_dialogue(false)
	current_npc = npc
	_record = catalog.npcs[str(int(float(npc.get_meta("npc_id"))))]
	var id: String = str(int(float(npc.get_meta("npc_id"))))
	_next_voice[id] = maxf(float(_next_voice.get(id, 0.0)), _clock + float(catalog.interaction.reenter_cooldown))
	opened = true
	_opened_at = player.global_position
	_pages.clear()
	for dialog: Dictionary in _record.dialogs:
		var clean := RegEx.new()
		clean.compile("<[^>]+>")
		_pages.append(clean.sub(str(dialog.get("display_text", dialog.text)), "", true).replace("\\r\\n", "\n").replace("\\n", "\n").strip_edges())
	if _pages.is_empty():
		for speech: Variant in _record.get("quest_speech_display", _record.quest_speech):
			if speech is String and not str(speech).is_empty():
				_pages.append(str(speech))
	_page = 0
	$Panel/Name.text = str(_record.get("display_name", _record.name))
	var tag: Label = npc.get_node_or_null("NameTag")
	if tag != null and not tag.text.is_empty():
		$Panel/Name.text = tag.text
	$Menu/Options/Name.text = $Panel/Name.text
	$Menu/Options/Talk.disabled = _pages.is_empty()
	_travel = npc.get_meta("npc_travel_action", Callable())
	$Menu/Options/Travel.visible = _travel.is_valid()
	$Menu/Options/Travel.text = str(npc.get_meta("npc_travel_label", "区域传送"))
	var roles: String = str(_record.roles)
	$Menu/Options/Shop.visible = roles.contains("[item shop]")
	$Menu/Options/Skill.visible = roles.contains("[job change]") or roles.contains("[skill]")
	panel.hide()
	$Menu.show()
	$Menu.reset_size()
	_resize()
	show()
	_stop_voice()
	if not _record.click_voice.is_empty():
		_play_voice(str(_record.click_voice[0]), npc)
	return true


## 保留程序直接进入对话的入口；实际世界单击必须先走服务菜单。
func open_dialogue(npc: Node2D) -> bool:
	if not open_menu(npc):
		return false
	_show_dialogue()
	return true


func _show_dialogue() -> void:
	if not opened or _pages.is_empty():
		return
	$Menu.hide()
	panel.show()
	var illustration: Dictionary = _record.get("illustration", {})
	var texture: Texture2D
	if int(illustration.get("frame", -2)) >= 0:
		texture = DnfRuntimeAssets.packed_img_frame_texture(str(illustration.npk), str(illustration.img), int(illustration.frame), "Npc")
	elif not _missing_warned.has("portrait:"+str(current_npc.get_meta("npc_id"))):
		_missing_warned["portrait:"+str(current_npc.get_meta("npc_id"))] = true
		push_warning("86原生对话立绘索引未提供该NPC："+str(current_npc.get_meta("npc_id")))
	$Panel/Portrait.texture = texture
	$Panel/Portrait.visible = texture != null
	if texture != null:
		# 仅等比缩小超大立绘，不放大/拉伸，不退回小头像。
		var fit: float = minf(1.0, minf(240.0/texture.get_width(), 280.0/texture.get_height()))
		$Panel/Portrait.size = texture.get_size() * fit
		$Panel/Portrait.position = Vector2(roundf((244.0-$Panel/Portrait.size.x)*0.5), panel.size.y-$Panel/Portrait.size.y)
	_page = 0
	_render_page()
	_resize()


func _render_page() -> void:
	$Panel/TextScroll/Text.text = _pages[_page]
	$Panel/TextScroll.scroll_vertical = 0
	$Panel/Talk.text = "下一句" if _page+1 < _pages.size() else "结束对话"


func _next_page() -> void:
	if _page+1 < _pages.size():
		_page += 1
		_render_page()
	else:
		close_dialogue()


func close_dialogue(farewell: bool = true) -> void:
	if opened and is_instance_valid(current_npc):
		var id: String = str(int(float(current_npc.get_meta("npc_id"))))
		_next_voice[id] = maxf(float(_next_voice.get(id, 0.0)), _clock + float(catalog.interaction.reenter_cooldown))
	if opened and farewell and is_instance_valid(current_npc) and not _record.get("close_voice", []).is_empty():
		_play_voice(str(_record.close_voice[0]), current_npc)
	elif opened:
		_stop_voice()
	opened = false
	current_npc = null
	_record = {}
	_travel = Callable()
	if is_node_ready():
		$Panel/Portrait.texture = null
		$Panel.hide()
		$Menu.hide()
	hide()


func _take_travel() -> void:
	var action: Callable = _travel
	close_dialogue(false)
	if action.is_valid():
		action.call()


func _resize() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	panel.size.x = minf(1066.0, maxf(640.0, size.x-24.0))
	panel.scale = Vector2.ONE * minf(1.0, (size.x-16.0)/panel.size.x)
	panel.position = Vector2(roundf((size.x-panel.size.x*panel.scale.x)*0.5), roundf(size.y-8.0-panel.size.y*panel.scale.y))
	if is_instance_valid(current_npc) and $Menu.visible:
		var point: Vector2 = current_npc.get_global_transform_with_canvas().origin + Vector2(28,-80)
		var extent: Vector2 = $Menu.get_combined_minimum_size()
		$Menu.position = point.clamp(Vector2(8,8), (size-extent-Vector2(8,86)).max(Vector2(8,8))).round()
