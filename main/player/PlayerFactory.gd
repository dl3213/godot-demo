class_name PlayerFactory
extends RefCounted
const KYO := "kof97_kyo"
const IORI := "kof97_iori"
const THE_SON := "the_son"
const YASUO := "yasuo"
const YasuoArt := preload("res://main/player/Yasuo/YasuoArt.gd")
const SON_WEAPONS: Array[StringName] = [&"bodyguard", &"dirty_hands", &"bloodline"]
const ROSTER := "res://main/scene/CharacterSelectScene/selectable_characters.json"
const KOF_IDS := {
	KYO: 0, IORI: 27, "kof97_leona": 9, "kof97_athena": 12, "kof97_mai": 16,
	"kof97_shermie": 22, "kof97_orochi_iori": 28, "kof97_orochi_leona": 29, "kof97_orochi": 30,
}
const KOF_PROFILE := "res://main/player/Kof97/characters/%s.json"
const KofAssets := preload("res://main/player/Kof97/Kof97Assets.gd")
## 玩家实例工厂（组合工具，2026-09-02 抽取）：
## 收敛 Elvengard/SeriasRoom 重复的"cid→角色映射 + 实例化 + stats 补全 + 挂载"逻辑。
## 场景只负责：决定出生点（position）、选择挂载父节点、viewport_clamp 开关。

## 可选本机归档缺失时禁止选入正式流程，保留原存档。
static func world_assets_ready(cid: String) -> bool:
	if cid == YASUO:
		return YasuoArt.ready()
	if cid == THE_SON:
		var entry := _the_son_entry(cid)
		if entry.is_empty():
			return false
		return not _town_animations(entry).is_empty() and _preview_texture(entry.standing_art) != null
	if cid not in KOF_IDS:
		return true
	var data := KofAssets.read_profile(KOF_PROFILE % cid)
	if int(data.get("set_id", -1)) != KOF_IDS[cid] or not data.has_all(["actions", "ground_combo", "skills", "world"]):
		return false
	var assets := KofAssets.new()
	if not assets.select_set(int(data.get("set_id", -1))):
		return false
	var required: Array = data.actions.values() + data.ground_combo + preload("res://main/player/Kof97/Kof97Skills.gd").clip_ids(data.skills)
	for number: Variant in required:
		var act: Dictionary = assets.acts.get(str(int(number)), {})
		if act.is_empty() or not ResourceLoader.exists(assets.directory + str(act.sheet), "Texture2D"):
			push_warning("缺少 %s 角色图集 ACT %03d" % [cid, int(number)])
			return false
	return true


static func _the_son_entry(cid: String) -> Dictionary:
	for entry: Dictionary in ConfigStore.read_dict(ROSTER).get("characters", []):
		if entry.get("id") == cid and entry.has_all(["town_idle", "town_walk", "town_run", "standing_art", "portrait_region"]):
			return entry
	return {}


## 本地素材可能尚未被编辑器导入。选角、城镇换人和首次出生均读同一份 PNG。
static func _preview_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path, "Texture2D"):
		return load(path) as Texture2D
	var image := Image.new()
	if FileAccess.file_exists(path) and image.load(path) == OK:
		return ImageTexture.create_from_image(image)
	push_warning("城镇展示素材缺失或无法读取 %s" % path)
	return null


## 新放入的精灵表可能尚无 .import。加载帧资源前先给原始 PNG 注册临时纹理，
## 由 SpriteFrames 持有引用，帧顺序与帧率始终取自同一份 .tres。
static func _town_idle_frames(path: String) -> SpriteFrames:
	if not ResourceLoader.exists(path, "SpriteFrames"):
		push_warning("缺少城镇待机资源 " + path)
		return null
	var sheets: Array[Texture2D] = []
	for dep: String in ResourceLoader.get_dependencies(path):
		var sheet := dep.rsplit("::", true, 1)[-1]
		if not sheet.ends_with(".png") or ResourceLoader.exists(sheet, "Texture2D"):
			continue
		var texture := _preview_texture(sheet)
		if texture == null:
			return null
		texture.resource_path = sheet
		sheets.append(texture)
	var frames := load(path) as SpriteFrames
	if frames == null or not frames.has_animation(&"base") or frames.get_frame_count(&"base") == 0:
		push_warning("缺少城镇待机底模 " + path)
		return null
	var count := frames.get_frame_count(&"base")
	for clip: StringName in SON_WEAPONS:
		for layer: StringName in [clip, StringName(clip + "_rear")]:
			if not frames.has_animation(layer) or frames.get_frame_count(layer) != count:
				push_warning("城镇装备层与底模帧数不一致 " + layer)
				return null
	return frames


