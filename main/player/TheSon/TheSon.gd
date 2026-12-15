extends "res://main/player/BasePlayerCharacter.gd"
## Body 控制动作和出弹时刻。双枪移动时，Stride 单独按步速播放走跑底模。
const BloodlineBullet := preload("res://main/player/TheSon/BloodlineBullet.gd")
const TheSonAudio := preload("res://main/player/TheSon/TheSonAudio.gd")
const BloodlineMagazine := preload("res://main/player/TheSon/BloodlineMagazine.gd")
const WeaponSwitch := preload("res://main/player/TheSon/WeaponSwitch.gd")

# 城镇过门会重建玩家，本次游戏内记住太子的选择，不写入角色存档。
static var _last_weapon_slot: int = 0

@onready var _body: AnimatedSprite2D = $Body
@onready var _rear: Sprite2D = $Body/RearArm
@onready var _front: Sprite2D = $Body/FrontArm
@onready var _stride: AnimatedSprite2D = $Body/Stride
@onready var _flash: Sprite2D = $Body/MuzzleFlash
@onready var _weapons: HBoxContainer = $WeaponHUD/Weapons
@onready var _magazine: BloodlineMagazine = $WeaponHUD/Magazine
@onready var _switch: WeaponSwitch = $WeaponSwitch
var _capacity: int
var _rounds: int
var _gait: State = State.Stay
var _weapon: StringName
var _motions: Dictionary
var _attacks: Dictionary = {}
var _sounds: TheSonAudio
var _last_melee_hit_sound: int = -1
var _bullet_hit_cooldown: float = 0.0


func configure(cid: String, title: String, motions: Dictionary) -> void:
	character_id = cid
	_char_name = cid
	$NameTag.text = title
	_motions = motions
	_motions[State.Stay].offset = $Body.offset


func _ready() -> void:
	set_process(false)
	add_to_group("player")
	CombatLayers.apply(self, "player")
	animated_sprite = _body
	box_painter = $BoxPainter
	var definition := ConfigStore.read_dict(box_painter.character_json)
	_anim_clips_data = definition.get("anim_clips", {})
	_capacity = int(_anim_clips_data.get("bloodline", {}).get("magazine_per_hand", 0))
	_rounds = _capacity
	_magazine.pressed.connect(_begin_reload)
	_sounds = TheSonAudio.new(get_tree().root.get_node_or_null("EventBus"), definition.get("sound_archive", ""))
	_attack_box_node().hit_landed.connect(_on_melee_hit_sound)
	for id: StringName in PlayerFactory.SON_WEAPONS:
		var attack := PlayerFactory.town_attack(id, _anim_clips_data.get(id, {}))
		if attack.is_empty() or (id == &"bloodline" and attack.accent_frames.is_empty()):
			push_warning("太子普攻清单或图集无效 " + id)
		else:
			_attacks[id] = attack
	_switch.configure(definition.weapon_switch, _anim_clips_data, _attacks)
	_skills_json_loaded = true
	_hotbar_json_loaded = true
	playable = PlayableScript.new(self)
	playable.facing_right = facing_right
	_sync_playable()
	for slot in PlayerFactory.SON_WEAPONS.size():
		var button := _weapons.get_child(slot) as Button
		button.pressed.connect(_select_weapon.bind(slot))
	_play_motion(State.Stay)
	_body.frame_changed.connect(_on_body_frame_changed)
	_body.animation_finished.connect(_on_motion_finished)
	_stride.frame_changed.connect(_sync_bloodline_layers)
	_select_weapon(_last_weapon_slot)
	_create_debug_node()
	if OS.is_debug_build():
		debug_node.visible = get_tree().debug_collisions_hint
		set_debug_boxes_visible(debug_node.visible)
	else:
		debug_node.process_mode = Node.PROCESS_MODE_DISABLED


func set_debug_boxes_visible(value: bool) -> void:
	super.set_debug_boxes_visible(value)
	# 只切换引擎对真实物理形状的绘制，过门判定始终启用。
	$BodyShape.visible = value


