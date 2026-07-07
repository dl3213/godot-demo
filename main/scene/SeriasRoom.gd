extends Node2D

## 赛利亚房间场景
## 背景图居中固定，角色在背景图范围内自由移动

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D

# 背景图实际尺寸（1066x644）
const BG_W: float = 1066.0
const BG_H: float = 644.0
const MARGIN: float = 40.0  # 角色移动边距


var _player_instance: Node = null


func _ready() -> void:
	# 摄像机固定在背景图中心，不跟随角色
	_camera.position = Vector2(BG_W / 2.0, BG_H / 2.0)
	_spawn_player()
	_setup_bounds()

	# 播放赛利亚房间 BGM（循环）
	if EventBus.instance:
		EventBus.instance.bgm_play.emit(
			"res://assets/dnf/Dungeon and Fighter - 赛丽亚的旅馆(ACT.5-大转移前) - gate new.mp3",
			1.5
		)

	# 场景退出时停止 BGM
	tree_exiting.connect(_on_before_exit)


func _on_before_exit() -> void:
	if EventBus.instance:
		EventBus.instance.bgm_stop.emit(0.5)


func _process(_delta: float) -> void:
	# 限制角色在背景图范围内移动（物理墙壁+位置clamp双重保障）
	if is_instance_valid(_player_instance):
		_player_instance.position = _player_instance.position.clamp(
			Vector2(MARGIN, MARGIN),
			Vector2(BG_W - MARGIN, BG_H - MARGIN)
		)


func _spawn_player() -> void:
	var cid := ""
	if Engine.get_main_loop() and Engine.get_main_loop().current_scene:
		cid = Global.instance.current_character_id

	if cid.is_empty():
		push_warning("SeriasRoom: no character selected, using swordman")
		cid = "swordman"

	match cid:
		"swordman":
			_setup_character(GhostKnight_male, "res://config/stats/swordman_base.tres")
		"f_swordman":
			_setup_character(GhostKnight_female, "res://config/stats/f_swordman_base.tres")
		"f_gunner":
			_setup_character(Gunner_female, "res://config/stats/f_gunner_base.tres")
		"atpriest":
			_setup_character(F_Priest, "res://config/stats/atpriest_base.tres")
		"fighter":
			_setup_character(Fighter, "res://config/stats/fighter_base.tres")
		"atfighter":
			_setup_character(AtFighter, "res://config/stats/atfighter_base.tres")
		"gunner":
			_setup_character(Gunner_male, "res://config/stats/gunner_base.tres")
		"mage":
			_setup_character(Mage, "res://config/stats/mage_base.tres")
		"atmage":
			_setup_character(AtMage, "res://config/stats/atmage_base.tres")
		"priest":
			_setup_character(Priest, "res://config/stats/priest_base.tres")
		"thief":
			_setup_character(Thief, "res://config/stats/thief_base.tres")
		_:
			push_warning("SeriasRoom: unknown character '%s', using swordman" % cid)
			_setup_character(GhostKnight_male, "res://config/stats/swordman_base.tres")


func _setup_character(CharClass, stats_path: String) -> void:
	if not is_instance_valid(CharClass.instance):
		CharClass._initialize(get_tree().root)

	var char_instance = CharClass.instance

	# 从旧父节点移除
	var cur = char_instance.get_parent()
	if cur and cur != self and cur != _player_container:
		cur.remove_child(char_instance)

	if not char_instance.stats:
		char_instance.stats = load(stats_path)

	# 角色初始位置在背景图中央偏下
	char_instance.position = Vector2(BG_W / 2.0, BG_H * 0.75)

	# 添加到场景
	if char_instance.get_parent() != _player_container:
		_player_container.add_child(char_instance)

	char_instance.set_active(true)
	_player_instance = char_instance


func _setup_bounds() -> void:
	# 四面物理墙壁，限制角色在背景图范围内
	var walls := StaticBody2D.new()
	walls.name = "RoomBounds"

	var wall_data := [
		{ "pos": Vector2(BG_W / 2.0, -MARGIN), "size": Vector2(BG_W, MARGIN * 2) },
		{ "pos": Vector2(BG_W / 2.0, BG_H + MARGIN), "size": Vector2(BG_W, MARGIN * 2) },
		{ "pos": Vector2(-MARGIN, BG_H / 2.0), "size": Vector2(MARGIN * 2, BG_H) },
		{ "pos": Vector2(BG_W + MARGIN, BG_H / 2.0), "size": Vector2(MARGIN * 2, BG_H) },
	]

	for w in wall_data:
		var wall := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = w["size"]
		wall.shape = shape
		wall.position = w["pos"]
		walls.add_child(wall)

	add_child(walls)
