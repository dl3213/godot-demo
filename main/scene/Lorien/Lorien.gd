extends Node2D
## 洛兰副本（PVF dungeon/act1/lorien.dgn + map/lorien/*.map 复刻）
## 迷宫: 2×3 格网（greed 门位掩码），多路径非直线；start 区随机出生，boss 区随机一格为真 boss
## 房间数据: config/dungeon_lorien.json（16 房布局池 + maze 网格，由 .tmp/extract_lorien_json.py 生成）
## 门: pathgate pos 4 门坐标（左/右/上/下），开门由格 doors 决定；走门换格
## 房间状态: 清空标记保留（回访不刷怪）；真 boss 格清空 → 通关
## 玩家受击链在副本侧运行时补全（"player" 组 + 碰撞形状 + HurtBox，不改角色 tscn/基类）

const DUNGEON_JSON := "res://config/dungeon_lorien.json"
const GROUND_TOP := 360.0
const FEET_MIN := 380.0
const FEET_MAX := 520.0
## 玩家 body 中心带（鬼剑 106 体型半高，feet = origin+53）
const PLAYER_Y_MIN := 327.0
const PLAYER_Y_MAX := 467.0
## 上下门触发带（贴近格顶/格底）与 x 吸附半径
const GATE_UP_Y := 345.0
const GATE_DOWN_Y := 455.0
const GATE_X_SNAP := 80.0

const GOBLIN_SCENE := preload("res://main/enemy/Goblin/Goblin.tscn")
const THROWER_SCENE := preload("res://main/enemy/Goblin/GoblinThrower.tscn")
const ELVENGARD_SCENE := preload("res://main/scene/Elvengard/Elvengard.tscn")
const ASSET_DIR := "res://main/scene/Lorien/assets/map/"
const GATE_TEX := Vector2(145, 252)

@onready var _ground: Node2D = $Ground
@onready var _decor_back: Node2D = $DecorBack
@onready var _decor: Node2D = $Decor
@onready var _room_root: Node2D = $RoomRoot
@onready var _player_container: Node2D = $PlayerContainer
@onready var _decor_front: Node2D = $DecorFront
@onready var _camera: Camera2D = $Camera2D
@onready var _clear_panel: Control = $HUD/ClearPanel

var _data: Dictionary = {}
var _cells: Dictionary = {}  # Vector2i -> 格定义（doors/zone）
var _cell_rooms: Dictionary = {}  # Vector2i -> 房间文件 key
var _cleared: Dictionary = {}  # Vector2i -> 该格怪已清空
var _boss_cell := Vector2i(-99, -99)  # 真 boss 格（含投掷哥布林）
var _cur := Vector2i.ZERO
var _player: Node = null
var _alive := 0
var _cur_has_boss := false
var _transitioning := false


func _ready() -> void:
	log.info("Lorien._ready: 洛兰副本启动")
	EventBus.bgm_stop.emit(0.5)
	_data = CharacterConfig.parse_json_file(DUNGEON_JSON)
	if _data.is_empty():
		push_error("Lorien: 副本数据缺失 " + DUNGEON_JSON)
		return
	_camera.make_current()
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_bottom = 600
	_build_maze()
	_spawn_player()
	# 出生：start 区随机格（含死路格——原版洛兰有时出生在右侧小房）
	var starts := _cells_of_zone("start")
	_cur = starts[randi() % starts.size()]
	log.info("Lorien: 出生格 (%d,%d) 真boss格 (%d,%d)" % [_cur.x, _cur.y, _boss_cell.x, _boss_cell.y])
	_build_cell(_cur)
	_player.position = Vector2(90.0, 347.0)
	$HUD/ClearPanel/Panel/VBox/ReturnBtn.pressed.connect(_return_town)
	# HUD 绑定延迟一帧（root 正在装载本场景，直接挂会 add_child failed——与 Elvengard 同因）
	_bind_hud.call_deferred()