func debug_animation_name() -> String:
	if _switch.visible and not _body.visible:
		return "switch_" + str(_weapon)
	return "reload" if _is_reloading() else str(_weapon)


func debug_state_name() -> String:
	if _switch.visible and not _body.visible:
		return "Switch"
	if _attack_hit > 0 and current_state == State.Attack1:
		var action := "Slash" if _weapon == &"bodyguard" else "Punch"
		return "%s %d%s" % [action, _attack_hit, " Return" if _body.animation != _weapon else ""]
	return "Reload" if _is_reloading() else super.debug_state_name()


func debug_animation_frame() -> int:
	return _switch.frame if _switch.visible and not _body.visible else _body.frame


func _unhandled_input(event: InputEvent) -> void:
	# 按键事件只记一次，短按不丢失，长按产生的键盘重复不计入近战连段。
	if not _attacks.has(_weapon) or not event.is_action_pressed("attack"):
		return
	if _weapon == &"bloodline":
		_request_bloodline()
	elif _attacks[_weapon].has("segments"):
		_request_melee()


func _request_melee() -> void:
	if current_state != State.Attack1:
		_attack_hit = 1
		combo_step = 1
		_start_attack(Input.get_axis("left", "right"))
		return
	var segments: Array = _attacks[_weapon].segments
	if _attack_hit >= segments.size():
		return
	# 与 DNF 普攻一样只预存下一击。收势还没结束时，可从下一击起始帧接回。
	combo_step = _attack_hit + 1
	if _body.animation != _weapon:
		_body.play(_weapon)
		_body.frame = int(segments[_attack_hit].from)


func _advance_melee() -> void:
	var segments: Array = _attacks[_weapon].segments
	if _attack_hit >= segments.size() or _body.frame < int(segments[_attack_hit].from):
		return
	if combo_step > _attack_hit:
		_attack_hit += 1
		_melee_play_id += 1
	else:
		# 非攻击轨不参与判定，避免收势沿用最后一帧的攻击盒。
		_update_attack_hitbox("base", 0)
		_body.play(StringName("recover_%d" % _attack_hit))


func _request_bloodline() -> void:
	if _is_reloading():
		return
	if _rounds == 0:
		_begin_reload()
		return
	var flashes: PackedInt32Array = _attacks[_weapon].accent_frames
	if current_state == State.Attack1:
		# 收势时允许重新起手，射击过程中重复按键不加速。
		if _body.frame <= flashes[-1] + 1:
			return
	else:
		# 起手和换弹续射都沿用当前朝向，后退键不会改变第一轮的方向。
		_start_attack(0.0)
	_body.frame = flashes[0]


func _start_attack(horizontal: float) -> void:
	if not is_zero_approx(horizontal):
		playable.facing_right = horizontal > 0.0
	_sync_facing()
	if _weapon != &"bloodline":
		velocity = Vector2.ZERO
	_melee_play_id += 1
	_play_motion(State.Attack1)


func _physics_process(delta: float) -> void:
	_bullet_hit_cooldown = maxf(0.0, _bullet_hit_cooldown - delta)
	_sync_playable()
	playable.process_input(delta)
	if current_state == State.Attack1:
		if _weapon != &"bloodline":
			return
		var gait := _ground_step(delta, _gait)
		# Playable 先按方向键完成位移。按住 X 时保留上一帧朝向，松开当帧即可转身。
		if Input.is_action_pressed("attack"):
			playable.facing_right = facing_right
		var turned: bool = facing_right != playable.facing_right
		_sync_facing()
		if gait != _gait or turned:
			_set_stride(gait)
			_sync_bloodline_layers()
		if _stride.visible:
			# 后退只倒放步伐，双臂、闪光和换弹仍按原时序播放。
			var backwards := velocity.x * _facing_sign() < 0.0
			_stride.speed_scale = _stride_speed(gait) * (-1.0 if backwards else 1.0)
		if _is_reloading():
			var progress := (_body.frame + _body.frame_progress) / _body.sprite_frames.get_frame_count(&"reload")
			_magazine.update_display(_rounds, _capacity, progress)
			$ReloadDrops.advance(progress)
		return
	_play_motion(_ground_step(delta, current_state))
	_sync_facing()
	if current_state != State.Stay:
		_body.speed_scale = _stride_speed(current_state)


