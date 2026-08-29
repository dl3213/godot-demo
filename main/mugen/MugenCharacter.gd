class_name MugenCharacter
extends Node2D
## MUGEN 角色加载器 —— 读 main/player/{角色}/ 全家桶，播放 AIR 动画。
##
## 用法:
##   var char = MugenCharacter.new()
##   add_child(char)
##   char.load_character("Mai Shiranui", Vector2(3.3, 3.3))
##   char.play_action(0)      # 站姿
##
## 坐标语义（MUGEN）:
##   精灵左上角 = 角色原点 + (帧 offset - 精灵 axis)  → 与 Godot 一致（y 向下）
##   localcoord(320×240) 由 base_scale 缩放到游戏分辨率

signal action_changed(action_no: int, action_name: String)
signal frame_changed(frame: int, total: int)

const TICKS_PER_SECOND := 60.0

var character_id := ""
var manifest: Dictionary = {}
var anims: Dictionary = {}
var sprites_index: Array = []
var sprite_map: Dictionary = {}     # "g,i" -> sprites_index 条目
var texture_cache: Dictionary = {}  # "g,i" -> Texture2D

var action_no := -1
var frame_index := 0
var frame_timer := 0.0
var playing := false
var paused := false
var base_scale := Vector2.ONE        # localcoord → 游戏缩放
var show_clsn := true                # 调试: 显示 Clsn 碰撞盒
var current_palette := 1             # 当前异色调色板（P1/P2...，v2 支持）
var move_input := 0.0                # 移动输入（-1 左 / 1 右 / 0 停）
var move_speed := 180.0              # 像素/秒（localcoord 缩放后约 3.33×）

var cns_data: Dictionary = {}        # cns.json（statedefs → anim 映射）
var skills: Dictionary = {}          # skills.json by_command
var _atlas_tex: Texture2D = null
var _atlas_map: Dictionary = {}      # "g,i" -> atlas_manifest 帧条目

var _sprite: Sprite2D


func _ready() -> void:
	_ensure_sprite()


func _ensure_sprite() -> void:
	if _sprite == null:
		# 优先复用场景预置的 Sprite2D 子节点（编辑器可见）；无则代码创建
		_sprite = get_node_or_null("Sprite2D") as Sprite2D
	if _sprite == null:
		_sprite = Sprite2D.new()
		_sprite.centered = false
		add_child(_sprite)
	_sprite.centered = false


## 加载角色。id 与 main/player/{id}/ 目录同名（含空格如 "Mai Shiranui"）。
func load_character(id: String, scale_override: Vector2 = Vector2.ONE) -> bool:
	character_id = id
	base_scale = scale_override
	var dir := "res://main/player/%s" % id
	var manifest_path := "%s/%s.json" % [dir, id]
	if not FileAccess.file_exists(manifest_path):
		push_error("[mugen] 找不到主清单: %s" % manifest_path)
		return false
	manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if manifest.is_empty():
		push_error("[mugen] 主清单解析失败: %s" % manifest_path)
		return false

	# anims.json（动作 → 帧列表）
	var anims_path := "%s/anims.json" % dir
	if FileAccess.file_exists(anims_path):
		anims = JSON.parse_string(FileAccess.get_file_as_string(anims_path))
	# sprites_index.json（精灵元数据）
	var sprites_path := "%s/sprites_index.json" % dir
	if FileAccess.file_exists(sprites_path):
		sprites_index = JSON.parse_string(FileAccess.get_file_as_string(sprites_path))
		for sp: Dictionary in sprites_index:
			sprite_map["%d,%d" % [sp["group"], sp["image"]]] = sp
	# atlas 图集（优先）：1 张纹理替代逐张 PNG（原素材在项目外 kof-asset/）
	var atlas_path := "%s/atlas_manifest.json" % dir
	if FileAccess.file_exists(atlas_path):
		var man: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(atlas_path))
		var files: Array = man.get("atlas_files", [])
		if not files.is_empty():
			_atlas_tex = load("res://main/player/%s/atlas/%s" % [id, files[0]])
		for f: Dictionary in man.get("frames", []):
			_atlas_map["%d,%d" % [f["group"], f["image"]]] = f

	# cns.json（Statedef → anim 映射，用于 play_state）
	var cns_path := "%s/cns.json" % dir
	if FileAccess.file_exists(cns_path):
		cns_data = JSON.parse_string(FileAccess.get_file_as_string(cns_path))
	# skills.json（命令 → 技能触发链）
	var skills_path := "%s/skills.json" % dir
	if FileAccess.file_exists(skills_path):
		skills = JSON.parse_string(FileAccess.get_file_as_string(skills_path)).get("by_command", {})

	# localcoord → 默认缩放建议（游戏视口 1066×644 / 240）
	var lc: Array = manifest.get("localcoord", [320, 240])
	if scale_override == Vector2.ONE:
		base_scale = Vector2(1066.0 / 320.0, 644.0 / 240.0)
	return true


func get_action_names() -> Array:
	## 所有动作号（排序）。
	var keys: Array = []
	for k: String in anims:
		keys.append(int(k))
	keys.sort()
	return keys


func play_action(action: int) -> void:
	if not anims.has(str(action)):
		return
	action_no = action
	frame_index = 0
	frame_timer = 0.0
	playing = true
	_update_sprite()
	action_changed.emit(action_no, anims[str(action_no)].get("name", ""))


func play_name(action_name: String) -> bool:
	## 按语义名播放（如 "Stand"/"WalkF"），找不到返回 false。
	for k: String in anims:
		if anims[k].get("name", "") == action_name:
			play_action(int(k))
			return true
	return false


