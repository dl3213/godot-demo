extends Node2D

func _ready() -> void:
	_spawn_player()

func _spawn_player() -> void:
	var cid := ""
	if Engine.get_main_loop() and Engine.get_main_loop().current_scene:
		cid = Global.instance.current_character_id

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
		"atpriest":
			_setup_f_priest()
		"fighter":
			_setup_base_player("Fighter", Fighter, "res://config/stats/fighter_base.tres")
		"atfighter":
			_setup_base_player("AtFighter", AtFighter, "res://config/stats/atfighter_base.tres")
		"gunner":
			_setup_base_player("Gunner_male", Gunner_male, "res://config/stats/gunner_base.tres")
		"mage":
			_setup_base_player("Mage", Mage, "res://config/stats/mage_base.tres")
		"atmage":
			_setup_base_player("AtMage", AtMage, "res://config/stats/atmage_base.tres")
		"priest":
			_setup_base_player("Priest", Priest, "res://config/stats/priest_base.tres")
		"thief":
			_setup_base_player("Thief", Thief, "res://config/stats/thief_base.tres")
		_:
			push_warning("Arena: unknown character '%s', using swordman" % cid)
			_setup_ghostknight_male()

# Existing character singleton pattern (extends PlayerCharacter)
func _setup_ghostknight_male() -> void:
	if not is_instance_valid(GhostKnight_male.instance):
		GhostKnight_male._initialize(get_tree().root)
	var char_instance = GhostKnight_male.instance
	var cur = char_instance.get_parent()
	if cur and cur != self:
		cur.remove_child(char_instance)
	if not char_instance.stats:
		char_instance.stats = preload("res://config/stats/swordman_base.tres")
	char_instance.position = Vector2(960, 500)
	if char_instance.get_parent() != self:
		add_child(char_instance)
	char_instance.set_active(true)

func _setup_ghostknight_female() -> void:
	if not is_instance_valid(GhostKnight_female.instance):
		GhostKnight_female._initialize(get_tree().root)
	var char_instance = GhostKnight_female.instance
	var cur = char_instance.get_parent()
	if cur and cur != self:
		cur.remove_child(char_instance)
	if not char_instance.stats:
		char_instance.stats = preload("res://config/stats/f_swordman_base.tres")
	char_instance.position = Vector2(960, 500)
	if char_instance.get_parent() != self:
		add_child(char_instance)
	char_instance.set_active(true)

func _setup_gunner_female() -> void:
	if not is_instance_valid(Gunner_female.instance):
		Gunner_female._initialize(get_tree().root)
	var char_instance = Gunner_female.instance
	var cur = char_instance.get_parent()
	if cur and cur != self:
		cur.remove_child(char_instance)
	if not char_instance.stats:
		char_instance.stats = preload("res://config/stats/f_gunner_base.tres")
	char_instance.position = Vector2(960, 500)
	if char_instance.get_parent() != self:
		add_child(char_instance)
	char_instance.set_active(true)

func _setup_f_priest() -> void:
	if not is_instance_valid(F_Priest.instance):
		F_Priest._initialize(get_tree().root)
	var char_instance = F_Priest.instance
	var cur = char_instance.get_parent()
	if cur and cur != self:
		cur.remove_child(char_instance)
	if not char_instance.stats:
		char_instance.stats = preload("res://config/stats/atpriest_base.tres")
	char_instance.position = Vector2(960, 500)
	if char_instance.get_parent() != self:
		add_child(char_instance)
	char_instance.set_active(true)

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
