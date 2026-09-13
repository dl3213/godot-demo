extends Node2D
## 洛兰副本（PVF dungeon/act1/lorien.dgn + map/lorien/*.map 复刻）
## 迷宫: 2×3 格网（greed 门位掩码），多路径非直线；start 区随机出生，boss 区随机一格为真 boss
## 房间数据: config/dungeon_lorien.json（16 房布局池 + maze 网格，由 .tmp/extract_lorien_json.py 生成）
## 门: 传送=门口组件门扇 Trigger body_entered（走到拱门里才触发，落位=get_landing_point 门口朝向前区域/框外防弹回）；
##     无组件/门扇框不可达的门 → 无传送（不建任何隐形触发区）；
##     DOOR_TELEPORT_OVERRIDE 自定义拓扑（Room_0_0 左拱↔Room_1_0 右拱互通，greed 掩码之外）；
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
## 玩家身体形状尺寸：由角色 DAMAGE BOX 数据（anim_clips["Stay"].hitboxes 全帧并集）解析，
## 见 _resolve_player_body_size()；门可达判定 _trigger_reachable 用其半箱（同源，天然一致）。
## 默认 30×100 为回退值（角色无数据时）。
var _player_body_size := Vector2(30.0, 100.0)
const DOOR_DELTA := {"right": Vector2i(1, 0), "left": Vector2i(-1, 0), "up": Vector2i(0, -1), "down": Vector2i(0, 1)}
## 非标准传送覆盖（greed 掩码之外的用户自定义门对）：格 → {门朝向 → 传送目标}
## 目标值：{"cell": 目标格, "door": 目标门朝向}（落到目标拱 get_landing_point 门口朝向前）或 null（禁用该门传送，删隐形兜底带）
## 自定义传送拓扑（override greed 掩码之外的拱对 + 禁用被取代的门）；
## (0,0)左↔(1,0)右 互通 / (1,0)下↔(0,1)上 互通 / (0,1)右↔(1,1)左 及 (0,1)下↔(0,2)上 走 greed 原逻辑不需 override
const DOOR_TELEPORT_OVERRIDE := {
	Vector2i(0, 0): {"left": {"cell": Vector2i(1, 0), "door": "right"}, "right": null},
	Vector2i(1, 0): {"right": {"cell": Vector2i(0, 0), "door": "left"}, "left": null, "down": {"cell": Vector2i(0, 1), "door": "up"}},
	Vector2i(0, 1): {"up": {"cell": Vector2i(1, 0), "door": "down"}},
}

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

## 调试用入口格：场景编辑器根节点 Inspector 直接改；越界/未静态化自动回退 (0,0)
@export var entry_cell := Vector2i.ZERO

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
var _cell_order: Dictionary = {}  # Vector2i -> 推进序号（出生格=1 起 BFS，门徽记序号注入用）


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
	# 出生：默认入口格 (0,0)（start 池随机的是该格房文件变体，s0 静态绑定兜底）；调试可经 Inspector entry_cell 直改
	_cur = entry_cell
	if not _cells.has(_cur) or _static_room_node(_cur) == "":
		push_warning("Lorien: entry_cell (%d,%d) 越界或未静态化，回退 (0,0)" % [_cur.x, _cur.y])
		_cur = Vector2i.ZERO
	log.info("Lorien: 出生格 (%d,%d) 真boss格 (%d,%d)" % [_cur.x, _cur.y, _boss_cell.x, _boss_cell.y])
	_build_cell(_cur)
	# 出生点：右移避开 Room_0_0 左门门扇触发框（x≤108.5——出生即传送），150=框外+余量
	_player.position = Vector2(150.0, 347.0)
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
	_compute_cell_orders()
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
	_player = PlayerFactory.spawn_player(PlayerFactory.current_cid(), _player_container, Vector2(150.0, 347.0), false)
	if _player == null:
		push_error("Lorien: 玩家生成失败")
		return
	_patch_player()


## 玩家运行时补全（副本专用，不改角色 tscn/基类）：
## ① "player" 组（AI 索敌约定）
## ② 身体碰撞形状——**唯一**形状，尺寸完全由 DNF DAMAGE BOX 数据驱动
##    （anim_clips[anim].hitboxes，与 HitboxDebug 同一数据源），随动画帧逐帧跟随；
##    该形状是 body_entered（门扇 Trigger / 敌人 DetectionArea 索敌）所必需，不额外叠加
## ⚠️ 代码受击箱（DungeonHurtBox）已移除（2026-09-11）——受击判定同样走 DAMAGE BOX 数据体系
var _player_shape: CollisionShape2D = null
var _player_body_size := Vector2(30.0, 100.0)   # 当前形状尺寸（回退/最近有效值）
var _player_shape_key := ""                     # "动画/帧" 去重，避免重复解析