func _ground_step(delta: float, previous: State) -> State:
	# 与 DNF 地面输入一致。仅左右双击进入 Dash，上下键可继续调整纵深。
	var dashing := previous == State.Dash
	if not dashing:
		var tap: Vector2 = playable.poll_double_tap()
		if tap.x != 0.0:
			playable.dash_arm_dir = tap
			dashing = true
	if dashing and playable.is_dash_dir_held():
		# move_dash 通过朝向计算速度，反向跑动时要按双击方向逐帧传入。
		playable.facing_right = playable.dash_arm_dir.x > 0.0
		playable.move_dash(delta)
		return State.Dash
	playable.move(delta)
	return State.Stay if playable.move_dir.is_zero_approx() else State.Move


func _stride_speed(gait: State) -> float:
	# 步幅只驱动动画时钟，实际位移与斜向速度由 Playable 和 DnfSpeed 决定。
	var speed := absf(velocity.x) if not is_zero_approx(velocity.x) else absf(velocity.y)
	return speed / float(_motions[gait].pixels_per_second)


func _sync_facing() -> void:
	facing_right = playable.facing_right
	_body.flip_h = not facing_right
	_rear.flip_h = _body.flip_h
	_front.flip_h = _body.flip_h
	_stride.flip_h = _body.flip_h
	_flash.flip_h = _body.flip_h
	if _switch.visible:
		_switch.scale.x = -1.0 if _body.flip_h else 1.0


func _set_stride(gait: State) -> void:
	if gait == _gait:
		return
	_gait = gait
	_stride.visible = gait != State.Stay
	# 只隐藏站姿合成图，保留子层和 Body 的帧事件。
	_body.self_modulate.a = 0.0 if _stride.visible else 1.0
	if not _stride.visible:
		_stride.stop()
		_flash.hide()
		return
	_stride.offset = _motions[gait].offset
	_stride.sprite_frames = _motions[gait].frames
	_stride.play(&"base")
	if current_state == gait:
		_stride.set_frame_and_progress(_body.frame, _body.frame_progress)
		_stride.speed_scale = _body.speed_scale


func _attack_offset(motion: Dictionary) -> Vector2:
	# 攻击图集左右留白不同。镜像后仍以脚底为原点。
	var offset: Vector2 = motion.offset
	if _body.flip_h:
		var texture: Texture2D = motion.frames.get_frame_texture(_weapon, 0)
		offset.x = -texture.get_width() - offset.x
	return offset


func _play_motion(state: State) -> void:
	var attacking := state == State.Attack1
	var motion: Dictionary = _attacks[_weapon] if attacking else _motions[state]
	if _body.sprite_frames == motion.frames:
		return
	if _switch.visible:
		_switch.release_pose()
	if attacking and _weapon == &"bloodline":
		_set_stride(current_state)
	if current_state == State.Attack1:
		$ReloadDrops.hide()
		$ReloadDrops.position = Vector2.ZERO
		_update_attack_hitbox("base", 0)
		_attack_hit = 0
		combo_step = 0
	current_state = state
	_rear.visible = not attacking
	_front.visible = not attacking
	_body.offset = _attack_offset(motion) if attacking else motion.offset
	_rear.offset = _body.offset
	_front.offset = _body.offset
	_body.speed_scale = 1.0
	_body.sprite_frames = motion.frames
	_body.play(_weapon if attacking else &"base")
	if not attacking and _stride.visible:
		_body.set_frame_and_progress(_stride.frame, _stride.frame_progress)
		_body.speed_scale = absf(_stride.speed_scale)
		_set_stride(State.Stay)
	if not attacking and not _weapon.is_empty():
		_sync_equipment()


