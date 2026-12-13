class_name CombatCamera extends Node
## 86 8e09b0/8e0ae0：等幅整数随机偏移，最新请求替换，结束归零。
var camera: Camera2D
var amplitude := 0
var duration_ms := 0.0
var elapsed_ms := 0.0
var applied := Vector2.ZERO

## 以技能指定的焦点替换副本水平跟随点，场景相机仍负责边界与平滑。
static func follow_x(actor: Node2D) -> float:
	if actor.has_method("skill_camera_offset_x"):
		return actor.position.x + float(actor.call("skill_camera_offset_x"))
	return actor.position.x

static func request(actor: Node, event: String, animation_ms: float = -1.0) -> CombatCamera:
	var value: Dictionary = CombatImpact.data().get("camera_events", {}).get(event, {})
	if value.is_empty() or not is_instance_valid(actor) or not actor.is_inside_tree(): return null
	var current := actor.get_viewport().get_camera_2d()
	if not is_instance_valid(current): return null
	var controller: CombatCamera = current.get_node_or_null("CombatCamera")
	if controller == null:
		controller = CombatCamera.new()
		controller.name = "CombatCamera"
		current.add_child(controller)
		controller.camera = current
		controller.process_priority = 200
	controller.begin(int(value.amplitude), animation_ms if animation_ms >= 0.0 else float(value.duration_ms))
	return controller

func begin(amount: int, milliseconds: float) -> void:
	clear()
	amplitude = maxi(0,amount)
	duration_ms = maxf(0.0,milliseconds)
	elapsed_ms = 0.0
	set_process(amplitude>0 and duration_ms>0.0)

func _process(delta: float) -> void:
	advance(delta*1000.0)

func advance(milliseconds: float) -> void:
	if not is_instance_valid(camera) or not camera.is_current():
		clear()
		return
	elapsed_ms += milliseconds
	if elapsed_ms >= duration_ms:
		clear()
		return
	# 只撤回本控制器上次偏移，保留场景已有offset；不改相机位置/边界或HUD。
	camera.offset -= applied
	applied = Vector2(randi_range(-amplitude,amplitude),randi_range(-amplitude,amplitude))
	camera.offset += applied

func clear() -> void:
	if is_instance_valid(camera): camera.offset -= applied
	applied = Vector2.ZERO
	amplitude = 0
	duration_ms = 0.0
	set_process(false)

func _exit_tree() -> void:
	clear()
