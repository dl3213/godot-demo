extends SceneTree
## 原素材/方向选材、真实伤害反馈、出生位置/生命周期和相机偏移隔离。
var fails := 0
var scene: Node2D
var player: BasePlayerCharacter
var enemy: BaseEnemy
var camera: Camera2D

func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ",message)

func run() -> void:
	CombatLog.enabled = false
	scene = Node2D.new()
	root.add_child(scene)
	current_scene = scene
	camera = Camera2D.new()
	scene.add_child(camera)
	camera.make_current()
	camera.offset = Vector2(7,-4)
	camera.position = Vector2(500,300)
	CombatImpact.prepare()
	var cfg := CombatImpact.data()
	var total := 0
	for name: String in cfg.clips:
		for frame: Dictionary in cfg.clips[name].frames:
			var source := CombatImpact.texture_for(frame)
			var texture: Texture2D = source.get("texture")
			check(texture != null,"native IMG frame "+name)
			if texture != null: total += 1
	var p := {"material":"[cut]","direction":"[hit lift up]","blood":"[blood]","elements":[],"attack_type":"[physic]"}
	check(CombatImpact.select_layers(p,false,true)==["slashsmall3.ani","splashbloodsmall1.ani"],"upward native variant + blood")
	p.direction = "[hit down]"
	check(CombatImpact.select_layers(p,true,false)==["slashlarge1.ani"],"downward variant without organic blood")
	p.direction = "[hit horizon]"
	check(CombatImpact.select_layers(p,false,false)==["slashsmall2.ani"],"horizontal native variant")
	p.material = "[blow]"
	check(CombatImpact.select_layers(p,false,false)==["knocksmall.ani"],"blunt material")
	p.material = "[cut]"
	p.elements = ["[dark element]"]
	p.attack_type = "[magic]"
	var names := CombatImpact.select_layers(p,false,false)
	check(names==["elementalhiteffect/dark_bg.ani","elementalhiteffect/dark_glow.ani","elementalhiteffect/dark_normal.ani","slashsmall2.ani"],"magic dark layered, no neutral magic overlay")
	p.elements = ["[no element]"]
	check(CombatImpact.select_layers(p,false,false)[0]=="elementalhiteffect/none_normal.ani","neutral magic source overlay")
	var fade := CombatImpact.new()
	scene.add_child(fade)
	fade.start(["elementalhiteffect/dark_bg.ani"])
	fade.set_process(false)
	var fade_source: Dictionary = cfg.clips["elementalhiteffect/dark_bg.ani"].frames[0]
	fade.update_at(float(fade_source.delay)*0.5)
	var fade_sprite: Sprite2D = fade.layers[0].sprite
	var fade_next: Dictionary = cfg.clips["elementalhiteffect/dark_bg.ani"].frames[1]
	check(is_equal_approx(fade_sprite.modulate.a,(float(fade_source.rgba[3])+float(fade_next.rgba[3]))/510.0),"source interpolation fades alpha continuously")
	check(is_equal_approx(fade_sprite.scale.x,(float(fade_source.rate[0])+float(fade_next.rate[0]))*0.5),"source interpolation changes native scale continuously")
	fade.queue_free()
	await process_frame
	# 真实父级场景含缩放，命中特效仍锁定世界交叠点。
	enemy = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	scene.add_child(enemy)
	enemy.position = Vector2(700,380)
	enemy.stats.hp = 100000
	enemy.stats.hp_max = 100000
	enemy.set_process(false)
	enemy.set_physics_process(false)
	enemy.ai_state_machine.set_process(false)
	for role: String in ["GhostKnight_male","GhostKnight_female","Gunner_female"]:
		player = load("res://main/player/"+role+"/"+role+".tscn").instantiate()
		scene.add_child(player)
		for i in 50: await process_frame
		player.set_process(false)
		player.set_physics_process(false)
		for fps: int in [30,60,144]:
			for direction: float in [-1.0,1.0]:
				var hit := HitBox.new()
				scene.add_child(hit)
				hit.damage = 1.0
				hit.segment_ledger = true
				hit.set_attack_segment(true,"test")
				var packet := HitFeedback.for_player(player,"Attack1")
				packet.facing = direction
				# 女枪枪身原ATK为etc；本轮该分支不得伪造普通斩击。
				hit.feedback_snapshot = packet
				var before := get_nodes_in_group("combat_impacts").size()
				enemy.hurt_box.receive_hit(hit)
				var effects := get_nodes_in_group("combat_impacts")
				var expected := CombatImpact.select_layers(packet.visual,true,true)
				if not expected.is_empty(): check(effects.size()==before+1,"exactly one impact per accepted native hit "+role)
				if effects.size()>before:
					var effect: CombatImpact = effects.back()
					effect.set_process(false)
					var origin := effect.global_position
					check(origin.is_equal_approx(enemy.hurt_box.global_position),"overlap fallback locked world origin")
					var elapsed := 0.0
					while elapsed < 250.0:
						elapsed += 1000.0/float(fps)
						effect.update_at(elapsed)
					check(effect.global_position==origin,"independent origin does not follow attacker")
					effect.update_at(10000.0)
					check(effect.is_queued_for_deletion(),"all layers finish and release")
				var rejected_count := get_nodes_in_group("combat_impacts").size()
				enemy.hurt_box.receive_hit(hit)
				check(get_nodes_in_group("combat_impacts").size()==rejected_count,"same segment rejected without VFX duplicate")
				hit.queue_free()
				await process_frame
		# 接触检测不扣血也不生火花。
		var detector := HitBox.new()
		detector.contact_only = true
		scene.add_child(detector)
		detector.feedback_snapshot = HitFeedback.for_player(player,"Attack1")
		var count := get_nodes_in_group("combat_impacts").size()
		enemy.hurt_box.receive_hit(detector)
		check(get_nodes_in_group("combat_impacts").size()==count,"grab try detection is not a damage impact")
		detector.queue_free()
		if role == "GhostKnight_male":
			var basic: RefCounted = player.get("_basic_skills")
			player._change_state(player.State.Stay)
			basic.begin(player._build_skill_data("skill/swordman/hopsmash.skl"))
			basic.stage = 1
			basic._play_stage()
			player.animated_sprite.set_frame_and_progress(4,0.0)
			basic.frame_changed()
			var landed_camera: CombatCamera = camera.get_node_or_null("CombatCamera")
			check(landed_camera != null and landed_camera.amplitude==2 and landed_camera.duration_ms==100.0,"actual hopsmash landing starts native first-phase shake")
			if landed_camera != null:
				landed_camera.set_process(false)
				landed_camera.advance(25)
				basic.frame_changed()
				check(landed_camera.elapsed_ms==25.0,"same landing frame does not restart camera timer")
				landed_camera.clear()
			basic.finish(false)
		if role == "Gunner_female": await gunner_impacts()
		player.queue_free()
		await process_frame
	# 原算法不衰减、不改相机位置/外部偏移；更换相机/删除控制器均归还。
	for fps: int in [30,60,144]:
		var controller := CombatCamera.request(enemy,"hopsmash_landing")
		controller.set_process(false)
		var baseline := camera.offset
		var time := 0.0
		while time < 100.0:
			controller.advance(1000.0/float(fps))
			time += 1000.0/float(fps)
			check(absf(controller.applied.x)<=2.0 and absf(controller.applied.y)<=2.0,"source amplitude bounds")
			check(controller.applied==controller.applied.round(),"integer source shake")
			check(camera.position==Vector2(500,300),"shake leaves tracking position unchanged")
		controller.advance(1000.0)
		check(camera.offset.is_equal_approx(baseline),"finish restores original offset "+str(fps))
		controller.begin(5,300)
		controller.advance(16)
		camera.offset += Vector2(3,1)
		controller.begin(2,100)
		check(camera.offset.is_equal_approx(baseline+Vector2(3,1)),"new request replaces and preserves external offset")
		controller.advance(16)
		controller.free()
		check(camera.offset.is_equal_approx(baseline+Vector2(3,1)),"free restores own offset")
		camera.offset = Vector2(7,-4)
	var old_camera_controller := CombatCamera.request(enemy,"hopsmash_landing")
	old_camera_controller.set_process(false)
	old_camera_controller.advance(10)
	var alternate := Camera2D.new()
	scene.add_child(alternate)
	alternate.make_current()
	old_camera_controller.advance(10)
	check(camera.offset.is_equal_approx(Vector2(7,-4)),"camera switch releases old camera shake")
	alternate.queue_free()
	camera.make_current()
	# 渐变图层实播，取样用于GL核图。
	if DisplayServer.get_name() != "headless":
		var effect := CombatImpact.new()
		scene.add_child(effect)
		effect.position = Vector2(500,270)
		effect.start(["slashlarge1.ani","elementalhiteffect/none_normal.ani"])
		effect.set_process(false)
		effect.update_at(40.0)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.tmp/86_hit_visual/impact_gl.png")
	scene.queue_free()
	await process_frame
	check(get_nodes_in_group("combat_impacts").is_empty(),"scene exit releases hit objects")
	# 给真实混音线程清理时间，不把固定FPS模拟时间当墙钟。
	for node: Node in root.get_node("AudioManager").find_children("*","AudioStreamPlayer",true,false):
		node.stop()
		node.stream = null
	DnfRuntimeAssets.clear_cache()
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec()-start < 150: await process_frame
	print("COMBAT IMPACT DONE frames=",total," fail=",fails)
	quit(fails)