func _bind_hud() -> void:
	if is_instance_valid(_player):
		GameHUD.ensure_bound(_player)


## 迷宫初始化：格网注册 + 房间文件分配（start→s池、normal→数字池、boss 区 1 真+余 bn）
func _build_maze() -> void:
	var maze: Dictionary = _data["maze"]
	for c: Dictionary in maze["grid"]:
		_cells[Vector2i(int(c["x"]), int(c["y"]))] = c
	var pool: Dictionary = _data["room_pool"]
	var used := {}
	for zone: String in ["start", "normal"]:
		var keys: Array = (pool[zone] as Array).duplicate()
		keys.shuffle()
		var i := 0
		for cell in _cells_of_zone(zone):
			var k: String = keys[i % keys.size()]
			_cell_rooms[cell] = k
			used[k] = true
			i += 1
	# boss 区：随机 1 格真 boss（b 池），其余 bn 池（不足用普通池补）
	var boss_cells := _cells_of_zone("boss")
	boss_cells.shuffle()
	var boss_keys: Array = (pool["boss"] as Array).duplicate()
	boss_keys.shuffle()
	var minor_keys: Array = (pool.get("boss_minor", []) as Array).duplicate()
	minor_keys.shuffle()
	var normal_keys: Array = (pool["normal"] as Array).duplicate()
	normal_keys.shuffle()
	for j in boss_cells.size():
		if j == 0:
			_cell_rooms[boss_cells[j]] = boss_keys[0]
			_boss_cell = boss_cells[j]
		else:
			var src: Array = minor_keys if not minor_keys.is_empty() else normal_keys
			_cell_rooms[boss_cells[j]] = src[j % src.size()]
	log.info("Lorien: 迷宫分配 %s" % [str(_cell_rooms)])


