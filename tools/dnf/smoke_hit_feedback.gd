extends SceneTree
## 真实受击信号/音频流/重复回调/发射快照，不只验证字典形状。
var fails := 0
var holder: Node2D
var player: BasePlayerCharacter
var enemy: BaseEnemy
var damage_events := 0
var landed_events := 0
var sounds := 0
var bullet_hits := 0
var nested := false
var resolved_order: Array[String] = []

func _initialize() -> void: call_deferred("run")
func check(ok: bool, text: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", text)

func clear_stop(node: Node) -> void:
	node.set("_hitstop_until_ms", 0)
	node.call("_refresh_anim_speed")

func heard(_stream: AudioStream, _db: float, _pan: float) -> void: sounds += 1
func landed(_target: Node, _amount: float) -> void: landed_events += 1
func damaged(_amount: float, _knockback: Vector2) -> void: damage_events += 1

func run() -> void:
	CombatLog.enabled = false
	holder = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	root.get_node("EventBus").sfx_play_stream.connect(heard)
	enemy = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(enemy)
	enemy.position = Vector2(900,380)
	enemy.stats.hp = 100000
	enemy.stats.hp_max = 100000
	enemy.set_process(false)
	enemy.set_physics_process(false)
	enemy.ai_state_machine.set_process(false)
	enemy.hurt_box.damage_received.connect(damaged)
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		player = load("res://main/player/"+role+"/"+role+".tscn").instantiate()
		holder.add_child(player)
		for i in 70: await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		player.position = Vector2(400,380)
		var kinds: Dictionary = {}
		for id: String in player._get_equip_db().weapon:
			var item: Dictionary = player._get_equip_db().weapon[id]
			var type: String = str(item.get("equ_path", "")).get_base_dir().get_file()
			if kinds.has(type): continue
			player.switch_equip_part("weapon",id)
			type = player._get_weapon_type()
			kinds[type] = true
			var resolved := HitFeedback.for_player(player,"Attack1")
			var expected: int = 70 if role=="Gunner_female" else int({"ssword":90,"katana":70,"club":100,"hsword":120,"beamsword":60}.get(type,-1))
			check(int(resolved.get("victim_stop_ms",-2))==expected,"native weapon inheritance "+role+"/"+type)
		for fps: int in [30,60,144]:
			var base: Dictionary = HitFeedback.data().roles[role]
			for alias: String in base.aliases:
				var context := HitFeedback.for_player(player,alias)
				check(not context.is_empty(),"source binding resolves "+role+"/"+alias)
				check(int(context.get("victim_stop_ms",-1))>=0,"non-negative resolved time")
			if role == "GhostKnight_female":
				check(HitFeedback.for_player(player,"DashAttack").victim_stop_ms == 0,"explicit dungeon 0 is not missing/inherited/PVP")
			if role == "Gunner_female":
				check(HitFeedback.for_player(player,"DashAttack").victim_stop_ms == 200,"native slide ATK 200")
			await actual_hit(role,fps)
		if role == "Gunner_female": await bullet_snapshot()
		player.queue_free()
		await process_frame
		print("HIT FEEDBACK VERIFIED ",role)
	# 受击角色的反应计时跟随角色暂停，界面/墙钟不冻结。
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 70: await process_frame
	player.set_process(false)
	player.set_physics_process(false)
	var packet := HitBox.new()
	packet.damage = 1
	packet.feedback_snapshot = {"native":true,"victim_stop_ms":200,"attacker_stop_ms":0,"source_atk":"test"}
	holder.add_child(packet)
	player._hurt_box_node().receive_hit(packet)
	var remaining := player.hit_timer
	for fps: int in [30,60,144]:
		player.apply_hitstop(200)
		player._process(1.0/fps)
		check(is_equal_approx(player.hit_timer,remaining),"hitstun clock does not expire during pause "+str(fps))
	var deadline: int = player._hitstop_until_ms
	player.apply_hitstop(1)
	check(player._hitstop_until_ms == deadline,"short stop cannot replace longer remaining stop")
	# 同步受击回调可以再次命中；事件必须携带各自快照，不能读取已被覆盖的last。
	var other := HurtBox.new()
	other.invincible_time = 0
	holder.add_child(other)
	var outer := HurtBox.new()
	outer.invincible_time = 0
	holder.add_child(outer)
	var nested_box := HitBox.new()
	holder.add_child(nested_box)
	nested_box.feedback_provider = func() -> Dictionary: return {"source_atk":"inner" if nested else "outer"}
	outer.damage_received.connect(func(_d: float,_k: Vector2):
		nested = true
		other.receive_hit(nested_box)
		check(str(outer.current_hit_feedback.source_atk)=="outer","outer damage callback retains its own context")
	)
	nested_box.hit_resolved.connect(func(_t: Node,_d: float,f: Dictionary): resolved_order.append(str(f.source_atk)))
	outer.receive_hit(nested_box)
	check(resolved_order==["inner","outer"],"nested accepted hits carry their own immutable snapshot")
	check(outer.current_hit_feedback.is_empty() and other.current_hit_feedback.is_empty(),"nested contexts cleared after callbacks")
	for node: Node in root.get_node("AudioManager").find_children("*","AudioStreamPlayer",true,false):
		node.stop()
		node.stream = null
	holder.queue_free()
	await process_frame
	DnfRuntimeAssets.clear_cache()
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec()-start < 150: await process_frame
	print("HIT FEEDBACK DONE fail=",fails)
	quit(fails)

func actual_hit(role: String, fps: int) -> void:
	player.current_skill_data = null
	player.skill_playing = false
	player._change_state(player.State.Attack1)
	var box := player._attack_box_node()
	box.guard_current_shapes = false # 此项测试反馈，真实原盒覆盖另走既有碰撞烟测。
	box.segment_ledger = true
	box.set_attack_segment(true,"feedback:"+str(fps))
	if not box.hit_landed.is_connected(landed): box.hit_landed.connect(landed)
	clear_stop(player)
	clear_stop(enemy)
	var context := player._capture_hit_feedback()
	var damage_before := damage_events
	var landed_before := landed_events
	var sounds_before := sounds
	var hp := enemy.stats.hp
	enemy.hurt_box.receive_hit(box)
	check(damage_events==damage_before+1 and landed_events==landed_before+1,"one accepted hit dispatches one pair of signals "+role)
	check(enemy.stats.hp == hp-box.damage,"damage formula unchanged "+role)
	check(absf(float(enemy._hitstop_until_ms-Time.get_ticks_msec())-float(context.victim_stop_ms))<20,"victim uses matching native time "+role)
	check(absf(float(player._hitstop_until_ms-Time.get_ticks_msec())-float(context.attacker_stop_ms))<20,"attacker uses matching native time "+role)
	check(sounds==sounds_before+(0 if str(context.hit_audio).is_empty() else 1),"one native audio, no enemy generic overlay "+role)
	enemy.hurt_box.receive_hit(box)
	check(damage_events==damage_before+1 and landed_events==landed_before+1,"same segment repeated callback is ignored")
	check(enemy.hurt_box.current_hit_feedback.is_empty(),"synchronous hit context restored")
	check(box.last_hit_feedback.has("point"),"hit position captured")
	# 真正的0时长/空声不退到旧100ms与随机斩击声。
	box.feedback_provider = Callable()
	box.feedback_snapshot = {"native":true,"attacker_stop_ms":0,"victim_stop_ms":0,"hit_audio":""}
	box.set_attack_segment(true,"zero:"+str(fps))
	clear_stop(player)
	clear_stop(enemy)
	sounds_before = sounds
	enemy.hurt_box.receive_hit(box)
	check(player._hitstop_until_ms==0 and enemy._hitstop_until_ms==0 and sounds==sounds_before,"native zero and silence are respected")
	box.feedback_provider = player._capture_hit_feedback
	box.set_attack_segment(false,"")
	player._change_state(player.State.Stay)
	await process_frame

func bullet_snapshot() -> void:
	var weapon_before: String = player._get_weapon_type()
	player._spawn_bullet()
	var bullet: HitBox
	for child: Node in holder.get_children():
		if child is Bullet: bullet = child
	check(bullet != null,"real native projectile created")
	if bullet == null: return
	bullet.set_physics_process(false)
	bullet.position = enemy.position
	var context := bullet.feedback_snapshot.duplicate(true)
	check(bool(context.get("native",false)) and context.weapon==weapon_before,"projectile keeps launch weapon/ATK")
	for id: String in player._get_equip_db().weapon:
		player.switch_equip_part("weapon",id)
		if player._get_weapon_type()!=weapon_before: break
	check(player._get_weapon_type()!=weapon_before and bullet.feedback_snapshot==context,"real weapon swap preserves already fired bullet snapshot")
	player._change_state(player.State.DashAttack)
	check(bullet.feedback_snapshot==context,"later slide does not replace projectile feedback")
	var before := damage_events
	var before_sounds := sounds
	bullet.hit_landed.connect(func(_t: Node,_a: float): bullet_hits+=1)
	# 两个Area信号任意先后均只结算一次，不再由子弹裸emit第二次。
	enemy.hurt_box.receive_hit(bullet)
	bullet.call("_on_area_entered",enemy.hurt_box)
	check(damage_events==before+1 and bullet_hits==1,"native bullet area callbacks yield one damage and one landed")
	check(sounds==before_sounds+(0 if str(context.hit_audio).is_empty() else 1),"bullet hit audio once and not slide audio")
	check(bullet.is_queued_for_deletion(),"first accepted hit immediately retires non-piercing bullet")
	var second := HurtBox.new()
	second.invincible_time = 0
	holder.add_child(second)
	var second_hits: Array = [0]
	second.damage_received.connect(func(_a: float,_k: Vector2): second_hits[0]+=1)
	second.receive_hit(bullet)
	check(second_hits[0]==0,"retired bullet cannot damage another target from queued overlap")
	await process_frame
