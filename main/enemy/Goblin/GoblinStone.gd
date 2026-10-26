class_name GoblinStone extends HitBox
## 86原石头OBJ/ANI/PTL。飞行沿现有二维目标投影，不冒充完整三维弹道。
const Debris := preload("res://main/enemy/Goblin/GoblinStoneDebris.gd")
const Geometry := preload("res://main/player/BoxGeometry.gd")
static var definition: Dictionary = {}
static var prepared: Array = []
static var fragments: Array = []
static var hit_sound: AudioStream
var velocity := Vector2.ZERO
var _age := 0.0
var _life := 1.2
var _finished := false
var _visual: Node2D

static func prepare(data: Dictionary) -> void:
	if not prepared.is_empty(): return
	definition = data
	for frame: Dictionary in data.motion.frames:
		prepared.append(_prepare_image("sprite/"+str(frame.path),int(frame.param)))
	var path := "sprite/monster/goblin/passiveobject/throwstonedestroy.img"
	for index in 2: fragments.append(_prepare_image(path,index))
	hit_sound = DnfRuntimeAssets.packed_sound_stream("sounds_effect.npk","staff_hit.ogg","Goblin")

static func _prepare_image(path: String, index: int) -> Dictionary:
	var source: Array = DnfRuntimeAssets.img_frames_by_path(path,"Goblin")
	var entry: Dictionary = source[index]
	return {"texture":DnfRuntimeAssets.img_frame_texture(path,index,"Goblin"),"crop":Vector2(float(entry.x),float(entry.y))}

func _ready() -> void:
	super._ready()
	if definition.is_empty(): prepare(ConfigStore.read_dict("res://main/enemy/Goblin/native_goblin.json").stone)
	collision_layer = CombatLayers.ENEMY_ATTACK
	collision_mask = CombatLayers.PLAYER_HURT
	segment_ledger = true
	guard_current_shapes = true
	set_attack_segment(true,"stone")
	var refs: Array = HitFeedback.data().get("objects", {}).get("goblin_stone", [])
	if not refs.is_empty(): feedback_snapshot = HitFeedback.for_enemy("", self, true, str(refs[0]))
	_life = float(definition.particle["life time"][0])/1000.0
	_visual = Node2D.new()
	_visual.name = "VisualRoot"
	add_child(_visual)
	var sprite := Sprite2D.new()
	sprite.name = "Visual"
	sprite.centered = false
	sprite.texture = prepared[0].texture
	var frame: Dictionary = definition.motion.frames[0]
	sprite.position = Vector2(float(frame.x),float(frame.y))+Vector2(prepared[0].crop)
	_visual.add_child(sprite)
	var shape := CollisionShape2D.new()
	var rect: Rect2 = Geometry.ani_rect(definition.motion.frames[0].attack_box[0])
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	shape.position = rect.get_center()
	add_child(shape)
	hit_landed.connect(_landed)
	add_to_group("enemy_projectiles")
	z_index = 200

func _process(delta: float) -> void:
	if _finished: return
	position += velocity*delta
	_age += delta
	var cycle: float = maxf(1.0,float(definition.motion.frames[0].delay))/1000.0
	_visual.rotation = fmod(_age/cycle,1.0)*float(definition.motion.frames[1].rotation)
	if _age >= _life: _finish()

func _landed(_target: Node, _damage: float) -> void:
	if _finished: return
	if hit_sound != null: get_tree().root.get_node("EventBus").sfx_play_stream.emit(hit_sound,-6.0,0.0)
	_finish()

func _finish() -> void:
	if _finished: return
	_finished = true
	set_attack_segment(false,"")
	_spawn_debris.call_deferred()

func _spawn_debris() -> void:
	if not is_inside_tree(): return
	var debris := Debris.new()
	debris.frames = fragments
	debris.source = definition.destroy
	get_parent().add_child(debris)
	debris.global_position = global_position
	queue_free()
