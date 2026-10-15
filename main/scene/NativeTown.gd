extends Node2D

## 原生多区城镇：四个新城镇共用数据驱动的内容、移动、音频和传送实现。
## 出口/行走带/落点只读 config；图集帧/动画/摆放只读素材 manifest。
@export_file("*.json") var config_path := ""
const TILE_W := 224.0
const VIEW_W := 1119.0
const VIEW_H := 600.0
var _assets := ""
var _package := ""
@export var area_id := 0

var _cfg: Dictionary = {}
var _manifest: Dictionary = {}
var _area: Dictionary = {}
var _content: Dictionary = {}
var _walk_rect: Rect2
var _atlas_cache: Dictionary = {}
var _player_instance: Node2D
var _transitioning := false
var _baking := false
var _gate_inside := false
var _toast_layer: CanvasLayer
var _swap_window: CanvasLayer
var _own_bgm := ""
var _own_ambient := ""
var _ground_shift := 0.0
var _last_walk_position := Vector2.ZERO
var _last_walk_player_id := 0
var _walk_rects: Array[Rect2] = []
var _animated_visuals: Array[AnimatedSprite2D] = []


func _load_data() -> bool:
	_cfg = ConfigStore.read_dict(config_path)
	_package = str(_cfg["scene_package"])
	_assets = "res://main/scene/%s/assets/" % _package
	_manifest = ConfigStore.read_dict(_assets + "manifest.json")
	_area = find_area(_cfg, area_id)
	var content: Variant = _manifest.get("areas", {}).get(str(area_id))
	if _area.is_empty() or not (content is Dictionary):
		push_error("NativeTown: 区数据缺失 → area%d" % area_id)
		return false
	_content = content
	var bounds: Array = _area.get("walk_rect", [])
	if bounds.size() != 4:
		push_error("NativeTown: 行走带缺失 → area%d" % area_id)
		return false
	_walk_rect = Rect2(float(bounds[0]), float(bounds[1]),
		float(bounds[2]) - float(bounds[0]), float(bounds[3]) - float(bounds[1]))
	_walk_rects.clear()
	for rect in _area["walk_rects"]:
		_walk_rects.append(Rect2(float(rect[0]),float(rect[1]),float(rect[2]-rect[0]),float(rect[3]-rect[1])))
	return true


func _ready() -> void:
	process_priority = 100
	if not _load_data():
		return
	var camera := $Camera2D as Camera2D
	camera.make_current()
	var camera_x: Array = _area["camera_x"]
	camera.limit_left = int(camera_x[0])
	camera.limit_right = int(camera_x[1])
	camera.limit_top = int(_area["view_y"][0])
	camera.limit_bottom = int(_area["view_y"][1])
	camera.position.y = (float(_area["view_y"][0])+float(_area["view_y"][1]))*0.5
	if not has_meta("baked"):
		_build_content()
		_build_exits()
	get_tree().create_timer(0.15).timeout.connect(_wire_exits, CONNECT_ONE_SHOT)
	_apply_npc_visibility()
	_play_animations()
	_spawn_player()
	_sync_ground_origin()
	_reset_walk_position()
	_setup_npc_travel()
	RenderingServer.frame_pre_draw.connect(_snap_parallax_offsets)
	call_deferred("_bind_hud")
	_start_audio()
	tree_exiting.connect(_on_before_exit)
	if not Global.has_meta(_package + "_title_seen"):
		Global.set_meta(_package + "_title_seen", true)
		_play_entering_title()


static func find_area(cfg: Dictionary, aid: int) -> Dictionary:
	for entry in cfg.get("areas", []):
		if entry is Dictionary and int(entry.get("id", -1)) == aid:
			return entry
	return {}


func _process(_delta: float) -> void:
	for sprite in _animated_visuals:
		if is_instance_valid(sprite): _sync_frame_appearance(sprite)
	if is_instance_valid(_player_instance):
		if _last_walk_player_id != _player_instance.get_instance_id():
			_player_instance.position = _clamp_to_walk(_player_instance.position)
			_reset_walk_position()
		_player_instance.position = _move_inside_walk(_last_walk_position, _player_instance.position)
		_last_walk_position = _player_instance.position
		_sync_ground_origin()
		$Camera2D.position.x = _player_instance.position.x
		_check_guild_return()

