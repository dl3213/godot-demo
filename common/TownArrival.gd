extends RefCounted
## 城镇步行过门落点：原生双向出口配对 → 门内侧合法区域 → 实际身体包络避门。
## 不改地图、出生配置或角色锚点；无步行门上下文的NPC旅行/初始进入保持原逻辑。

const MARGIN := 10.0
const EPS := 0.1
static var _configs: Dictionary = {}

static func describe(scene: Node) -> Dictionary:
	if scene == null or not scene.scene_file_path.begins_with("res://main/scene/"):
		return {}
	if _configs.is_empty():
		var files := DirAccess.get_files_at("res://config")
		files.sort()
		for file: String in files:
			if file.ends_with("_areas.json"):
				_configs[file.trim_suffix("_areas.json")] = ConfigStore.read_dict("res://config/" + file)
	var package := scene.scene_file_path.get_base_dir().get_file().to_lower()
	var town: Variant = scene.get("town_id")
	var area: Variant = scene.get("area_id")
	if area == null:
		return {}
	for cfg: Dictionary in _configs.values():
		var matches: bool = int(cfg.get("scene_town", -1)) == int(town) if town != null else _configs.get(package,{}) == cfg
		if matches:
			for item: Dictionary in cfg.get("areas", []):
				if int(item.get("id", -1)) == int(area):
					return {"town":int(cfg["scene_town"]), "area":int(area), "data":item}
	return {}

static func _player(scene: Node) -> Node2D:
	if not is_instance_valid(scene):
		return null
	var candidate: Variant = scene.get("_player_instance")
	return candidate as Node2D if is_instance_valid(candidate) else null

static func _rect(values: Array, corners: bool = false) -> Rect2:
	if values.size() != 4:
		return Rect2()
	var pos := Vector2(float(values[0]), float(values[1]))
	var end := Vector2(float(values[2]), float(values[3]))
	return Rect2(pos, end - pos if corners else end)

static func _portal_rect(scene: Node, index: int, row: Dictionary) -> Rect2:
	var player := _player(scene)
	var name := str(scene.call("_exit_name",row,index)) if scene.has_method("_exit_name") else "ExitArea_%d" % index
	var area := scene.get_node_or_null(NodePath(name))
	if player != null and area != null:
		for child: Node in area.get_children():
			if child is CollisionShape2D and child.shape != null:
				var local: Transform2D = (player.get_parent() as Node2D).global_transform.affine_inverse() * child.global_transform
				return local * child.shape.get_rect()
	return _rect(row.get("rect", []))

## body_entered可能仍来自设置出生点前的物理缓存；切场景前必须复核当前几何。
static func is_touching_portal(scene: Node, body: Node, row: Dictionary) -> bool:
	if body != _player(scene):
		return false
	var desc := describe(scene)
	if desc.is_empty():
		return false
	var rows: Array = desc.data.get("movable",[])
	var index := rows.find(row)
	if index < 0:
		return false
	var shape := body.get_node_or_null("BodyShape") as CollisionShape2D
	if shape == null or shape.shape == null:
		return false
	var bounds: Rect2 = (body.get_parent() as Node2D).global_transform.affine_inverse() * shape.global_transform * shape.shape.get_rect()
	return bounds.intersects(_portal_rect(scene,index,row).grow(0.5))

static func capture(source: Node, target: Node) -> Dictionary:
	var src := describe(source)
	var dst := describe(target)
	var player := _player(source)
	if src.is_empty() or dst.is_empty() or player == null:
		return {}
	var body := player.get_node_or_null("BodyShape") as CollisionShape2D
	if body == null or body.shape == null:
		return {}
	var parent := player.get_parent() as Node2D
	var bounds: Rect2 = parent.global_transform.affine_inverse() * body.global_transform * body.shape.get_rect()
	var rows: Array = src.data.get("movable", [])
	var choice := -1
	var best := INF
	for i in rows.size():
		var to: Dictionary = rows[i].get("to", {})
		var matches: bool = int(to.get("town", -1)) == dst.town and int(to.get("area", -1)) == dst.area
		# 公会旧版回城行重复且房间编号过时；实际目标由SharedSeriasRoom保存的来源决定。
		if src.town == 8 and src.area == 1 and target.has_method("_clear_spawn_from_exits"):
			matches = source.has_method("_is_guild_return") and source.call("_is_guild_return",rows[i])
		if not matches:
			continue
		var rect := _portal_rect(source, i, rows[i])
		if not rect.grow(1.0).intersects(bounds):
			continue
		var distance := bounds.get_center().distance_squared_to(rect.get_center())
		if distance < best:
			best = distance
			choice = i
	if choice < 0:
		return {} # 菜单旅行/调试直接切场景，不冒充步行过门。
	var movement: Variant = player.get("playable")
	var facing: bool = movement.facing_right if movement != null else bool(player.get("facing_right"))
	return {"source":src, "target":dst, "rect":_portal_rect(source,choice,rows[choice]),
		"point":bounds.get_center(), "facing_right":facing, "source_room":source.has_method("_clear_spawn_from_exits"),
		"arrival_portal":rows[choice].get("arrival_portal",-1)}