## 播放 MUGEN 状态号对应动画（查 cns statedefs 的 anim，fallback 状态号）。
func play_state(state_no: int) -> bool:
	var anim_no := state_no
	for sd: Dictionary in cns_data.get("statedefs", []):
		if int(sd.get("id", -1)) == state_no and sd.has("anim"):
			anim_no = int(sd["anim"])
			break
	if not anims.has(str(anim_no)):
		return false
	play_action(anim_no)
	return true


## 查询命令 → 技能（skills.json by_command）。
func get_skills_for_command(command_name: String) -> Array:
	return skills.get(command_name, [])


## 当前帧的 Clsn 盒（相对角色原点，MUGEN 坐标）。
func get_current_clsn() -> Dictionary:
	if action_no < 0 or not anims.has(str(action_no)):
		return {}
	var frames: Array = anims[str(action_no)].get("frames", [])
	if frame_index >= frames.size() or frames.is_empty():
		return {}
	return {
		"clsn1": frames[frame_index].get("clsn1", []),
		"clsn2": frames[frame_index].get("clsn2", []),
	}


func stop() -> void:
	playing = false
	_sprite.texture = null


## 设置移动输入（-1 左 / 1 右 / 0 停）。方向键 → 角色左右移动。
func set_move_input(dir_h: float) -> void:
	move_input = dir_h


func _process(delta: float) -> void:
	# 移动（方向键）
	if move_input != 0.0:
		position.x += move_input * move_speed * delta
	if not playing or paused or action_no < 0:
		return
	var act: Dictionary = anims.get(str(action_no), {})
	var frames: Array = act.get("frames", [])
	if frames.is_empty():
		return
	var fr: Dictionary = frames[frame_index]
	var ticks: int = fr.get("ticks", 1)
	frame_timer += delta
	var dur := float(ticks) / TICKS_PER_SECOND
	if dur <= 0.0:
		dur = 0.05
	if frame_timer < dur:
		return
	frame_timer = 0.0
	frame_index += 1
	if frame_index >= frames.size():
		var loopstart: int = act.get("loopstart", -1)
		if loopstart >= 0:
			frame_index = loopstart
		else:
			frame_index = frames.size() - 1
			playing = false
	_update_sprite()
	frame_changed.emit(frame_index, frames.size())


func _draw() -> void:
	if not show_clsn:
		return
	var clsn := get_current_clsn()
	_draw_clsn_box(clsn.get("clsn1", []), Color(1, 0.2, 0.2, 0.55), 1.5)
	_draw_clsn_box(clsn.get("clsn2", []), Color(0.2, 1, 0.3, 0.55), 1.5)


func _draw_clsn_box(boxes: Array, color: Color, width: float) -> void:
	for box: Array in boxes:
		if box.size() < 4:
			continue
		var rect := Rect2(
			Vector2(box[0], box[1]) * base_scale,
			Vector2(box[2] - box[0], box[3] - box[1]) * base_scale
		)
		draw_rect(rect, color, false, width)


func _update_sprite() -> void:
	_ensure_sprite()
	var act: Dictionary = anims.get(str(action_no), {})
	var frames: Array = act.get("frames", [])
	if frame_index >= frames.size() or frames.is_empty():
		return
	var fr: Dictionary = frames[frame_index]
	var spr_key := "%d,%d" % [fr["sprite"][0], fr["sprite"][1]]
	_sprite.texture = _get_texture(spr_key)
	if _sprite.texture == null:
		return
	var axis := _get_axis(spr_key)
	var offset := Vector2(float(fr["offset"][0]), float(fr["offset"][1]))
	_sprite.position = (offset - axis) * base_scale
	_sprite.scale = base_scale
	var flip: String = str(fr.get("flip", ""))
	_sprite.flip_h = flip.contains("H")
	_sprite.flip_v = flip.contains("V")
	queue_redraw()


func _get_texture(key: String) -> Texture2D:
	var cache_key := "%s|p%d" % [key, current_palette]
	if texture_cache.has(cache_key):
		return texture_cache[cache_key]
	# 优先 atlas 图集（AtlasTexture）
	if _atlas_tex != null and _atlas_map.has(key):
		var f: Dictionary = _atlas_map[key]
		var at := AtlasTexture.new()
		at.atlas = _atlas_tex
		at.region = Rect2(f["x"], f["y"], f["w"], f["h"])
		texture_cache[cache_key] = at
		return at
	var sp: Dictionary = sprite_map.get(key, {})
	if sp.is_empty() or not sp.has("file"):
		return null
	# 异色路径: current_palette > 1 时查 palettes 字段（sprites_p{k}/）
	var rel: String = sp["file"]
	var pals: Dictionary = sp.get("palettes", {})
	if current_palette > 1 and pals.has(str(current_palette)):
		rel = pals[str(current_palette)]
	# file 是分类相对路径；原素材已移出项目（kof-asset/），仅 atlas 未覆盖时回退
	var path := "res://main/player/%s/%s" % [character_id, rel]
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null:
		return null
	var tex := ImageTexture.create_from_image(img)
	texture_cache[cache_key] = tex
	return tex


## 切换异色调色板（1 = P1 默认，2+ = P2/P3...，需导出 --export-palettes）。
func set_palette(n: int) -> void:
	if n < 1:
		n = 1
	current_palette = n
	if action_no >= 0:
		_update_sprite()  # 立即重载当前帧纹理


func _get_axis(key: String) -> Vector2:
	var sp: Dictionary = sprite_map.get(key, {})
	if sp.is_empty():
		return Vector2.ZERO
	return Vector2(float(sp.get("axis_x", 0)), float(sp.get("axis_y", 0)))