func _clamp_to_walk(point: Vector2) -> Vector2:
	var x := clampf(point.x, _walk_rect.position.x, _walk_rect.end.x)
	var closest_y := point.y
	var distance := INF
	# 每个 x 只取覆盖此 x 的原生矩形；分离的纵向区间不填成一个大矩形。
	for raw in _area.get("walk_rects", []):
		var r: Array = raw
		if x < float(r[0]) or x > float(r[2]):
			continue
		var y := clampf(point.y, float(r[1]), float(r[3]))
		if absf(y - point.y) < distance:
			closest_y = y
			distance = absf(y - point.y)
	return Vector2(x, closest_y)


func _atlas_texture(rect: Variant) -> Texture2D:
	if not (rect is Dictionary):
		return null
	var r: Dictionary = rect
	var page := int(r["atlas"])
	if not _atlas_cache.has(page):
		_atlas_cache[page] = load(_assets + "%s_atlas_%04d.png" % [_package,page])
	var image: Texture2D = _atlas_cache[page]
	if image == null:
		push_warning("NativeTown: 图集缺失 → page%d" % page)
		return null
	var texture := AtlasTexture.new()
	texture.atlas = image
	texture.region = Rect2(float(r["x"]), float(r["y"]), float(r["w"]), float(r["h"]))
	texture.filter_clip = true
	return texture


func _group_for(layer: String) -> Node2D:
	var group := get_node_or_null(NodePath(layer)) as Node2D
	if group == null:
		push_warning("NativeTown: 未知 PVF 层 → " + layer)
	return group


func _make_visual(entry: Dictionary) -> Node2D:
	var frames: Array = entry.get("frames", [])
	if frames.is_empty():
		return null
	var textures: Array[Texture2D] = []
	for frame in frames:
		var texture: Texture2D
		if frame.get("blank", false):
			texture = ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
		else:
			texture = _atlas_texture(frame.get("rect"))
		if texture == null:
			push_warning("NativeTown: 素材缺失，跳过 → " + str(entry.get("ref", "")))
			return null
		textures.append(texture)
	var first: Dictionary = frames[0]
	var origin := Vector2(float(first.get("ox", 0)), float(first.get("oy", 0)))
	if frames.size() == 1:
		var sprite := Sprite2D.new()
		sprite.texture = textures[0]
		sprite.centered = false
		sprite.position = origin
		_apply_frame_color(sprite,first,first,0.0)
		return sprite
	var animated := AnimatedSprite2D.new()
	animated.centered = false
	animated.position = origin
	var sprite_frames := SpriteFrames.new()
	sprite_frames.rename_animation("default", "idle")
	sprite_frames.set_animation_speed("idle", 1.0)
	sprite_frames.set_animation_loop("idle", bool(entry.get("loop", false)))
	var offsets: Array[Vector2] = []
	for i in frames.size():
		var frame: Dictionary = frames[i]
		var delay := float(frame.get("delay", 0)) / 1000.0
		if delay <= 0.0:
			push_warning("NativeTown: 多帧动画缺正时长，跳过 → " + str(entry.get("ref", "")))
			return null
		sprite_frames.add_frame("idle", textures[i], delay)
		offsets.append(Vector2(float(frame.get("ox", 0)), float(frame.get("oy", 0))) - origin)
	animated.sprite_frames = sprite_frames
	animated.set_meta("frame_offsets", offsets)
	animated.set_meta("native_frames", frames)
	_apply_frame_color(animated,first,first,0.0)
	return animated


func _play_animations() -> void:
	_animated_visuals.clear()
	for node in find_children("*", "AnimatedSprite2D", true, false):
		var sprite := node as AnimatedSprite2D
		_animated_visuals.append(sprite)
		if sprite.has_meta("frame_offsets"):
			sprite.frame_changed.connect(_sync_frame_offset.bind(sprite))
			_sync_frame_offset(sprite)
		sprite.play("idle")


func _sync_frame_offset(sprite: AnimatedSprite2D) -> void:
	var offsets: Array = sprite.get_meta("frame_offsets", [])
	if sprite.frame < offsets.size():
		sprite.offset = offsets[sprite.frame]


