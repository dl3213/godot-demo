extends AnimatedSprite2D

# ============================================================
#
#
# ============================================================

@onready var body_sprite: Sprite2D = $BodySprite
@onready var coat_sprite: Sprite2D = $CoatSprite

var body_coords: Array[Dictionary] = []
var coat_coords: Array[Dictionary] = []

var body_textures: Dictionary = {}   # int actual_idx → Texture2D
var coat_textures: Dictionary = {}   # int actual_idx → Texture2D

const BODY_ANIM_DIR: String = "res://assets/dnf/GhostKnight_male/animation/basic/Stay/"
const COAT_FRAMES_DIR: String = "res://assets/dnf/GhostKnight_male/equipment/coat/frames/"
const MASTER_JSON_PATH: String = "res://main/player/GhostKnight_male/GhostKnight_male.json"

const STAY_START_IDX: int = 90
const STAY_FRAME_COUNT: int = 6


func _ready() -> void:
	_load_coords_json()
	_load_textures()
	_build_sprite_frames()
	
	frame_changed.connect(_on_frame_changed)
	
	_on_frame_changed()
	
	play("Stay")


func _load_coords_json() -> void:
	var file := FileAccess.open(MASTER_JSON_PATH, FileAccess.READ)
	if not file:
		push_error("无法打开 GhostKnight_male.json")
		return

	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	if err != OK:
		push_error("解析 GhostKnight_male.json 失败: ", json.get_error_message())
		return

	var data: Dictionary = json.data
	if data.has("body_coords"):
		body_coords.assign(data["body_coords"] as Array)
	else:
		push_error("GhostKnight_male.json 缺少 body_coords")
	if data.has("coat_coords"):
		coat_coords.assign(data["coat_coords"] as Array)
	else:
		push_error("GhostKnight_male.json 缺少 coat_coords")


func _load_textures() -> void:
	for i in STAY_START_IDX:
		pass
	for i in range(STAY_START_IDX, STAY_START_IDX + STAY_FRAME_COUNT):
		var path := BODY_ANIM_DIR.path_join("%04d.png" % i)
		var tex := load(path) as Texture2D
		if tex:
			body_textures[i] = tex
		else:
			push_warning("身体纹理缺失: ", path)
	
	for i in range(STAY_START_IDX, STAY_START_IDX + STAY_FRAME_COUNT):
		var path := COAT_FRAMES_DIR.path_join("%04d.png" % i)
		var tex := load(path) as Texture2D
		if tex:
			coat_textures[i] = tex


func _build_sprite_frames() -> void:
	var sf := SpriteFrames.new()
	sf.add_animation("Stay")
	sf.set_animation_speed("Stay", 8.0)
	sf.set_animation_loop("Stay", true)
	
	for i in range(STAY_START_IDX, STAY_START_IDX + STAY_FRAME_COUNT):
		if body_textures.has(i):
			sf.add_frame("Stay", body_textures[i])
	
	sprite_frames = sf
	animation = "Stay"


func _on_frame_changed() -> void:
	var actual_idx: int = STAY_START_IDX + frame
	
	if actual_idx >= body_coords.size():
		return
	
	var b: Dictionary = body_coords[actual_idx]
	
	if body_textures.has(actual_idx):
		body_sprite.texture = body_textures[actual_idx]
		body_sprite.centered = true
	
	if coat_textures.has(actual_idx) and actual_idx < coat_coords.size():
		var c: Dictionary = coat_coords[actual_idx]
		
		coat_sprite.texture = coat_textures[actual_idx]
		coat_sprite.centered = false
		
		var offset_x: float = (float(c.x) - float(b.x)) - float(b.w) / 2.0
		var offset_y: float = (float(c.y) - float(b.y)) - float(b.h) / 2.0
		coat_sprite.position = Vector2(offset_x, offset_y)
	else:
		coat_sprite.texture = null
		coat_sprite.position = Vector2.ZERO
