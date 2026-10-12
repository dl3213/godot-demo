extends Node2D

## 阿法利亚营地：PVF 六区内容离线解包、同一 builder 烘焙进 tscn。
## 出口/行走带/落点只读 config；图集帧/动画/摆放只读素材 manifest。
const CONFIG_PATH := "res://config/alfhlyra_areas.json"
const MANIFEST_PATH := "res://main/scene/Alfhlyra/assets/manifest.json"
const ASSETS := "res://main/scene/Alfhlyra/assets/"
const TOWN_ID := 4
const TILE_Y := -42.0
const TILE_GRID_SIZE := 16.0
const TILE_W := 224.0
const VIEW_W := 1119.0
const VIEW_H := 600.0
const AREA_SCENES := {
	0: "res://main/scene/Alfhlyra/Alfhlyra.tscn",
	1: "res://main/scene/Alfhlyra/Alfhlyra_area1.tscn",
	2: "res://main/scene/Alfhlyra/Alfhlyra_area2.tscn",
	3: "res://main/scene/Alfhlyra/Alfhlyra_area3.tscn",
	4: "res://main/scene/Alfhlyra/Alfhlyra_area4.tscn",
	5: "res://main/scene/Alfhlyra/Alfhlyra_area5.tscn",
}
const ELVENGARD_SCENE := "res://main/scene/Elvengard/Elvengard.tscn"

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


func _load_data() -> bool:
	_cfg = ConfigStore.read_dict_optional(CONFIG_PATH)
	_manifest = ConfigStore.read_dict_optional(MANIFEST_PATH)
	_area = find_area(_cfg, area_id)
	var content: Variant = _manifest.get("areas", {}).get(str(area_id))
	if _area.is_empty() or not (content is Dictionary):
		push_error("Alfhlyra: 区数据缺失 → area%d" % area_id)
		return false
	_content = content
	var bounds: Array = _area.get("walk_rect", [])
	if bounds.size() != 4:
		push_error("Alfhlyra: 行走带缺失 → area%d" % area_id)
		return false
	_walk_rect = Rect2(float(bounds[0]), float(bounds[1]),
		float(bounds[2]) - float(bounds[0]), float(bounds[3]) - float(bounds[1]))
	return true


func _ready() -> void:
	if not _load_data():
		return
	var camera := $Camera2D as Camera2D
	camera.make_current()
	var camera_x: Array = _area["camera_x"]
	camera.limit_left = int(camera_x[0])
	camera.limit_right = int(camera_x[1])
	camera.limit_top = 0
	camera.limit_bottom = int(VIEW_H)
	if not has_meta("baked"):
		_build_content()
		_build_exits()
	get_tree().create_timer(0.15).timeout.connect(_wire_exits, CONNECT_ONE_SHOT)
	_play_animations()
	_spawn_player()
	call_deferred("_bind_hud")
	_start_audio()
	tree_exiting.connect(_on_before_exit)
	if area_id == 0 and not Global.has_meta("alfhlyra_title_seen"):
		Global.set_meta("alfhlyra_title_seen", true)
		_play_entering_title()


static func find_area(cfg: Dictionary, aid: int) -> Dictionary:
	for entry in cfg.get("areas", []):
		if entry is Dictionary and int(entry.get("id", -1)) == aid:
			return entry
	return {}


func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		_player_instance.position = _clamp_to_walk(_player_instance.position)
		$Camera2D.position.x = _player_instance.position.x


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
		_atlas_cache[page] = load(ASSETS + "Alfhlyra_atlas_%04d.png" % page)
	var image: Texture2D = _atlas_cache[page]
	if image == null:
		push_warning("Alfhlyra: 图集缺失 → page%d" % page)
		return null
	var texture := AtlasTexture.new()
	texture.atlas = image
	texture.region = Rect2(float(r["x"]), float(r["y"]), float(r["w"]), float(r["h"]))
	texture.filter_clip = true
	return texture


func _group_for(layer: String) -> Node2D:
	var group := get_node_or_null(NodePath(layer)) as Node2D
	if group == null:
		push_warning("Alfhlyra: 未知 PVF 层 → " + layer)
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
			push_warning("Alfhlyra: 素材缺失，跳过 → " + str(entry.get("ref", "")))
			return null
		textures.append(texture)
	var first: Dictionary = frames[0]
	var origin := Vector2(float(first.get("ox", 0)), float(first.get("oy", 0)))
	if frames.size() == 1:
		var sprite := Sprite2D.new()
		sprite.texture = textures[0]
		sprite.centered = false
		sprite.position = origin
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
			push_warning("Alfhlyra: 多帧动画缺正时长，跳过 → " + str(entry.get("ref", "")))
			return null
		sprite_frames.add_frame("idle", textures[i], delay)
		offsets.append(Vector2(float(frame.get("ox", 0)), float(frame.get("oy", 0))) - origin)
	animated.sprite_frames = sprite_frames
	animated.set_meta("frame_offsets", offsets)
	return animated