func _patch_player() -> void:
	_player.add_to_group("player")
	_player_shape = CollisionShape2D.new()
	_player_shape.name = "BodyShape"
	var shape := RectangleShape2D.new()
	shape.size = _player_body_size
	_player_shape.shape = shape
	_player.add_child(_player_shape)
	_sync_player_body_size()
	var spr: AnimatedSprite2D = _player.get("animated_sprite")
	if spr and not spr.frame_changed.is_connected(_sync_player_body_size):
		spr.frame_changed.connect(_sync_player_body_size)


## 当前动画帧的 DAMAGE BOX 并集 → 身体形状（无数据帧保留上次有效尺寸，避免 body_entered 抖动）
func _sync_player_body_size() -> void:
	if not is_instance_valid(_player) or _player_shape == null:
		return
	var spr: AnimatedSprite2D = _player.get("animated_sprite")
	if spr == null:
		return
	var key := "%s/%d" % [spr.animation, spr.frame]
	if key == _player_shape_key:
		return
	var size := _boxes_span(str(spr.animation), spr.frame)
	if size == Vector2.ZERO:
		return  # 该帧无 DAMAGE BOX 数据 → 保留旧形状
	_player_shape_key = key
	_player_body_size = size
	var sh := _player_shape.shape as RectangleShape2D
	if sh:
		sh.size = size


## 取某动画某帧的 DAMAGE BOX 并集尺寸（frame < 0 → 该动画全部帧）；无数据返回 ZERO
func _boxes_span(anim: String, frame: int) -> Vector2:
	var clips: Variant = _player.get("_anim_clips_data") if _player else null
	if not (clips is Dictionary):
		return Vector2.ZERO
	var clip: Variant = (clips as Dictionary).get(anim)
	if not (clip is Dictionary):
		return Vector2.ZERO
	var hb: Variant = (clip as Dictionary).get("hitboxes")
	if not (hb is Dictionary) or (hb as Dictionary).is_empty():
		return Vector2.ZERO
	var keys: Array = (hb as Dictionary).keys() if frame < 0 else [str(frame)]
	var min_x := INF
	var min_y := INF
	var max_x := -INF
	var max_y := -INF
	for k: Variant in keys:
		var boxes: Variant = (hb as Dictionary).get(str(k))
		var arr: Array = boxes if boxes is Array else [boxes]
		for b: Variant in arr:
			if not (b is Dictionary):
				continue
			var bx := float((b as Dictionary).get("x", 0.0))
			var by := float((b as Dictionary).get("y", 0.0))
			var bw := float((b as Dictionary).get("w", 0.0))
			var bh := float((b as Dictionary).get("h", 0.0))
			if bw <= 0.0 or bh <= 0.0:
				continue
			min_x = min(min_x, bx - bw / 2.0)
			max_x = max(max_x, bx + bw / 2.0)
			min_y = min(min_y, by - bh / 2.0)
			max_y = max(max_y, by + bh / 2.0)
	if max_x > min_x and max_y > min_y:
		return Vector2(max_x - min_x, max_y - min_y)
	return Vector2.ZERO


func _process(_delta: float) -> void:
	if not is_instance_valid(_player) or _transitioning:
		return
	var room: Dictionary = _room()
	var w: float = float(room.get("width", 1600.0))
	# 行走带（body 中心）与横向边界
	_player.position = _player.position.clamp(Vector2(20.0, PLAYER_Y_MIN), Vector2(w - 20.0, PLAYER_Y_MAX))
	# 相机水平跟随（limit 自动裁剪）
	_camera.position.x = _player.position.x
	# 四向门触发已事件化：门组件门扇 Trigger body_entered → _on_door_zone_entered（见 _rebuild_door_zones）


## 格→静态房节点名：同房 key 复用走格级覆盖（CELL_ROOM_OVERRIDE），空串=未静态化
func _static_room_node(cell: Vector2i) -> String:
	var overridden: String = CELL_ROOM_OVERRIDE.get(cell, "")
	if overridden != "":
		return overridden
	return STATIC_ROOM_NODES.get(str(_cell_rooms.get(cell, "")), "")


