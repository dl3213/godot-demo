extends AnimatedSprite2D

# ============================================================
# 原型 B — 2x Sprite2D + frame_changed 信号同步
#
# 架构: 
#   AnimatedSprite2D (root)  ← 驱动帧索引 & 播放身体动画
#     ├─ Sprite2D "BodySprite"  ← 身体纹理 (centered)
#     └─ Sprite2D "CoatSprite"  ← 上衣纹理 + 偏移 (not centered)
#
# 帧同步: frame_changed 信号 → 更新两个 Sprite2D
# 偏移公式: offset = (coat.x - body.x) - body.w/2
# ============================================================

# ── 节点引用 ──────────────────────────────────────────────
@onready var body_sprite: Sprite2D = $BodySprite
@onready var coat_sprite: Sprite2D = $CoatSprite

# ── 坐标数据 ──────────────────────────────────────────────
var body_coords: Array[Dictionary] = []
var coat_coords: Array[Dictionary] = []

# ── 纹理缓存 ──────────────────────────────────────────────
var body_textures: Dictionary = {}   # int actual_idx → Texture2D
var coat_textures: Dictionary = {}   # int actual_idx → Texture2D

# ── 路径配置 ──────────────────────────────────────────────
const BODY_ANIM_DIR: String = "res://assets/static/dnf/swordman/animation/basic/Stay/"
const COAT_FRAMES_DIR: String = "res://assets/static/dnf/swordman/equipment/coat/frames/"
const BODY_COORDS_PATH: String = "res://assets/static/dnf/swordman/data/body_coords.json"
const COAT_COORDS_PATH: String = "res://assets/static/dnf/swordman/equipment/coat/coords.json"

# Stay 动画帧范围 (对应 body_coords.json 中的索引)
const STAY_START_IDX: int = 90
const STAY_FRAME_COUNT: int = 6


# ── 生命周期 ──────────────────────────────────────────────
func _ready() -> void:
	_load_coords_json()
	_load_textures()
	_build_sprite_frames()
	
	# 连接 frame_changed 信号同步 Sprite2D
	frame_changed.connect(_on_frame_changed)
	
	# 初始帧同步
	_on_frame_changed()
	
	# 开始播放
	play("Stay")


# ── JSON 坐标加载 ─────────────────────────────────────────
func _load_coords_json() -> void:
	# 身体坐标
	var file := FileAccess.open(BODY_COORDS_PATH, FileAccess.READ)
	if file:
		var json := JSON.new()
		var err := json.parse(file.get_as_text())
		if err == OK:
			var data: Dictionary = json.data
			body_coords.assign(data["frames"] as Array)
		else:
			push_error("解析 body_coords.json 失败: ", json.get_error_message())
	else:
		push_error("无法打开 body_coords.json")
	
	# 上衣坐标
	file = FileAccess.open(COAT_COORDS_PATH, FileAccess.READ)
	if file:
		var json := JSON.new()
		var err := json.parse(file.get_as_text())
		if err == OK:
			var data: Dictionary = json.data
			coat_coords.assign(data["frames"] as Array)
		else:
			push_error("解析 coat/coords.json 失败: ", json.get_error_message())
	else:
		push_error("无法打开 coat/coords.json")


# ── 纹理加载 ──────────────────────────────────────────────
func _load_textures() -> void:
	# 身体帧纹理 (Stay: 90~95)
	for i in STAY_START_IDX:
		pass  # 跳过无效
	for i in range(STAY_START_IDX, STAY_START_IDX + STAY_FRAME_COUNT):
		var path := BODY_ANIM_DIR.path_join("%04d.png" % i)
		var tex := load(path) as Texture2D
		if tex:
			body_textures[i] = tex
		else:
			push_warning("身体纹理缺失: ", path)
	
	# 上衣帧纹理 (仅 90~95 实际存在)
	for i in range(STAY_START_IDX, STAY_START_IDX + STAY_FRAME_COUNT):
		var path := COAT_FRAMES_DIR.path_join("%04d.png" % i)
		var tex := load(path) as Texture2D
		if tex:
			coat_textures[i] = tex
		# 缺帧不报错 → coat_sprite.texture = null 透明显示


# ── SpriteFrames 构建 ─────────────────────────────────────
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


# ── 帧同步处理 ────────────────────────────────────────────
func _on_frame_changed() -> void:
	# AnimatedSprite2D.frame 是 0-indexed 在当前动画内
	var actual_idx: int = STAY_START_IDX + frame
	
	if actual_idx >= body_coords.size():
		return
	
	var b: Dictionary = body_coords[actual_idx]
	
	# ── 更新身体 Sprite2D ──
	if body_textures.has(actual_idx):
		body_sprite.texture = body_textures[actual_idx]
		body_sprite.centered = true
	
	# ── 更新上衣 Sprite2D ──
	if coat_textures.has(actual_idx) and actual_idx < coat_coords.size():
		var c: Dictionary = coat_coords[actual_idx]
		
		coat_sprite.texture = coat_textures[actual_idx]
		coat_sprite.centered = false
		
		# 偏移公式: offset = (coat.x - body.x) - body.w/2
		var offset_x: float = (float(c.x) - float(b.x)) - float(b.w) / 2.0
		var offset_y: float = (float(c.y) - float(b.y)) - float(b.h) / 2.0
		coat_sprite.position = Vector2(offset_x, offset_y)
	else:
		# 缺帧降级: 非 Stay 状态下 coat 透明显示（不报错）
		coat_sprite.texture = null
		coat_sprite.position = Vector2.ZERO