static func _town_animations(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	var idle := _town_idle_frames(entry.town_idle)
	var walk := _town_motion(entry.town_walk)
	var run := _town_motion(entry.town_run)
	if idle == null or walk.is_empty() or run.is_empty():
		return {}
	return {BasePlayerCharacter.State.Stay: {"frames": idle},
		BasePlayerCharacter.State.Move: walk, BasePlayerCharacter.State.Dash: run}


## 走跑只读取共用底模和前后装备层，预览合成图不参与运行。
static func _town_motion(path: String) -> Dictionary:
	var data := ConfigStore.read_dict(path)
	var size: Array = data.get("size", [])
	var anchor: Array = data.get("anchor", [])
	var count := int(data.get("frames", 0))
	var columns := int(data.get("columns", 0))
	var fps := float(data.get("fps", 0))
	var step := float(data.get("preview_pixels_per_frame", 0))
	if size.size() != 2 or anchor.size() != 2 or min(count, columns, fps, step) <= 0:
		push_warning("太子走跑清单无效 " + path)
		return {}
	var cell := Vector2i(int(size[0]), int(size[1]))
	var layers := {&"base": data.get("base", "")}
	for clip: Dictionary in data.get("clips", []):
		var id := StringName(clip.get("id", ""))
		if id in SON_WEAPONS:
			layers[id] = clip.get("front", "")
			layers[StringName(id + "_rear")] = clip.get("rear", "")
	if layers.size() != 1 + 2 * SON_WEAPONS.size():
		push_warning("太子走跑装备层不全 " + path)
		return {}
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	for layer: StringName in layers:
		var sheet := _preview_texture(path.get_base_dir().path_join(layers[layer]))
		if not _add_town_clip(frames, layer, sheet, cell, columns, count, fps):
			push_warning("太子走跑图集缺失或尺寸不符 %s / %s" % [path, layer])
			return {}
	return {"frames": frames, "offset": -Vector2(anchor[0], anchor[1]), "pixels_per_second": step * fps}


static func _add_town_clip(frames: SpriteFrames, clip: StringName, sheet: Texture2D,
		cell: Vector2i, columns: int, count: int, fps: float, durations: Array = []) -> bool:
	if sheet == null or min(cell.x, cell.y, columns, count, fps) <= 0:
		return false
	if sheet.get_width() < cell.x * columns or sheet.get_height() < cell.y * ceili(float(count) / columns):
		return false
	if not durations.is_empty() and durations.size() != count:
		return false
	frames.add_animation(clip)
	frames.set_animation_speed(clip, fps)
	for i in count:
		var frame := AtlasTexture.new()
		frame.atlas = sheet
		frame.region = Rect2i(Vector2i(i % columns, floori(float(i) / columns)) * cell, cell)
		frame.filter_clip = true
		frames.add_frame(clip, frame, 1.0 if durations.is_empty() else float(durations[i]))
	return true


## 太刀 V8 使用逐帧毫秒表，指虎单拳和双枪 V2 使用固定帧率。近战连段另读分段清单。
## 合成图已包含手臂及特效。只播放动作本身，不计预览循环的停顿。
static func town_attack(id: StringName, clip: Dictionary) -> Dictionary:
	var path: String = clip.get("manifest", "")
	var data := ConfigStore.read_dict(path)
	var size: Array = data.get("size", [])
	var anchor: Array = data.get("anchor", [])
	if size.size() != 2 or anchor.size() != 2:
		return {}
	var sheet_path: String = ""
	var count := 0
	var durations: Array = []
	var accents := PackedInt32Array()
	var layers: Array = []
	var fps := float(data.get("fps", 0))
	if data.get("clip", "") == id:
		sheet_path = clip.get("sheet", "")
		count = int(data.get("count", 0))
		durations = data.get("frame_ms", [])
		if durations.size() != count:
			return {}
		fps = 1000.0
	else:
		for entry: Dictionary in data.get("clips", []):
			if entry.get("id") == id:
				sheet_path = entry.get("sheet", "")
				count = int(entry.get("frames", 0))
				accents = PackedInt32Array(entry.get("accent_frames", []))
				layers = entry.get("layers", [])
				break
	if sheet_path.is_empty():
		return {}
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	var cell := Vector2i(int(size[0]), int(size[1]))
	var sheet := _preview_texture(path.get_base_dir().path_join(sheet_path))
	if not _add_town_clip(frames, id, sheet, cell, int(data.get("columns", 0)), count, fps, durations):
		return {}
	frames.set_animation_loop(id, false)
	if clip.has("combo_manifest"):
		return _town_melee_combo(id, clip, frames, cell, anchor)
	if clip.has("reload_frames"):
		if not _add_bloodline_layers(frames, path.get_base_dir(), layers, clip, cell, int(data.columns), count):
			push_warning("太子射击分层或换弹帧序无效 " + path)
			return {}
	return {"frames": frames, "offset": -Vector2(anchor[0], anchor[1]), "accent_frames": accents}


## 工程映射：连续输入沿用连段原时序，停手时切到本段收势。换装仍取各自的单击图集。
static func _town_melee_combo(id: StringName, clip: Dictionary, single: SpriteFrames,
		single_cell: Vector2i, single_anchor: Array) -> Dictionary:
	var path: String = clip.combo_manifest
	var data := ConfigStore.read_dict(path)
	var segments: Array = data.get("segments", [])
	var recoveries: Array = clip.get("combo_recovery", [])
	var count := int(data.get("count", data.get("frames", 0)))
	var durations: Array = data.get("frame_ms", [])
	var fps := float(data.get("fps", 0)) if durations.is_empty() else 1000.0
	var size: Array = data.get("size", [])
	var anchor: Array = data.get("anchor", [])
	if segments.size() < 2 or recoveries.size() != segments.size() - 1 \
			or size.size() != 2 or anchor.size() != 2 or data.get("clip", id) != id:
		return {}
	var cell := Vector2i(int(size[0]), int(size[1]))
	# V8 单刀与四连击留白不同。只给本次创建的单击切片补透明边，脚底在镜像和换装时不跳。
	var pad := Vector2i(int(anchor[0]) - int(single_anchor[0]), int(anchor[1]) - int(single_anchor[1]))
	var extra := cell - single_cell
	if pad.x < 0 or pad.y < 0 or pad.x > extra.x or pad.y > extra.y:
		return {}
	if extra != Vector2i.ZERO:
		for index in single.get_frame_count(id):
			var texture := single.get_frame_texture(id, index) as AtlasTexture
			texture.margin = Rect2(pad, extra)
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	var sheet := _preview_texture(path.get_base_dir().path_join(data.get("sheet", "")))
	if not _add_town_clip(frames, id, sheet, cell, int(data.get("columns", 0)), count, fps, durations):
		return {}
	frames.set_animation_loop(id, false)
	var next := 0
	for i in segments.size():
		var segment: Dictionary = segments[i]
		if int(segment.from) != next or int(segment.to) < next:
			return {}
		next = int(segment.to) + 1
		if i == recoveries.size():
			break
		var recovery: Dictionary = recoveries[i]
		var source := single if recovery.source == "single" else frames
		var track := StringName("recover_%d" % (i + 1))
		frames.add_animation(track)
		frames.set_animation_loop(track, false)
		frames.set_animation_speed(track, source.get_animation_speed(id))
		if recovery.frames.is_empty():
			return {}
		for index: Variant in recovery.frames:
			if int(index) < 0 or int(index) >= source.get_frame_count(id):
				return {}
			frames.add_frame(track, source.get_frame_texture(id, int(index)), source.get_frame_duration(id, int(index)))
	if next != count:
		return {}
	return {"frames": frames, "switch_frames": single, "segments": segments,
		"offset": -Vector2(anchor[0], anchor[1])}


## 工程编排：移动射击和换弹共用 V2 分层切片，换弹只重排双臂及身体，不取闪光。
static func _add_bloodline_layers(frames: SpriteFrames, folder: String, layers: Array,
		clip: Dictionary, cell: Vector2i, columns: int, count: int) -> bool:
	var poses: Array = clip.reload_frames
	var duration := float(clip.get("reload_ms", 0)) / 1000.0
	var sources: Array[StringName] = [&"shot_rear", &"shot_base", &"shot_front", &"shot_effects"]
	if layers.size() < sources.size() or poses.is_empty() or duration <= 0.0:
		return false
	var tracks: Array[StringName] = [&"reload_rear", &"reload", &"reload_front"]
	var fps := frames.get_animation_speed(&"bloodline")
	for i in sources.size():
		var sheet := _preview_texture(folder.path_join(layers[i]))
		if not _add_town_clip(frames, sources[i], sheet, cell, columns, count, fps):
			return false
	for i in tracks.size():
		var track := tracks[i]
		frames.add_animation(track)
		frames.set_animation_loop(track, false)
		frames.set_animation_speed(track, poses.size() / duration)
		for pose: Array in poses:
			if pose.size() != tracks.size() or int(pose[i]) < 0 or int(pose[i]) >= count:
				return false
			frames.add_frame(track, frames.get_frame_texture(sources[i], int(pose[i])))
	return true


static func preview_icon(data: Dictionary) -> Texture2D:
	var region: Array = data.portrait_region
	var portrait := AtlasTexture.new()
	portrait.atlas = _preview_texture(data.standing_art)
	if portrait.atlas == null:
		return null
	portrait.region = Rect2(region[0], region[1], region[2], region[3])
	return portrait


## 当前选中角色 cid（Global.current_character_id；无则默认男鬼剑）。
## ⚠️ autoload 名必须运行时解析，避免 --script 在 autoload 注册前编译失败。
static func current_cid() -> String:
	var cid := ""
	var loop := Engine.get_main_loop()
	if loop:
		var g: Node = loop.root.get_node_or_null("Global")
		if g != null:
			cid = str(g.current_character_id)
	if cid.is_empty():
		cid = "swordman"
	return cid


## 原地替换玩家（2026-10-05，城镇/副本"` 换角色"用）：
## 先完整实例化新角色，成功后才释放 old_player；在**同一父节点 + 同一 position**生成。
## 返回新实例；加载/实例化失败时保留 old_player 并返回 null。
## ⚠️ 不碰场景其余状态（怪/门/相机/格）；调用方负责重绑 HUD/相机等引用。
static func swap_player(old_player: Node, cid: String, viewport_clamp: bool = true) -> Node:
	if old_player == null or not is_instance_valid(old_player):
		push_error("PlayerFactory.swap_player: old_player 无效")
		return null
	var parent: Node = old_player.get_parent()
	if parent == null:
		push_error("PlayerFactory.swap_player: old_player 无父节点")
		return null
	# 取旧角色的**局部**位置（spawn_player 内部按 ci.position 赋值 = 局部坐标）
	var pos: Vector2 = old_player.position
	if parent is Node2D:
		# 转回父局部（父容器通常在原点，此处兜底防偏移）
		pos = (parent as Node2D).to_local(old_player.global_position)
	var new_player := _instantiate_player(cid, pos, viewport_clamp)
	if new_player == null:
		return null
	parent.add_child(new_player)
	if cid in KOF_IDS and not str(new_player.get("error")).is_empty():
		new_player.queue_free()
		return null
	if new_player.has_method("set_active"):
		new_player.set_active(true)
	_remember_spawned_character(new_player, cid)
	# 新角色已成功进入场景树，再移除旧角色，失败时不会丢失当前玩家。
	if old_player.has_method("set_active"):
		old_player.set_active(false)
	old_player.remove_from_group("player")
	old_player.queue_free()
	var tree := parent.get_tree()
	var saves := tree.root.get_node_or_null("SaveManager")
	if saves != null:
		saves.call("remember_character_scene", tree.current_scene, cid)
	return new_player


## cid → {scene, stats} 映射（默认/未知 → 男鬼剑）
static func get_class_paths(cid: String) -> Dictionary:
	if cid in KOF_IDS:
		return {"scene": "res://main/player/Kof97/Kof97Player.tscn", "stats": ""}
	match cid:
		YASUO:
			return {"scene":"res://main/player/Yasuo/Yasuo.tscn","stats":""}
		THE_SON:
			return {"scene": "res://main/player/TheSon/TheSon.tscn", "stats": ""}
		"swordman":
			return {
				"scene": "res://main/player/GhostKnight_male/GhostKnight_male.tscn",
				"stats": "res://main/player/GhostKnight_male/GhostKnight_male_base.tres",
			}
		"f_swordman":
			return {
				"scene": "res://main/player/GhostKnight_female/GhostKnight_female.tscn",
				"stats": "res://main/player/GhostKnight_female/GhostKnight_female_base.tres",
			}
		"f_gunner":
			return {
				"scene": "res://main/player/Gunner_female/Gunner_female.tscn",
				"stats": "res://main/player/Gunner_female/Gunner_female_base.tres",
			}
	return get_class_paths("swordman")


## 实例化当前角色并挂载：load scene → instantiate → stats 补全（缺省才赋）→
## position → viewport_clamp → add_child → set_active(true)。返回实例（失败 null）。
static func spawn_player(cid: String, parent: Node, pos: Vector2, viewport_clamp: bool = true) -> Node:
	var ci := _instantiate_player(cid, pos, viewport_clamp)
	if ci == null:
		return null
	if parent:
		parent.add_child(ci)
	if ci.has_method("set_active"):
		ci.set_active(true)
	_remember_spawned_character(ci, cid)
	return ci


static func _remember_spawned_character(player: Node, cid: String) -> void:
	if not player.is_inside_tree() or (cid not in KOF_IDS and cid not in ["swordman", "f_swordman", "f_gunner", THE_SON, YASUO]):
		return
	var global := player.get_tree().root.get_node_or_null("Global")
	if global != null:
		global.current_character_id = cid


## 只负责构造和配置玩家，不挂场景树；供 spawn_player/swap_player 共用。
static func _instantiate_player(cid: String, pos: Vector2, viewport_clamp: bool) -> Node:
	if cid == YASUO and (not YasuoArt.ready() or YasuoArt.frames() == null):
		push_warning("亚索图集缺失，取消本次换人")
		return null
	var paths := get_class_paths(cid)
	var packed := load(paths.scene) as PackedScene
	if packed == null:
		push_error("PlayerFactory: 加载场景失败 " + paths.scene)
		return null
	var ci := packed.instantiate()
	if ci == null:
		push_error("PlayerFactory: 实例化场景失败 " + paths.scene)
		return null
	if cid in KOF_IDS:
		ci.set("character_id", cid)
		ci.set("profile_path", KOF_PROFILE % cid)
	elif cid == THE_SON:
		var entry := _the_son_entry(cid)
		var animations := _town_animations(entry)
		if animations.is_empty():
			ci.free()
			return null
		ci.call("configure", cid, entry.name, animations)
	if ci.get("stats") == null and not paths.stats.is_empty():
		ci.set("stats", load(paths.stats))
	ci.position = pos
	# 场景级边界 clamp（Elvengard 场景自管边界故关；SeriasRoom 等默认开）
	if viewport_clamp == false:
		ci.set("_use_viewport_clamp", false)
	return ci
