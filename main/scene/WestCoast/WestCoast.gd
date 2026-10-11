## 西海岸（WestCoast）城镇场景 —— area_id 多区分发（T0/T1）
## 单一事实源：
##   - res://main/scene/WestCoast/assets/scene_data.json（T0-1 产物：11 区 tile/背景/摆件/NPC + atlas 帧坐标）
##   - res://config/westcoast_areas.json（11 区出口/行走带/出生点/副本门/sound）
## 素材：assets/WestCoast_atlas_0000..0006.png（pack_strips_atlas 产物）
## A9 铁律：读不到 = 该层无画面 + push_warning，无回落、不猜。
extends Node2D

const SCENE_DATA_PATH := "res://main/scene/WestCoast/assets/scene_data.json"
const AREAS_CONFIG_PATH := "res://config/westcoast_areas.json"
const ATLAS_PREFIX := "res://main/scene/WestCoast/assets/WestCoast_atlas_%04d.png"
const BGM_DIR := "res://main/scene/WestCoast/assets/bgm/"
const HENDON_SCENE := "res://main/scene/HendonMyre/HendonMyre.tscn"

# 与赫顿玛尔同口径（T0-4/T0-5 定稿；西海岸地图同体系）
const TILE_W := 224.0
const TILE_Y := -42.0
const BASE_TILE_H := 520.0
const EXT_TILE_Y := TILE_Y + BASE_TILE_H
const BG_Y := 0.0
const MAP_Y := 80.0
const VIEW_TOP := 0
const VIEW_BOTTOM := 600
const VIEW_W := 1119.0
const BGM_FADE_IN := 1.5

const TOWN_HENDONMYRE := 2
const TOWN_WESTCOAST := 3

const BGM_MAP := {
	"M_WESTCOAST": "westcoast_new.ogg",
	"M_GATE_NEW": "gate_new.ogg",
}
const AMB_IDS := ["AMB_TOWN_03", "AMB_PORT_01"]

@export var area_id := 0

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D

var _scene_data: Dictionary = {}
var _content: Dictionary = {}
var _areas_cfg: Dictionary = {}
var _area: Dictionary = {}
var _walk_rect := Rect2(0, 0, 1, 1)
var _atlas_cache := {}
var _player_instance: Node = null
var _transitioning := false
var _toast_layer: CanvasLayer = null
var _dungeon_gate_inside := false
var _town_gate_inside := false
## B 烘焙态（离线工具 bake_westcoast_scene.gd 设 true）：抑制 body_entered 连线（bind dict 存不进 tscn）
var _baking := false


func _ready() -> void:
	_camera.make_current()
	_scene_data = ConfigStore.read_dict_optional(SCENE_DATA_PATH)
	_areas_cfg = ConfigStore.read_dict_optional(AREAS_CONFIG_PATH)
	_area = _scene_area()
	_content = _area_entry()
	_resolve_walk_rect()
	_camera.limit_left = int(_walk_rect.position.x)
	_camera.limit_right = int(_walk_rect.end.x)
	_camera.limit_top = VIEW_TOP
	_camera.limit_bottom = VIEW_BOTTOM
	var baked := has_meta("baked")
	if baked:
		_wire_baked_signals()
	else:
		_build_content()
	_spawn_player()
	call_deferred("_bind_hud")
	_start_bgm()
	tree_exiting.connect(_on_before_exit)
	if not baked:
		_setup_exits()
	log.info("WestCoast: area={} 骨架就绪, 子节点={}", area_id, get_child_count())


# ── 数据 ──────────────────────────────────────────────
func _area_entry() -> Dictionary:
	var areas: Variant = _scene_data.get("areas")
	if areas is Dictionary and (areas as Dictionary).get(str(area_id)) is Dictionary:
		return (areas as Dictionary)[str(area_id)]
	push_warning("WestCoast: scene_data 缺 area=%d（A9 内容不建）" % area_id)
	return {}


func _scene_area() -> Dictionary:
	var arr: Variant = _areas_cfg.get("areas")
	if arr is Array:
		for a in (arr as Array):
			if a is Dictionary and int((a as Dictionary).get("id", -1)) == area_id:
				return a
	return {}


func _arr(d: Dictionary, key: String) -> Array:
	var v: Variant = d.get(key)
	return v if v is Array else []


func _resolve_walk_rect() -> void:
	var wr: Variant = _area.get("walk_rect")
	if wr is Array and (wr as Array).size() >= 4:
		var w := wr as Array
		_walk_rect = Rect2(float(w[0]), float(w[1]), float(w[2]) - float(w[0]), float(w[3]) - float(w[1]))
	else:
		push_warning("WestCoast: area=%d 缺 walk_rect（A9 不夹取）" % area_id)


