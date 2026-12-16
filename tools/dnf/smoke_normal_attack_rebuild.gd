extends SceneTree
## 三角色原盒、女鬼三段/方向/时钟及女枪空射/滑铲的实际状态与命中门禁。
var fails: int = 0
var holder: Node2D
var player: BasePlayerCharacter
var bullets: int = 0
var contacts: int = 0
var target: HurtBox

func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ",message)

func reset() -> void:
	for action: String in ["attack","left","right","up","down"]: Input.action_release(action)
	for child: Node in holder.get_children():
		if child is Bullet or str(child.name).begins_with("GunMuzzleFlash"): child.free()
	player._change_state(player.State.Stay)
	player.is_jumping = false
	player._jump_prepare_left = 0.0
	player._jump_landing = false
	player.jump_z = 0.0
	player.jump_velocity = 0.0
	player.skill_playing = false
	player.current_skill_data = null
	player.combo_step = 0
	player._attack_hit = 0
	player._hitstop_until_ms = 0
	player._refresh_anim_speed()
	player.position = Vector2(500,350)
	player.animated_sprite.flip_h = false
	player.playable.facing_right = true
	target.position = Vector2(-4000,-4000)

func start_attack() -> void:
	player.combo_step = 1
	player._attack_hit = 1
	player._change_state(player.State.Attack1)

func female() -> void:
	var clips: Dictionary = player._anim_clips_data
	check(PackedInt32Array(clips.Attack3.frames) == PackedInt32Array([58,59,60,61,62,63])
		and PackedInt32Array(clips.Attack3.delay) == PackedInt32Array([50,50,50,50,50,200]), "90us 第三刀原帧与时长")
	check(PackedInt32Array(clips.DashAttack.frames) == PackedInt32Array([31,32,33,34,35,35,174,175,176])
		and PackedInt32Array(clips.DashAttack.delay) == PackedInt32Array([65,65,65,65,65,65,50,50,50]), "90us 冲刺攻击保留重复帧和短收势")
	check(clips.Attack3.sounds.get("2") == ["R_SW_3ATK"] and not player._normal_presentation.voice_groups.has("Attack3"), "第三刀喊声只由原帧派发")
	check(player._get_max_combo()==3,"female base uses three stages without inactive passives")
	check(player._anim_clips_data.Attack1.frames.map(func(v): return int(v))==[48,49,50,51,51,52],"female original duplicate frame restored")
	check(player._anim_clips_data.JumpAttack.frames.size()==11,"female double-cycle aerial attack restored")
	for fps: int in [30,60,144]:
		for direction: String in ["neutral","right","left"]:
			reset()
			if direction!="neutral": Input.action_press(direction)
			start_attack()
			var origin: Vector2 = player.position
			var elapsed: float = 0.0
			while elapsed < 0.1-0.000000001:
				var dt: float = minf(1.0/fps,0.1-elapsed)
				player._advance_body_animation(dt)
				elapsed += dt
			var expected: float = {"neutral":3.0,"right":10.6,"left":0.0}[direction]
			check(absf(player.position.x-origin.x-expected)<0.05,"female directional movement "+direction+" "+str(fps))
		reset()
		Input.action_press("attack")
		start_attack()
		var seen: Dictionary = {}
		for i in fps*2:
			seen[str(player.animated_sprite.animation)] = true
			player._advance_body_animation(1.0/fps)
			if player.current_state==player.State.Stay: break
		check(seen.has("Attack2") and seen.has("Attack3") and not seen.has("Attack4"),"held X follows original three-stage branch "+str(fps))
		reset()
		start_attack()
		var origin: Vector2 = player.position
		player._hitstop_until_ms = Time.get_ticks_msec()+10000
		player._refresh_anim_speed()
		player._advance_body_animation(1.0)
		check(player.position==origin and player.animated_sprite.frame==0,"female hitstop freezes displacement and body")
	reset()
	# 持续重叠重播同一普攻，也应每次只伤害一次，不需依赖离开Area。
	target.position=player.position
	await physics_frame
	contacts=0
	for n in 2:
		start_attack()
		player.animated_sprite.set_frame_and_progress(3,0.0)
		player._on_animated_frame_changed()
		player._attack_box_node().sample_attack_segment()
		player._hitstop_until_ms=0
		player._refresh_anim_speed()
	check(contacts==2,"female replayed normal original boxes hit exactly once each")

