extends SceneTree
## 检查双向立绘的视口与生命周期，再独立验证 26 招由真实 HUD 输入触发。
const Cutin := preload("res://main/player/AwakeningCutin.gd")
var fails := 0
var tested := 0
var inputs := 0
var impacts := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", label)

func run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.size = Vector2i(1119, 600)
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var actor: BasePlayerCharacter = load("res://main/player/%s/%s.tscn" % [role, role]).instantiate()
		root.add_child(actor)
		await process_frame
		var screen: Cutin = actor.get_node("AwakeningCutin")
		var data: Dictionary = actor.get("_awakening")
		check(data.size() == (10 if role == "GhostKnight_female" else 8), role)
		for key: String in data:
			var entry: Dictionary = data[key]
			var first: Rect2
			var viewport := actor.get_viewport_rect()
			for right: bool in [true, false]:
				actor.playable.facing_right = right
				actor.animated_sprite.flip_h = not right
				actor.skill_used.emit(key)
				var portrait := screen.portrait
				check(is_instance_valid(portrait), key + " 触发")
				if not is_instance_valid(portrait):
					continue
				var clock := 0.0
				var bounds: Rect2
				for frame: Dictionary in entry.tracks[0].frames:
					screen.advance(clock + float(frame.delay) / 2)
					clock += float(frame.delay)
					if frame.img.is_empty():
						continue
					var sprite: Sprite2D = portrait.renderer.tracks[0].sprite
					check(sprite.texture != null and sprite.visible, key + " 帧 " + str(frame.index))
					if sprite.texture != null:
						var rect: Rect2 = sprite.global_transform * sprite.get_rect()
						if rect.intersection(viewport).get_area() > bounds.intersection(viewport).get_area():
							bounds = rect
				check(bounds.intersection(viewport).get_area() > 60000, key + " 视口可见")
				if entry.has("slide_ms"):
					check(absf(bounds.end.y - viewport.size.y) <= 2.0, key + " 一觉底边")
				if right:
					first = bounds
					print("CUTIN ", key.get_file(), " ", bounds, " ms=", clock)
				else:
					check(absf(first.position.x + bounds.end.x - viewport.size.x) < 2, key + " 镜像")
				screen.advance(clock)
				check(screen.portrait == null and not screen.is_processing(), key + " 回收")
				tested += 1
			await process_frame
		for key: String in data:
			await cast(role,key)
		actor.skill_used.emit(data.keys()[0])
		actor._change_state(BasePlayerCharacter.State.Damage1)
		check(screen.portrait == null, role + " 受击")
		actor.queue_free()
		await process_frame
	check(inputs == 26, "真实输入数量")
	check(tested == 52, "双向数量")
	print("AWAKENING CUTINS DONE fail=", fails, " tested=", tested," casts=", inputs)
	quit(1 if fails else 0)

func cast(role: String, key: String) -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	var actor: BasePlayerCharacter = load("res://main/player/%s/%s.tscn" % [role,role]).instantiate()
	holder.add_child(actor)
	var dummy: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	var job := int(actor.get_native_skill_catalog().skills[key].professions[0])
	actor.set_growtype(job)
	actor.stats.mp = 100000
	actor.position = Vector2(300,320)
	actor.playable.facing_right = true
	actor.animated_sprite.flip_h = false
	dummy.position = actor.position + Vector2(105,47)
	var hud := root.get_node("GameHUD")
	hud.call("ensure_bound",actor)
	await process_frame
	root.get_node("SkillManager").get("_cooldowns").clear()
	if key in preload("res://main/player/GhostKnight_male/BerserkerSkills.gd").FRENZY_REQUIRED:
		actor.get("_buffs").call("apply","frenzy",0.0,1.0,0.0,"skill/swordman/frenzy.skl",true)
	if key == "skill/swordman/waveeye.skl":
		actor.get("_buffs").call("apply","dotarea",5000.0)
	if key == "skill/atgunner/g0.skl":
		check(actor.try_cast_skill_key("skill/atgunner/g1.skl"),"启动科罗纳")
		for tick in 120:
			await process_frame
			if not actor.skill_playing:
				break
	var bar := hud.get_node("SkillBar")
	var screen: Cutin = actor.get_node("AwakeningCutin")
	check(actor.assign_hotbar_skill("skill_e",key), "可绑定 "+key)
	bar.call("trigger_slot","skill_e")
	bar.call("release_slot","skill_e")
	check(is_instance_valid(screen.portrait), "真实出招触发 "+key)
	if is_instance_valid(screen.portrait):
		inputs += 1
	if key == "skill/swordman/swordman_handlingsword.skl":
		for tick in 360:
			await process_frame
			if not actor.skill_playing:
				break
		check(actor.get("_handling").get("orbit").size() == 5 and screen.portrait == null, "万剑归宗御剑状态")
		impacts = 0
		dummy.hurt_box.damage_received.connect(func(damage: float, _knockback: Vector2) -> void:
			if damage > 0: impacts += 1)
		bar.call("trigger_slot","skill_e")
		check(screen.portrait == null and actor.get("_handling").get("orbit").is_empty(), "万剑归宗收剑不重复立绘")
		for tick in 400:
			await process_frame
		check(impacts > 0, "万剑归宗收剑实际命中")
		print("HANDLING hits=",impacts)
	holder.queue_free()
	await process_frame
