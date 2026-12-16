extends SceneTree
var fails := 0
var player: BasePlayerCharacter
var enemy: Goblin
var hits: Dictionary = {}
var sound_counts: Dictionary = {}
func heard(stream: AudioStream, _db: float, _pan: float) -> void:
	sound_counts[stream] = int(sound_counts.get(stream,0))+1
var holder: Node2D
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", message)
func landed(_target: Node, _damage: float) -> void:
	var name := str(player.animated_sprite.animation)
	print("NORMAL HIT ", name, " f", player.animated_sprite.frame, " key=", player._attack_box_node().get("_segment_key"), " ledger=", player._attack_box_node().segment_ledger)
	hits[name] = int(hits.get(name, 0)) + 1
	check(player._hitstop_until_ms > Time.get_ticks_msec(), "real attacker hitstop feedback")
func reset() -> void:
	var controller: RefCounted = player.get("_basic_skills")
	if controller != null: controller.finish(false)
	player.skill_playing = false
	player.current_skill_data = null
	player.combo_step = 0
	player._attack_hit = 0
	player._change_state(player.State.Stay)
	player.position = Vector2(500, 330)
	player.stats.mp = 100000
	player._hitstop_until_ms = 0
	root.get_node("SkillManager").get("_cooldowns").clear()
func step(dt: float) -> void:
	player._hitstop_until_ms = 0
	player._refresh_anim_speed()
	player._process(dt)
func run() -> void:
	CombatLog.enabled = false
	holder = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	root.get_node("EventBus").sfx_play_stream.connect(heard)
	for role: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		player = load("res://main/player/" + role + "/" + role + ".tscn").instantiate()
		holder.add_child(player)
		for i in 70: await process_frame
		player.set_process(false)
		reset()
		if role == "GhostKnight_male": await normal_and_swap()
		else: await weapon_swap(role)
		for fps: int in [30, 60, 144]:
			reset()
			var code: String = {"GhostKnight_male":"swordman", "GhostKnight_female":"atswordman", "Gunner_female":"atgunner"}[role]
			var key := "skill/" + code + "/magicalattackup.skl"
			var indicator: Node2D = player.get("_buff_cast_indicator")
			var charging: AudioStream = indicator.get("_audio_streams").MOON_CURTAIN_LIGHT
			var before_charging: int = int(sound_counts.get(charging,0))
			player.try_cast_skill_key(key)
			var released: AudioStream = indicator.get("_audio_streams").BUFF_ICON_SET
			var intup: AudioStream = indicator.get("_audio_streams").BUFF_INTUP
			check(released != null and intup != null,"native generic/specific release streams preloaded")
			check(charging != null and charging != released and int(sound_counts.get(charging,0))==before_charging+1,"distinct native casting SFX fires on entry "+role)
			var before_release: int = int(sound_counts.get(released,0))
			var before_intup: int = int(sound_counts.get(intup,0))
			check(indicator.get_node("Under").texture.get_size() == Vector2(52,4), "native cast bar frame dimensions")
			check(indicator.get_node("Bar").texture_progress.get_size() == Vector2(50,2), "native cyan fill frame dimensions")
			check(indicator.get_node("Decoration").texture.get_size() == Vector2(59,9) and indicator.get_node("Cap").texture.get_size() == Vector2(1,4), "native decoration and moving cap")
			check(indicator.casting and indicator.visible and indicator.get_node("Bar").visible, "casting bar begins " + role)
			var control: RefCounted = player.get("_basic_skills")
			var cast_ms: float = float(control.get("runtime").source.casting_ms) / player.get_speed_rate("cast speed")
			var time := 0.0
			while time < cast_ms * 0.5 / 1000.0:
				var dt := minf(1.0/fps, cast_ms * 0.5 / 1000.0 - time)
				step(dt)
				time += dt
			check(absf(indicator.get_node("Bar").value - 25.0) <= 1.0, "progress uses real casting clock and integer clipping " + role)
			check(indicator.get_node("Cap").position.x == -25.0+indicator.get_node("Bar").value, "cap follows integer fill edge")
			check(indicator.position.y < 0.0, "casting indicator above head")
			var found := false
			for track: Dictionary in player._native_effect_player.tracks:
				if str(track.definition.get("attachment", "")) == "buff_head": found = true
			check(found, "native gathering effect attached at head " + role)
			check(int(sound_counts.get(released,0))==before_release and int(sound_counts.get(intup,0))==before_intup,"release SFX do not play during charging")
			check(int(sound_counts.get(charging,0))==before_charging+1,"casting progress frames do not restart casting SFX")
			while time < (cast_ms + 150) / 1000.0:
				step(1.0/fps)
				time += 1.0/fps
			check(not indicator.casting and indicator.get_node("Icon").visible and indicator.get_node("Icon").texture != null, "completed cast shows native skill icon " + role)
			check(not indicator.get_node("Bar").visible, "bar ends with casting")
			check(not indicator.get_node("Under").visible and not indicator.get_node("Decoration").visible and not indicator.get_node("Cap").visible,"all native gauge layers finish together")
			check(int(sound_counts.get(released,0))==before_release+1 and int(sound_counts.get(intup,0))==before_intup+1,"native generic and ancient-memory SFX each play once at release")
			indicator.complete()
			check(int(sound_counts.get(released,0))==before_release+1,"duplicate completion does not replay release SFX")
			check(int(sound_counts.get(charging,0))==before_charging+1,"completion does not replay casting SFX")
			indicator._process(1.0)
			check(not indicator.visible, "completion icon expires")
			reset()
			player.try_cast_skill_key(key)
			step(0.05)
			control.finish(false)
			check(not indicator.visible and not indicator.casting, "interrupted buff clears indicator")
			check(int(sound_counts.get(released,0))==before_release+1,"cancel does not play completion SFX")
			check(int(sound_counts.get(charging,0))==before_charging+2,"next cast gets one new entry SFX, cancel adds none")
		reset()
		var leap: String = "skill/"+{"GhostKnight_male":"swordman","GhostKnight_female":"atswordman","Gunner_female":"atgunner"}[role]+"/jumppowerup.skl"
		var indicator: Node2D = player.get("_buff_cast_indicator")
		var generic_stream: AudioStream = indicator.get("_audio_streams").BUFF_ICON_SET
		var leap_stream: AudioStream = indicator.get("_audio_streams").BUFF_LEAP
		var casting_stream: AudioStream = indicator.get("_audio_streams").MOON_CURTAIN_LIGHT
		var casting_before: int = int(sound_counts.get(casting_stream,0))
		var generic_before: int = int(sound_counts.get(generic_stream,0))
		var leap_before: int = int(sound_counts.get(leap_stream,0))
		player.try_cast_skill_key(leap)
		check(int(sound_counts.get(casting_stream,0))==casting_before+1,"leap starts native casting SFX "+role)
		for i in 180:
			step(1.0/60)
			if not indicator.casting: break
		check(int(sound_counts.get(generic_stream,0))==generic_before+1 and int(sound_counts.get(leap_stream,0))==leap_before+1,"actual leap release plays generic/specific SFX once "+role)
		check(int(sound_counts.get(casting_stream,0))==casting_before+1,"leap completion does not replay casting SFX "+role)
		player.queue_free()
		await process_frame
	print("COMBAT FEEDBACK DONE fail=", fails)
	quit(fails)
