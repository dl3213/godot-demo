extends SceneTree
## 本轮表现/AI/血条实际资源与行为回归，默认不读写真存档。
var fails := 0
var player: BasePlayerCharacter
var basic: RefCounted
var holder: Node2D
var shots: Array[AudioStream] = []
func _initialize() -> void: call_deferred("run")
func check(ok: bool, text: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ",text)
func record(stream: AudioStream, _db: float, _pan: float) -> void: shots.append(stream)
func reset() -> void:
	Input.action_release("skill_z")
	basic.finish(false)
	for object: Dictionary in basic.get("_objects"):
		if is_instance_valid(object.node): object.node.queue_free()
	basic.get("_objects").clear()
	player.position = Vector2(400,350)
	player._change_state(player.State.Stay)
	player.stats.mp = 100000
	player._hitstop_until_ms = 0
	player._refresh_anim_speed()
	root.get_node("SkillManager").get("_cooldowns").clear()
	shots.clear()
func advance(seconds: float, fps: int) -> void:
	var remaining := seconds
	while remaining > 0.00000001:
		var dt: float = minf(remaining,1.0/float(fps))
		player._hitstop_until_ms = 0
		player._refresh_anim_speed()
		player._process(dt)
		remaining -= dt
func objects(tag: String) -> Array:
	return basic.get("_objects").filter(func(o: Dictionary) -> bool: return str(o.get("tag",""))==tag and is_instance_valid(o.node) and not o.node.is_queued_for_deletion())
func load_player(role: String) -> void:
	player = load("res://main/player/%s/%s.tscn" % [role,role]).instantiate()
	holder.add_child(player)
	for i in 70: await process_frame
	player.set_process(false)
	player.set_physics_process(false)
	basic = player.get("_basic_skills")
	player.set_growtype(0)
func run() -> void:
	root.size = Vector2i(1119,600)
	holder = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	root.get_node("EventBus").sfx_play_stream.connect(record)
	await load_player("Gunner_female")
	for fps: int in [30,60,144]:
		reset()
		player.try_cast_skill_key("skill/atgunner/liftshot.skl")
		advance(0.7,fps)
		check(not basic.active,"liftshot does not play 10000ms body hold "+str(fps))
		for left: bool in [false,true]:
			reset()
			player.animated_sprite.flip_h = left
			player.playable.facing_right = not left
			Input.action_press("skill_z")
			player.try_cast_skill_key("skill/atgunner/gatling.skl")
			advance(0.8,fps)
			var bullet: Node2D
			for object: Dictionary in basic.get("_objects"):
				if not is_instance_valid(object.node) or object.node.is_queued_for_deletion(): continue
				for track: Dictionary in object.node.get("tracks"):
					if str(track.definition.ani).ends_with("subweaponbulletgatlingfront.ani"): bullet=object.node
			check(bullet!=null,"gatling creates actual native bullet "+str(fps))
			if bullet != null:
				bullet.update_at(100.0)
				var sprite: Sprite2D = bullet.tracks[0].sprite
				var x: float = sprite.global_position.x
				check(sprite.visible and sprite.texture.get_width()>1,"gatling bullet renders source IMG")
				bullet.update_at(300.0)
				check(is_equal_approx((sprite.global_position.x-x)*(-1.0 if left else 1.0),160.0),"800px/s bullet travels with locked facing")
			var events: Dictionary = player._animation_audio_events
			var audible := false
			for event: Dictionary in events.R_MACHINEGUNA:
				var stream: AudioStream = DnfRuntimeAssets.packed_sound_stream(event.npk,event.file,"Gunner_female")
				audible = audible or stream in shots
			check(audible,"gatling plays native machinegun random group")
			check(basic.runtime.pulse_audio_group.size()==4,"native GROUP includes delayed reload/cartridge sounds")
			basic.finish(false)
			check(basic.get("_rapid_audio").is_empty(),"cancel clears pending shot group sounds")
		reset()
		Input.action_press("skill_z")
		player.try_cast_skill_key("skill/atgunner/flamethrower.skl")
		advance(1.0,fps)
		var flames: Array = objects("rapid_flame")
		check(not flames.is_empty() and basic.get("_rapid_visual_phase")=="loop","flamethrower enters continuous fire loop")
		var visible := false
		for object: Dictionary in flames:
			object.node.update_at(100.0)
			for track: Dictionary in object.node.tracks: visible = visible or track.sprite.visible
		check(visible,"flame and glow resolve actual native IMG")
		player.release_skill_key("skill/atgunner/flamethrower.skl")
		advance(0.05,fps)
		check(not basic.active and objects("rapid_flame").is_empty(),"release clears looping flames")
	reset()
	var enemy: Goblin = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(enemy)
	await process_frame
	await process_frame
	enemy.set_physics_process(false)
	enemy.ai_state_machine.set_process(false)
	enemy.position = Vector2(650,350)
	enemy.stats.hp = 2000
	enemy.stats.hp_max = 2000
	enemy.hp_changed.emit(40,2000,2000)
	var bar: Node2D = enemy.get_node("HealthBar")
	check(bar.get_node("Bar").max_value==2000 and bar.get_node("Bar").value==2000,"monster HP bar initialized/subscribed")
	enemy.take_damage(100)
	check(bar.get_node("Bar").value==1900,"monster HP bar responds to damage")
	player.try_cast_skill_key("skill/atgunner/robotrx78.skl")
	advance(1.0,60)
	var robots: Array = objects("robot")
	check(robots.size()==1,"summon creates one RX78 AI")
	if not robots.is_empty():
		var robot: Node2D = robots[0].node
		var distance: float = robot.global_position.distance_to(enemy.global_position)
		advance(1.0,60)
		check(robot.global_position.distance_to(enemy.global_position)<distance and robot.phase=="move","robot seeks nearest living enemy")
		enemy.position = robot.global_position+Vector2(25,0)
		var hp := enemy.stats.hp
		for i in 3: await physics_frame
		advance(0.6,60)
		check(robot.phase=="boom","robot reaches target and self-destructs")
		check(enemy.stats.hp<hp,"robot explosion original box deals damage")
		var once := enemy.stats.hp
		advance(0.1,60)
		check(enemy.stats.hp==once,"explosion hits target once")
	enemy.stats.hp = 0
	enemy.died.emit()
	check(not bar.visible,"dead monster hides health bar")
	enemy.queue_free()
	await process_frame
	reset()
	player.try_cast_skill_key("skill/atgunner/robotrx78.skl")
	advance(1.0,60)
	check(objects("robot").size()==1,"RX78 waits when no living target exists")
	advance(9.0,60)
	check(objects("robot").is_empty(),"RX78 lifetime expiry explodes and cleans up without a target")
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	for i in 3: await process_frame
	dummy.take_damage(1000)
	check(dummy.get_node("HealthBar/Value").text=="∞" and dummy.get_node("HealthBar/Bar").value==1,"infinite dummy retains full HP bar")
	dummy.queue_free()
	reset()
	player.queue_free()
	await process_frame
	await load_player("GhostKnight_male")
	for fps: int in [30,60,144]:
		for left: bool in [false,true]:
			reset()
			player.animated_sprite.flip_h = left
			player.playable.facing_right = not left
			player._start_jump()
			advance(0.3,fps)
			player.try_cast_skill_key("skill/swordman/ashenfork.skl")
			var x := player.position.x
			advance(1.2,fps)
			check((player.position.x-x)*(-1.0 if left else 1.0)>50,"ashenfork descends diagonally with facing "+str(fps))
			check(not player.is_jumping and player.jump_z==0,"ashenfork lands normally")
		reset()
		player.try_cast_skill_key("skill/swordman/gorecross.skl")
		advance(0.44,fps)
		var waves: Array = objects("cross_wave")
		check(waves.size()==1,"one flying cross object after second slash")
		if not waves.is_empty():
			var object: Dictionary = waves[0]
			check(object.node.tracks.size()==2,"only the new cross layers fly; old low effect absent")
			var collider: Node2D = object.collision
			var before: Vector2 = collider.global_position
			advance(0.1,fps)
			check((collider.global_position.x-before.x)*player._facing_sign()>0,"cross attack boxes move forward")
			check(object.node.tracks[0].definition.motion.velocity[0]==collider.source.motion.velocity[0],"cross FX and collider share velocity")
	reset()
	player.queue_free()
	await process_frame
	print("SKILL FOLLOWUPS DONE fail=",fails)
	quit(fails)
