extends Node2D

const TownScenes := preload("res://common/TownScenes.gd")
const TownArrival := preload("res://common/TownArrival.gd")

## 所有城镇共用的赛利亚房间；town_id/area_id参数决定原生走带和返回目标。
## 出口/行走带/落点只读 config；图集帧/动画/摆放只读素材 manifest。
const CONFIG_PATHS := {
	1:"res://main/scene/Elvengard/elvengard_areas.json", 2:"res://main/scene/HendonMyre/hendonmyre_areas.json",
	3:"res://main/scene/WestCoast/westcoast_areas.json", 4:"res://main/scene/Alfhlyra/alfhlyra_areas.json",
	5:"res://main/scene/StormPass/stormpass_areas.json", 6:"res://main/scene/Ghent/ghent_areas.json",
	9:"res://main/scene/LuftHafen/lufthafen_areas.json",
	11:"res://main/scene/Shonan/shonan_areas.json",
	14:"res://main/scene/Slough/slough_areas.json",
}
const TOWN_PACKAGES := {1:"Elvengard",2:"HendonMyre",3:"WestCoast",4:"Alfhlyra",5:"StormPass",6:"Ghent",9:"LuftHafen",11:"Shonan",14:"Slough"}
const MANIFEST_PATH := "res://main/scene/SeriasRoom/assets/shared/manifest.json"
const ASSETS := "res://main/scene/SeriasRoom/assets/shared/"
const TILE_W := 224.0
const VIEW_W := 1119.0
const VIEW_H := 600.0
## 600px原图位于world_y=-120..480；固定取完整原图，不截顶后重复底板。
const ROOM_VIEW_TOP := -120.0
const INITIAL_BGM: Array[String] = [
	"res://main/scene/SeriasRoom/assets/bgm/Dungeon and Fighter - 赛丽亚的旅馆(ACT.1-ACT.4) - gate.mp3",
	"res://main/scene/SeriasRoom/assets/bgm/Dungeon and Fighter - 赛丽亚的旅馆(ACT.5-大转移前) - gate new.mp3",
	"res://main/scene/SeriasRoom/assets/bgm/Dungeon and Fighter - 赛丽亚的旅馆(大转移) - seria gate.mp3",
]
@export var town_id := 1
@export var area_id := 1
@export var initial_room := false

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
var _travel_menu: PopupMenu
var _animated_visuals: Array[AnimatedSprite2D] = []
var _exits_ready := false
var _initial_exit_index := -1
var _room_exit_armed := false


func _load_data() -> bool:
	_cfg = ConfigStore.read_dict(CONFIG_PATHS[town_id])
	_manifest = ConfigStore.read_dict_optional(MANIFEST_PATH)
	_area = find_area(_cfg, area_id)
	var content: Variant = _manifest.get("room")
	if _area.is_empty() or not (content is Dictionary):
		push_error("SharedSeriasRoom: 区数据缺失 → area%d" % area_id)
		return false
	_content = content
	var bounds: Array = _area.get("walk_rect", [])
	if bounds.size() != 4:
		push_error("SharedSeriasRoom: 行走带缺失 → area%d" % area_id)
		return false
	_walk_rect = Rect2(float(bounds[0]), float(bounds[1]),
		float(bounds[2]) - float(bounds[0]), float(bounds[3]) - float(bounds[1]))
	_walk_rects.clear()
	for rect in _area["walk_rects"]:
		_walk_rects.append(Rect2(float(rect[0]),float(rect[1]),float(rect[2]-rect[0]),float(rect[3]-rect[1])))
	_connect_edited_room_exit()
	return true


## 编辑器内下移共享回城门时，由真实门形状接出室内走廊；不改各城PVF原生数据。
func _connect_edited_room_exit() -> void:
	var rows: Array = _area.get("movable", [])
	for i in rows.size():
		if exit_action(rows[i]) != "area":
			continue
		var area := get_node_or_null("ExitArea_%d" % i) as Area2D
		if area == null:
			continue
		for node: Node in area.get_children():
			var shape := node as CollisionShape2D
			if shape == null or shape.shape == null:
				continue
			# 出口节点与玩家容器都可在编辑器移动，统一转换到玩家局部坐标。
			var gate: Rect2 = ($PlayerContainer as Node2D).transform.affine_inverse() * area.transform * shape.transform * shape.shape.get_rect()
			var corridors: Array[Rect2] = []
			for native: Rect2 in _walk_rects:
				var left := maxf(native.position.x,gate.position.x)
				var right := minf(native.end.x,gate.end.x)
				if left < right and gate.end.y > native.end.y:
					corridors.append(Rect2(Vector2(left,native.end.y),Vector2(right-left,gate.end.y-native.end.y)))
			if not corridors.is_empty():
				# 取距离门最近的原生走带，避免向多个不相邻平台重复接廊。
				corridors.sort_custom(func(a: Rect2,b: Rect2) -> bool: return a.position.y > b.position.y)
				_walk_rects.append(corridors[0])
				_walk_rect = _walk_rect.merge(corridors[0])