## 走门触发：门口组件门扇 Trigger body_entered（走到拱门里才触发）；
## DOOR_TELEPORT_OVERRIDE 覆盖的门：接 override 目标对（落到对面拱门口前）或禁用（null=该门无传送）；
## 组件缺失/门扇框不可达的门 → 无传送（不建任何隐形触发区）
func _rebuild_door_zones(cell_key: Vector2i) -> void:
	var doors: Dictionary = _cells[cell_key].get("doors", {})
	var room: Dictionary = _data["rooms"][str(_cell_rooms[cell_key])]
	var w: float = float(room.get("width", 1600.0))
	var overrides: Dictionary = DOOR_TELEPORT_OVERRIDE.get(cell_key, {})
	var gates_node := _room_gates(cell_key)
	for dir: String in DOOR_DELTA:
		var covered: bool = overrides.has(dir)
		var cfg: Variant = overrides.get(dir) if covered else null
		if covered and cfg == null:
			continue  # 禁用门（该门无传送）
		if not bool(doors.get(dir, false)) and not covered:
			continue
		var door := _find_door(gates_node, dir)
		if door != null and _trigger_reachable(door, w):
			# 组件常驻不销毁：接线去重（一次连接永续），换格后由 body 位置自动决定是否触发
			var trg := door.get_door_trigger()
			if not trg.has_meta("lorien_wired"):
				if covered:
					trg.body_entered.connect(_on_door_override_entered.bind(cfg["cell"], cfg["door"], cell_key))
				else:
					trg.body_entered.connect(_on_door_zone_entered.bind(DOOR_DELTA[dir], cell_key))
				trg.set_meta("lorien_wired", true)
	_wire_room_doors(cell_key)


## override 门对传送入口（DOOR_TELEPORT_OVERRIDE 配置）；source_cell 校验防邻格越界 Trigger
func _on_door_override_entered(body: Node2D, target_cell: Vector2i, target_door: String, source_cell: Vector2i) -> void:
	if _transitioning or body != _player:
		return
	if source_cell != _cur:
		return
	_teleport_to(target_cell, target_door)


## 传送换格：落位=目标格指定拱 get_landing_point()（门口朝向前，框外防弹回）
func _teleport_to(cell_key: Vector2i, entry_door: String) -> void:
	if not _cells.has(cell_key) or _static_room_node(cell_key) == "":
		push_warning("Lorien: override 传送目标 (%s) 无效" % [str(cell_key)])
		return
	var room: Dictionary = _data["rooms"][str(_cell_rooms[cell_key])]
	var w: float = float(room.get("width", 1600.0))
	var gates: Dictionary = room.get("gates", {})
	var doors: Dictionary = _cells[cell_key].get("doors", {})
	var door := _find_door(_room_gates(cell_key), entry_door)
	var pos: Vector2
	if door != null and _trigger_reachable(door, w):
		pos = door.get_landing_point()
	else:
		# 目标拱不可用 → 旧 gates 公式兜底（按 entry_door 反向内侧）
		if entry_door == "left":
			pos = Vector2(float(gates["right"][0]) - 70.0, 347.0) if bool(doors.get("right", false)) else Vector2(90.0, 347.0)
		elif entry_door == "right":
			pos = Vector2(float(gates["left"][0]) + 70.0, 347.0) if bool(doors.get("left", false)) else Vector2(90.0, 347.0)
		elif entry_door == "up":
			pos = Vector2(float(gates["down"][0]), 440.0)
		else:
			pos = Vector2(float(gates["up"][0]), 350.0)
	_switch_to(cell_key, pos)


## 换格核心：BGM/显隐/触发重建/怪物 + 玩家落位（_goto_cell 与 override 传送共用）
func _switch_to(cell_key: Vector2i, pos: Vector2) -> void:
	_transitioning = true
	_cur = cell_key
	_build_cell(cell_key)
	_player.position = pos
	log.info("Lorien: 进入格 (%d,%d) [%s]" % [_cur.x, _cur.y, str(_cell_rooms[_cur])])
	if _minimap != null:
		_minimap.set_player_cell(_cur)
	_transitioning = false


## 当前格静态房 Gates 容器（Room position=0，房局部坐标=全局；未静态化/缺容器返回 null）
func _room_gates(cell_key: Vector2i) -> Node2D:
	var static_name := _static_room_node(cell_key)
	if static_name == "":
		return null
	return _rooms_root.get_node_or_null(NodePath(static_name + "/Gates"))


## Gates 下找指定方向门组件（门面场景根的 Door 子节点，兼容基件直摆）
func _find_door(gates_node: Node2D, dir: String) -> LorienDoor:
	if gates_node == null:
		return null
	for child in gates_node.get_children():
		var door := child as LorienDoor
		if door == null:
			door = (child as Node2D).get_node_or_null(^"Door") as LorienDoor
		if door != null and door.dir_key() == dir:
			return door
	return null


## 门组件门扇触发框与玩家 body 可达区域有交集才可组件化触发
## （body 30×100 中心可走带 x∈[20,w-20] y∈[PLAYER_Y_MIN,PLAYER_Y_MAX]；重叠 ⇔ 中心距框缘 ≤ 半箱）
func _trigger_reachable(door: LorienDoor, w: float) -> bool:
	var trg := door.get_door_trigger()
	if trg == null:
		return false
	var cs := trg.get_child(0) as CollisionShape2D
	var rect := cs.shape as RectangleShape2D
	if rect == null:
		return false
	var half: Vector2 = rect.size * 0.5
	var player_half: Vector2 = _player_body_size * 0.5
	var center: Vector2 = (door.get_parent() as Node2D).position + cs.position
	return center.x + half.x + player_half.x > 20.0 \
		and center.x - half.x - player_half.x < w - 20.0 \
		and center.y + half.y + player_half.y > PLAYER_Y_MIN \
		and center.y - half.y - player_half.y < PLAYER_Y_MAX