func gunner_impacts() -> void:
	var normal: RefCounted = player.get("_normal_attack")
	var kinds := {}
	for id: String in player._get_equip_db().weapon:
		var item: Dictionary = player._get_equip_db().weapon[id]
		var kind := str(item.get("equ_path", "")).get_base_dir().get_file()
		if kinds.has(kind): continue
		player.switch_equip_part("weapon",id)
		kind = player._get_weapon_type()
		kinds[kind] = true
		for aim: String in ["up","down","jump"]:
			var cfg: Dictionary = normal.config.projectiles[kind][aim]
			var assets: Dictionary = normal.projectile_assets[kind+"/"+aim]
			var bullet: HitBox = load("res://main/player/Gunner_female/GunnerProjectile.gd").new()
			bullet.setup_native(player,1.0,cfg,assets.bullet,Vector2(0,-50),80.0,aim=="jump")
			scene.add_child(bullet)
			bullet.guard_current_shapes = false # 只隔离反馈测试；实际弹道命中由既有专项核对。
			bullet.damage = 1.0
			var before := get_nodes_in_group("combat_impacts").size()
			enemy.hurt_box.receive_hit(bullet)
			var effects := get_nodes_in_group("combat_impacts")
			check(effects.size()==before+1,"five native gun impacts "+kind+"/"+aim)
			if effects.size()>before:
				var effect: CombatImpact = effects.back()
				effect.set_process(false)
				var selected: Array = []
				for layer: Dictionary in effect.layers: selected.append(layer.name)
				if kind=="hcannon":
					check(selected.has("knocksmall.ani") or selected.has("knocklarge.ani"),"cannon ATK blow uses source knock, no flying flame")
				else:
					var expected: String = CombatImpact.data().gunner_normal_hits[kind][aim]
					check(selected.has(expected),"source custom gun hit ANI selected")
					var expected_angle := deg_to_rad(-float(cfg.rotation_angle[1])) if kind=="bowgun" else 0.0
					check(is_equal_approx(effect.custom_rotation,expected_angle),"only bowgun adds flight rotation; Up/DownDefault keeps source orientation")
				if kind=="bowgun":
					var origin := effect.global_position
					enemy.position.x += 30
					effect._process(0)
					check(effect.global_position.is_equal_approx(origin+Vector2(30,0)),"bowgun native target-anchored impact follows victim")
					enemy.position.x -= 30
				effect.update_at(10000)
			var count := get_nodes_in_group("combat_impacts").size()
			enemy.hurt_box.receive_hit(bullet)
			check(get_nodes_in_group("combat_impacts").size()==count,"retired projectile cannot emit duplicate hit VFX")
			bullet.queue_free()
			await process_frame
	check(kinds.size()==5,"all five weapon types covered")