func _ready() -> void:
	process_priority = 100
	_restore_initial_town()
	if not _load_data():
		return
	var camera := $Camera2D as Camera2D
	camera.make_current()
	var camera_x: Array = _area.get("camera_x",[-29,1171])
	camera.limit_left = int(camera_x[0])
	camera.limit_right = int(camera_x[1])
	camera.limit_top = int(ROOM_VIEW_TOP)
	camera.limit_bottom = int(ROOM_VIEW_TOP + VIEW_H)
	camera.position.y = ROOM_VIEW_TOP + VIEW_H * 0.5
	if not has_meta("baked"):
		_build_content()
		_build_exits()
	get_tree().create_timer(0.15).timeout.connect(_wire_exits, CONNECT_ONE_SHOT)
	_play_animations()
	_spawn_player()
	_sync_ground_origin()
	_reset_walk_position()
	RenderingServer.frame_pre_draw.connect(_snap_parallax_offsets)
	call_deferred("_bind_hud")
	call_deferred("_attach_town_menu")
	_start_audio()
	tree_exiting.connect(_on_before_exit)


func _restore_initial_town() -> void:
	if not initial_room:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var saves := tree.root.get_node_or_null("SaveManager")
	if saves == null:
		return
	var context: Dictionary = saves.call("get_character_room", PlayerFactory.current_cid())
	town_id = int(context["town"])
	area_id = int(context["area"])


static func find_area(cfg: Dictionary, aid: int) -> Dictionary:
	for entry in cfg.get("areas", []):
		if entry is Dictionary and int(entry.get("id", -1)) == aid:
			return entry
	return {}


func _process(_delta: float) -> void:
	for sprite in _animated_visuals:
		if is_instance_valid(sprite): _sync_frame_appearance(sprite)
	if is_instance_valid(_player_instance):
		if not _exits_ready:
			_clear_spawn_from_exits()
		_player_instance.position = _clamp_to_walk(_player_instance.position)
		_reset_walk_position()
		$Camera2D.position.x = _player_instance.position.x
		if _exits_ready and not _transitioning:
			if not _room_exit_armed:
				var touching := false
				for row: Dictionary in _area.get("movable", []):
					if exit_action(row) == "area" and TownArrival.is_touching_portal(self,_player_instance,row):
						touching = true
				_room_exit_armed = not touching
			# body_entered可能在身体边缘刚碰门时已发出；走深入后需持续核对，而非只等一次信号。
			for row: Dictionary in _area.get("movable", []):
				if _room_exit_armed and exit_action(row) == "area" and _is_inside_room_exit(row):
					_on_exit_entered(_player_instance,row)
					break

func _clamp_to_walk(point: Vector2) -> Vector2:
	var x := clampf(point.x, _walk_rect.position.x, _walk_rect.end.x)
	var closest_y := point.y
	var distance := INF
	# 每个 x 只取覆盖此 x 的原生矩形；分离的纵向区间不填成一个大矩形。
	for rect: Rect2 in _walk_rects:
		if x < rect.position.x or x > rect.end.x:
			continue
		var y := clampf(point.y, rect.position.y, rect.end.y)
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
		_atlas_cache[page] = load(ASSETS + "SharedSeriasRoom_atlas_%04d.png" % page)
	var image: Texture2D = _atlas_cache[page]
	if image == null:
		push_warning("SharedSeriasRoom: 图集缺失 → page%d" % page)
		return null
	var texture := AtlasTexture.new()
	texture.atlas = image
	texture.region = Rect2(float(r["x"]), float(r["y"]), float(r["w"]), float(r["h"]))
	texture.filter_clip = true
	return texture


func _group_for(layer: String) -> Node2D:
	var group := get_node_or_null(NodePath(layer)) as Node2D
	if group == null:
		push_warning("SharedSeriasRoom: 未知 PVF 层 → " + layer)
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
			push_warning("SharedSeriasRoom: 素材缺失，跳过 → " + str(entry.get("ref", "")))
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
			push_warning("SharedSeriasRoom: 多帧动画缺正时长，跳过 → " + str(entry.get("ref", "")))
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