func _on_motion_finished() -> void:
	if current_state != State.Attack1:
		return
	var reloaded := _is_reloading()
	if reloaded:
		_rounds = _capacity
		_magazine.update_display(_rounds, _capacity)
	_play_motion(_gait)
	if reloaded and Input.is_action_pressed("attack"):
		_request_bloodline()


func _is_reloading() -> bool:
	return _body.animation == &"reload"


func _begin_reload() -> void:
	if _weapon != &"bloodline" or not _attacks.has(_weapon) or _is_reloading() or _rounds >= _capacity:
		return
	_play_motion(State.Attack1)
	_body.play(&"reload")
	$ReloadDrops.advance(0.0)
	$ReloadDrops.show()
	_sync_bloodline_layers()
	_magazine.update_display(_rounds, _capacity, 0.0)
	_sounds.play("sndReloadClip")


# 近战连续有效帧只结算一次。双枪由每颗子弹独立结算。
func _normal_attack_uses_segment_ledger(_anim_name: String) -> bool:
	return true


func _select_weapon(slot: int) -> void:
	var next := PlayerFactory.SON_WEAPONS[slot]
	if _weapon == next:
		return
	if current_state == State.Attack1:
		_play_motion(_gait)
	# 工程映射：三套切换声按姿态选配，初次进城和恢复装备时静音。
	if not _weapon.is_empty():
		_switch.begin(_weapon, next, current_state == State.Stay)
		_sounds.play(_anim_clips_data[next].switch_sound)
	_last_weapon_slot = slot
	_weapon = next
	(_weapons.get_child(slot) as Button).button_pressed = true
	_sync_equipment()
	# 换武器会打断换弹。只有完整播完换弹动作才补满，切回空弹夹重新换弹。
	_magazine.visible = _weapon == &"bloodline" and _attacks.has(_weapon)
	if _magazine.visible:
		_magazine.update_display(_rounds, _capacity)
		if _rounds == 0:
			_begin_reload()


func _on_body_frame_changed() -> void:
	if current_state != State.Attack1:
		_sync_equipment()
		return
	if _is_reloading():
		_sync_bloodline_layers()
		return
	if _body.animation != _weapon:
		return
	if _weapon == &"bloodline":
		_sync_bloodline_layers()
		_advance_bloodline()
	else:
		_advance_melee()
		if _body.animation != _weapon:
			return
		# 挥动声峰值在起音后约 50 ms，提前一帧播放，挥空也能听见。
		var boxes: Dictionary = _anim_clips_data[_weapon].attack_box
		if not boxes.has(str(_body.frame)) and boxes.has(str(_body.frame + 1)):
			_sounds.play(["sndSwing1", "sndSwing2"].pick_random())
		_update_attack_hitbox(_weapon, _body.frame)


func _on_melee_hit_sound(_target: Node, _damage: float) -> void:
	# 同一次挥动打中多个目标，命中声只叠一组。
	if _last_melee_hit_sound == _melee_play_id:
		return
	_last_melee_hit_sound = _melee_play_id
	_sounds.play("sndHit")
	if _weapon == &"bodyguard":
		_sounds.play(["sndCut1", "sndCut2"].pick_random())
	else:
		_sounds.play("sndPunch")


func _on_bullet_hit_sound(target: Node, _damage: float) -> void:
	# 工程映射：双枪借用通用命中声。合并相邻的两枚弹音效，不合并伤害。
	if _bullet_hit_cooldown <= 0.0:
		var on_dummy := target is HurtBox and target.get_parent().is_in_group("training_targets")
		_sounds.play("sndHit", 8.0 if on_dummy else 0.0)
		_bullet_hit_cooldown = 0.06


func _advance_bloodline() -> void:
	# V2 每次闪光后有一帧后坐。按住时循环 3–8 帧，松手后跳过剩余闪光，播放收势。
	# 改写 frame 会同步触发 frame_changed，回到首帧时只在该帧发射一次。
	var flashes: PackedInt32Array = _attacks[_weapon].accent_frames
	var recovery := flashes[-1] + 2
	var held := Input.is_action_pressed("attack")
	# 最后一轮闪光和后坐播完再换弹，即便此时已松开 X。
	if _rounds == 0 and (_body.frame in flashes or _body.frame == recovery):
		_begin_reload()
		return
	if _body.frame == recovery and held:
		_body.frame = flashes[0]
	elif _body.frame in flashes:
		if _body.frame == flashes[0] or held:
			_fire_bloodline()
		else:
			_body.frame = recovery


