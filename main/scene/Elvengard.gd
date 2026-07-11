extends Node2D

## 艾尔文防线场景
## 场景树（背景/NPC/墙壁/BGM）在 Elvengard.tscn 中预制
## 本脚本处理运行时动态逻辑：玩家生成、行走边界、摄像机、菜单、BGM 管理

const MARGIN: float = 40.0
## 行走上边界 Y（玩家身体上限，脚底对齐地面 y=381）
## body_sprite 居中无 offset, 鬼剑士 64×106 半高=53 → 381-53=328
const WALK_BOUNDARY_Y: float = 328.0
## 行走下边界 Y（允许往下走一段）
const WALK_BOUNDARY_Y_BOTTOM: float = 500.0

## 场景边界（最右地面 G8 止于 x=2016，BT8 止于 x=2128）
const SCENE_LEFT: float = 0.0
const SCENE_RIGHT: float = 2016.0

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D
@onready var _bgm: AudioStreamPlayer = $BGM
@onready var _entrance_area: Area2D = $SeriaHouse/EntranceArea

var _player_instance: Node = null
var _enter_triggered := false


func _ready() -> void:
	log.info("Elvengard._ready: 开始, 子节点={}", get_child_count())

	# 显式激活相机
	_camera.make_current()
	log.info("Elvengard: 相机已激活")

	# 启动所有动画
	_play_animations()

	# 玩家
	_spawn_player()
	log.info("Elvengard: 玩家已生成 _player_instance={} 父节点={}",
		_player_instance.name if is_instance_valid(_player_instance) else "null",
		_player_instance.get_parent().name if is_instance_valid(_player_instance) and _player_instance.get_parent() else "null")

	# 摄像机水平跟随边界（垂直方向固定，不跟随）
	_camera.limit_left = int(SCENE_LEFT)
	_camera.limit_right = int(SCENE_RIGHT)

	# 赛利亚房间入口（延迟 0.15 秒连接，避免从赛利亚房返回时原地触发）
	get_tree().create_timer(0.15).timeout.connect(_connect_entrance, CONNECT_ONE_SHOT)


func _connect_entrance() -> void:
	if _entrance_area and is_instance_valid(_entrance_area):
		_entrance_area.body_entered.connect(_on_seria_house_entered)

	# 菜单
	add_child(TownMenu.new())
	add_child(TownMap.new())
	tree_exiting.connect(_on_before_exit)
	log.info("Elvengard._ready: 完成, 子节点={}", get_child_count())


func _play_animations() -> void:
	for child in get_children():
		if child is AnimatedSprite2D:
			child.play("idle")


func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		# 场景级边界（Y 范围行走）
		_player_instance.position = _player_instance.position.clamp(
			Vector2(MARGIN, WALK_BOUNDARY_Y),
			Vector2(SCENE_RIGHT - MARGIN, WALK_BOUNDARY_Y_BOTTOM)
		)
		# 摄像机水平跟随玩家（垂直固定）
		_camera.position.x = _player_instance.position.x


func _on_before_exit() -> void:
	_bgm.stop()


func _on_seria_house_entered(body: Node) -> void:
	if _enter_triggered:
		return
	if not body is PlayerCharacter:
		return
	_enter_triggered = true
	log.info("Elvengard: 进入赛利亚房间, 玩家位置={}", body.position)
	# 在 await 之前先实例化场景
	var serias_room := preload("res://main/scene/SeriasRoom.tscn").instantiate()
	if serias_room == null:
		push_error("Elvengard: 实例化 SeriasRoom.tscn 失败! 返回 null")
		return
	log.info("Elvengard: 实例化成功, 子节点={}", serias_room.get_child_count())
	BgmManager.stop_playlist(0.5)
	await get_tree().create_timer(0.55).timeout
	SceneManager.goto(serias_room, "serias_room")


func _spawn_player() -> void:
	var cid := ""
	if Engine.get_main_loop() and Engine.get_main_loop().current_scene:
		cid = Global.current_character_id
	if cid.is_empty():
		cid = "swordman"
	match cid:
		"swordman": _setup(GhostKnight_male, "res://config/stats/swordman_base.tres")
		"f_swordman": _setup(GhostKnight_female, "res://config/stats/f_swordman_base.tres")
		"f_gunner": _setup(Gunner_female, "res://config/stats/f_gunner_base.tres")
		"atpriest": _setup(F_Priest, "res://config/stats/atpriest_base.tres")
		"fighter": _setup(Fighter, "res://config/stats/fighter_base.tres")
		"atfighter": _setup(AtFighter, "res://config/stats/atfighter_base.tres")
		"gunner": _setup(Gunner_male, "res://config/stats/gunner_base.tres")
		"mage": _setup(Mage, "res://config/stats/mage_base.tres")
		"atmage": _setup(AtMage, "res://config/stats/atmage_base.tres")
		"priest": _setup(Priest, "res://config/stats/priest_base.tres")
		"thief": _setup(Thief, "res://config/stats/thief_base.tres")
		_: _setup(GhostKnight_male, "res://config/stats/swordman_base.tres")


func _setup(CharClass, stats_path: String) -> void:
	if not is_instance_valid(CharClass.instance):
		log.info("Elvengard._setup: 玩家无效, 重新创建")
		CharClass.instance = null
		CharClass._initialize(get_tree().root)
	var ci = CharClass.instance
	var p = ci.get_parent()
	log.info("Elvengard._setup: 玩家={} 旧父节点={}", ci.name, p.name if p else "null")
	if p and p != self and p != _player_container:
		p.remove_child(ci)
		log.info("Elvengard._setup: 从 [{}] 移除玩家", p.name)
	if not ci.stats:
		ci.stats = load(stats_path)
		log.info("Elvengard._setup: 加载属性 {}", stats_path)
	# 使用覆盖出生点（从赛利亚房间返回时在房门口）
	if Global.player_spawn_override != Vector2(-1, -1):
		ci.position = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	else:
		ci.position = Vector2(533, WALK_BOUNDARY_Y)
	ci._use_viewport_clamp = false
	if ci.get_parent() != _player_container:
		_player_container.add_child(ci)
		log.info("Elvengard._setup: 玩家加入新 PlayerContainer")
	ci.set_active(true)
	_player_instance = ci
	log.info("Elvengard._setup: 完成, 玩家位置={}", ci.position)
