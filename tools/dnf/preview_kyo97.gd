extends SceneTree
## KOF97 Kyo 图形预览（实验）：读取 .tmp/kof97/out 的 atlas + JSON，自动循环
## idle → walk → attack。运行：
##   & 'C:\Workspace\4dev\godot\Godot_v4.7-stable_win64.exe' --path . --script tools/dnf/preview_kyo97.gd
## 键 1/2/3 切换 idle/walk/attack，Esc 退出。数据由 .tmp/kof97_export.py 生成。

const DATA_PATH := "res://.tmp/kof97/out/kyo97.json"
const ATLAS_PATH := "res://.tmp/kof97/out/kyo97_atlas.png"
const AUTO_CYCLE_MS := 3000.0

var data: Dictionary = {}
var texture: ImageTexture = null
var sprite: Sprite2D = null
var label: Label = null
var anim_name: String = "idle"
var frame_index: int = 0
var frame_elapsed_ms: float = 0.0
var auto_elapsed_ms: float = 0.0
var auto_mode: bool = true

func _initialize() -> void:
	call_deferred("setup")

func setup() -> void:
	if not FileAccess.file_exists(DATA_PATH) or not FileAccess.file_exists(ATLAS_PATH):
		print("preview data missing: run .tmp/kof97_export.py first")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not (parsed is Dictionary):
		print("invalid kyo97.json")
		quit(1)
		return
	data = parsed
	var image: Image = Image.load_from_file(ProjectSettings.globalize_path(ATLAS_PATH))
	if image == null:
		print("invalid atlas")
		quit(1)
		return
	texture = ImageTexture.create_from_image(image)
	DisplayServer.window_set_size(Vector2i(640, 480))
	RenderingServer.set_default_clear_color(Color(0.16, 0.16, 0.18))
	sprite = Sprite2D.new()
	sprite.centered = false
	root.add_child(sprite)
	label = Label.new()
	label.position = Vector2(16, 16)
	label.add_theme_font_size_override("font_size", 18)
	root.add_child(label)
	_play("idle")

func _play(name: String) -> void:
	if not data.get("animations", {}).has(name):
		return
	anim_name = name
	frame_index = 0
	frame_elapsed_ms = 0.0
	auto_elapsed_ms = 0.0
	_apply_frame()

func _apply_frame() -> void:
	var anim: Dictionary = data.get("animations", {}).get(anim_name, {})
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return
	frame_index = clampi(frame_index, 0, frames.size() - 1)
	var frame: Dictionary = frames[frame_index]
	var rect_data: Array = frame.get("rect", [0, 0, 16, 16])
	var offset: Array = frame.get("offset", [0, 0])
	sprite.texture = texture
	sprite.region_enabled = true
	sprite.region_rect = Rect2(float(rect_data[0]), float(rect_data[1]),
		float(rect_data[2]), float(rect_data[3]))
	sprite.position = Vector2(320.0 + float(offset[0]), 400.0 + float(offset[1]))
	label.text = "%s  %d/%d  (1 idle / 2 walk / 3 attack, Esc quit)" % [
		anim_name, frame_index + 1, frames.size()]

func _process(delta: float) -> bool:
	if sprite == null:
		return false
	if Input.is_key_pressed(KEY_ESCAPE):
		quit(0)
		return true
	if Input.is_key_pressed(KEY_1):
		auto_mode = false
		if anim_name != "idle":
			_play("idle")
	if Input.is_key_pressed(KEY_2):
		auto_mode = false
		if anim_name != "walk":
			_play("walk")
	if Input.is_key_pressed(KEY_3):
		auto_mode = false
		if anim_name != "attack":
			_play("attack")
	if auto_mode:
		auto_elapsed_ms += delta * 1000.0
		if auto_elapsed_ms >= AUTO_CYCLE_MS:
			auto_elapsed_ms = 0.0
			if anim_name == "idle":
				_play("walk")
			elif anim_name == "walk":
				_play("attack")
			else:
				_play("idle")
	var anim: Dictionary = data.get("animations", {}).get(anim_name, {})
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return false
	frame_elapsed_ms += delta * 1000.0
	var duration: float = maxf(16.0, float(frames[frame_index].get("duration_ms", 100.0)))
	while frame_elapsed_ms >= duration:
		frame_elapsed_ms -= duration
		frame_index += 1
		if frame_index >= frames.size():
			if bool(anim.get("loop", false)):
				frame_index = 0
			else:
				frame_index = frames.size() - 1
				frame_elapsed_ms = 0.0
				if auto_mode:
					anim_name = "idle"
					frame_index = 0
					auto_elapsed_ms = AUTO_CYCLE_MS - 1.0
				break
		_apply_frame()
	_apply_frame()
	return false
