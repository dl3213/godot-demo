extends Node2D

var _player_instance: Node

func _ready() -> void:
	_spawn_player()
	call_deferred("_bind_hud")

func _spawn_player() -> void:
	var cid := ""
	if Engine.get_main_loop() and Engine.get_main_loop().current_scene:
		cid = Global.current_character_id

	if cid.is_empty():
		push_warning("Arena: no character selected, using swordman")
		cid = "swordman"

	# Map character_id to their singleton class
	match cid:
		"swordman":
			_setup_ghostknight_male()
		"f_swordman":
			_setup_ghostknight_female()
		"f_gunner":
			_setup_gunner_female()
		_:
			push_warning("Arena: unknown character '%s', using swordman" % cid)
			_setup_ghostknight_male()

# Existing character singleton pattern (extends PlayerCharacter)
func _setup_ghostknight_male() -> void:
	var scene = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn") as PackedScene
	var char_instance = scene.instantiate()
	if not char_instance.stats:
		char_instance.stats = preload("res://main/player/GhostKnight_male/GhostKnight_male_base.tres")
	char_instance.position = Vector2(960, 500)
	add_child(char_instance)
	char_instance.set_active(true)
	_player_instance = char_instance

func _setup_ghostknight_female() -> void:
	var scene = load("res://main/player/GhostKnight_female/GhostKnight_female.tscn") as PackedScene
	var char_instance = scene.instantiate()
	if not char_instance.stats:
		char_instance.stats = preload("res://main/player/GhostKnight_female/GhostKnight_female_base.tres")
	char_instance.position = Vector2(960, 500)
	add_child(char_instance)
	char_instance.set_active(true)
	_player_instance = char_instance

func _setup_gunner_female() -> void:
	var scene = load("res://main/player/Gunner_female/Gunner_female.tscn") as PackedScene
	var char_instance = scene.instantiate()
	if not char_instance.stats:
		char_instance.stats = preload("res://main/player/Gunner_female/Gunner_female_base.tres")
	char_instance.position = Vector2(960, 500)
	add_child(char_instance)
	char_instance.set_active(true)
	_player_instance = char_instance

func _bind_hud() -> void:
	var hud = GameHUD.instance if is_instance_valid(GameHUD.instance) else null
	if hud == null:
		hud = preload("res://main/ui/GameHUD/GameHUD.tscn").instantiate()
		get_tree().root.add_child(hud)
	if _player_instance and is_instance_valid(_player_instance):
		hud.bind_player(_player_instance)


# BasePlayerCharacter subclass singleton pattern (future classes)
func _setup_base_player(name_str: String, CharClass, stats_path: String) -> void:
	if not is_instance_valid(CharClass.instance):
		CharClass._initialize(get_tree().root)
	var char_instance = CharClass.instance
	var cur = char_instance.get_parent()
	if cur and cur != self:
		cur.remove_child(char_instance)
	if not char_instance.stats:
		char_instance.stats = load(stats_path)
	char_instance.position = Vector2(960, 500)
	if char_instance.get_parent() != self:
		add_child(char_instance)
	char_instance.set_active(true)
	_player_instance = char_instance
