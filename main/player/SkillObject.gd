extends Node2D
## 世界锚点的独立技能表现对象。帧绘制统一委托 NativeSkillEffects，
## 避免世界对象与角色挂接轨道对镜像、旋转、缩放、加法透明度采用两套口径。
## 对象时钟不继承角色之后的攻速/顿帧；判定由各技能的攻击对象负责。

const Effects := preload("res://main/player/NativeSkillEffects.gd")

var player: Node2D
var tracks: Array[Dictionary] = []
var elapsed_ms: float = 0.0
var life_ms: float = 0.0
var renderer: Node2D

func setup(owner_player: Node2D, definitions: Array, point: Vector2, facing: float) -> void:
	player = owner_player
	top_level = true
	global_position = point
	# 工程映射：世界对象冻结出生朝向，避免施法者转身使已生成的法阵镜像。
	for definition: Dictionary in definitions:
		if not definition.has("ani") or not definition.has("frames"):
			continue
		var track: Dictionary = definition.duplicate(true)
		track["object_space"] = true
		track["flip_h_override"] = facing < 0.0
		track["detached"] = false
		tracks.append(track)
		var duration: float = 0.0
		for frame: Dictionary in track.get("frames", []):
			duration += maxf(1.0, float(frame.get("delay", 1.0)))
		var lifetime: float = float(track.get("lifetime_ms", duration))
		life_ms = maxf(life_ms, float(track.get("start_ms", 0.0)) + lifetime)
	renderer = Effects.new()
	add_child(renderer)
	renderer.set("follow_owner_clock", false)
	var shared: Node = owner_player.get("_native_effect_player")
	if is_instance_valid(shared):
		renderer.call("use_texture_cache", shared.get("_cache"))
	renderer.call("play_tracks", owner_player, tracks)
	# 由本对象统一推进，防止子播放器再推进一次。
	renderer.set_process(false)
	set_process(true)
	update_at(0.0)

func _process(delta: float) -> void:
	update_at(elapsed_ms + delta * 1000.0)

func update_at(time_ms: float) -> void:
	elapsed_ms = time_ms
	if not is_instance_valid(player):
		queue_free()
		return
	if is_instance_valid(renderer):
		renderer.call("update_at", time_ms)
	if elapsed_ms >= life_ms:
		retire()

func retire() -> void:
	hide()
	set_process(false)
	if is_instance_valid(renderer):
		renderer.call("stop")
	queue_free()