func _build_tiles() -> void:
	pass # Native shared room uses dummy.til; its own background supplies the floor.

func _spawn_player() -> void:
	var spawn: Array = _area.get("spawn") if _area.get("spawn") is Array else [499.5,250]
	var point := Vector2(float(spawn[0]), float(spawn[1]))
	if Global.player_spawn_override != Vector2(-1, -1):
		point = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	_player_instance = PlayerFactory.spawn_player(PlayerFactory.current_cid(), $PlayerContainer, point, false)
	_clear_spawn_from_exits()


## 三角色实际身体盒高度不同；出生不能在延迟连线前就与出口重叠。
func _clear_spawn_from_exits() -> void:
	var body := _player_instance.get_node("BodyShape") as CollisionShape2D
	for attempt in 80:
		var bounds: Rect2 = body.global_transform * body.shape.get_rect()
		var overlaps := false
		for node in get_children():
			if node is Area2D and String(node.name).begins_with("ExitArea_"):
				var col := node.get_child(0) as CollisionShape2D
				var exit_bounds: Rect2 = col.global_transform * col.shape.get_rect()
				# 留出动画身体盒/物理overlap缓存的余量，不能仅卡在当前帧边缘。
				if bounds.intersects(exit_bounds.grow(8.0)):
					overlaps = true
					break
		if not overlaps:
			return
		var previous := _player_instance.position
		_player_instance.position = _clamp_to_walk(previous-Vector2(0,1))
		if _player_instance.position == previous:
			break
	push_error("SharedSeriasRoom: 出生点无法离开出口 → town%d" % town_id)


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


func _attach_town_menu() -> void:
	# TownMenu引用选角，选角又引用初始房；运行期加载，避免PackedScene预加载环。
	var script := load("res://main/ui/TownMenu.gd") as GDScript
	var menu := script.new() as CanvasLayer
	menu.name = "TownMenu"
	add_child(menu)


func _start_audio() -> void:
	if initial_room:
		var saved := ConfigStore.read_text_optional("res://serias_bgm.cfg").strip_edges()
		var index := (saved.to_int()+1)%INITIAL_BGM.size() if saved.is_valid_int() else 0
		AudioManager.start_playlist(INITIAL_BGM,1.5,index)
		_own_bgm = INITIAL_BGM[index]
		EventBus.ambient_stop.emit(0.5)
		return
	var paths := {"M_GATE_NEW":ASSETS+"bgm/gate_new.ogg"}
	for sound in _area.get("sound", []):
		var path := str(paths.get(sound, ""))
		if path.is_empty() or not FileAccess.file_exists(path):
			push_warning("SharedSeriasRoom: 音频缺失 → " + str(sound))
			continue
		if str(sound).begins_with("M_"):
			_own_bgm = path
			# AudioManager按实际播放路径避免同曲重启；只看残留stream会误把淡出当作正在播放。
			AudioManager.start_playlist([path], 1.5)
		elif str(sound).begins_with("AMB_"):
			_own_ambient = path
			EventBus.ambient_play.emit(path, 1.5)
	if _own_ambient.is_empty():
		EventBus.ambient_stop.emit(0.5)


func _on_before_exit() -> void:
	var current_music := AudioManager.bgm_player.stream
	# MP3由AudioManager字节加载，stream.resource_path为空；路径归属用其实际播放字段。
	var current_path: String = AudioManager.get("_bgm_current_path")
	if initial_room and _initial_exit_index < 0 and get_tree().current_scene == self and current_music != null and INITIAL_BGM.has(current_path):
		_initial_exit_index = AudioManager.get_playlist_index()
	if initial_room and _initial_exit_index >= 0:
		ConfigStore.write_text("res://serias_bgm.cfg",str(_initial_exit_index))
	var successor := get_tree().current_scene
	if successor != null and successor != self:
		# 接棒场景已选播放列表；旧流可能仍在淡出，不能据其路径误停正在接棒的列表。
		return
	var bgm := AudioManager.bgm_player.stream
	if bgm != null and (INITIAL_BGM.has(current_path) if initial_room else current_path == _own_bgm):
		AudioManager.stop_playlist(0.5)
	var ambient := AudioManager.ambient_player.stream
	if ambient != null and not _own_ambient.is_empty() and ambient.resource_path == _own_ambient:
		EventBus.ambient_stop.emit(0.5)


