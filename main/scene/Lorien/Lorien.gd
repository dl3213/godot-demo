extends Node2D
## 洛兰副本（PVF dungeon/act1/lorien.dgn + map/lorien/*.map 复刻）
## 迷宫: 2×3 格网（greed 门位掩码），多路径非直线；start 区随机出生，boss 区随机一格为真 boss
## 房间数据: config/dungeon_lorien.json（16 房布局池 + maze 网格，由 .tmp/extract_lorien_json.py 生成）
## 门: 左右门=贴房间边缘传送（走过拱门到房间尽头，DNF 语义）；上下门=走带顶/底 + x 吸附拱门；
##     仅静态房（编辑器摆好的场景）可进入，未静态化格走门拒传
## 房间状态: 清空标记保留（回访不刷怪）；真 boss 格清空 → 通关
## 玩家受击链在副本侧运行时补全（"player" 组 + 碰撞形状 + HurtBox，不改角色 tscn/基类）

const DUNGEON_JSON := "res://config/dungeon_lorien.json"
## 副本 BGM（audio.xml MUSIC 映射，客户端散文件）：普通房=M_FOREST_01_NEW（16 房 [sound] 段）、boss 房=M_FOREST_02（b1/b2/b3）；单曲列表经 start_playlist 轮播=循环
const BGM_LIST: Array[String] = ["res://main/scene/Lorien/assets/bgm/forest01_new.ogg"]
const BGM_BOSS_LIST: Array[String] = ["res://main/scene/Lorien/assets/bgm/forest02.ogg"]
const FEET_MIN := 380.0
const FEET_MAX := 520.0
## 玩家可走带 = 完整地板范围（草冠沿 y=295 ~ 画面底 600；body 中心，feet = origin+53）
const PLAYER_Y_MIN := 242.0
const PLAYER_Y_MAX := 547.0
## 上下门触发带（贴近格顶/格底）与 x 吸附半径
const GATE_UP_Y := 345.0
const GATE_DOWN_Y := 455.0
const GATE_X_SNAP := 80.0

const GOBLIN_SCENE := preload("res://main/enemy/Goblin/Goblin.tscn")
const THROWER_SCENE := preload("res://main/enemy/Goblin/GoblinThrower.tscn")
const ELVENGARD_SCENE := preload("res://main/scene/Elvengard/Elvengard.tscn")
const MINIMAP_HUD := preload("res://main/scene/Lorien/MinimapHUD.gd")
## 静态房间表（房间文件 key → tscn 节点名；编辑器摆好的固定房间，所见即所得）
## 仅静态房可进入；未列入映射的格走门不传送（待后续房间静态化后补充映射）
const STATIC_ROOM_NODES := {"s0": "Room_0_0", "s2": "Room_1_0", "8": "Room_0_1", "bn10": "Room_0_2", "b3": "Room_1_1"}
# 同一房 key 复用于多格时的格级节点覆盖（b3 布局同时用于 (1,1) 普通房与 (1,2) 真 boss 房，门配置不同）
const CELL_ROOM_OVERRIDE := {Vector2i(1, 2): "Room_1_2"}

@onready var _room_root: Node2D = $RoomRoot
@onready var _player_container: Node2D = $PlayerContainer
@onready var _rooms_root: Node2D = $Rooms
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
var _minimap: Control = null
var _cur_bgm_is_boss := false  # 当前 BGM 段：boss 房=M_FOREST_02，其余=M_FOREST_01_NEW（.map [sound] 段驱动）


