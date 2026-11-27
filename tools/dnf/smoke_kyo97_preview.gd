extends SceneTree
## KOF97 Kyo 预览数据门禁：加载 .tmp/kof97/out 的 atlas + JSON，验证三套动画的
## 帧数 / 矩形 / 时长 / 锚点 / 循环规则，并模拟推进。
## 数据由 .tmp/kof97_export.py 生成；缺失时打印 SKIP 并以 0 退出（不阻塞干净 clone 的门禁）。
## 判据：KYO97 PREVIEW DONE fail=0。

const DATA_PATH := "res://.tmp/kof97/out/kyo97.json"
const ATLAS_PATH := "res://.tmp/kof97/out/kyo97_atlas.png"

var fails: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func load_json() -> Variant:
	var text: String = FileAccess.get_file_as_string(DATA_PATH)
	if text.is_empty():
		return null
	return JSON.parse_string(text)

func step_animation(anim: Dictionary, state: Dictionary, dt_ms: float) -> void:
	var frames: Array = anim.get("frames", [])
	if frames.is_empty():
		return
	state.elapsed_ms += dt_ms
	while state.elapsed_ms >= float(frames[state.index].duration_ms):
		state.elapsed_ms -= float(frames[state.index].duration_ms)
		state.index += 1
		if state.index >= frames.size():
			if bool(anim.get("loop", false)):
				state.index = 0
			else:
				state.index = frames.size() - 1
				state.done = true
				state.elapsed_ms = 0.0
				break

func run() -> void:
	if not FileAccess.file_exists(DATA_PATH) or not FileAccess.file_exists(ATLAS_PATH):
		print("KYO97 PREVIEW SKIP (run .tmp/kof97_export.py first)")
		quit(0)
		return
	var doc: Variant = load_json()
	check(doc is Dictionary, "JSON 可解析")
	if not (doc is Dictionary):
		print("KYO97 PREVIEW DONE fail=", fails)
		quit(1)
		return
	var data: Dictionary = doc
	check(str(data.get("character", "")) == "Kyo Kusanagi", "角色名 = Kyo Kusanagi")
	check(str(data.get("atlas", "")) == "kyo97_atlas.png", "atlas 文件名")
	var atlas_size: Array = data.get("atlas_size", [])
	check(atlas_size.size() == 2 and int(atlas_size[0]) > 0 and int(atlas_size[1]) > 0,
		"atlas 尺寸有效")
	var image: Image = Image.load_from_file(ProjectSettings.globalize_path(ATLAS_PATH))
	check(image != null, "atlas PNG 可加载")
	if image == null:
		print("KYO97 PREVIEW DONE fail=", fails)
		quit(1)
		return
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	check(texture != null, "atlas 纹理可创建")

	var expected := {"idle": 16, "walk": 6, "attack": 2}
	var animations: Dictionary = data.get("animations", {})
	check(animations.size() == 3, "三套动画")
	for name: String in expected.keys():
		var anim: Dictionary = animations.get(name, {})
		check(not anim.is_empty(), "%s 存在" % name)
		var frames: Array = anim.get("frames", [])
		check(frames.size() == int(expected[name]), "%s 帧数 = %d（实际 %d）" % [name, expected[name], frames.size()])
		check(bool(anim.get("loop", false)) == (name != "attack"),
			"%s 循环规则" % name)
		for i in frames.size():
			var frame: Dictionary = frames[i]
			var rect_data: Array = frame.get("rect", [])
			check(rect_data.size() == 4, "%s[%d] rect 四元组" % [name, i])
			if rect_data.size() != 4:
				continue
			var rect := Rect2(float(rect_data[0]), float(rect_data[1]),
				float(rect_data[2]), float(rect_data[3]))
			check(rect.position.x >= 0 and rect.position.y >= 0
				and rect.end.x <= image.get_width() and rect.end.y <= image.get_height(),
				"%s[%d] rect 在 atlas 内" % [name, i])
			check(float(frame.get("duration_ms", 0.0)) > 0.0, "%s[%d] 时长 >0" % [name, i])
			var offset: Array = frame.get("offset", [])
			check(offset.size() == 2, "%s[%d] offset 二元组" % [name, i])
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = rect
			check(atlas.get_size() == Vector2(rect.size.x, rect.size.y),
				"%s[%d] AtlasTexture 区域尺寸" % [name, i])

	var idle: Dictionary = animations.get("idle", {})
	var idle_frames: Array = idle.get("frames", [])
	if not idle_frames.is_empty():
		var state := {"index": 0, "elapsed_ms": 0.0, "done": false}
		var total: float = 0.0
		for frame: Dictionary in idle_frames:
			total += float(frame.duration_ms)
		step_animation(idle, state, total + 10.0)
		check(not bool(state.done) and int(state.index) < idle_frames.size(),
			"idle 循环回到帧内")
	var attack: Dictionary = animations.get("attack", {})
	if not attack.get("frames", []).is_empty():
		var state2 := {"index": 0, "elapsed_ms": 0.0, "done": false}
		var total2: float = 0.0
		for frame: Dictionary in attack.frames:
			total2 += float(frame.duration_ms)
		step_animation(attack, state2, total2 + 10.0)
		check(bool(state2.done), "attack 播完停止")
		check(int(state2.index) == attack.frames.size() - 1, "attack 停在最后一帧")

	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.region_enabled = true
	if not idle_frames.is_empty():
		var rect_data: Array = idle_frames[0].rect
		sprite.region_rect = Rect2(float(rect_data[0]), float(rect_data[1]),
			float(rect_data[2]), float(rect_data[3]))
	check(sprite.texture == texture and sprite.region_enabled, "Sprite2D 可挂 atlas")
	root.add_child(sprite)
	sprite.queue_free()

	print("KYO97 PREVIEW DONE fail=", fails)
	quit(0 if fails == 0 else 1)