func _cells_of_zone(zone: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for key: Vector2i in _cells:
		if str(_cells[key]["zone"]) == zone:
			out.append(key)
	out.shuffle()
	return out


func _room() -> Dictionary:
	return _data["rooms"][str(_cell_rooms[_cur])]


func _cell() -> Dictionary:
	return _cells[_cur]


func _spawn_player() -> void:
	_player = PlayerFactory.spawn_player(PlayerFactory.current_cid(), _player_container, Vector2(90.0, 347.0), false)
	if _player == null:
		push_error("Lorien: 玩家生成失败")
		return
	_patch_player()


## 玩家受击链运行时补全（副本专用，不改角色 tscn/基类）：
## ① "player" 组（AI 索敌约定）② 碰撞形状（此前玩家无形状=一切 Area2D 永不感知）
## ③ HurtBox（敌人攻击层 8 → 玩家受击层 32）→ _on_damage_received（受击打断）
func _patch_player() -> void:
	_player.add_to_group("player")
	var body_cs := CollisionShape2D.new()
	var body_shape := RectangleShape2D.new()
	body_shape.size = Vector2(30, 100)
	body_cs.shape = body_shape
	_player.add_child(body_cs)
	var hurt := HurtBox.new()
	hurt.name = "DungeonHurtBox"
	hurt.collision_layer = 32
	hurt.collision_mask = 8
	var hurt_cs := CollisionShape2D.new()
	var hurt_shape := RectangleShape2D.new()
	hurt_shape.size = Vector2(26, 80)
	hurt_cs.shape = hurt_shape
	hurt.add_child(hurt_cs)
	hurt.damage_received.connect(_player._on_damage_received)
	_player.add_child(hurt)


func _process(_delta: float) -> void:
	if not is_instance_valid(_player) or _transitioning:
		return
	var room: Dictionary = _room()
	var w: float = float(room.get("width", 1600.0))
	# 行走带（body 中心）与横向边界
	_player.position = _player.position.clamp(Vector2(20.0, PLAYER_Y_MIN), Vector2(w - 20.0, PLAYER_Y_MAX))
	# 相机水平跟随（limit 自动裁剪）
	_camera.position.x = _player.position.x
	# 四向门判定
	var gates: Dictionary = room["gates"]
	var doors: Dictionary = _cell()["doors"]
	var p: Vector2 = _player.position
	if bool(doors.get("right", false)) and p.x > float(gates["right"][0]) - 40.0:
		_goto_cell(Vector2i(1, 0))
	elif bool(doors.get("left", false)) and p.x < float(gates["left"][0]) + 40.0:
		_goto_cell(Vector2i(-1, 0))
	elif bool(doors.get("up", false)) and p.y < GATE_UP_Y and absf(p.x - float(gates["up"][0])) < GATE_X_SNAP:
		_goto_cell(Vector2i(0, -1))
	elif bool(doors.get("down", false)) and p.y > GATE_DOWN_Y and absf(p.x - float(gates["down"][0])) < GATE_X_SNAP:
		_goto_cell(Vector2i(0, 1))


## 走门换格：进入位置 = 反向门内（缺门则房间左缘）
func _goto_cell(dir: Vector2i) -> void:
	_transitioning = true
	var next := _cur + dir
	if not _cells.has(next):
		_transitioning = false
		return
	_cur = next
	_build_cell(_cur)
	var gates: Dictionary = _room()["gates"]
	var doors: Dictionary = _cell()["doors"]
	var pos: Vector2
	if dir.x > 0:
		pos = Vector2(float(gates["left"][0]) + 70.0, 347.0) if bool(doors.get("left", false)) else Vector2(90.0, 347.0)
	elif dir.x < 0:
		pos = Vector2(float(gates["right"][0]) - 70.0, 347.0) if bool(doors.get("right", false)) else Vector2(90.0, 347.0)
	elif dir.y > 0:
		pos = Vector2(float(gates["up"][0]), 350.0)
	else:
		pos = Vector2(float(gates["down"][0]), 440.0)
	_player.position = pos
	log.info("Lorien: 进入格 (%d,%d) [%s]" % [_cur.x, _cur.y, str(_cell_rooms[_cur])])
	_transitioning = false


func _build_cell(cell_key: Vector2i) -> void:
	for container: Node in [_ground, _decor_back, _decor, _room_root, _decor_front]:
		for c in container.get_children():
			c.queue_free()
	var cell: Dictionary = _cells[cell_key]
	var room: Dictionary = _data["rooms"][str(_cell_rooms[cell_key])]
	var w: float = float(room.get("width", 1600.0))
	_camera.limit_right = int(w)
	# 地板：tile00 整图（上 278px 透明头），草地表面落在 y=360，X×1.4（70宽屏拉伸）
	var floor_sprite := Sprite2D.new()
	floor_sprite.texture = load(ASSET_DIR + "tile00.png")
	floor_sprite.centered = false
	floor_sprite.scale = Vector2(1.4, 1.0)
	floor_sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	floor_sprite.region_enabled = true
	floor_sprite.region_rect = Rect2(0, 0, w / 1.4 + 16, 520)
	floor_sprite.position = Vector2(0, GROUND_TOP - 278)
	_ground.add_child(floor_sprite)
	# 装饰：PVF [animation] 原文（左上 = pos + IMAGE_POS），分层
	var ani_defs: Dictionary = _data["ani_defs"]
	for d: Array in room.get("decor", []):
		var def: Array = ani_defs.get(str(d[0]), [])
		if def.is_empty():
			continue
		var spr := Sprite2D.new()
		spr.texture = load(ASSET_DIR + str(def[0]))
		spr.centered = false
		spr.position = Vector2(float(d[2]) + float(def[1]), float(d[3]) + float(def[2]))
		match str(d[1]):
			"bottom":
				_decor_back.add_child(spr)
			"close":
				_decor_front.add_child(spr)
			_:
				_decor.add_child(spr)  # closeback / normal
	# [passive object] 前景大树（全部房间同款）
	for o: Dictionary in _data.get("object_defs", []):
		if float(o["x"]) > w:
			continue
		var spr := Sprite2D.new()
		spr.texture = load(ASSET_DIR + str(o["tex"]))
		spr.centered = false
		spr.position = Vector2(float(o["x"]) - spr.texture.get_width() * 0.5, float(o["y"]) - spr.texture.get_height())
		_decor_front.add_child(spr)
	# 石拱门：按格 doors 渲染（四向），pos 为门中心 x / 门点 y
	var gates: Dictionary = room["gates"]
	var doors: Dictionary = cell["doors"]
	for dir_name: String in ["left", "right", "up", "down"]:
		if bool(doors.get(dir_name, false)):
			var g: Array = gates[dir_name]
			_spawn_gate(Vector2(float(g[0]), float(g[1])))
	# 怪物（id → 类型：1=goblin 2=thrower；JSON 数字解析为 float，str(2.0)="2.0" 必须 int() 归一）
	_alive = 0
	_cur_has_boss = false
	if not _cleared.get(cell_key, false):
		var types: Dictionary = _data.get("monster_types", {})
		for m: Dictionary in room.get("monsters", []):
			var is_thrower := str(types.get(str(int(m["id"])), "goblin")) == "thrower"
			var scene: PackedScene = THROWER_SCENE if is_thrower else GOBLIN_SCENE
			var enemy: BaseEnemy = scene.instantiate()
			enemy.position = Vector2(float(m.get("x", 400.0)), randf_range(FEET_MIN, FEET_MAX))
			enemy.died.connect(_on_enemy_died)
			_room_root.add_child(enemy)
			_alive += 1
			if is_thrower:
				_cur_has_boss = true
	log.info("Lorien: 格 (%d,%d) [%s] 怪物 %d" % [cell_key.x, cell_key.y, str(_cell_rooms[cell_key]), _alive])


## pathgate 石拱门：sidegate(拱框) + sidedoor(门扇) + sidelight(光效 2 帧闪烁)，pos 为门中心 x / 门点 y
func _spawn_gate(gate: Vector2) -> void:
	var left := gate.x - GATE_TEX.x * 0.5
	var top := gate.y - GATE_TEX.y * 0.5
	var gate_spr := Sprite2D.new()
	gate_spr.texture = load(ASSET_DIR + "gate_side.png")
	gate_spr.centered = false
	gate_spr.position = Vector2(left, top)
	_decor_front.add_child(gate_spr)
	var door_spr := Sprite2D.new()
	door_spr.texture = load(ASSET_DIR + "gate_door.png")
	door_spr.centered = false
	door_spr.position = Vector2(left, top)
	_decor_front.add_child(door_spr)
	var light := AnimatedSprite2D.new()
	var frames := SpriteFrames.new()
	frames.add_animation("blink")
	frames.set_animation_speed("blink", 3.0)
	frames.add_frame("blink", load(ASSET_DIR + "gate_light_0.png"))
	frames.add_frame("blink", load(ASSET_DIR + "gate_light_1.png"))
	light.sprite_frames = frames
	light.animation = "blink"
	light.play()
	light.position = gate
	_decor_front.add_child(light)


func _on_enemy_died() -> void:
	_alive -= 1
	if _alive > 0:
		return
	# 本格清空：留痕（回访不刷怪）；真 boss 格 → 通关
	_cleared[_cur] = true
	if _cur == _boss_cell:
		_on_cleared()


func _on_cleared() -> void:
	_clear_panel.visible = true


func _return_town() -> void:
	_clear_panel.visible = false
	# 出生点：副本门触发区西侧（防回城即重触发）
	Global.player_spawn_override = Vector2(2260.0, 328.0)
	SceneManager.goto(ELVENGARD_SCENE.instantiate(), "elvengard_return")
