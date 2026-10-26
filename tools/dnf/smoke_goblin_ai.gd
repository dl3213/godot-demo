extends SceneTree
class Target extends CharacterBody2D:
	var stats := BaseStats.new()
	var hurt: HurtBox
	var hits := 0
	var times: Array[float] = []
	var elapsed := 0.0
	func _ready() -> void:
		stats.hp = 10000
		add_to_group("player")
		collision_layer = CombatLayers.PLAYER_BODY
		var body := CollisionShape2D.new()
		body.shape = RectangleShape2D.new()
		body.shape.size = Vector2(20,40)
		add_child(body)
		hurt = HurtBox.new()
		hurt.name = "HurtBox"
		hurt.invincible_time = 0
		hurt.owner_stats = stats
		hurt.collision_layer = CombatLayers.PLAYER_HURT
		hurt.collision_mask = CombatLayers.ENEMY_ATTACK
		var shape := CollisionShape2D.new()
		shape.shape = RectangleShape2D.new()
		shape.shape.size = Vector2(20,40)
		shape.position = Vector2(0,-24)
		hurt.add_child(shape)
		add_child(hurt)
		hurt.damage_received.connect(func(amount: float, _kb: Vector2):
			hits += 1
			stats.hp -= amount
			times.append(elapsed))

var failures := 0
var world: Node2D
var deaths := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ",label)
func clear_stop(mob: Goblin) -> void:
	mob._hitstop_until_ms = 0
	if mob._hitstop_timer != null: mob._hitstop_timer.stop()
	mob._refresh_anim_speed()
func spawn_mob(thrower: bool = false) -> Goblin:
	var path := "res://main/enemy/Goblin/"+("GoblinThrower" if thrower else "Goblin")+".tscn"
	var mob: Goblin = load(path).instantiate()
	mob.position = Vector2(300,430)
	world.add_child(mob)
	return mob
func wait_frames(count: int) -> void:
	for i in count: await process_frame
