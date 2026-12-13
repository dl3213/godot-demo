extends SceneTree
const Collision := preload("res://main/player/GhostKnight_male/MaleSkillObject.gd")
var fails := 0
var player: BasePlayerCharacter
var basic: RefCounted
var holder: Node2D
var target: HurtBox
var neighbor: HurtBox
var damage_counts: Dictionary = {}
var observed: Dictionary = {}
var peak_body_frame := 0

func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ",message)
func hit(_damage: float, _knockback: Vector2, id: int) -> void:
	damage_counts[id] = int(damage_counts.get(id,0))+1
func hurt(point: Vector2) -> HurtBox:
	var box := HurtBox.new()
	box.invincible_time = 0.0
	box.position = point
	box.collision_layer = CombatLayers.ENEMY_HURT
	box.collision_mask = CombatLayers.PLAYER_ATTACK
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(6,6)
	box.add_child(shape)
	holder.add_child(box)
	box.damage_received.connect(hit.bind(box.get_instance_id()))
	return box
func reset(profession: int = 0) -> void:
	Input.action_release("left")
	Input.action_release("right")
	Input.action_release("attack")
	Input.action_release("skill_z")
	basic.finish(false)
	for object: Dictionary in basic.get("_objects"):
		if is_instance_valid(object.node): object.node.queue_free()
	basic.get("_objects").clear()
	player.set_growtype(profession)
	player.is_jumping = false
	player.jump_z = 0.0
	player.jump_velocity = 0.0
	player.animated_sprite.position.y = 0.0
	player.visual_root.position.y = 0.0
	player.skill_playing = false
	player.current_skill_data = null
	player._change_state(player.State.Stay)
	player.position = Vector2(500,300)
	player.animated_sprite.flip_h = false
	player.stats.mp = 100000
	player._hitstop_until_ms = 0
	player._refresh_anim_speed()
	root.get_node("SkillManager").get("_cooldowns").clear()
	target.position = Vector2(-4000,-4000)
	neighbor.position = Vector2(-4000,-4200)
	damage_counts.clear()
	observed.clear()
	peak_body_frame = 0
func cast(slug: String) -> void:
	player.try_cast_skill_key("skill/swordman/"+slug+".skl")
func advance(seconds: float, fps: int) -> void:
	var left := seconds
	while left > 0.000001:
		var dt := minf(left,1.0/fps)
		player._hitstop_until_ms = 0 # Deterministic collision clock; real hitstop remains covered by combat/training.
		player._refresh_anim_speed()
		player._process(dt)
		if str(player.animated_sprite.animation) == "gorecross": peak_body_frame = maxi(peak_body_frame,player.animated_sprite.frame)
		for object: Dictionary in basic.get("_objects"):
			if is_instance_valid(object.get("collision")):
				var key: String = str(object.collision.source.object)
				observed[key] = int(observed.get(key,0))+1
		left -= dt
		await physics_frame
		await process_frame
func count(box: HurtBox) -> int: return int(damage_counts.get(box.get_instance_id(),0))
func has_object(slug: String) -> bool:
	for key: String in observed:
		if key.ends_with("/"+slug+".obj"): return true
	return false