func _wire_room_doors(cell_key: Vector2i) -> void:
	var gates_node := _room_gates(cell_key)
	if gates_node == null:
		return
	var doors: Dictionary = _cells[cell_key].get("doors", {})
	for child in gates_node.get_children():
		var door := child as LorienDoor
		if door == null:
			door = (child as Node2D).get_node_or_null(^"Door") as LorienDoor
		if door == null or not bool(doors.get(door.dir_key(), false)):
			continue
		var dir_key := door.dir_key()
		var overrides: Dictionary = DOOR_TELEPORT_OVERRIDE.get(cell_key, {})
		var next: Vector2i
		if overrides.has(dir_key) and overrides[dir_key] is Dictionary:
			next = overrides[dir_key]["cell"]
		else:
			next = cell_key + DOOR_DELTA[dir_key]
		door.setup(true, _dest_room_type(next), int(_cell_order.get(next, 0)), next == _boss_cell and _cells.has(next))


## 邻格房型 → 门徽记类型（PVF 房前缀语义：s=start b=boss bn=命名精英）
func _dest_room_type(cell: Vector2i) -> LorienDoor.RoomType:
	if not _cells.has(cell):
		return LorienDoor.RoomType.NORMAL
	if cell == _boss_cell:
		return LorienDoor.RoomType.BOSS
	match str(_cells[cell]["zone"]):
		"start":
			return LorienDoor.RoomType.START
		"boss":
			return LorienDoor.RoomType.ELITE
		_:
			return LorienDoor.RoomType.NORMAL


## 推进序号：出生格 BFS **访问序**编号（greed doors 双向一致，沿可达链 1,2,3…各格唯一）——门徽记序号注入
func _compute_cell_orders() -> void:
	_cell_order.clear()
	var seq := 1
	_cell_order[Vector2i.ZERO] = seq
	var queue: Array[Vector2i] = [Vector2i.ZERO]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for dir: String in DOOR_DELTA:
			var nxt: Vector2i = cur + DOOR_DELTA[dir]
			if _cells.has(nxt) and not _cell_order.has(nxt) and bool(_cells[cur]["doors"].get(dir, false)):
				seq += 1
				_cell_order[nxt] = seq
				queue.append(nxt)



## 走门事件入口：仅玩家本体响应；_transitioning 防换格途中重复触发；source_cell 校验防邻格越界 Trigger
func _on_door_zone_entered(body: Node2D, dir: Vector2i, source_cell: Vector2i) -> void:
	if _transitioning or body != _player:
		return
	if source_cell != _cur:
		return
	_goto_cell(dir)


## 走门换格：目标格必须有静态房才传送；落位=对面门组件 get_landing_point()（门口朝向前区域，框外防弹回），
## 无组件/门扇框不可达 → 旧 gates 公式兜底（落位安全带外）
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
	_player.position = _landing_for(next, dir)
	log.info("Lorien: 进入格 (%d,%d) [%s]" % [_cur.x, _cur.y, str(_cell_rooms[_cur])])
	if _minimap != null:
		_minimap.set_player_cell(_cur)
	_transitioning = false


## 进入落位：目标格对面方向门组件 get_landing_point()（门口朝向前区域）；兜底=旧 gates 公式
func _landing_for(cell_key: Vector2i, dir: Vector2i) -> Vector2:
	var opp_key := ""
	for k: String in DOOR_DELTA:
		if DOOR_DELTA[k] == -dir:
			opp_key = k
			break
	var room: Dictionary = _data["rooms"][str(_cell_rooms[cell_key])]
	var w: float = float(room.get("width", 1600.0))
	var gates: Dictionary = room.get("gates", {})
	var doors: Dictionary = _cells[cell_key].get("doors", {})
	var door := _find_door(_room_gates(cell_key), opp_key)
	if door != null and bool(doors.get(opp_key, false)) and _trigger_reachable(door, w):
		return door.get_landing_point()
	if dir.x > 0:
		return Vector2(float(gates["left"][0]) + 70.0, 347.0) if bool(doors.get("left", false)) else Vector2(90.0, 347.0)
	if dir.x < 0:
		return Vector2(float(gates["right"][0]) - 70.0, 347.0) if bool(doors.get("right", false)) else Vector2(90.0, 347.0)
	if dir.y > 0:
		return Vector2(float(gates["up"][0]), 350.0)
	return Vector2(float(gates["down"][0]), 440.0)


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
	_rebuild_door_zones(cell_key)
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