func run() -> void:
	CombatLog.enabled = false
	seed(237041)
	world = Node2D.new()
	root.add_child(world)
	current_scene = world
	var fps := int(OS.get_cmdline_user_args()[0]) if not OS.get_cmdline_user_args().is_empty() else 60
	for ranged: bool in [false,true]:
		var mob := spawn_mob(ranged)
		await wait_frames(3)
		mob.ai_state_machine.set_process(false)
		check(mob.animated_sprite.sprite_frames.get_frame_count("walk")==6,"all six native Move frames")
		check(mob.animated_sprite.sprite_frames.get_frame_count("attack")==5,"native attack windup retained")
		check(mob.animated_sprite.sprite_frames.get_frame_duration("attack",4)==200,"native 200ms recovery retained")
		check(mob.animated_sprite.sprite_frames.get_frame_count("damage")==1,"damage hold not stitched to another reaction")
		var origin := mob.global_position
		var raw := 350.0 if ranged else 300.0
		for i in fps*2:
			mob.move_ai_towards(Vector2(850,430),1.0/fps)
			await process_frame
		check(absf(mob.global_position.x-origin.x-143.0*raw/1000.0*2.0)<1.5,"native straight displacement "+str(ranged))
		mob.global_position = origin
		for i in fps*2:
			mob.move_ai_towards(Vector2(850,515),1.0/fps)
			await process_frame
		var expected := Vector2(119,100)*raw/1000.0*2.0
		check(mob.global_position.distance_to(origin+expected)<1.5,"monster diagonal uses100Y, not player95Y")
		mob.move_bonus_percent = 10
		check(is_equal_approx(mob.move_rate(),raw*1.1/1000.0),"conditional speed bonus remains configurable")
		for id: String in mob._audio:
			for event: Dictionary in mob._audio[id]: check(event.stream != null,"native sound loaded "+id)
		mob.queue_free()
		await process_frame
	var mob := spawn_mob()
	var origin := mob.global_position
	var wander_distance := 0.0
	for i in fps*5:
		await process_frame
		wander_distance = maxf(wander_distance,mob.global_position.distance_to(origin))
		check(mob.global_position.y>=mob.ground_min_y and mob.global_position.y<=mob.ground_max_y,"wander stays in scene walk band")
	check(wander_distance>5,"unprovoked goblin actually wanders")
	mob.apply_hitstop(10000)
	origin = mob.global_position
	await wait_frames(10)
	check(mob.global_position.is_equal_approx(origin),"hitstop freezes AI movement as well as animation")
	clear_stop(mob)
	var target := Target.new()
	world.add_child(target)
	target.global_position = mob.global_position+Vector2(150,-30)
	var far := Target.new()
	world.add_child(far)
	far.global_position = mob.global_position+Vector2(250,0)
	for i in 4: await physics_frame
	check(mob.find_ai_target()==target,"nearest living target selected")
	far.stats.hp = 0
	for i in fps*9:
		target.elapsed = float(i)/fps
		clear_stop(mob)
		await process_frame
	check(target.hits>=2,"chase aligns lane and lands repeated real attacks")
	for i in range(1,target.times.size()):
		check(target.times[i]-target.times[i-1]>=1.5-2.0/fps,"native 1500ms delay and one hit per swing")
	check(far.hits==0,"dead target ignored")
	mob.ai_state_machine.set_process(false)
	mob.ai_state_machine.switch_state(AIStateMachine.StateType.DAMAGE)
	var state: State_Damage = mob.ai_state_machine.get("_current_state")
	state.update(mob,0.2)
	mob.take_damage(1)
	check(is_zero_approx(state._timer),"another hit restarts stun")
	check(not mob.hit_box.get("_segment_active"),"damage cancels melee hit window immediately")
	clear_stop(mob)
	mob.died.connect(func(): deaths+=1)
	mob.take_damage(99999)
	mob.die()
	check(deaths==1 and mob.ai_state_machine.get_current_type()==AIStateMachine.StateType.DEATH,"lethal path enters death and emits exactly once")
	mob.ai_state_machine.switch_state(AIStateMachine.StateType.CHASE)
	check(mob.ai_state_machine.get_current_type()==AIStateMachine.StateType.DEATH,"death cannot resume chase")
	clear_stop(mob)
	mob.ai_state_machine.set_process(true)
	var weak: WeakRef = weakref(mob)
	await wait_frames(fps*2)
	check(weak.get_ref()==null,"death control holds released and corpse freed")
	target.queue_free()
	far.queue_free()
	await process_frame
	await projectile_test(fps)
	world.queue_free()
	await process_frame
	# 固定帧率会加速模拟时间；退出前给真实音频线程处理stop，避免未消费混音引用。
	var audio: Node = root.get_node("AudioManager")
	for slots: Array in audio.get("_poly_pan_slots").values():
		for slot: Dictionary in slots:
			slot.player.stop()
			slot.player.stream = null
	OS.delay_msec(80)
	await process_frame
	print("GOBLIN AI DONE fps=",fps," fail=",failures)
	quit(failures)

func projectile_test(fps: int) -> void:
	var transformed := Node2D.new()
	transformed.position = Vector2(130,50)
	world.add_child(transformed)
	var thrower: GoblinThrower = load("res://main/enemy/Goblin/GoblinThrower.tscn").instantiate()
	thrower.position = Vector2(250,380)
	transformed.add_child(thrower)
	thrower.ai_state_machine.set_process(false)
	var target := Target.new()
	world.add_child(target)
	target.global_position = thrower.global_position+Vector2(180,0)
	for i in 4: await physics_frame
	thrower.begin_ai_attack()
	var shots := {}
	for i in fps*2:
		await process_frame
		check(not thrower.hit_box.get("_segment_active"),"Throw ANI does not gain a melee hitbox")
		for stone: GoblinStone in get_nodes_in_group("enemy_projectiles"):
			shots[stone.get_instance_id()] = true
			check(stone.global_position.distance_to(thrower.global_position)<400,"projectile birth uses world coordinates under transformed parent")
			check(stone.get_node("VisualRoot/Visual").texture != null,"original projectile IMG loaded")
	check(shots.size()==1,"throw frame emits exactly one projectile")
	check(target.hits==1,"native stone makes one real hit")
	check(get_nodes_in_group("enemy_projectiles").is_empty(),"stone expires or destroys after contact")
	thrower.play_ai_animation("idle")
	thrower.begin_ai_attack()
	thrower.take_damage(1)
	clear_stop(thrower)
	await wait_frames(fps)
	check(get_nodes_in_group("enemy_projectiles").is_empty(),"interrupted throw never emits a late stone")
	transformed.queue_free()
	target.queue_free()
	await process_frame