static func _body_envelope(player: Node2D) -> Rect2:
	var body := player.get_node("BodyShape") as CollisionShape2D
	var result: Rect2 = player.global_transform.affine_inverse() * body.global_transform * body.shape.get_rect()
	var painter: Variant = player.get("box_painter")
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	if painter == null or sprite == null or sprite.sprite_frames == null:
		return result
	# 起步/转向后的身体盒也须避门，不能只按落地瞬间的Stay形状卡边。
	for anim: String in ["Stay", "Move", "Dash"]:
		if not sprite.sprite_frames.has_animation(anim):
			continue
		for frame in sprite.sprite_frames.get_frame_count(anim):
			for facing: float in [-1.0, 1.0]:
				for rect: Rect2 in painter.damage_rects(anim, frame, facing):
					result = result.merge(rect)
	return result

static func _subtract(region: Rect2, obstacle: Rect2) -> Array[Rect2]:
	var cut := region.intersection(obstacle)
	if not cut.has_area():
		return [region]
	var parts: Array[Rect2] = [
		Rect2(region.position, Vector2(cut.position.x-region.position.x, region.size.y)),
		Rect2(Vector2(cut.end.x,region.position.y), Vector2(region.end.x-cut.end.x, region.size.y)),
		Rect2(Vector2(cut.position.x,region.position.y), Vector2(cut.size.x, cut.position.y-region.position.y)),
		Rect2(Vector2(cut.position.x,cut.end.y), Vector2(cut.size.x, region.end.y-cut.end.y))]
	var out: Array[Rect2] = []
	for part: Rect2 in parts:
		if part.size.x > EPS*2 and part.size.y > EPS*2:
			out.append(part)
	return out

## 纯几何求解：只在目标门前/后半平面、原生走带与所有出口的差集中找最近落点。
static func solve(data: Dictionary, gate: Rect2, body: Rect2, obstacles: Array[Rect2], lateral: float = 0.5, side: String = "") -> Dictionary:
	var walks: Array[Rect2] = []
	for values: Array in data.get("walk_rects", []):
		walks.append(_rect(values, true))
	if walks.is_empty():
		return {}
	var anchor := gate.get_center()
	var vertical := gate.size.x >= gate.size.y
	if vertical:
		anchor.x = gate.position.x + gate.size.x * lateral
	else:
		anchor.y = gate.position.y + gate.size.y * lateral
	anchor -= body.get_center()
	var directions: Array[Vector2] = []
	directions.assign([Vector2.DOWN, Vector2.UP] if vertical else [Vector2.RIGHT, Vector2.LEFT])
	if not gate.has_area():
		directions.assign([Vector2.ZERO])
	var explicit: Dictionary = {"left":Vector2.LEFT,"right":Vector2.RIGHT,"front":Vector2.DOWN,"back":Vector2.UP,"up":Vector2.UP,"down":Vector2.DOWN}
	if explicit.has(side):
		directions.assign([explicit[side]])
	var forbidden: Array[Rect2] = []
	for obstacle: Rect2 in obstacles:
		forbidden.append(Rect2(obstacle.position - body.end - Vector2.ONE*MARGIN, obstacle.size + body.size + Vector2.ONE*MARGIN*2))
	var answer := {}
	var best := INF
	for direction: Vector2 in directions:
		for walk: Rect2 in walks:
			var low := walk.position + Vector2.ONE*EPS
			var high := walk.end - Vector2.ONE*EPS
			if direction.x > 0: low.x = maxf(low.x,gate.end.x-body.position.x+MARGIN)
			if direction.x < 0: high.x = minf(high.x,gate.position.x-body.end.x-MARGIN)
			if direction.y > 0: low.y = maxf(low.y,gate.end.y-body.position.y+MARGIN)
			if direction.y < 0: high.y = minf(high.y,gate.position.y-body.end.y-MARGIN)
			if high.x <= low.x or high.y <= low.y:
				continue
			var regions: Array[Rect2] = [Rect2(low,high-low)]
			for obstacle: Rect2 in forbidden:
				var next: Array[Rect2] = []
				for region: Rect2 in regions:
					next.append_array(_subtract(region,obstacle))
				regions = next
			for region: Rect2 in regions:
				var point := anchor.clamp(region.position+Vector2.ONE*EPS,region.end-Vector2.ONE*EPS)
				var distance := point.distance_squared_to(anchor)
				if distance < best:
					best = distance
					answer = {"position":point,"direction":direction}
	return answer

