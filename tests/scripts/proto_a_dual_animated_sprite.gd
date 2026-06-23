extends Node2D

## 原型 A — 双 AnimatedSprite2D 动画轨道同步测试
## 两个 AnimatedSprite2D 共享同一 SpriteFrames 资源
## body_sprite 驱动动画/帧变化，coat_sprite 通过信号同步跟随

const ANIM_CLIPS_PATH: String = "res://assets/static/dnf/swordman/data/anim_clips.json"
const BODY_ANIM_DIR: String = "res://assets/static/dnf/swordman/animation/basic/Stay"
const COAT_ANIM_DIR: String = "res://assets/static/dnf/swordman/equipment/coat/frames"

@onready var body_sprite: AnimatedSprite2D = $BodySprite
@onready var coat_sprite: AnimatedSprite2D = $CoatSprite

# ── 生命周期 ──────────────────────────────────────────────

func _ready() -> void:
	var sf: SpriteFrames = _build_shared_sprite_frames()
	if sf == null:
		push_error("SpriteFrames 构建失败")
		return

	# 两个精灵共享同一 SpriteFrames 资源
	body_sprite.sprite_frames = sf
	coat_sprite.sprite_frames = sf

	# 连接信号：body → coat 同步
	body_sprite.frame_changed.connect(_on_body_frame_changed)
	if body_sprite.has_signal("animation_changed"):
		body_sprite.animation_changed.connect(_on_body_animation_changed)

	# 启动动画
	body_sprite.play("body_stay")
	coat_sprite.play("coat_stay")

	print("=== 原型 A 已启动 — 双轨动画同步 ===")
	print("  body_stay 帧数: ", sf.get_frame_count("body_stay"))
	print("  coat_stay 帧数: ", sf.get_frame_count("coat_stay"))
	print("  FPS: ", sf.get_animation_speed("body_stay"))
	print("  Loop: ", sf.get_animation_loop("body_stay"))

# ── 信号回调：帧同步 ──────────────────────────────────────

func _on_body_frame_changed() -> void:
	coat_sprite.frame = body_sprite.frame

# ── 信号回调：动画同步 ─────────────────────────────────────

func _on_body_animation_changed(anim_name: String) -> void:
	# coat 动画名映射：body_stay → coat_stay
	var coat_anim: String = anim_name.replace("body_", "coat_")
	if coat_sprite.sprite_frames.has_animation(coat_anim):
		coat_sprite.play(coat_anim)
	else:
		coat_sprite.stop()

# ── SpriteFrames 构建 ─────────────────────────────────────

func _build_shared_sprite_frames() -> SpriteFrames:
	var sf := SpriteFrames.new()

	# 1. 构建 body_stay 动画
	var body_ok := _build_body_animation(sf)
	if not body_ok:
		return null

	# 2. 构建 coat_stay 动画
	_build_coat_animation(sf)

	return sf


func _build_body_animation(sf: SpriteFrames) -> bool:
	"""从 anim_clips.json 读取 Stay 配置，加载身体帧"""
	var clip := _load_stay_clip()
	if clip.is_empty():
		return false

	var start: int = clip.get("start", 90)
	var count: int = clip.get("count", 6)
	var fps: float = clip.get("fps", 8.0)
	var loop: bool = clip.get("loop", true)

	sf.add_animation("body_stay")
	sf.set_animation_speed("body_stay", fps)
	sf.set_animation_loop("body_stay", loop)

	for i in range(start, start + count):
		var tex_path: String = BODY_ANIM_DIR.path_join("%04d.png" % i)
		var tex := load(tex_path) as Texture2D
		if tex:
			sf.add_frame("body_stay", tex)
		else:
			push_warning("身体帧加载失败: " + tex_path)

	if sf.get_frame_count("body_stay") == 0:
		push_error("身体动画无有效帧")
		return false

	return true


func _build_coat_animation(sf: SpriteFrames) -> void:
	"""加载 coat 帧（如不存在则降级）"""
	sf.add_animation("coat_stay")
	sf.set_animation_speed("coat_stay", 8.0)
	sf.set_animation_loop("coat_stay", true)

	var dir := DirAccess.open(COAT_ANIM_DIR)
	if not dir:
		push_warning("上衣帧目录不存在，测试缺帧降级模式: " + COAT_ANIM_DIR)
		return

	# 按文件名排序
	dir.list_dir_begin()
	var files: Array[String] = []
	var f_name := dir.get_next()
	while f_name != "":
		if f_name.ends_with(".png"):
			files.append(f_name)
		f_name = dir.get_next()
	dir.list_dir_end()
	files.sort()

	if files.is_empty():
		push_warning("上衣帧目录无 PNG 文件，测试缺帧降级模式")
		return

	for f_name in files:
		var tex_path: String = COAT_ANIM_DIR.path_join(f_name)
		var tex := load(tex_path) as Texture2D
		if tex:
			sf.add_frame("coat_stay", tex)

	var frame_count: int = sf.get_frame_count("coat_stay")
	if frame_count == 0:
		push_warning("上衣动画无有效帧，测试缺帧降级模式")
	else:
		print("  加载上衣帧数: ", frame_count)


func _load_stay_clip() -> Dictionary:
	"""从 anim_clips.json 读取 Stay 动画配置"""
	var file := FileAccess.open(ANIM_CLIPS_PATH, FileAccess.READ)
	if not file:
		push_error("无法读取动画配置: " + ANIM_CLIPS_PATH)
		return {}

	var json_text := file.get_as_text()
	var json := JSON.new()
	var parse_err := json.parse(json_text)
	if parse_err != OK:
		push_error("解析 anim_clips.json 失败: " + json.get_error_message())
		return {}

	var clips: Dictionary = json.data
	if not clips.has("Stay"):
		push_error("anim_clips.json 缺少 Stay 配置")
		return {}

	return clips["Stay"] as Dictionary