func run() -> void:
	CombatLog.enabled = false
	holder = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 65: await process_frame
	player.set_process(false)
	player.config = player.config.duplicate(true)
	player.config.passive_levels.vaneslashex = 0
	basic = player.get("_basic_skills")
	target = hurt(Vector2(-4000,-4000))
	neighbor = hurt(Vector2(-4000,-4200))
	var data: Dictionary = basic.get("_collision_data")
	check(data.coverage.size()==18,"all eighteen active/conditional basic skills classified")
	for object: Dictionary in data.objects.values():
		for frame: Dictionary in object.frames:
			if frame.attack_box.is_empty(): continue
			var texture: Texture2D = DnfRuntimeAssets.img_frame_texture(frame.img,int(frame.index),"GhostKnight_male")
			check(texture!=null and texture.get_width()>1,"object visible active source "+str(frame.img))
	for fps: int in [30,60,144]:
		for left: bool in [false,true]:
			reset()
			player.animated_sprite.flip_h = left
			target.position = player.position+Vector2(-180 if left else 180,0)
			await advance(0.05,fps)
			cast("normalwave")
			await advance(0.25,fps)
			for object: Dictionary in basic.get("_objects"):
				if is_instance_valid(object.get("collision")):
					player.box_painter.visible = false
					object.collision.update_at(object.collision.age_ms)
					check(not object.collision.visible and object.collision.hit_box.get("_segment_active"),"F3 hides independent debug without disabling damage")
					player.box_painter.visible = true
			await advance(1.0,fps)
			check(has_object("normalwave") and count(target)==1,"wave independent once, mirrored fps="+str(fps)+" left="+str(left)+" hits="+str(count(target)))
			check(basic.get("_objects").is_empty(),"wave expires")
		for profession: int in [0,3]:
			reset(profession)
			target.position = player.position+Vector2(35,0)
			await advance(0.05,fps)
			cast("gorecross")
			await advance(2.5,fps)
			check(peak_body_frame <= 11 if profession == 0 else peak_body_frame >= 14,"cross third body profession gate")
			check(has_object("gorecross"),"cross projectile native source")
			check(count(target)>0,"cross real hits")
			reset(profession)
			cast("hopsmash")
			await advance(1.6,fps)
			check(has_object("hopsmashsub") == (profession==3),"hop impact only Berserker "+str(fps))
		reset()
		player._start_jump()
		await advance(0.25,fps)
		cast("ashenfork")
		await advance(1.2,fps)
		check(has_object("ashenforksub"),"native high jump landing impact "+str(fps))
		reset()
		target.position = player.position+Vector2(50,0)
		await advance(0.05,fps)
		cast("vaneslash")
		for i in 30:
			await advance(1.0/float(fps),fps)
			if basic.get("_grab").is_holding(): break
		var capture_point := Vector2.ZERO
		for object: Dictionary in basic.get("_objects"):
			if str(object.get("tag","")) == "vane": capture_point = object.collision.origin
		check(capture_point.is_equal_approx(player.global_position+Vector2(121.0-player._fx_dnf_k.x,-80.0-player._fx_dnf_k.y)),"Vane source XYZ projected from native physical pivot")
		neighbor.position = capture_point+Vector2(-55,0)
		await advance(2.5,fps)
		check(count(target)==6,"real Vane target upper/ring/final "+str(fps)+" hits="+str(count(target)))
		check(count(neighbor)==4,"Vane surrounding ring hits "+str(fps)+" hits="+str(count(neighbor)))
		check(not basic.active and basic.get("_grab").target == null,"Vane completes and releases target")
		reset(1)
		player.config.passive_levels.vaneslashex = 1
		target.position = player.position + Vector2(50, 0)
		await advance(0.05, fps)
		cast("vaneslash")
		await advance(2.5, fps)
		check(count(target) == 8, "裂波斩强化一级多两次旋转命中 %d hits=%d" % [fps, count(target)])
		check(data.objects.vane.control.hit_count == 3, "强化不能修改共享碰撞数据")
		player.config.passive_levels.vaneslashex = 0
		reset()
		cast("vaneslash")
		await advance(2.0,fps)
		check(not has_object("vaneslash") and count(target)==0,"miss creates neither a followup nor damage")
		reset()
		target.position = player.position+Vector2(50,0)
		await advance(0.05,fps)
		cast("vaneslash")
		await advance(0.3,fps)
		player._change_state(player.State.Damage1)
		var old_count := count(target)
		await advance(1.5,fps)
		check(count(target)==old_count and basic.get("_grab").target == null,"interrupted grab clears damage and target")
		reset()
		var temporary := hurt(player.position+Vector2(50,0))
		await advance(0.05,fps)
		cast("vaneslash")
		await advance(0.3,fps)
		temporary.queue_free()
		await process_frame
		await advance(1.5,fps)
		check(not basic.active,"deleted captured target cannot leave caster stuck")
		reset()
		cast("tripleslash")
		await advance(0.08,fps)
		var x := player.position.x
		Input.action_press("left")
		await advance(0.04,fps)
		check(player.position.x < x and player.animated_sprite.flip_h,"triple reverses within current segment "+str(fps))
		Input.action_release("left")
		Input.action_press("right")
		x = player.position.x
		await advance(0.04,fps)
		check(player.position.x > x and not player.animated_sprite.flip_h,"triple reverses back without restarting")
		Input.action_release("right")
		reset()
		cast("moonlightslash")
		Input.action_press("left")
		await advance(0.04,fps)
		check(not player.animated_sprite.flip_h,"only triple opts into direction control")
	reset()
	player.queue_free()
	await process_frame
	for sound: Node in root.get_node("AudioManager").find_children("*","AudioStreamPlayer",true,false):
		sound.stop()
		sound.stream = null
	DnfRuntimeAssets.clear_cache()
	var shutdown_start := Time.get_ticks_msec()
	while Time.get_ticks_msec()-shutdown_start < 150: await process_frame
	print("MALE OBJECT COLLISIONS DONE fail=",fails)
	quit(0 if fails == 0 else 1)