func _build_content() -> void:
	_build_tiles()
	var sight: Dictionary = _content.get("sight", {})
	for group_name in ["far", "middle", "near"]:
		if sight.has(group_name):
			var parallax := get_node(NodePath(group_name)) as Parallax2D
			parallax.scroll_scale = Vector2(float(sight[group_name]) / 100.0, 1.0)
	for bg in _content.get("background_animation", []):
		var layer := str(bg.get("layer", ""))
		if layer == "distantback":
			layer = "far"
		elif layer == "middleback":
			layer = "middle"
		var group := _group_for(layer)
		var frames: Array = bg.get("frames", [])
		if group == null or frames.is_empty():
			continue
		var texture := _atlas_texture(frames[0].get("rect"))
		if texture == null:
			continue
		var width := float(texture.get_width())
		var map_width := float((_content.get("tile", []) as Array).size()) * TILE_W
		for i in int(ceil((map_width + VIEW_W) / width)):
			var node := _make_visual(bg)
			if node != null:
				node.name = "Background_%02d" % i
				node.position = Vector2(node.position.x + i * width, float(_area["background_y"]) + float(frames[0].get("oy",0)))
				group.add_child(node)
	var map_y := float(_content["background_pos"])
	for prop in _content.get("animation", []):
		var group := _group_for(str(prop.get("layer", "")))
		var node := _make_visual(prop)
		if group == null or node == null:
			continue
		node.name = "%s_%02d" % [str(prop["ref"]).get_file().get_basename(), int(prop["order"])]
		node.position += Vector2(float(prop["x"]), float(prop["y"]) + map_y - float(prop.get("z",0)))
		group.add_child(node)
	for npc in _content.get("npc", []):
		var sprite := _make_visual(npc["ani"])
		if sprite == null:
			continue
		var root := Node2D.new()
		var names: Dictionary = _cfg.get("npc_name_overrides", {})
		var display_name := str(names.get(str(int(npc["id"])), npc["name"]))
		root.name = "NPC_%d" % int(npc["id"])
		root.position = Vector2(float(npc["x"]), float(npc["y"]) + map_y - float(npc.get("z",0)))
		root.set_meta("npc_id", int(npc["id"]))
		root.set_meta("display_name", display_name)
		sprite.name = "Sprite"
		if sprite is Sprite2D:
			(sprite as Sprite2D).flip_h = str(npc["facing"]) == "left"
		elif sprite is AnimatedSprite2D:
			(sprite as AnimatedSprite2D).flip_h = str(npc["facing"]) == "left"
		root.add_child(sprite)
		var first: Dictionary = (npc["ani"]["frames"] as Array)[0]
		var rect: Dictionary = first["rect"]
		var label := Label.new()
		label.name = "NameTag"
		label.text = display_name
		var visible: Array = first.get("visible_rect", [0,0,rect["w"],rect["h"]])
		var left := float(visible[0])
		var right := float(visible[2])
		if str(npc["facing"]) == "left":
			left = float(rect["w"])-float(visible[2])
			right = float(rect["w"])-float(visible[0])
		var bounds := Rect2(sprite.position+Vector2(left,float(visible[1])),Vector2(right-left,float(visible[3])-float(visible[1])))
		root.set_meta("visible_bounds",bounds)
		label.position = bounds.position + Vector2(bounds.size.x*0.5-90.0,-26.0)
		label.size = Vector2(180, 22)
		label.z_index = 10
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_color", Color(1, 0.92, 0.6))
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_font_size_override("font_size", 14)
		root.add_child(label)
		$NpcContainer.add_child(root)
	_build_room_floor_fill()
	_apply_npc_visibility()


func _apply_npc_visibility() -> void:
	# 守护石五档共用同一原生位置；保留所有节点，按显式本地选择显示一档。
	for group in _cfg.get("npc_visibility",{}).get(str(area_id),[]):
		var ids: Array[int] = []
		for value in group["ids"]: ids.append(int(value))
		for npc in $NpcContainer.get_children():
			var ident := int(float(npc.get_meta("npc_id",-1)))
			if ids.has(ident): npc.visible = ident == int(group["visible_id"])