func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		_player_instance.position = _clamp_to_walk(_player_instance.position)
		_camera.position.x = _player_instance.position.x


func _clamp_to_walk(p: Vector2) -> Vector2:
	var x := clampf(p.x, _walk_rect.position.x, _walk_rect.end.x)
	var yt := _walk_rect.position.y
	var yb := _walk_rect.end.y
	var wrs: Variant = _area.get("walk_rects")
	if wrs is Array:
		for r in (wrs as Array):
			if r is Array and (r as Array).size() >= 4:
				var rr := r as Array
				if x >= float(rr[0]) and x <= float(rr[2]):
					yt = minf(yt, float(rr[1]))
					yb = maxf(yb, float(rr[3]))
	return Vector2(x, clampf(p.y, yt, yb))


# ── 纹理（atlas 区域）──────────────────────────────────
func _atlas_tex(rect: Variant) -> Texture2D:
	if not (rect is Dictionary):
		return null
	var r := rect as Dictionary
	var sheet := int(r.get("atlas", 0))
	if not _atlas_cache.has(sheet):
		var path := ATLAS_PREFIX % sheet
		var img := load(path) as Texture2D
		if img == null:
			push_warning("WestCoast: atlas 缺失（A9）→ " + path)
		_atlas_cache[sheet] = img
	var atlas_img: Texture2D = _atlas_cache[sheet]
	if atlas_img == null:
		return null
	var at := AtlasTexture.new()
	at.atlas = atlas_img
	at.region = Rect2(float(r.get("x", 0)), float(r.get("y", 0)), float(r.get("w", 0)), float(r.get("h", 0)))
	at.filter_clip = true
	return at


func _first_frame_tex(frames: Variant) -> Texture2D:
	if frames is Array and not (frames as Array).is_empty():
		return _atlas_tex((frames as Array)[0].get("rect"))
	return null


func _img_pos(frames: Variant) -> Vector2:
	if frames is Array and not (frames as Array).is_empty():
		var f0: Dictionary = (frames as Array)[0]
		return Vector2(float(f0.get("ox", 0)), float(f0.get("oy", 0)))
	return Vector2.ZERO


# ── 内容构建 ──────────────────────────────────────────
func _build_content() -> void:
	if _content.is_empty():
		return
	var n := _build_tiles()
	for a in _arr(_content, "background_animation"):
		n += _one_bg(a)
	for a in _arr(_content, "animation"):
		n += _one_prop(a)
	for x in _arr(_content, "npc"):
		n += _one_npc(x)
	log.info("WestCoast: area={} content 子精灵={}", area_id, n)


func _group_for(layer: String) -> Node2D:
	var key := layer.replace("[", "").replace("]", "")
	var n := get_node_or_null(NodePath(key))
	if n is Node2D:
		return n as Node2D
	push_warning("WestCoast: 未知层组（A9 跳过）→ " + layer)
	return null


static func _bg_group(layer: String) -> String:
	var l := layer.replace("[", "").replace("]", "")
	if l == "distantback":
		return "far"
	if l == "middleback":
		return "middle"
	return l


func _build_tiles() -> int:
	var count := 0
	for entry_v in _arr(_content, "tile"):
		var entry: Dictionary = entry_v
		var tex := _atlas_tex(entry.get("rect"))
		if tex == null:
			push_warning("WestCoast: tile 素材缺失（A9）→ " + str(entry.get("ref", "")))
			continue
		var s := Sprite2D.new()
		s.name = "tile_%02d" % int(entry.get("order", 0))
		s.texture = tex
		s.centered = false
		s.position = Vector2(int(entry.get("order", 0)) * TILE_W, TILE_Y)
		$tile.add_child(s)
		count += 1
	for entry_v in _arr(_content, "extended_tile"):
		var entry: Dictionary = entry_v
		var tex := _atlas_tex(entry.get("rect"))
		if tex == null:
			continue
		var s := Sprite2D.new()
		s.name = "xtile_%02d" % int(entry.get("order", 0))
		s.texture = tex
		s.centered = false
		s.position = Vector2(int(entry.get("order", 0)) * TILE_W, EXT_TILE_Y)
		$tile.add_child(s)
		count += 1
	return count


func _one_bg(a: Dictionary) -> int:
	var tex := _first_frame_tex(a.get("frames"))
	if tex == null:
		push_warning("WestCoast: 背景缺失（A9）→ " + str(a.get("ref", "")))
		return 0
	var parent := _group_for(_bg_group(str(a.get("layer", ""))))
	if parent == null:
		return 0
	var w := float(tex.get_width())
	if w <= 0.0:
		return 0
	var ip := _img_pos(a.get("frames"))
	var copies := int(ceil((_walk_rect.size.x + VIEW_W) / w))
	var base := str(a.get("ref", "")).get_file().get_basename()
	for i in copies:
		var s := Sprite2D.new()
		s.name = "%s_%02d" % [base, i]
		s.texture = tex
		s.centered = false
		s.position = Vector2(ip.x + i * w, BG_Y)
		parent.add_child(s)
	return copies


