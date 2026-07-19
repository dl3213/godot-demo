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
var _hud_bound := false


func _ready() -> void:
	log.info("Elvengard._ready: 开始, 子节点={}", get_child_count())

	# 显式激活相机
	_camera.make_current()
	log.info("Elvengard: 相机已激活")

	# 启动所有动画
	_play_animations()

	# 玩家
	_spawn_player()
	call_deferred("_bind_hud")
	log.info("Elvengard: 玩家已生成 _player_instance={} 父节点={}",
		_player_instance.name if is_instance_valid(_player_instance) else "null",
		_player_instance.get_parent().name if is_instance_valid(_player_instance) and _player_instance.get_parent() else "null")

	# 摄像机水平跟随，无硬边界限制（物理墙壁已在场景中布置）
	_camera.limit_left = -100000
	_camera.limit_right = 100000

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
	for child in find_children("*", "AnimatedSprite2D", true, false):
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


func _bind_hud() -> void:
	if _hud_bound:
		return
	if not is_instance_valid(_player_instance):
		return
	_hud_bound = true
	var hud := GameHUD.instance if is_instance_valid(GameHUD.instance) else null
	if not hud:
		log.info("Elvengard: GameHUD 未就绪，就地创建")
		hud = preload("res://main/ui/GameHUD.tscn").instantiate()
		get_tree().root.add_child(hud)
	hud.bind_player(_player_instance)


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

	var scene_path: String
	var stats_path: String

	match cid:
		"swordman":
			scene_path = "res://main/player/GhostKnight_male/GhostKnight_male.tscn"
			stats_path = "res://config/stats/swordman_base.tres"
		"f_swordman":
			scene_path = "res://main/player/GhostKnight_female/GhostKnight_female.tscn"
			stats_path = "res://config/stats/f_swordman_base.tres"
		"f_gunner":
			scene_path = "res://main/player/Gunner_female/Gunner_female.tscn"
			stats_path = "res://config/stats/f_gunner_base.tres"
		"atpriest":
			scene_path = "res://main/player/F_Priest/F_Priest.tscn"
			stats_path = "res://config/stats/atpriest_base.tres"
		"fighter":
			scene_path = "res://main/player/Fighter/Fighter.tscn"
			stats_path = "res://config/stats/fighter_base.tres"
		"atfighter":
			scene_path = "res://main/player/AtFighter/AtFighter.tscn"
			stats_path = "res://config/stats/atfighter_base.tres"
		"gunner":
			scene_path = "res://main/player/Gunner_male/Gunner_male.tscn"
			stats_path = "res://config/stats/gunner_base.tres"
		"mage":
			scene_path = "res://main/player/Mage/Mage.tscn"
			stats_path = "res://config/stats/mage_base.tres"
		"atmage":
			scene_path = "res://main/player/AtMage/AtMage.tscn"
			stats_path = "res://config/stats/atmage_base.tres"
		"priest":
			scene_path = "res://main/player/Priest/Priest.tscn"
			stats_path = "res://config/stats/priest_base.tres"
		"thief":
			scene_path = "res://main/player/Thief/Thief.tscn"
			stats_path = "res://config/stats/thief_base.tres"
		_:
			scene_path = "res://main/player/GhostKnight_male/GhostKnight_male.tscn"
			stats_path = "res://config/stats/swordman_base.tres"

	_setup(scene_path, stats_path)


func _setup(scene_path: String, stats_path: String) -> void:
	var packed := load(scene_path) as PackedScene
	if not packed:
		push_error("Elvengard._setup: 加载场景失败 " + scene_path)
		return

	var ci: Node = packed.instantiate()
	if not ci:
		push_error("Elvengard._setup: 实例化场景失败 " + scene_path)
		return

	ci.stats = load(stats_path)
	log.info("Elvengard._setup: 玩家={} 加载属性 {}", ci.name, stats_path)

	# 使用覆盖出生点（从赛利亚房间返回时在房门口）
	if Global.player_spawn_override != Vector2(-1, -1):
		ci.position = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	else:
		ci.position = Vector2(533, WALK_BOUNDARY_Y)

	ci._use_viewport_clamp = false
	_player_container.add_child(ci)
	if ci.has_method("set_active"):
		ci.set_active(true)
	_player_instance = ci
	log.info("Elvengard._setup: 完成, 玩家位置={}", ci.position)
