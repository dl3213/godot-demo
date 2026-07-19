extends Node2D

## 赛利亚房间场景
## 背景图居中固定，角色在背景图范围内自由移动

const BG_W: float = 1066.0
const BG_H: float = 644.0
const MARGIN: float = 40.0
## LowerZone 顶部/底部 Y（从碰撞箱动态读取）
var _lower_zone_top: float
var _lower_zone_bottom: float

const BGM_LIST: Array[String] = [
	"res://assets/dnf/serias_room/bgm/Dungeon and Fighter - 赛丽亚的旅馆(ACT.1-ACT.4) - gate.mp3",
	"res://assets/dnf/serias_room/bgm/Dungeon and Fighter - 赛丽亚的旅馆(ACT.5-大转移前) - gate new.mp3",
	"res://assets/dnf/serias_room/bgm/Dungeon and Fighter - 赛丽亚的旅馆(大转移) - seria gate.mp3",
]

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D
@onready var _upper_zone: Area2D = $UpperZone
@onready var _lower_zone: Area2D = $LowerZone
@onready var _exit_area: Area2D = $ExitArea
## 玩家 Legs 碰撞箱在 CharacterBody2D 本地坐标中的偏移和半宽
const LEGS_LOCAL: Vector2 = Vector2(4.5, -14.5)
const LEGS_HALF: Vector2 = Vector2(22.5, 24.5)  # size 45×49 的一半

var _player_instance: Node = null
var _exit_triggered := false
var _player_in_exit_zone := false
var _hud_bound := false


func _ready() -> void:
	log.info("SeriasRoom._ready: 开始, 子节点={}", get_child_count())

	# 显式激活相机
	_camera.make_current()
	log.info("SeriasRoom: 相机已激活")

	# 强制重启所有的 AnimatedSprite2D 动画（解决外部创建 .tres 可能不被缓存识别的问题）
	_force_restart_animations()

	_spawn_player()
	call_deferred("_bind_hud")
	log.info("SeriasRoom: 玩家已生成 _player_instance={} 父节点={}",
		_player_instance.name if is_instance_valid(_player_instance) else "null",
		_player_instance.get_parent().name if is_instance_valid(_player_instance) and _player_instance.get_parent() else "null")

	_setup_exit()
	_start_bgm()
	# 从 LowerZone 碰撞箱读取行走边界
	_setup_lower_zone_bounds()
	# 上下屏碰撞区信号
	_upper_zone.body_entered.connect(_on_upper_zone_entered)
	_lower_zone.body_entered.connect(_on_lower_zone_entered)
	# 出口碰撞检测 - Legs 完整进入才触发
	_exit_area.body_entered.connect(_on_exit_area_entered)
	_exit_area.body_exited.connect(_on_exit_area_exited)
	tree_exiting.connect(_on_before_exit)
	add_child(TownMenu.new())
	add_child(TownMap.new())
	log.info("SeriasRoom._ready: 完成, 子节点={}", get_child_count())


func _force_restart_animations() -> void:
	"""强制重启所有 AnimatedSprite2D 动画，解决 .tres 资源加载后动画可能不自动播放的问题"""
	for child in find_children("*", "AnimatedSprite2D"):
		var spr := child as AnimatedSprite2D
		if not spr:
			continue
		if not spr.sprite_frames:
			push_warning("SeriasRoom: AnimatedSprite2D " + spr.name + " 没有 sprite_frames")
			continue
		if spr.sprite_frames.has_animation("idle"):
			spr.stop()
			spr.play("idle")
			log.info("SeriasRoom: 重启动画 {}", spr.name)
		else:
			push_warning("SeriasRoom: " + spr.name + " 没有 idle 动画, 可用=" + str(spr.sprite_frames.get_animation_list()))


func _start_bgm() -> void:
	"""启动 BGM 循环播放"""
	# 从上次退出的下一首开始
	var last_idx := -1
	var cfg := FileAccess.open("res://serias_bgm.cfg", FileAccess.READ)
	if cfg:
		var raw := cfg.get_as_text().strip_edges()
		last_idx = int(raw) if raw.is_valid_int() else -1
		cfg.close()
	var start_idx := 0
	if last_idx >= 0:
		start_idx = (last_idx + 1) % BGM_LIST.size()
	BgmManager.start_playlist(BGM_LIST, 1.5, start_idx)