func _one_prop(a: Dictionary) -> int:
	var tex := _first_frame_tex(a.get("frames"))
	if tex == null:
		push_warning("WestCoast: 摆件缺失（A9）→ " + str(a.get("ref", "")))
		return 0
	var parent := _group_for(str(a.get("layer", "")))
	if parent == null:
		return 0
	var s := Sprite2D.new()
	s.name = "%s_%02d" % [str(a.get("ref", "")).get_file().get_basename(), int(a.get("order", 0))]
	s.texture = tex
	s.centered = false
	s.position = Vector2(float(a.get("x", 0.0)), float(a.get("y", 0.0)) + MAP_Y) + _img_pos(a.get("frames"))
	parent.add_child(s)
	return 1


func _one_npc(x: Dictionary) -> int:
	var ani: Variant = x.get("ani")
	var frames: Variant = (ani as Dictionary).get("frames") if ani is Dictionary else null
	var tex := _first_frame_tex(frames)
	if tex == null:
		push_warning("WestCoast: NPC 素材缺失（A9）→ id=" + str(x.get("id", "")))
		return 0
	var display: Variant = x.get("name")
	var disp := "NPC" if display == null or str(display).is_empty() else str(display)
	var root := Node2D.new()
	root.name = "npc_" + str(x.get("id", ""))
	root.set_meta("npc_id", str(x.get("id", "")))
	root.set_meta("facing", str(x.get("facing", "")))
	root.set_meta("display_name", disp)
	root.position = Vector2(float(x.get("x", 0.0)), float(x.get("y", 0.0)) + MAP_Y) + _img_pos(frames)
	var s := Sprite2D.new()
	s.name = "Sprite"
	s.texture = tex
	s.centered = false
	s.flip_h = str(x.get("facing", "")) == "left"
	root.add_child(s)
	root.add_child(_make_nametag(disp, float(tex.get_width())))
	$NpcContainer.add_child(root)
	return 1


func _make_nametag(display: String, content_w: float) -> Label:
	var tag := Label.new()
	tag.name = "NameTag"
	tag.z_index = 10
	tag.position = Vector2(content_w * 0.5 - 70.0, -26.0)
	tag.size = Vector2(140.0, 22.0)
	tag.text = display
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_color_override("font_color", Color(1, 0.92, 0.6, 1))
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tag.add_theme_constant_override("outline_size", 5)
	tag.add_theme_font_size_override("font_size", 14)
	return tag


# ── 玩家 / HUD ────────────────────────────────────────
func _spawn_player() -> void:
	var pos := _spawn_pos()
	if Global.player_spawn_override != Vector2(-1, -1):
		pos = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	_player_instance = PlayerFactory.spawn_player(PlayerFactory.current_cid(), _player_container, pos, false)


func _spawn_pos() -> Vector2:
	var sp: Variant = _area.get("spawn")
	if sp is Array and (sp as Array).size() >= 2:
		return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
	push_warning("WestCoast: area=%d 缺 spawn（A9 用行走带左下）" % area_id)
	return Vector2(_walk_rect.position.x + 10.0, _walk_rect.end.y - 10.0)


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


# ── BGM / 环境音 ──────────────────────────────────────
func _sound_list() -> Array:
	var s: Variant = _area.get("sound")
	return s if s is Array else []


func _bgm_path_for(id: String) -> String:
	return BGM_DIR + str(BGM_MAP[id]) if BGM_MAP.has(id) else ""


func _start_bgm() -> void:
	var bgm: Array[String] = []
	for s in _sound_list():
		var p := _bgm_path_for(str(s))
		if not p.is_empty():
			bgm.append(p)
	if bgm.is_empty():
		push_warning("WestCoast: area=%d 无 BGM（A9）" % area_id)
	else:
		AudioManager.start_playlist(bgm, BGM_FADE_IN)
	_ambient()


func _ambient() -> void:
	for s in _sound_list():
		if AMB_IDS.has(str(s)):
			var p := BGM_DIR + str(s).to_lower() + ".ogg"
			if FileAccess.file_exists(p):
				EventBus.ambient_play.emit(p, BGM_FADE_IN)
				return
			push_warning("WestCoast: 环境音缺失（A9）→ " + p)


func _on_before_exit() -> void:
	AudioManager.stop_playlist(0.5)
	EventBus.ambient_stop.emit(0.5)