func _build_room_floor_fill() -> void:
	# dummy.til 门区的室内背景止于 y=480：复用它自身底部地板填满视口。
	# 保留原始背景/NPC/门口摆放，不调整它们的位置。
	for tile in _content.get("tile", []):
		if tile.get("rect") is Dictionary:
			return
	for prop in _content.get("animation", []):
		if not str(prop["ref"]).ends_with("/backgruond.ani"):
			continue
		var first: Dictionary = (prop["frames"] as Array)[0]
		var r: Dictionary = first["rect"].duplicate()
		var bottom := float(prop["y"]) + float(_content["background_pos"]) + float(first["oy"]) + float(r["h"])
		if bottom >= VIEW_H:
			return
		var height := minf(VIEW_H - bottom, float(r["h"]))
		r["y"] = float(r["y"]) + float(r["h"]) - height
		r["h"] = height
		var sprite := Sprite2D.new()
		sprite.name = "RoomFloorFill"
		sprite.centered = false
		sprite.texture = _atlas_texture(r)
		sprite.position = Vector2(float(prop["x"]) + float(first["ox"]), bottom)
		$tile.add_child(sprite)
		return


func _build_tiles() -> void:
	for entry in _content.get("tile", []):
		var texture := _atlas_texture(entry.get("rect"))
		if texture == null: continue # Native dummy.til has no image.
		var sprite := Sprite2D.new()
		sprite.name = "Tile_%02d" % int(entry["order"])
		sprite.centered = false
		sprite.texture = texture
		var image_pos: Array = entry.get("image_pos", [0])
		sprite.position = Vector2(int(entry["order"])*TILE_W,float(_area["tile_y"])-float(image_pos[0]))
		$tile.add_child(sprite)
	for entry in _content.get("extended_tile", []):
		var texture := _atlas_texture(entry.get("rect"))
		if texture == null: continue
		var sprite := Sprite2D.new()
		sprite.name = "ExtendedTile_%02d" % int(entry["order"])
		sprite.centered = false
		sprite.texture = texture
		var image_pos: Array = entry.get("image_pos",[0])
		sprite.position = Vector2(int(entry["order"])*TILE_W,float(_area["extended_y"])-float(image_pos[0]))
		$tile.add_child(sprite)


func _spawn_player() -> void:
	var spawn: Array = _area["spawn"]
	var point := Vector2(float(spawn[0]), float(spawn[1]))
	if Global.player_spawn_override != Vector2(-1, -1):
		point = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	_player_instance = PlayerFactory.spawn_player(PlayerFactory.current_cid(), $PlayerContainer, point, false)


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


func _start_audio() -> void:
	var paths: Dictionary = _cfg.get("sound_assets", {})
	for sound in _area.get("sound", []):
		var path := str(paths.get(sound, ""))
		if path.is_empty() or not FileAccess.file_exists(path):
			push_warning("NativeTown: 音频缺失 → " + str(sound))
			continue
		if str(sound).begins_with("M_"):
			_own_bgm = path
			var stream := AudioManager.bgm_player.stream
			if stream == null or stream.resource_path != path or not AudioManager.bgm_player.playing:
				AudioManager.start_playlist([path], 1.5)
		elif str(sound).begins_with("AMB_"):
			_own_ambient = path
			EventBus.ambient_play.emit(path, 1.5)
	if _own_ambient.is_empty():
		EventBus.ambient_stop.emit(0.5)


func _on_before_exit() -> void:
	var successor := get_tree().current_scene
	if successor != null and successor != self:
		return  # 同城接棒者已经选择目标区音轨。
	var bgm := AudioManager.bgm_player.stream
	if bgm != null and not _own_bgm.is_empty() and bgm.resource_path == _own_bgm:
		AudioManager.stop_playlist(0.5)
	var ambient := AudioManager.ambient_player.stream
	if ambient != null and not _own_ambient.is_empty() and ambient.resource_path == _own_ambient:
		EventBus.ambient_stop.emit(0.5)


func exit_action(row: Dictionary) -> String:
	var town := int(row["to"]["town"])
	var aid := int(row["to"]["area"])
	if town == -1: return "dungeon"
	if _is_guild_return(row): return "guild_return"
	if town == int(_cfg["scene_town"]) and _cfg["area_scenes"].has(str(aid)): return "area"
	if _cfg.get("external_configs",{}).has(str(town)): return "external"
	return "placeholder"


