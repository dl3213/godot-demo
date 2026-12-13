extends Node2D
## 86修炼道场：静态可编辑沙包；Esc仅返回来源城镇/结束游戏。
const DATA_PATH := "res://main/scene/HendonMyre/training_room.json"
const TownArrival := preload("res://common/TownArrival.gd")
var _data: Dictionary = {}
var _walks: Array[Rect2] = []
var _player_instance: Node2D
var _foot_offset: Vector2 = Vector2.ZERO
var _last_ground: Vector2
var _transitioning: bool = false
var _swap_window: CanvasLayer
var _music_owned: bool = false
var return_position: Vector2 = Vector2(-1,-1)
var return_facing_right: bool = true
var return_scene_path: String = "res://main/scene/HendonMyre/HendonMyre.tscn"

func _ready() -> void:
	process_priority = 100  # 在玩家移动后收敛本帧地面位置。
	_data = ConfigStore.read_dict(DATA_PATH)
	var ground_y: Array = _data.controller.ground_y
	var floor_band := Rect2(0,float(ground_y[0]),float(_data.map_size[0]),float(ground_y[1])-float(ground_y[0]))
	for values: Array in _data.walk_rects:
		# TIL保留原始通行数据，项目身体中心→脚底的走带再与截图主地板范围求交。
		# 不能把高台附近的原始0格直接当成玩家脚底可站的位置。
		var native := Rect2(Vector2(values[0],values[1]),Vector2(values[2]-values[0],values[3]-values[1]))
		var playable := native.intersection(floor_band)
		if playable.has_area(): _walks.append(playable)
	$Camera2D.make_current()
	$Camera2D.limit_left = 0
	$Camera2D.limit_right = int(_data.map_size[0])
	$Camera2D.limit_top = int(_data.view_y[0])
	$Camera2D.limit_bottom = int(_data.view_y[1])
	_player_instance = PlayerFactory.spawn_player(PlayerFactory.current_cid(),$Actors,Vector2.ZERO,false)
	if _player_instance == null: return
	_player_instance.add_to_group("player")
	_foot_offset = _feet_offset(_player_instance)
	# 出生点与沙包均由静态场景保存；不重建沙包或重置编辑器调整。
	_place_player(_nearest_walk($PlayerSpawn.position))
	$ExitMenu.return_requested.connect(return_town)
	var audio: Node = get_tree().root.get_node("AudioManager")
	var playlist: Array[String] = [str(_data.bgm)]
	audio.call("start_playlist",playlist,0.4)
	_music_owned = true
	_bind_player.call_deferred()

func _bind_player() -> void:
	get_tree().root.get_node("GameHUD").call("ensure_bound",_player_instance)

func _feet_offset(player: Node2D) -> Vector2:
	# 根为身体中心。只转换本场景地面投影，不改三角色根/动画/全局47px合同。
	var sprite: AnimatedSprite2D = player.get("animated_sprite")
	if sprite == null or not sprite.sprite_frames.has_animation("Stay"): return Vector2.ZERO
	var texture: Texture2D = sprite.sprite_frames.get_frame_texture("Stay",0)
	if texture == null: return Vector2.ZERO
	var used: Rect2i = texture.get_image().get_used_rect()
	return Vector2(0,float(used.end.y)-texture.get_height()*0.5)

func _contains(point: Vector2) -> bool:
	for rect: Rect2 in _walks:
		if rect.has_point(point): return true
	return false

func _nearest_walk(point: Vector2) -> Vector2:
	var result := point
	var distance: float = INF
	for rect: Rect2 in _walks:
		var candidate := point.clamp(rect.position+Vector2.ONE*0.1,rect.end-Vector2.ONE*0.1)
		if candidate.distance_squared_to(point) < distance:
			distance = candidate.distance_squared_to(point)
			result = candidate
	return result

func constrain_motion(start: Vector2, target: Vector2) -> Vector2:
	# 小于原生16px格的连续步进，不能越过阻挡格后投影到另一条走带。
	var steps: int = maxi(1,ceili(start.distance_to(target)/8.0))
	var step: Vector2 = (target-start)/steps
	var current := start
	for i in steps:
		var candidate := current+step
		if _contains(candidate):
			current = candidate
		else:
			if _contains(current+Vector2(step.x,0)): current.x += step.x
			if _contains(current+Vector2(0,step.y)): current.y += step.y
	return current