func _play_animations() -> void:
	for node in find_children("*", "AnimatedSprite2D", true, false):
		var sprite := node as AnimatedSprite2D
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
				node.position = Vector2(node.position.x + i * width, 0.0)
				group.add_child(node)
	var map_y := float(_content["background_pos"])
	for prop in _content.get("animation", []):
		var group := _group_for(str(prop.get("layer", "")))
		var node := _make_visual(prop)
		if group == null or node == null:
			continue
		node.name = "%s_%02d" % [str(prop["ref"]).get_file().get_basename(), int(prop["order"])]
		node.position += Vector2(float(prop["x"]), float(prop["y"]) + map_y)
		group.add_child(node)
	for npc in _content.get("npc", []):
		var sprite := _make_visual(npc["ani"])
		if sprite == null:
			continue
		var root := Node2D.new()
		var names: Dictionary = _cfg.get("npc_name_overrides", {})
		var display_name := str(names.get(str(int(npc["id"])), npc["name"]))
		root.name = "NPC_%d" % int(npc["id"])
		root.position = Vector2(float(npc["x"]), float(npc["y"]) + map_y)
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
		label.position = sprite.position + Vector2(float(rect["w"]) * 0.5 - 90.0, -26.0)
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
	var tiles: Array = _content.get("tile", [])
	var floor_bottom := TILE_Y
	var tile_grid_bottom := TILE_Y
	for entry in tiles:
		var texture := _atlas_texture(entry.get("rect"))
		if texture == null:
			continue  # PVF dummy.til 为无图占位；不构造替代地板。
		var sprite := Sprite2D.new()
		sprite.name = "Tile_%02d" % int(entry["order"])
		sprite.centered = false
		sprite.texture = texture
		sprite.position = Vector2(int(entry["order"]) * TILE_W, TILE_Y)
		$tile.add_child(sprite)
		floor_bottom = maxf(floor_bottom, TILE_Y + texture.get_height())
		# IMG 含底边装饰；extended tile 按 .til 通行格高度衔接，主区 30×16=480。
		tile_grid_bottom = maxf(tile_grid_bottom, TILE_Y + (entry["pass_grid"] as Array).size() * TILE_GRID_SIZE)
	var extension: Array = _content.get("extended_tile", [])
	for entry in extension:
		var texture := _atlas_texture(entry.get("rect"))
		if texture == null:
			continue
		var y := tile_grid_bottom
		var row := 0
		while y < VIEW_H:
			var sprite := Sprite2D.new()
			sprite.name = "Extended_%02d" % int(entry["order"]) if row == 0 else "ExtendedFill_%02d_%02d" % [row, int(entry["order"])]
			sprite.centered = false
			sprite.texture = texture
			sprite.position = Vector2(int(entry["order"]) * TILE_W, y)
			$tile.add_child(sprite)
			y += texture.get_height()
			row += 1
	if not extension.is_empty() or floor_bottom <= TILE_Y or floor_bottom >= VIEW_H:
		return
	var main_area: Dictionary = _manifest["areas"]["0"]
	var fill: Dictionary = (main_area["extended_tile"] as Array)[0]
	var fill_texture := _atlas_texture(fill.get("rect"))
	if fill_texture == null:
		return
	var y := floor_bottom
	var row := 0
	while y < VIEW_H:
		for i in tiles.size():
			var sprite := Sprite2D.new()
			sprite.name = "GroundFill_%02d_%02d" % [row, i]
			sprite.centered = false
			sprite.texture = fill_texture
			sprite.position = Vector2(i * TILE_W, y)
			$tile.add_child(sprite)
		y += fill_texture.get_height()
		row += 1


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
			push_warning("Alfhlyra: 音频缺失 → " + str(sound))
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
	if successor != null and successor != self and successor.get_script() == get_script():
		return  # 同城接棒者已经选择目标区音轨。
	var bgm := AudioManager.bgm_player.stream
	if bgm != null and not _own_bgm.is_empty() and bgm.resource_path == _own_bgm:
		AudioManager.stop_playlist(0.5)
	var ambient := AudioManager.ambient_player.stream
	if ambient != null and not _own_ambient.is_empty() and ambient.resource_path == _own_ambient:
		EventBus.ambient_stop.emit(0.5)


static func exit_action(row: Dictionary) -> String:
	var target: Dictionary = row.get("to", {})
	var town := int(target.get("town", -1))
	var aid := int(target.get("area", -1))
	if town == -1:
		return "dungeon"
	if town == TOWN_ID and AREA_SCENES.has(aid):
		return "area"
	if town == 1 and aid == 0:
		return "elvengard"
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
			_transition_to(str(AREA_SCENES[aid]), "alfhlyra" if aid == 0 else "alfhlyra_area%d" % aid, row)
		"elvengard":
			_transition_to(ELVENGARD_SCENE, "elvengard_return", row)
		"dungeon":
			if _gate_inside:
				return
			_gate_inside = true
			var names: Dictionary = _cfg.get("dungeon_gates", {})
			_show_toast(str(names.get(str(_area.get("dungeon_gate", -1)), "副本")) + "：副本暂未开放")
		"placeholder":
			var names: Dictionary = _cfg.get("towns", {})
			_show_toast(str(names.get(str(row["to"]["town"]), "区域")) + "：建设中")


func _transition_to(path: String, ident: String, row: Dictionary) -> void:
	var land: Variant = row.get("land")
	if not (land is Array) or (land as Array).size() != 2:
		var target := find_area(_cfg, int(row["to"]["area"]))
		land = target.get("spawn") if int(row["to"]["town"]) == TOWN_ID else null
	if not (land is Array) or (land as Array).size() != 2:
		push_error("Alfhlyra: 目标落点缺失，传送未执行")
		return
	_transitioning = true
	call_deferred("_perform_transition", path, ident, Vector2(float(land[0]), float(land[1])))


func _perform_transition(path: String, ident: String, land: Vector2) -> void:
	# body_entered 在物理查询刷新中发出；延至空闲帧再创建玩家及碰撞形状。
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		push_error("Alfhlyra: 目标场景加载失败 → " + path)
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
	var cutscene := load(ASSETS + "cutscene/cutscene.png") as Texture2D
	var title := load(ASSETS + "cutscene/title.png") as Texture2D
	if cutscene == null or title == null:
		push_warning("Alfhlyra: 进城插画缺失，跳过")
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


func bake_build() -> void:
	_baking = true
	if _load_data():
		_build_content()
		_build_exits()