# ── 出口（config movable → Area2D）────────────────────
func _setup_exits() -> void:
	var mov: Variant = _area.get("movable")
	if not (mov is Array):
		return
	var idx := 0
	for row in (mov as Array):
		if row is Dictionary:
			_make_exit_area(row as Dictionary, idx)
		idx += 1


func _make_exit_area(row: Dictionary, idx: int) -> void:
	var rc: Variant = row.get("rect")
	if not (rc is Array) or (rc as Array).size() < 4:
		return
	var r := rc as Array
	if float(r[2]) <= 0.0 or float(r[3]) <= 0.0:
		return
	var area := Area2D.new()
	area.name = "ExitArea_%d" % idx
	area.collision_layer = 0
	area.collision_mask = 1  # 玩家身体层
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(float(r[2]), float(r[3]))
	col.shape = shape
	col.position = Vector2(float(r[0]) + float(r[2]) * 0.5, float(r[1]) + float(r[3]) * 0.5)
	area.add_child(col)
	if not _baking:
		area.body_entered.connect(_on_exit_body_entered.bind(row))
	add_child(area)


func _on_exit_body_entered(body: Node, row: Dictionary) -> void:
	if _transitioning or body != _player_instance:
		return
	var to: Dictionary = row.get("to", {})
	var town := int(to.get("town", -999))
	var tarea := int(to.get("area", -999))
	if town == TOWN_HENDONMYRE:
		_transitioning = true
		_goto_hendonmyre()
	elif town == TOWN_WESTCOAST:
		_transitioning = true
		_goto_area(tarea)
	elif town == -1:
		_show_toast("副本：暂未开放")
	else:
		_show_toast("建设中")


func _goto_hendonmyre() -> void:
	Global.player_spawn_override = _return_spawn()
	var scn := load(HENDON_SCENE) as PackedScene
	if scn == null:
		push_warning("WestCoast: HendonMyre.tscn 缺失 → " + HENDON_SCENE)
		_transitioning = false
		return
	SceneManager.goto(scn.instantiate(), "hendonmyre")


func _return_spawn() -> Vector2:
	for row in _arr(_area, "movable"):
		var to: Dictionary = row.get("to", {})
		if int(to.get("town", -99)) == TOWN_HENDONMYRE and row.has("land"):
			var l: Array = row["land"]
			return Vector2(float(l[0]), float(l[1]))
	return Vector2(-1, -1)


func _goto_area(tarea: int) -> void:
	var path := "res://main/scene/WestCoast/WestCoast%s.tscn" % ("" if tarea == 0 else "_area%d" % tarea)
	var scn := load(path) as PackedScene
	if scn == null:
		push_warning("WestCoast: 目标区 tscn 缺失（A9 不切）→ " + path)
		_transitioning = false
		return
	SceneManager.goto(scn.instantiate(), "westcoast" if tarea == 0 else "westcoast_area%d" % tarea)


func _show_toast(msg: String) -> void:
	if _toast_layer == null:
		_toast_layer = CanvasLayer.new()
		add_child(_toast_layer)
	var lbl := Label.new()
	lbl.text = msg
	lbl.position = Vector2(420, 500)
	lbl.add_theme_color_override("font_color", Color(1, 0.9, 0.5, 1))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	lbl.add_theme_constant_override("outline_size", 4)
	_toast_layer.add_child(lbl)
	var tw := create_tween()
	tw.tween_property(lbl, "modulate:a", 0.0, 1.2).set_delay(0.6)
	tw.tween_callback(lbl.queue_free)


# ── B 烘焙（bake_westcoast_scene.gd）────────────────────
## 离线烘焙入口：工具不 add_child（_ready 不跑）→ 手工读数据 + 建内容 + 出口（不连线）。
func bake_build() -> void:
	_scene_data = ConfigStore.read_dict_optional(SCENE_DATA_PATH)
	_areas_cfg = ConfigStore.read_dict_optional(AREAS_CONFIG_PATH)
	_area = _scene_area()
	_content = _area_entry()
	_resolve_walk_rect()
	_build_content()
	_setup_exits()


## 已烘焙场景运行期补连线：ExitArea_{i} ↔ config areas[id].movable[i]（tscn 存不了 bind 的 dict）。
func _wire_baked_signals() -> void:
	var mov: Variant = _area.get("movable")
	if not (mov is Array):
		return
	var arr := mov as Array
	for i in arr.size():
		var a := get_node_or_null(NodePath("ExitArea_%d" % i)) as Area2D
		if a != null and not a.body_entered.is_connected(_on_exit_body_entered):
			a.body_entered.connect(_on_exit_body_entered.bind(arr[i]))