func exit_action(row: Dictionary) -> String:
	var target: Dictionary = row.get("to", {})
	var town := int(target.get("town", -1))
	var aid := int(target.get("area", -1))
	if town == -1:
		return "dungeon"
	if town == 8 and aid == 1:
		return "guild"
	if town == town_id and aid >= 0:
		return "area"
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
	_clear_spawn_from_exits()
	# 坐标调整需等物理overlap缓存清除后再接线，避免出生信号先于连线。
	await get_tree().physics_frame
	await get_tree().physics_frame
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
	_exits_ready = true


func _on_gate_exited(body: Node) -> void:
	if body == _player_instance:
		_gate_inside = false


## 回城门只认可角色根进入中央后半段；原生物理矩形保留供配门与出生避让。
func _is_inside_room_exit(row: Dictionary) -> bool:
	var index := (_area.get("movable", []) as Array).find(row)
	if index < 0 or not is_instance_valid(_player_instance):
		return false
	var rect := TownArrival._portal_rect(self,index,row)
	var inset := minf(40.0,rect.size.x*0.15)
	var point: Vector2 = _player_instance.position
	return point.x >= rect.position.x+inset and point.x <= rect.end.x-inset \
		and point.y >= rect.get_center().y and point.y <= rect.end.y


func _on_exit_entered(body: Node, row: Dictionary) -> void:
	if not TownArrival.is_touching_portal(self,body,row):
		return
	if _transitioning or body != _player_instance:
		return
	if exit_action(row) == "area" and (not _room_exit_armed or not _is_inside_room_exit(row)):
		return
	match exit_action(row):
		"guild":
			var cfg := ConfigStore.read_dict("res://main/scene/GuildAgit/guildagit_areas.json")
			var land: Array = _area.get("spawn") if _area.get("spawn") is Array else [499,250]
			Global.set_meta("guild_return_context",{"town":town_id,"area":area_id,"path":scene_file_path,"land":land,"initial_room":initial_room})
			_transition_to(str(cfg["area_scenes"]["1"]),"guildagit_area1",{"land":cfg["entry_land"],"to":{"town":8,"area":1}})
		"area":
			var aid := int(row["to"]["area"])
			var prefix: String = TOWN_PACKAGES[town_id]
			var path := "res://main/scene/%s/%s%s.tscn" % [prefix,prefix,"" if aid == 0 else "_area%d" % aid]
			_transition_to(path,prefix.to_lower() if aid == 0 else prefix.to_lower()+"_area%d" % aid,row)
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
		land = target.get("spawn") if int(row["to"]["town"]) == town_id else null
	if not (land is Array) or (land as Array).size() != 2:
		push_error("SharedSeriasRoom: 目标落点缺失，传送未执行")
		return
	_transitioning = true
	call_deferred("_perform_transition", path, ident, Vector2(float(land[0]), float(land[1])), row)


func _perform_transition(path: String, ident: String, land: Vector2, target: Dictionary) -> void:
	# body_entered 在物理查询刷新中发出；延至空闲帧再创建玩家及碰撞形状。
	var scene := TownScenes.instantiate(path,int(target["to"]["town"]),int(target["to"]["area"]),bool(target.get("initial_room",false)))
	if scene == null:
		push_error("SharedSeriasRoom: 目标场景加载失败 → " + path)
		_transitioning = false
		return
	if initial_room:
		_initial_exit_index = AudioManager.get_playlist_index()
	Global.player_spawn_override = land
	SceneManager.goto(scene, ident)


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
		_room_exit_armed = false
		if initial_room:
			_restore_initial_town()
			_load_data()
			# 同一室内换角时，门的目标跟随新角色存档；原生门几何和美术不变。
			for node: Node in get_children():
				if node is Area2D and String(node.name).begins_with("ExitArea_"):
					for connection: Dictionary in node.body_entered.get_connections():
						var callback: Callable = connection["callable"]
						if callback.get_object() == self and callback.get_method() == "_on_exit_entered":
							node.body_entered.disconnect(callback)
			call_deferred("_wire_exits")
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


## PVF actor原点是地面，玩家根是身体参考中心。只在雪地三区转换，保持本地走带原值。
## Stay IMAGE POS + body reference center 是现有角色渲染的DNF坐标转换；不取跳跃/当前帧脚底。
func _sync_ground_origin() -> void:
	pass # Shared room keeps the established body-reference actor coordinates.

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