func _build_exits() -> void:
	var rows: Array = _area.get("movable", [])
	for i in rows.size():
		var row: Dictionary = rows[i]
		var values: Array = row["rect"]
		var area := Area2D.new()
		area.name = "DungeonGateArea" if exit_action(row) == "dungeon" else "ExitArea_%d" % i
		area.collision_layer = 0
		area.collision_mask = CombatLayers.PLAYER_BODY
		var shape := RectangleShape2D.new()
		shape.size = Vector2(float(values[2]), float(values[3]))
		var collision := CollisionShape2D.new()
		collision.shape = shape
		collision.position = Vector2(float(values[0]), float(values[1])) + shape.size * 0.5
		area.add_child(collision)
		add_child(area)


func _wire_exits() -> void:
	var rows: Array = _area.get("movable", [])
	for i in rows.size():
		if _is_guild_return(rows[i]): continue # 重叠回城门在_process内按锚点和物理重叠共同选择。
		var name := "DungeonGateArea" if exit_action(rows[i]) == "dungeon" else "ExitArea_%d" % i
		var area := get_node_or_null(NodePath(name)) as Area2D
		if area == null:
			continue
		var entered := _on_exit_entered.bind(rows[i])
		if not area.body_entered.is_connected(entered):
			area.body_entered.connect(entered)
		if exit_action(rows[i]) == "dungeon" and not area.body_exited.is_connected(_on_gate_exited):
			area.body_exited.connect(_on_gate_exited)


func _on_gate_exited(body: Node) -> void:
	if body == _player_instance:
		_gate_inside = false


func _on_exit_entered(body: Node, row: Dictionary) -> void:
	if _transitioning or body != _player_instance:
		return
	match exit_action(row):
		"area":
			var aid := int(row["to"]["area"])
			_transition_to(str(_cfg["area_scenes"][str(aid)]),_package.to_lower()+"_area%d" % aid,row)
		"external":
			_goto_external(row)
		"guild_return":
			_goto_guild_return()
		"dungeon":
			if _gate_inside:
				return
			_gate_inside = true
			var names: Dictionary = _cfg.get("dungeon_gates", {})
			_show_toast(str(names.get(str(_area.get("dungeon_gate", -1)), "副本")) + "：副本暂未开放")
		"placeholder":
			var names: Dictionary = _cfg.get("towns", {})
			_show_toast(str(names.get(str(int(row["to"]["town"])), "区域")) + "：建设中")


func _transition_to(path: String, ident: String, row: Dictionary) -> void:
	var land: Variant = row.get("land")
	if not (land is Array) or (land as Array).size() != 2:
		var target := find_area(_cfg, int(row["to"]["area"]))
		land = target.get("spawn") if int(row["to"]["town"]) == int(_cfg["scene_town"]) else null
	if not (land is Array) or (land as Array).size() != 2:
		push_error("NativeTown: 目标落点缺失，传送未执行")
		return
	_transitioning = true
	call_deferred("_perform_transition", path, ident, Vector2(float(land[0]), float(land[1])))


func _perform_transition(path: String, ident: String, land: Vector2) -> void:
	# body_entered 在物理查询刷新中发出；延至空闲帧再创建玩家及碰撞形状。
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		push_error("NativeTown: 目标场景加载失败 → " + path)
		_transitioning = false
		return
	Global.player_spawn_override = land
	SceneManager.goto(scene.instantiate(), ident)


func _show_toast(text: String) -> void:
	if is_instance_valid(_toast_layer):
		_toast_layer.queue_free()
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 50
	var label := Label.new()
	label.text = text
	label.position = Vector2(250, 510)
	label.size = Vector2(619, 30)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(1, 0.9, 0.5))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	_toast_layer.add_child(label)
	add_child(_toast_layer)
	var tween := _toast_layer.create_tween()
	tween.tween_property(label, "modulate:a", 0.0, 0.5).set_delay(1.5)
	tween.tween_callback(_toast_layer.queue_free)