func _fire_bloodline() -> void:
	_rounds -= 1
	_magazine.update_display(_rounds, _capacity)
	_sounds.play("sndMP5")
	var cfg: Dictionary = _anim_clips_data[_weapon].projectile
	var facing := _facing_sign()
	var attack := _attack_box_node()
	for origin: Array in cfg.origins:
		var bullet := BloodlineBullet.new()
		bullet.setup(self, Vector2(facing, 0), cfg.speed, cfg.range, 1.0, 0.0, null, "bloodline", [[cfg.box]])
		# 工程映射：保留原每轮总伤害，按两枚独立弹平分。离体后不跟随角色转向或换装。
		bullet.damage = (stats.attack if stats else attack.damage) / cfg.origins.size()
		bullet.knockback.x *= facing
		bullet.feedback_snapshot["has_impact_sfx"] = _sounds.can_play("sndHit")
		bullet.hit_landed.connect(_on_bullet_hit_sound)
		bullet.position = position + (_front.offset - _body.offset) + Vector2(origin[0] * facing, origin[1])
		get_parent().add_child(bullet)


func _sync_bloodline_layers() -> void:
	if current_state != State.Attack1 or _weapon != &"bloodline":
		return
	var reload := _is_reloading()
	_body.offset = _attack_offset(_attacks[_weapon])
	_rear.visible = reload or _stride.visible
	_front.visible = _rear.visible
	_flash.visible = _stride.visible and not reload
	# 工程映射：用走跑肩点替换 V2 站姿肩点，保留双臂后坐，闪光和出弹点共用偏移。
	var shift := Vector2.ZERO
	if _stride.visible:
		var clip: Dictionary = _anim_clips_data.bloodline
		var anchors: Dictionary = clip.shoulder_offsets
		var stride: Array = (anchors.run if _gait == State.Dash else anchors.walk)[_stride.frame]
		var pose := int(clip.reload_frames[_body.frame][1]) if reload else _body.frame
		var shot: Array = anchors.shot[pose]
		shift = Vector2((stride[0] - shot[0]) * _facing_sign(), stride[1] - shot[1])
	_front.offset = _body.offset + shift
	_rear.offset = _front.offset
	var frames := _body.sprite_frames
	if reload:
		$ReloadDrops.scale.x = _facing_sign()
		$ReloadDrops.position = shift
		_rear.texture = frames.get_frame_texture(&"reload_rear", _body.frame)
		_front.texture = frames.get_frame_texture(&"reload_front", _body.frame)
	elif _stride.visible:
		_rear.texture = frames.get_frame_texture(&"shot_rear", _body.frame)
		_front.texture = frames.get_frame_texture(&"shot_front", _body.frame)
		_flash.offset = _front.offset
		_flash.texture = frames.get_frame_texture(&"shot_effects", _body.frame)


func _sync_equipment() -> void:
	var frames := _body.sprite_frames
	_rear.texture = frames.get_frame_texture(_weapon + "_rear", _body.frame)
	_front.texture = frames.get_frame_texture(_weapon, _body.frame)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key or not key.pressed or key.echo or key.get_modifiers_mask() != 0:
		return
	var code := key.keycode
	if _weapon == &"bloodline" and (code == KEY_R or key.physical_keycode == KEY_R):
		_begin_reload()
	elif code >= KEY_1 and code <= KEY_3:
		_select_weapon(code - KEY_1)
	elif code >= KEY_KP_1 and code <= KEY_KP_3:
		_select_weapon(code - KEY_KP_1)
	else:
		return
	get_viewport().set_input_as_handled()


func get_hotbar() -> Dictionary:
	return {}


func get_body_shape_size() -> Vector2:
	return ($BodyShape.shape as RectangleShape2D).size