func _bind_hud() -> void:
	if _hud_bound:
		return
	if not is_instance_valid(_player_instance):
		return
	_hud_bound = true
	var hud := GameHUD.instance if is_instance_valid(GameHUD.instance) else null
	if not hud:
		log.info("SeriasRoom: GameHUD 未就绪，就地创建")
		hud = preload("res://main/ui/GameHUD.tscn").instantiate()
		get_tree().root.add_child(hud)
	hud.bind_player(_player_instance)


func _on_before_exit() -> void:
	var idx: int = BgmManager.get_playlist_index()
	var cf := FileAccess.open("res://serias_bgm.cfg", FileAccess.WRITE)
	if cf:
		cf.store_string(str(idx))
		cf.close()
	BgmManager.stop_playlist(0.5)


func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		_player_instance.position = _player_instance.position.clamp(
			Vector2(MARGIN, _lower_zone_top),
			Vector2(BG_W - MARGIN, _lower_zone_bottom - MARGIN)
		)
		# Legs 碰撞箱完全进入 ExitArea 时才切换场景
		if _player_in_exit_zone and not _exit_triggered and _is_legs_fully_in_exit():
			_exit_to_elvengard()


func _spawn_player() -> void:
	var cid := ""
	if Engine.get_main_loop() and Engine.get_main_loop().current_scene:
		cid = Global.current_character_id
	if cid.is_empty():
		cid = "swordman"
	match cid:
		"swordman": _setup_char_from_scene("res://main/player/GhostKnight_male/GhostKnight_male.tscn", "res://config/stats/swordman_base.tres")
		"f_swordman": _setup_char_from_scene("res://main/player/GhostKnight_female/GhostKnight_female.tscn", "res://config/stats/f_swordman_base.tres")
		"f_gunner": _setup_char_from_scene("res://main/player/Gunner_female/Gunner_female.tscn", "res://config/stats/f_gunner_base.tres")
		"atpriest": _setup_char_from_scene("res://main/player/F_Priest/F_Priest.tscn", "res://config/stats/atpriest_base.tres")
		"fighter": _setup_char(Fighter, "res://config/stats/fighter_base.tres")
		"atfighter": _setup_char(AtFighter, "res://config/stats/atfighter_base.tres")
		"gunner": _setup_char(Gunner_male, "res://config/stats/gunner_base.tres")
		"mage": _setup_char(Mage, "res://config/stats/mage_base.tres")
		"atmage": _setup_char(AtMage, "res://config/stats/atmage_base.tres")
		"priest": _setup_char(Priest, "res://config/stats/priest_base.tres")
		"thief": _setup_char(Thief, "res://config/stats/thief_base.tres")
		_: _setup_char_from_scene("res://main/player/GhostKnight_male/GhostKnight_male.tscn", "res://config/stats/swordman_base.tres")


func _setup_char(CharClass, stats_path: String) -> void:
	if not is_instance_valid(CharClass.instance):
		log.info("SeriasRoom._setup_char: 玩家无效, 重新创建")
		CharClass.instance = null
		CharClass._initialize(get_tree().root)
	var ci = CharClass.instance
	var p = ci.get_parent()
	log.info("SeriasRoom._setup_char: 玩家={} 旧父节点={}", ci.name, p.name if p else "null")
	if p and p != self and p != _player_container:
		p.remove_child(ci)
		log.info("SeriasRoom._setup_char: 从 [{}] 移除玩家", p.name)
	if not ci.stats:
		ci.stats = load(stats_path)
		log.info("SeriasRoom._setup_char: 加载属性 {}", stats_path)
	ci.position = Vector2(BG_W / 2.0, BG_H * 0.75)
	if ci.get_parent() != _player_container:
		_player_container.add_child(ci)
		log.info("SeriasRoom._setup_char: 玩家加入新 PlayerContainer")
	ci.set_active(true)
	_player_instance = ci
	log.info("SeriasRoom._setup_char: 完成, 玩家位置={}", ci.position)