func weapon_geometry(role: String) -> void:
	var kinds: Dictionary = {}
	for id: String in player._get_equip_db().weapon:
		player.switch_equip_part("weapon",id)
		var type: String = player._get_weapon_type()
		if role == "GhostKnight_female":
			# 90us 这两段的攻击框仅来自女鬼剑 at_ 武器层，逐件验证，不能只检查武器大类。
			for alias: String in ["Attack3", "DashAttack"]:
				reset()
				player._change_state(player.State.Attack3 if alias == "Attack3" else player.State.DashAttack)
				var active: Array[int] = []
				for i in player.animated_sprite.sprite_frames.get_frame_count(alias):
					player.animated_sprite.set_frame_and_progress(i, 0.0)
					if player.box_painter.attack_active:
						active.append(i)
				if alias == "Attack3":
					check(active == [3,4], "第三刀武器帧 " + id)
				else:
					check(active in [[1,2,3],[2,3],[2,3,6]], "前冲攻击武器帧 " + id)
		if kinds.has(type) and id!="lswd0900": continue
		kinds[type]=true
		reset()
		start_attack()
		player.animated_sprite.set_frame_and_progress(3,0.0)
		player._on_animated_frame_changed()
		var dirs: Array = player.get_weapon_ani_dirs()
		if role=="GhostKnight_female":
			check(dirs.all(func(v): return str(v).begins_with("at_")),"female real EQU model "+id)
			check(player.get_weapon_attack_boxes_raw("Attack1",3).is_empty(),"female never borrows male normal weapon box "+id)
		elif role=="GhostKnight_male":
			check(not player.get_weapon_attack_boxes_raw("Attack1",3).is_empty(),"male real weapon box including Apophis "+id)
		check(player._attack_box_node().segment_ledger,"normal replay ledger enabled "+id)
	check(kinds.size()==5,"five weapon geometries "+role)

func gunner() -> void:
	var kinds: Dictionary = {}
	for id: String in player._get_equip_db().weapon:
		player.switch_equip_part("weapon",id)
		var type: String = player._get_weapon_type()
		if kinds.has(type): continue
		kinds[type]=true
		for fps: int in [30,60,144]:
			reset()
			player._start_jump()
			player._advance_normal_jump(0.3)
			player._change_state(player.State.JumpAttack)
			var air: RefCounted = player.get("_air_attack")
			var expected: int = {"revolver":4,"automatic":5,"musket":2,"hcannon":1,"bowgun":7}[type]
			var before: int = bullets
			for i in fps*4:
				air.queue()
				player._advance_body_animation(1.0/fps) # 独立推进空射，保持高度以测完整每跳上限。
				if not air.active: break
			check(bullets-before==expected and air.shots==expected,"five guns actual air bullet limit "+type+" "+str(fps))
			check(not air.begin(),"exhausted same jump cannot restart shots")
			reset()
			player._start_jump()
			player._advance_normal_jump(0.3)
			player._change_state(player.State.JumpAttack)
			before=bullets
			player._change_state(player.State.Damage1)
			player._advance_body_animation(1.0)
			check(not air.active and bullets==before,"interrupted air windup has no delayed shot")
		# 实际Dash+X入口，原滑铲盒对真实HurtBox命中，不只播动作。
		reset()
		target.position=player.position
		await physics_frame
		player.playable.dash_arm_dir=Vector2.RIGHT
		Input.action_press("right")
		player._change_state(player.State.Dash)
		await process_frame
		Input.action_press("attack")
		contacts=0
		player._process(1.0/60.0)
		Input.action_release("attack")
		check(player.current_state==player.State.DashAttack,"actual Dash+X enters slide")
		for i in 60:
			player._hitstop_until_ms=0
			player._refresh_anim_speed()
			player._advance_body_animation(1.0/60.0)
			if player.current_state!=player.State.DashAttack: break
		check(contacts==1,"sliding original body box hits once "+type+" actual="+str(contacts))
		check(player.position.x>510,"slide moves through project collision path")
		print("AIR SLIDE VERIFIED ",type)
	# 落地恰在pre-wait之前，剩余delta不得迟发子弹或留在空射状态。
	reset()
	player.switch_equip_part("weapon","gg_auto0402")
	player._start_jump()
	player._advance_normal_jump(0.3)
	player._change_state(player.State.JumpAttack)
	var before: int = bullets
	player.jump_z=0.1
	player.jump_velocity=-500.0
	player._advance_normal_jump(0.1)
	check(not player.is_jumping and player.current_state==player.State.Stay and bullets==before,"landing clears air windup immediately without late bullet")
	reset()
	player._start_jump()
	player._advance_normal_jump(0.3)
	player._change_state(player.State.JumpAttack)
	var air: RefCounted = player.get("_air_attack")
	player._advance_body_animation(0.3)
	var spent: int = air.shots
	player.switch_equip_part("weapon","gg_bowgun0303")
	check(not air.active and player.current_state==player.State.Jump and air.shots==spent,"midair gun change stops old phase without resetting quota")
	check(player.get("_normal_attack").pending_audio.is_empty(),"midair gun change discards old delayed gun sounds")
	# 没有装备武器时只返回跳跃，不索引不存在的枪表。
	var weapon: Dictionary = player._equipment_config.weapon
	player._equipment_config.weapon={}
	player._change_state(player.State.JumpAttack)
	check(not air.active and player.current_state==player.State.Jump,"unarmed air attack safely rejected")
	player._equipment_config.weapon=weapon