func _place_player(ground: Vector2) -> void:
	_player_instance.position = ground-_foot_offset
	_last_ground = ground
	_update_camera()
	$Camera2D.reset_smoothing()
	$Camera2D.force_update_scroll()

func _process(_delta: float) -> void:
	if not is_instance_valid(_player_instance) or _transitioning: return
	var ground := constrain_motion(_last_ground,_player_instance.position+_foot_offset)
	_player_instance.position = ground-_foot_offset
	_last_ground = ground
	_update_camera()

func _update_camera() -> void:
	$Camera2D.position = Vector2(CombatCamera.follow_x(_player_instance),220)

## 技能选点传入世界坐标的角色根。与行走复用同一个脚底偏移和连续投影。
func constrain_skill_target(start: Vector2, target: Vector2) -> Vector2:
	var ground := constrain_motion($Actors.to_local(start) + _foot_offset, $Actors.to_local(target) + _foot_offset)
	return $Actors.to_global(ground - _foot_offset)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_switch_character"):
		if _swap_window == null:
			_swap_window = preload("res://main/ui/CharacterSwapWindow.tscn").instantiate()
			add_child(_swap_window)
			_swap_window.character_selected.connect(_swap_character)
		_swap_window.open(PlayerFactory.current_cid())
		get_viewport().set_input_as_handled()

func _swap_character(cid: String) -> void:
	var ground := _last_ground
	var fresh: Node2D = PlayerFactory.swap_player(_player_instance,cid,false)
	if fresh == null: return
	get_tree().root.get_node("Global").current_character_id = cid
	_player_instance = fresh
	_player_instance.add_to_group("player")
	_foot_offset = _feet_offset(fresh)
	# 换角后三角色身体包络不同，不能沿用入图角色计算的贴门回程位置。
	return_position = Vector2(-1,-1)
	_place_player(ground)
	_bind_player()

func return_town() -> void:
	if _transitioning: return
	$ExitMenu.close()
	_transitioning = true
	_return_deferred.call_deferred()

func _return_deferred() -> void:
	var town: Node2D = load(return_scene_path).instantiate()
	# 直接预览也从同一入口返回；按实际门形状和走带求解，不回固定出生点。
	if return_position == Vector2(-1,-1):
		var cfg: Dictionary = ConfigStore.read_dict("res://main/scene/HendonMyre/hendonmyre_areas.json")
		var area: Dictionary = cfg.areas[0]
		var gate: Area2D = town.get_node("DungeonGateArea")
		var shape: CollisionShape2D = gate.get_child(0)
		var rect := Rect2(gate.position+shape.position-shape.shape.size*0.5,shape.shape.size)
		var obstacles: Array[Rect2] = [rect]
		for row: Dictionary in area.movable:
			var v: Array = row.rect
			obstacles.append(Rect2(v[0],v[1],v[2],v[3]))
		var solved := TownArrival.solve(area,rect,TownArrival._body_envelope(_player_instance),obstacles,0.5,"down")
		if solved.is_empty():
			town.free()
			_transitioning = false
			push_error("修炼道场：入口前没有安全回程点")
			return
		return_position = solved.position
	get_tree().root.get_node("Global").player_spawn_override = return_position
	get_tree().root.get_node("SceneManager").call("goto",town,"hendonmyre")
	var player: Node = town.get("_player_instance")
	if player != null:
		player.facing_right = return_facing_right
		player.playable.facing_right = return_facing_right
		player.animated_sprite.flip_h = not return_facing_right
		player.call("_on_animated_frame_changed")

func _exit_tree() -> void:
	# 只清本图持有的BGM；不能覆盖新场景已经接棒的曲目。
	var audio: Node = get_tree().root.get_node_or_null("AudioManager")
	if _music_owned and audio != null:
		var bgm: AudioStreamPlayer2D = audio.get("bgm_player")
		if bgm != null and bgm.stream != null and bgm.stream.resource_path == str(_data.get("bgm","")):
			audio.call("stop_playlist")