func _setup_char_from_scene(tscn_path: String, stats_path: String) -> void:
	var scene = load(tscn_path) as PackedScene
	if scene == null:
		push_error("SeriasRoom: 加载场景失败: " + tscn_path)
		return
	var ci = scene.instantiate()
	if not ci.stats:
		ci.stats = load(stats_path)
		log.info("SeriasRoom._setup_char_from_scene: 加载属性 {}", stats_path)
	ci.position = Vector2(BG_W / 2.0, BG_H * 0.75)
	_player_container.add_child(ci)
	ci.set_active(true)
	_player_instance = ci
	log.info("SeriasRoom._setup_char_from_scene: 完成, 玩家={} 位置={}", ci.name, ci.position)


func _setup_exit() -> void:
	var label := Label.new()
	label.text = "▼ 艾尔文防线"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	label.size = Vector2(200, 30)
	label.position = Vector2(BG_W / 2.0 - 100, BG_H - MARGIN - 30)
	add_child(label)


func _setup_lower_zone_bounds() -> void:
	"""从 LowerZone 的碰撞箱动态读取行走边界"""
	var shape_node: CollisionShape2D = _lower_zone.get_node("CollisionShape2D")
	var rect: RectangleShape2D = shape_node.shape as RectangleShape2D
	var center: Vector2 = shape_node.position
	_lower_zone_top = center.y - rect.size.y / 2.0
	_lower_zone_bottom = center.y + rect.size.y / 2.0


func _on_upper_zone_entered(body: Node) -> void:
	if body is PlayerCharacter:
		log.info("SeriasRoom: 玩家进入上半屏")


func _on_lower_zone_entered(body: Node) -> void:
	if body is PlayerCharacter:
		log.info("SeriasRoom: 玩家进入下半屏")


func _on_exit_area_entered(body: Node) -> void:
	if body is PlayerCharacter:
		_player_in_exit_zone = true


func _on_exit_area_exited(body: Node) -> void:
	if body is PlayerCharacter:
		_player_in_exit_zone = false


func _is_legs_fully_in_exit() -> bool:
	"""检测 Legs 碰撞箱是否完全在 ExitArea 内部"""
	var exit_node: CollisionShape2D = _exit_area.get_node("CollisionShape2D")
	var exit_rect: RectangleShape2D = exit_node.shape as RectangleShape2D
	var exit_center: Vector2 = exit_node.global_position
	var exit_left: float = exit_center.x - exit_rect.size.x / 2.0
	var exit_top: float = exit_center.y - exit_rect.size.y / 2.0
	var exit_right: float = exit_center.x + exit_rect.size.x / 2.0
	var exit_bottom: float = exit_center.y + exit_rect.size.y / 2.0

	var legs_center: Vector2 = _player_instance.global_position + LEGS_LOCAL
	var legs_left: float = legs_center.x - LEGS_HALF.x
	var legs_top: float = legs_center.y - LEGS_HALF.y
	var legs_right: float = legs_center.x + LEGS_HALF.x
	var legs_bottom: float = legs_center.y + LEGS_HALF.y

	return (legs_left >= exit_left and legs_top >= exit_top
		and legs_right <= exit_right and legs_bottom <= exit_bottom)


func _exit_to_elvengard() -> void:
	if _exit_triggered:
		return
	_exit_triggered = true
	log.info("SeriasRoom: 返回艾尔文防线, 玩家位置={}", _player_instance.position if is_instance_valid(_player_instance) else "null")
	# 从赛利亚房间返回时出生在房门口正下方
	# EntranceArea 中心 (877, 295), Y 用地面行走边界
	Global.player_spawn_override = Vector2(877, 328)
	# 绕过缓存重新加载场景
	var packed = ResourceLoader.load("res://main/scene/Elvengard.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("SeriasRoom: 加载 Elvengard.tscn 失败!")
		return
	var elvengard = packed.instantiate()
	if elvengard == null:
		push_error("SeriasRoom: 实例化 Elvengard.tscn 失败! 返回 null")
		return
	BgmManager.stop_playlist(0.5)
	await get_tree().create_timer(0.55).timeout
	SceneManager.goto(elvengard, "elvengard")