func normal_and_swap() -> void:
	enemy = load("res://main/enemy/Goblin/Goblin.tscn").instantiate()
	holder.add_child(enemy)
	enemy.ai_state_machine.set_process(false)
	enemy.set_physics_process(false)
	enemy.stats.hp_max = 10000
	enemy.stats.hp = 10000
	print("GOBLIN INVINCIBLE ", enemy.hurt_box.invincible_time)
	check(is_zero_approx(enemy.hurt_box.invincible_time), "serialized goblin has no unintended half-second invulnerability")
	player._attack_box_node().hit_landed.connect(landed)
	for fps: int in [30,60,144]:
		reset()
		enemy.position = player.position + Vector2(75,24)
		for i in 3: await physics_frame
		hits.clear()
		var hp: float = enemy.stats.hp
		player.combo_step = 1
		player._attack_hit = 1
		player._change_state(player.State.Attack1)
		for i in fps*3:
			if player.combo_step < player._get_max_combo(): player._queue_attack_combo()
			step(1.0/fps)
			await process_frame
			if player.current_state == player.State.Stay: break
		for name: String in ["Attack1","Attack2","Attack3"]:
			check(int(hits.get(name,0)) == 1, "actual goblin receives each normal hit exactly once " + name + " fps=" + str(fps) + " hits=" + str(hits) + " enemy=" + str(enemy.position) + " player=" + str(player.position))
		# 满级空槽物攻 46，基础精通 +427.2%，普通三段分别 -15%、0%、+20%。
		check(is_equal_approx(hp - enemy.stats.hp, 46.0 * 5.272 * (0.85 + 1.0 + 1.2)), "男鬼剑普攻三段实际扣血")
	player._attack_box_node().hit_landed.disconnect(landed)
	enemy.queue_free()
	await process_frame
	await weapon_swap("GhostKnight_male")

func weapon_swap(role: String) -> void:
	reset()
	var code: String = {"GhostKnight_male":"swordman", "GhostKnight_female":"atswordman", "Gunner_female":"atgunner"}[role]
	var key := "skill/" + code + "/magicalattackup.skl"
	player.try_cast_skill_key(key)
	var root_id: int = player._effect_root.get_instance_id()
	var rear: Node = player._native_effect_player.get("_rear_root")
	var db := player._get_equip_db()
	var types: Array = ["revolver","automatic","musket","hcannon","bowgun"] if role == "Gunner_female" else ["ssword","katana","club","hsword","beamsword"]
	for type: String in types:
		reset()
		for id: String in db.weapon:
			if str(db.weapon[id].get("equ_path", "")).contains("weapon/" + type + "/"):
				player.switch_equip_part("weapon",id)
				break
		await process_frame
		check(is_instance_valid(player._effect_root) and player._effect_root.get_instance_id() == root_id, "swap preserves skill effect root " + type)
		check(is_instance_valid(rear), "swap preserves rear effect layer " + type)
		player.try_cast_skill_key(key)
		step(0.15)
		check(is_instance_valid(player._native_effect_player), "cast after weapon switch works " + type)