func _play_entering_title() -> void:
	var cutscene := load(_assets + "cutscene/cutscene.png") as Texture2D
	var title := load(_assets + "cutscene/title.png") as Texture2D
	if cutscene == null or title == null:
		push_warning("NativeTown: 进城插画缺失，跳过")
		return
	var layer := CanvasLayer.new()
	layer.name = "EnteringTitle"
	layer.layer = 90
	var image := TextureRect.new()
	image.texture = cutscene
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.set_anchors_preset(Control.PRESET_FULL_RECT)
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(image)
	var heading := TextureRect.new()
	heading.texture = title
	heading.position = Vector2((VIEW_W - title.get_width()) * 0.5, 35)
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(heading)
	add_child(layer)
	image.modulate.a = 0.0
	heading.modulate.a = 0.0
	var tween := layer.create_tween()
	tween.tween_property(image, "modulate:a", 1.0, 0.35)
	tween.parallel().tween_property(heading, "modulate:a", 1.0, 0.35)
	tween.tween_interval(1.4)
	tween.tween_property(image, "modulate:a", 0.0, 0.5)
	tween.parallel().tween_property(heading, "modulate:a", 0.0, 0.5)
	tween.tween_callback(layer.queue_free)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_switch_character"):
		var player := _player_instance as BasePlayerCharacter
		if player == null or player.current_state == BasePlayerCharacter.State.Dead:
			return
		if _swap_window == null:
			_swap_window = preload("res://main/ui/CharacterSwapWindow.tscn").instantiate()
			add_child(_swap_window)
			_swap_window.character_selected.connect(_on_character_selected)
		_swap_window.open(PlayerFactory.current_cid())
		get_viewport().set_input_as_handled()


func _on_character_selected(cid: String) -> void:
	if cid == PlayerFactory.current_cid():
		return
	var player := PlayerFactory.swap_player(_player_instance, cid, false)
	if player != null:
		Global.current_character_id = cid
		_player_instance = player
		GameHUD.ensure_bound(player)
		_sync_ground_origin()
		_reset_walk_position()


func bake_build() -> void:
	_baking = true
	if _load_data():
		_build_content()
		_build_exits()


func _reset_walk_position() -> void:
	_last_walk_position = _player_instance.position
	_last_walk_player_id = _player_instance.get_instance_id()


## PVF actor原点是地面，玩家根是身体参考中心。仅在本城室外转换，保持本地走带原值。
## Stay IMAGE POS + body reference center 是现有角色渲染的DNF坐标转换；不取跳跃/当前帧脚底。
func _sync_ground_origin() -> void:
	if _area.get("shared_room",false):
		return
	if not _player_instance.get("_body_ref_ready"):
		return
	var center: Vector2 = _player_instance.get("_body_ref_center")
	var clips: Dictionary = _player_instance.get("_anim_clips_data")
	var default_anim: String = _player_instance.get("_default_anim")
	var image_pos: Array = clips[default_anim]["image_pos"]
	var shift := float(_content["background_pos"]) + center.y + float(image_pos[1])
	var delta := shift - _ground_shift
	if is_zero_approx(delta):
		return
	$PlayerContainer.position.y += delta
	# 玩家整体世界坐标变化，出口的物理坐标同量转换；PVF rect和本地出生点不改。
	for node in get_children():
		if node is Area2D and (String(node.name).begins_with("ExitArea_") or String(node.name).begins_with("DungeonGateArea")):
			node.position.y += delta
	_ground_shift = shift


## 求线段从合法起点能连续走到的最远点：合并矩形内的参数区间，绝不跨越空白。
func _clip_walk_segment(start: Vector2, end: Vector2) -> Vector2:
	var movement := end - start
	var intervals: Array[Vector2] = []
	for rect in _walk_rects:
		var lo := 0.0
		var hi := 1.0
		var valid := true
		for axis in 2:
			if is_zero_approx(movement[axis]):
				if start[axis] < rect.position[axis] - 0.001 or start[axis] > rect.end[axis] + 0.001:
					valid = false
					break
			else:
				var a := (rect.position[axis] - start[axis]) / movement[axis]
				var b := (rect.end[axis] - start[axis]) / movement[axis]
				lo = maxf(lo, minf(a, b))
				hi = minf(hi, maxf(a, b))
		if valid and hi >= lo:
			intervals.append(Vector2(lo, hi))
	intervals.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var reach := 0.0
	for interval in intervals:
		if interval.x > reach + 0.00001:
			break
		reach = maxf(reach, interval.y)
	return start + movement * clampf(reach, 0.0, 1.0)