func run() -> void:
	CombatLog.enabled=false
	root.size=Vector2i(1119,600)
	holder=Node2D.new()
	root.add_child(holder)
	current_scene=holder
	holder.child_entered_tree.connect(func(node: Node):
		if node is Bullet:
			bullets+=1
			check(is_equal_approx(node.damage, 38.0 * 5.272), "女枪普通弹按空槽物攻与基础精通计算一次")
			node.set_physics_process(false))
	target=HurtBox.new()
	target.owner_stats=BaseStats.new()
	target.owner_stats.hp=100000
	target.invincible_time=0
	target.collision_layer=CombatLayers.ENEMY_HURT
	target.collision_mask=CombatLayers.PLAYER_ATTACK
	var shape:=CollisionShape2D.new()
	shape.shape=RectangleShape2D.new()
	shape.shape.size=Vector2(800,600)
	target.add_child(shape)
	holder.add_child(target)
	target.position=Vector2(-4000,-4000)
	target.damage_received.connect(func(_d: float,_k: Vector2): contacts+=1)
	for role: String in ["GhostKnight_male","GhostKnight_female","Gunner_female"]:
		player=load("res://main/player/"+role+"/"+role+".tscn").instantiate()
		holder.add_child(player)
		for i in 70: await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		reset()
		if role!="Gunner_female": weapon_geometry(role)
		if role=="GhostKnight_female":
			var rates := {"Attack1":0.75,"Attack2":0.85,"Attack3":2.05,"Attack4":1.4,"DashAttack":3.0,"JumpAttack":2.5}
			for action: String in rates:
				check(is_equal_approx(player.normal_attack_damage(action), 47.0 * 5.272 * rates[action]), "女鬼剑地下城倍率 " + action)
			await female()
		if role=="Gunner_female": await gunner()
		reset()
		player.queue_free()
		await process_frame
		print("NORMAL REBUILD VERIFIED ",role)
	for node: Node in root.get_node("AudioManager").find_children("*","AudioStreamPlayer",true,false):
		node.stop()
		node.stream=null
	holder.queue_free()
	await process_frame
	DnfRuntimeAssets.clear_cache()
	var cleanup_start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec()-cleanup_start < 150: await process_frame
	print("NORMAL REBUILD DONE fail=",fails)
	quit(fails)