static func apply(scene: Node, context: Dictionary) -> void:
	if context.is_empty():
		_clear_unsafe_spawn(scene)
		return
	var player := _player(scene)
	if player == null:
		return
	var dst: Dictionary = context.target
	var src: Dictionary = context.source
	var rows: Array = dst.data.get("movable", [])
	var obstacles: Array[Rect2] = []
	var candidates: Array[int] = []
	for i in rows.size():
		obstacles.append(_portal_rect(scene,i,rows[i]))
		var to: Dictionary = rows[i].get("to", {})
		var matches: bool = int(to.get("town",-1)) == src.town and int(to.get("area",-1)) == src.area
		if dst.town == 8 and dst.area == 1 and src.town != 8 and context.get("source_room",false):
			matches = scene.has_method("_is_guild_return") and scene.call("_is_guild_return",rows[i])
		if matches:
			var duplicate := false
			for existing: int in candidates:
				if obstacles[existing].is_equal_approx(obstacles[i]):
					duplicate = true
			if not duplicate:
				candidates.append(i)
	# 历史工程单向出口必须显式指向目标门，不能按大区名猜另一扇门或退回固定出生点。
	var explicit_portal := int(context.get("arrival_portal",-1))
	if candidates.is_empty() and explicit_portal >= 0 and explicit_portal < rows.size():
		candidates.append(explicit_portal)
	if candidates.size() != 1:
		push_warning("TownArrival: 对应回程门不唯一 %s/%s→%s/%s（%s），保留显式落点" % [src.town,src.area,dst.town,dst.area,candidates.size()])
		return
	var index := candidates[0]
	var rect := obstacles[index]
	var source_rect: Rect2 = context.rect
	var source_point: Vector2 = context.point
	var lateral := (source_point.x-source_rect.position.x)/source_rect.size.x if rect.size.x >= rect.size.y else (source_point.y-source_rect.position.y)/source_rect.size.y
	var area := scene.get_node_or_null("ExitArea_%d" % index)
	var side := str(area.get_meta("arrival_side",rows[index].get("arrival_side",""))) if area != null else str(rows[index].get("arrival_side",""))
	var result := solve(dst.data,rect,_body_envelope(player),obstacles,clampf(lateral,0.0,1.0),side)
	if result.is_empty():
		push_error("TownArrival: 对应门前没有安全合法落点 %s/%s" % [dst.town,dst.area])
		return
	player.position = result.position
	var direction: Vector2 = result.direction
	var facing: bool = context.facing_right if context.facing_right != null else true
	if direction.x != 0:
		facing = direction.x > 0
	player.set("facing_right",facing)
	var playable: Variant = player.get("playable")
	if playable != null:
		playable.facing_right = facing
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	if sprite != null:
		sprite.flip_h = not facing
		player.call("_on_animated_frame_changed")
	if scene.has_method("_reset_walk_position"):
		scene.call("_reset_walk_position")
	scene.set_meta("town_arrival",{"from_town":src.town,"from_area":src.area,"portal":index,"position":player.position,"direction":direction})
	var camera := scene.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.position.x = player.position.x
		if scene.has_method("_update_camera_position"):
			scene.call("_update_camera_position")
		camera.reset_smoothing()
		camera.force_update_scroll()


## 经SceneManager的初次进入/显式NPC落点也不能出生即碰门；已有安全落点保持不变。
static func _clear_unsafe_spawn(scene: Node) -> void:
	var desc := describe(scene)
	var player := _player(scene)
	if desc.is_empty() or player == null:
		return
	var body := _body_envelope(player)
	var placed := Rect2(player.position+body.position,body.size)
	var obstacles: Array[Rect2] = []
	var unsafe := false
	var rows: Array = desc.data.get("movable",[])
	for i in rows.size():
		var obstacle := _portal_rect(scene,i,rows[i])
		obstacles.append(obstacle)
		unsafe = unsafe or placed.intersects(obstacle.grow(8.0))
	if not unsafe:
		return
	var result := solve(desc.data,Rect2(player.position+body.get_center(),Vector2.ZERO),body,obstacles)
	if result.is_empty():
		push_error("TownArrival: 初始出生点没有可用安全位置")
		return
	player.position = result.position
	if scene.has_method("_reset_walk_position"):
		scene.call("_reset_walk_position")