func _ready() -> void:
	log.info("Lorien._ready: 洛兰副本启动")
	# 副本 BGM：PVF [music] M_FOREST_01_NEW → audio.xml FILE="music\forest01_new.ogg"（客户端散文件，不打包 NPK）；单曲列表=轮播循环。boss 曲待 pvfUtility 确认 dgn [music] 后追加
	AudioManager.start_playlist(BGM_LIST, 1.5)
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
	# 出生：固定入口格 (0,0)；start 池随机的是该格房文件变体（s0 静态绑定兜底）
	_cur = Vector2i(0, 0)
	log.info("Lorien: 出生格 (%d,%d) 真boss格 (%d,%d)" % [_cur.x, _cur.y, _boss_cell.x, _boss_cell.y])
	_build_cell(_cur)
	_player.position = Vector2(90.0, 347.0)
	$HUD/ClearPanel/Panel/VBox/ReturnBtn.pressed.connect(_return_town)
	# 右上角小地图（贴边：名称条右缘/顶缘贴屏幕，地图区右对齐名称条右端）
	_minimap = MINIMAP_HUD.new()
	_minimap.position = Vector2(1119.0 - 202.0, 0.0)
	$HUD.add_child(_minimap)
	_minimap.setup(_data["maze"], _boss_cell, str(_data.get("name", "")))
	_minimap.set_player_cell(_cur)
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
		keys.erase("s0")  # s0 为静态固定房
		keys.erase("8")  # 8 已被 (0,1) 静态绑定，防重复分配
		var i := 0
		for cell in _cells_of_zone(zone):
			if cell == Vector2i(0, 0):
				_cell_rooms[cell] = "s0"  # Room_0_0 静态绑定
				continue
			if cell == Vector2i(1, 0):
				_cell_rooms[cell] = "s2"  # Room_1_0 静态绑定
				used["s2"] = true
				continue
			if cell == Vector2i(0, 1):
				_cell_rooms[cell] = "8"  # Room_0_1 静态绑定
				used["8"] = true
				continue
			if cell == Vector2i(1, 1):
				_cell_rooms[cell] = "b3"  # Room_1_1 静态绑定（b3 虽在 boss 池，此处作 normal 房）
				used["b3"] = true
				continue
			var k: String = keys[i % keys.size()]
			_cell_rooms[cell] = k
			used[k] = true
			i += 1
	# boss 区：全静态绑定——(0,2)=bn10 小 boss 房、(1,2)=b3 真 boss 房（用户截图 boss=b3 布局）
	_cell_rooms[Vector2i(0, 2)] = "bn10"
	_cell_rooms[Vector2i(1, 2)] = "b3"
	_boss_cell = Vector2i(1, 2)
	# 静态房绑定：Room_0_0 = s0（编辑器所见即所得，覆盖池分配）
	_cell_rooms[Vector2i(0, 0)] = "s0"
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
	var gates: Dictionary = room["gates"]
	var doors: Dictionary = _cell()["doors"]
	var p: Vector2 = _player.position
	# 四向门判定：左右门=贴房间边传送（走过拱门到房间尽头，DNF 语义）；上下门=走带顶/底 + x 吸附拱门
	if bool(doors.get("right", false)) and p.x > w - 40.0:
		_goto_cell(Vector2i(1, 0))
	elif bool(doors.get("left", false)) and p.x < 40.0:
		_goto_cell(Vector2i(-1, 0))
	elif bool(doors.get("up", false)) and p.y < GATE_UP_Y and absf(p.x - float(gates["up"][0])) < GATE_X_SNAP:
		_goto_cell(Vector2i(0, -1))
	elif bool(doors.get("down", false)) and p.y > GATE_DOWN_Y and absf(p.x - float(gates["down"][0])) < GATE_X_SNAP:
		_goto_cell(Vector2i(0, 1))


## 格→静态房节点名：同房 key 复用走格级覆盖（CELL_ROOM_OVERRIDE），空串=未静态化
func _static_room_node(cell: Vector2i) -> String:
	var overridden: String = CELL_ROOM_OVERRIDE.get(cell, "")
	if overridden != "":
		return overridden
	return STATIC_ROOM_NODES.get(str(_cell_rooms.get(cell, "")), "")


## 走门换格：目标格必须有静态房（编辑器摆好的场景）才传送；进入位置 = 反向门内（缺门则房间左缘）
func _goto_cell(dir: Vector2i) -> void:
	var next := _cur + dir
	if not _cells.has(next):
		return
	if _static_room_node(next) == "":
		log.info("Lorien: 格 (%d,%d) [%s] 未静态化，传送取消" % [next.x, next.y, str(_cell_rooms.get(next, ""))])
		return
	_transitioning = true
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
	if _minimap != null:
		_minimap.set_player_cell(_cur)
	_transitioning = false


func _build_cell(cell_key: Vector2i) -> void:
	# BGM 切段（.map [sound] 段：boss 房 M_FOREST_02，其余 M_FOREST_01_NEW；同段不重启）
	var want_boss := cell_key == _boss_cell
	if want_boss != _cur_bgm_is_boss:
		_cur_bgm_is_boss = want_boss
		AudioManager.start_playlist(BGM_BOSS_LIST if want_boss else BGM_LIST, 1.0)
		log.info("Lorien: BGM 切至 %s" % ["M_FOREST_02" if want_boss else "M_FOREST_01_NEW"])
	for c in _room_root.get_children():
		c.queue_free()
	var room: Dictionary = _data["rooms"][str(_cell_rooms[cell_key])]
	var w: float = float(room.get("width", 1600.0))
	_camera.limit_right = int(w)
	# 静态房显隐（仅编辑器摆好的 Rooms/Room_x_y）；动态构建已删，未静态化格不可进入（_goto_cell 拒传）
	var room_key := str(_cell_rooms[cell_key])
	var static_node_name: String = _static_room_node(cell_key)
	for room_node: Node2D in _rooms_root.get_children():
		room_node.visible = room_node.name == static_node_name
	log.info("Lorien: 静态房 %s [%s]" % [static_node_name, room_key])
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
			if is_thrower:
				# 真 boss 房的投掷哥布林=领主（紫名"领主 - 投掷哥布林"标识）
				(enemy as GoblinThrower).is_lord = cell_key == _boss_cell
			enemy.died.connect(_on_enemy_died)
			_room_root.add_child(enemy)
			_alive += 1
			if is_thrower:
				_cur_has_boss = true
	log.info("Lorien: 格 (%d,%d) [%s] 怪物 %d" % [cell_key.x, cell_key.y, str(_cell_rooms[cell_key]), _alive])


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