## 先截住越界位移，再沿边界滑动；两个轴顺序择近，不把角色推到另一层平台。
func _move_inside_walk(start: Vector2, end: Vector2) -> Vector2:
	var hit := _clip_walk_segment(start, end)
	var remaining := end - hit
	if remaining.is_zero_approx():
		return end
	var x_first := _clip_walk_segment(hit, hit + Vector2(remaining.x, 0))
	x_first = _clip_walk_segment(x_first, x_first + Vector2(0, remaining.y))
	var y_first := _clip_walk_segment(hit, hit + Vector2(0, remaining.y))
	y_first = _clip_walk_segment(y_first, y_first + Vector2(remaining.x, 0))
	return x_first if x_first.distance_squared_to(end) <= y_first.distance_squared_to(end) else y_first



func _snap_parallax_offsets() -> void:
	var left := -get_canvas_transform().origin.x
	for name in ["far", "middle", "near"]:
		var layer := get_node(NodePath(name)) as Parallax2D
		layer.scroll_offset.x = fposmod(left*layer.scroll_scale.x,1.0)


func _apply_frame_color(node: CanvasItem, frame: Dictionary, next: Dictionary, progress: float) -> void:
	var rgba: Array = frame.get("rgba", [255,255,255,255])
	var color := Color(float(rgba[0])/255.0,float(rgba[1])/255.0,float(rgba[2])/255.0,float(rgba[3])/255.0)
	if frame.get("interpolation", false):
		var target: Array = next.get("rgba",[255,255,255,255])
		color = color.lerp(Color(float(target[0])/255.0,float(target[1])/255.0,float(target[2])/255.0,float(target[3])/255.0),progress)
	node.self_modulate = color
	if frame.get("effect", "") == "LINEARDODGE":
		if node.material == null:
			var add := CanvasItemMaterial.new()
			add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			node.material = add
	else:
		node.material = null


func _sync_frame_appearance(sprite: AnimatedSprite2D) -> void:
	var frames: Array = sprite.get_meta("native_frames", [])
	if frames.is_empty(): return
	var index := sprite.frame
	var next := mini(index+1,frames.size()-1)
	if next == index and sprite.sprite_frames.get_animation_loop("idle"): next = 0
	_apply_frame_color(sprite,frames[index],frames[next],sprite.frame_progress)




func _is_guild_return(row: Dictionary) -> bool:
	return int(_cfg["scene_town"]) == 8 and area_id == 1 and row["rect"] == _cfg["guild_return_rect"]


func _check_guild_return() -> void:
	if _transitioning or int(_cfg["scene_town"]) != 8 or area_id != 1: return
	for i in (_area["movable"] as Array).size():
		var row: Dictionary = _area["movable"][i]
		if not _is_guild_return(row): continue
		var values: Array = row["rect"]
		var rect := Rect2(float(values[0]),float(values[1]),float(values[2]),float(values[3]))
		if not rect.has_point(_player_instance.position): return
		# 公会战门与回城门有原生交叠；靠近公会战门的站位不应误回城。
		for other in _area["movable"]:
			if int(other["to"]["town"]) != 38: continue
			var v: Array = other["rect"]
			var war := Rect2(float(v[0]),float(v[1]),float(v[2]),float(v[3]))
			if war.has_point(_player_instance.position) and _player_instance.position.distance_squared_to(war.get_center()) < _player_instance.position.distance_squared_to(rect.get_center()): return
		var area := get_node("ExitArea_%d" % i) as Area2D
		if area.overlaps_body(_player_instance): _goto_guild_return()
		return


func _goto_guild_return() -> void:
	var context: Dictionary = Global.get_meta("guild_return_context",_cfg["default_return"])
	_transition_to(str(context["path"]),"guild_return",{"land":context["land"],"to":{"town":context["town"],"area":context["area"]}})
	if Global.has_meta("guild_return_context"): Global.remove_meta("guild_return_context")


func _goto_external(row: Dictionary) -> void:
	var target := ConfigStore.read_dict(str(_cfg["external_configs"][str(int(row["to"]["town"]))]))
	var aid := int(row["to"]["area"])
	_transition_to(str(target["area_scenes"][str(aid)]),str(target["scene_package"]).to_lower()+"_area%d" % aid,row)


func _setup_npc_travel() -> void:
	var spec: Dictionary = _cfg.get("npc_travel",{})
	if spec.is_empty() or area_id != int(spec["area"]): return
	var travel: Node = load("res://main/scene/TownNpcTravel.gd").new()
	add_child(travel)
	travel.setup(self,spec)
