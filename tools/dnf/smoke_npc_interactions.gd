extends SceneTree
var fails: int = 0
var heard: Array[AudioStream] = []
var ui: Node

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, text: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", text)

func record(stream: AudioStream, _volume: float, _pan: float) -> void:
	heard.append(stream)

func belongs_to(ids: Array, stream: AudioStream) -> bool:
	for id: String in ids:
		for event: Dictionary in ui.catalog.events.get(id, []):
			if not bool(event.get("silent",false)) and not bool(event.get("missing_source",false)):
				if DnfRuntimeAssets.packed_sound_stream(event.npk,event.file,"Npc") == stream:
					return true
	return false

func run() -> void:
	root.size = Vector2i(1119,600)
	ui = root.get_node("GameHUD/NpcDialogue")
	var bus: Node = root.get_node("EventBus")
	bus.npc_voice_play_stream.connect(record)
	# 指定帧快路径与既有完整IMG解码器逐像素一致，包含LINK帧和无效索引。
	var map_pack := DnfRuntimeAssets.npk(DnfRuntimeAssets.img_npk_path("sprite/map/npc/npcface02.img","Npc"))
	var face_data: PackedByteArray = map_pack.read_bytes("sprite/map/npc/npcface02.img")
	var full_faces: Array = DnfImgDecoder.decode(face_data).frames
	for index in full_faces.size():
		var selected: Dictionary = DnfImgDecoder.decode_frame(face_data,index)
		if full_faces[index].image != null:
			check(selected.get("image") != null and selected.image.get_data() == full_faces[index].image.get_data(), "selected IMG frame preserves native pixels and LINK " + str(index))
	check(DnfImgDecoder.decode_frame(face_data,-1).is_empty() and DnfImgDecoder.decode_frame(face_data,full_faces.size()).is_empty(), "invalid portrait indices do not select a different face")
	var cases: Array = [
		["res://main/scene/SeriasRoom/SharedSeriasRoom.tscn",2],
		["res://main/scene/Elvengard/Elvengard.tscn",8],
		["res://main/scene/HendonMyre/HendonMyre.tscn",6],
		["res://main/scene/WestCoast/WestCoast_area6.tscn",60],
		["res://main/scene/Ghent/Ghent.tscn",56],
		["res://main/scene/HendonMyre/HendonMyre_area6.tscn",123],
		["res://main/scene/Shonan/Shonan_area1.tscn",122],
		["res://main/scene/LuftHafen/LuftHafen_area1.tscn",65],
	]
	for spec: Array in cases:
		var town: Node2D = load(spec[0]).instantiate()
		root.add_child(town)
		current_scene = town
		for i in 25:
			await process_frame
		var player: Node2D = town.get("_player_instance")
		check(is_instance_valid(player), "town has player " + spec[0])
		if not is_instance_valid(player):
			continue
		player.set_process(false)
		player.set_physics_process(false)
		town.set_process(false)
		ui.set_process(false)
		ui.bind_player(player)
		check(ui.scene == town and not ui.npcs.is_empty(), "HUD binding discovers the current town NPCs")
		var npc: Node2D
		for candidate: Node2D in ui.npcs:
			if int(float(candidate.get_meta("npc_id"))) == spec[1]:
				npc = candidate
		check(npc != null, "NPC ID found " + str(spec[1]))
		if npc != null:
			player.global_position = ui.call("_npc_anchor",npc)
			heard.clear()
			ui.poll_nearby()
			var entry: Dictionary = ui.catalog.npcs[str(spec[1])]
			if not entry.field_voice.is_empty():
				check(heard.size() == 1, "approach resolves a native NPC voice")
				if not heard.is_empty():
					check(belongs_to(entry.field_voice,heard[0]), "approach voice belongs to the nearest NPC field wav")
			var first: int = heard.size()
			ui.poll_nearby()
			check(heard.size() == first, "staying near does not replay every frame")
			heard.clear()
			check(ui.open_menu(npc), "click opens NPC service choices first")
			check(ui.opened and ui.visible and ui.get_node("Menu").visible and not ui.panel.visible, "service menu precedes dialogue")
			check(ui.get_node("Menu/Options/Shop").visible == str(entry.roles).contains("[item shop]"), "shop choice follows native NPC role")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://.tmp/npc_dialogue/menu_%s.png" % spec[1])
			# 真正点服务菜单的对话按钮，验证CanvasLayer/_input不吞掉GUI事件。
			# 菜单显示后容器会延迟排版，headless 也要等按钮位置稳定。
			await process_frame
			await process_frame
			var talk_click := InputEventMouseButton.new()
			talk_click.button_index = MOUSE_BUTTON_LEFT
			talk_click.position = ui.get_node("Menu/Options/Talk").get_global_rect().get_center()
			talk_click.pressed = true
			Input.parse_input_event(talk_click)
			await process_frame
			talk_click.pressed = false
			Input.parse_input_event(talk_click)
			await process_frame
			check(ui.panel.visible and not ui.get_node("Menu").visible, "talk choice switches to illustration dialogue")
			check(ui.panel.position.x >= 0.0 and ui.panel.position.y >= 0.0 and ui.panel.get_rect().end.y <= 600.0, "dialogue fits bottom of viewport")
			check(ui.get_node("Panel/Background").texture != null, "86 original dialogue background resolves from project NPK")
			if int(entry.illustration.frame) >= 0:
				check(ui.get_node("Panel/Portrait").texture != null, "native dialogue illustration resolves via exact NPC index")
			if spec[1] == 2:
				var portrait := ui.get_node("Panel/Portrait").texture as Texture2D
				check(entry.illustration.frame == 1 and portrait != null and portrait.get_size() == Vector2(213,229), "Seria uses native half-body illustration, not 64x130 avatar")
				check(ui.get_node("Panel/Portrait").position.y < 0, "illustration extends above translucent panel")
				check(entry.dialogs[0].text.contains("賽麗亞") and entry.dialogs[0].display_text.contains("赛丽亚"), "source traditional retained with explicit simplified display")
				check(not ui.get_node("Panel/TextScroll/Text").text.contains("賽麗亞"), "visible dialogue uses simplified text")
			if not entry.click_voice.is_empty():
				check(heard.size() == 1, "click selects greeting voice instead of field/farewell")
				if not heard.is_empty():
					check(belongs_to(entry.click_voice,heard[0]), "click voice follows popup wav greeting mapping")
			check(ui.get_node("Menu/Options/Travel").visible == npc.has_meta("npc_travel_action"), "regional travel remains in service menu")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://.tmp/npc_dialogue/npc_%s.png" % spec[1])
			if ui.get("_pages").size() > 1:
				var before: String = ui.get_node("Panel/TextScroll/Text").text
				ui.get_node("Panel/Talk").pressed.emit()
				check(ui.get_node("Panel/TextScroll/Text").text != before, "next line reads the next ordinary PVF dialogue")
			var advance := InputEventKey.new()
			advance.keycode = KEY_SPACE
			advance.pressed = true
			for i in ui.get("_pages").size():
				ui.call("_input",advance)
			check(not ui.opened, "Space advances dialogue and closes after final page")
			ui.close_dialogue()
			check(not ui.opened and not ui.visible, "close hides shared dialogue")
			if not entry.close_voice.is_empty() and not heard.is_empty():
				check(belongs_to(entry.close_voice,heard.back()), "close plays popup wav farewell instead of repeating greeting")
			player.global_position += Vector2(2000,0)
			check(not ui.open_dialogue(npc), "remote clicks cannot bypass interaction range")
			player.global_position = ui.call("_npc_anchor",npc)
			ui.open_menu(npc)
			var esc: InputEventAction = InputEventAction.new()
			esc.action = "ui_cancel"
			esc.pressed = true
			ui.call("_input",esc)
			check(not ui.opened, "Escape also closes the initial service menu")
		ui.clear_player()
		check(ui.player == null and ui.scene == null and ui.npcs.is_empty(), "unbind clears old scene references")
		var audio: Node = root.get_node("AudioManager")
		check(int(audio.get("_npc_voice_id")) == -1, "unbind stops the NPC voice slot")
		town.queue_free()
		await process_frame
	# 从共享对话框按钮走真实区域传送；不用旧PopupMenu信号替代新入口。
	for spec: Array in [
		["res://main/scene/WestCoast/WestCoast_area6.tscn",60,"res://main/scene/Ghent/Ghent.tscn"],
		["res://main/scene/Ghent/Ghent.tscn",56,"res://main/scene/WestCoast/WestCoast_area6.tscn"],
		["res://main/scene/HendonMyre/HendonMyre_area6.tscn",123,"res://main/scene/Shonan/Shonan_area1.tscn"],
		["res://main/scene/Shonan/Shonan_area1.tscn",122,"res://main/scene/HendonMyre/HendonMyre_area6.tscn"],
		["res://main/scene/LuftHafen/LuftHafen_area1.tscn",65,"res://main/scene/Slough/Slough.tscn"],
	]:
		var town: Node2D = load(spec[0]).instantiate()
		root.add_child(town)
		current_scene = town
		for i in 25:
			await process_frame
		var player: Node2D = town.get("_player_instance")
		player.set_process(false)
		player.set_physics_process(false)
		town.set_process(false)
		ui.bind_player(player)
		var target: Node2D
		for npc: Node2D in ui.npcs:
			if int(float(npc.get_meta("npc_id"))) == spec[1]:
				target = npc
		check(target != null, "travel NPC available")
		if target == null:
			continue
		player.global_position = ui.call("_npc_anchor",target)
		var sprite: Node2D = target.get_node("Sprite")
		var point: Vector2 = sprite.get_global_transform_with_canvas() * (ui.call("_visible_rect",sprite) as Rect2).get_center()
		var click: InputEventMouseButton = InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = point
		# 完整鼠标派发：UI hover/相机坐标/旧TravelInteraction与新入口共存。
		Input.parse_input_event(click)
		await process_frame
		check(ui.opened and ui.current_npc == target and ui.get_node("Menu").visible and not ui.panel.visible, "world single click opens service menu before dialogue")
		click.pressed = false
		Input.parse_input_event(click)
		ui.get_node("Menu/Options/Travel").pressed.emit()
		await create_timer(0.1).timeout
		for i in 25:
			await process_frame
		check(current_scene != town and current_scene.scene_file_path == spec[2], "new dialogue travel reaches configured target " + spec[2])
		check(not ui.opened and ui.scene == current_scene, "travel closes old dialogue and binds incoming scene")
		ui.clear_player()
		current_scene.queue_free()
		await process_frame
	# 全部已导入事件均逐候选解码，不以随机命中一条代替素材完整性。
	var checked: int = 0
	for id: String in ui.catalog.events:
		for event: Dictionary in ui.catalog.events[id]:
			if bool(event.get("silent",false)):
				continue
			if bool(event.get("missing_source",false)):
				check(event.file in ["steam_out.ogg.3","roger_amb_04.ogg","roger_amb_05.ogg"], "missing source is explicitly recorded without a substitute")
				continue
			check(DnfRuntimeAssets.packed_sound_stream(event.npk,event.file,"Npc") != null, "native stream exists " + event.file)
			checked += 1
	# NPC替换/停止只作用于NPC声部，不中断人物技能喊声。
	var audio_manager: Node = root.get_node("AudioManager")
	var character_voice := AudioStreamGenerator.new()
	bus.emit_signal("voice_play_stream",character_voice,-10.0,0.0)
	var character_id: int = audio_manager.get("_voice_serial")
	var greeting: Dictionary = ui.catalog.events[ui.catalog.npcs["2"].click_voice[0]][0]
	var greeting_stream: AudioStream = DnfRuntimeAssets.packed_sound_stream(greeting.npk,greeting.file,"Npc")
	bus.emit_signal("npc_voice_play_stream",greeting_stream,-5.0,0.0)
	var npc_voice_id: int = audio_manager.get("_npc_voice_id")
	check(npc_voice_id != character_id, "NPC uses an independently owned slot in the existing voice pool")
	bus.emit_signal("npc_voice_stop")
	for slot: Dictionary in audio_manager.get("_poly_pan_slots").get(&"voice",[]):
		if int(slot.id) == character_id:
			check(slot.player.playing, "stopping NPC leaves the character voice playing")
		if int(slot.id) == npc_voice_id:
			check(not slot.player.playing and slot.player.stream == null, "NPC stop releases its stream")
	heard.clear()
	audio_manager.stop_playlist()
	for node: Node in audio_manager.find_children("*", "", true, false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer2D:
			node.stop()
			node.stream = null
	await process_frame
	# 固定帧率下也让音频线程释放最后一批真实流。
	OS.delay_msec(150)
	await process_frame
	print("NPC INTERACTIONS DONE fail=",fails," streams=",checked)
	call_deferred("quit",fails)
