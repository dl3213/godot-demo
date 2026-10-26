extends "res://main/combat/Bullet.gd"
## 普通弹使用原OBJ/ANI素材；命中/伤害继续走项目Bullet/HurtBox。
## 根Y沿既有地面判定带；视觉独立按原生Z投影，不更改角色根/47px。
const Visual := preload("res://main/player/Gunner_female/GunnerShotVisual.gd")
const Geometry := preload("res://main/player/BoxGeometry.gd")
var presentation: Dictionary
var prepared: Array
var visual_offset: Vector2
var visual: Visual
var age: float = 0.0
var lifetime: float = 0.0
var fall_speed: float = 0.0
var native_z: float = 0.0
var airborne: bool = false

func setup_native(owner_player: Node2D, facing: float, definition: Dictionary, assets: Array, offset: Vector2, z: float, from_air: bool = false) -> void:
	airborne = from_air
	presentation = definition
	prepared = assets
	visual_offset = offset
	native_z = z
	lifetime = float(definition.life_ms) * 0.001
	var pitch: float = deg_to_rad(-float(definition.rotation_angle[1]))
	var velocity: float = float(definition.x_speed)
	fall_speed = velocity * sin(pitch)
	var boxes: Array = []
	for frame: Dictionary in definition.tracks[0].frames:
		var projected: Array = []
		for rect: Rect2 in Geometry.ani_rects(frame.get("attack_box", [])):
			projected.append({"x":rect.position.x,"y":rect.position.y,"w":rect.size.x,"h":rect.size.y})
		boxes.append(projected)
	# 手炮没有飞行贴图/速度；保留静态原生两帧判定，禁止把炮焰当弹丸。
	setup(owner_player, Vector2(facing,0), velocity * cos(pitch), maxf(1.0,velocity*lifetime),1.0,12.0,null,"native",boxes)
	var paths: Array = HitFeedback.data().get("objects", {}).get(str(definition.get("object", "")), [])
	if not paths.is_empty():
		feedback_snapshot = HitFeedback.for_player(owner_player, "", str(paths[0]), true)
		var kind: String = owner_player.call("_get_weapon_type")
		# 普通弹的etc是原生自定义命中分支，不能强行套近战斩击火花。
		var slug := str(definition.get("object", "")).get_file()
		var aim := "jump" if slug.begins_with("jump") else "down" if slug.begins_with("down") else "up"
		var custom := str(CombatImpact.data().get("gunner_normal_hits", {}).get(kind, {}).get(aim, ""))
		if not custom.is_empty():
			feedback_snapshot.visual.custom_clip = custom
			# Up/DownDefault已各自选原斜向图；只有ac0510的手弩附着图另设飞行角。
			feedback_snapshot.visual.custom_rotation = deg_to_rad(-float(definition.rotation_angle[1])) if kind == "bowgun" else 0.0
			feedback_snapshot.visual.follow_target = kind == "bowgun"
		feedback_snapshot.facing = facing
		var ids: Array = HitFeedback.data().roles.Gunner_female.get("bullet_hit_groups", {}).get(kind, [])
		if not ids.is_empty() and not bool(HitFeedback.data().attacks[str(paths[0])].audio_override):
			feedback_snapshot.hit_audio = str(ids[0]) # 普通子弹；不凭“末枪”伪造爆头事件。

func _ready() -> void:
	super._ready()
	visual = Visual.new()
	visual.prepared = prepared
	visual.facing = _facing_sign
	visual.hold_last = true
	visual.position = visual_offset
	visual.rotation = deg_to_rad(-float(presentation.rotation_angle[1])) * _facing_sign
	add_child(visual)
	visual.set_process(false)

func _physics_process(delta: float) -> void:
	age += delta
	super._physics_process(delta)
	visual.advance(delta)
	if airborne:
		global_position.y += fall_speed * delta # 同一高度投影移动判定，不在空中沿地面立即命中。
	visual.position = visual_offset + Vector2(0, 0 if airborne else fall_speed * age)
	_update_box_frame(visual.frame_index)
	if age >= lifetime or (fall_speed > 0.0 and fall_speed * age >= native_z):
		_despawn("原PTL寿命/落地")

func _update_box_frame(frame_idx: int) -> void:
	if not _using_boxes:
		return
	var boxes: Array = _boxes[mini(frame_idx, _boxes.size()-1)]
	for i in _box_shapes.size():
		var col: CollisionShape2D = _box_shapes[i]
		col.disabled = i >= boxes.size()
		if col.disabled:
			continue
		var box: Dictionary = boxes[i]
		var center := Vector2(float(box.x)+float(box.w)*0.5,float(box.y)+float(box.h)*0.5)
		col.position = Vector2(center.x * _facing_sign, center.y)
		(col.shape as RectangleShape2D).size = Vector2(float(box.w),float(box.h))
