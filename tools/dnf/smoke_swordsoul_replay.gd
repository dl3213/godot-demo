extends SceneTree
## 单独运行、使用内存快捷栏。默认轮播全表，--suite 连续验证正向、反向、范围外和远端。
## 日志只统计本项目实际可见轨道、音频流事件和沙包伤害，不能证明与原客户端一致。
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const SLOT := "skill_e"
const ComboVisual := preload("res://main/player/SkillObject.gd")
const COMBO_STAGES := {"ssword":3, "katana":4, "club":4, "hsword":2, "beamsword":3}
var player: BasePlayerCharacter
var dummy: BaseEnemy
var bar: Node
var casts: Array[String] = []
var hits: Array[int] = []
var ratios: Array[float] = []
var hit_sources: Array[String] = []
var combo_objects: Array[String] = []
var impulses: Dictionary = {}
var sounds: Array[int] = []
var swing_sources: Dictionary = {}
var swing_frames: Array[int] = []
var end_sources: Array[AudioStream] = []
var end_swings: Array[int] = []
var mind_hold_frames := 0
var combo_voice_sources: Array[AudioStream] = []
var combo_voices: Array[int] = []
var voices: Array[int] = []
var tick: int
var fails: int = 0
var count: int = 0
var miss: bool
var far: bool
var mirror: bool
var total_objects: int = 0
var extra_input := false
var low_mastery := false
var limit_enabled := true
var rapid_cap := 0
var contact_status: Array[String] = []
var crash_hold_frames := 1
var wind_ticks: Array[int] = []
var wave_count := 0
var shock_count := 0
var wave_direction := 0
var wave_y := 0.0
var wave_interval := 0.0
var draw_hold_frames := 1
var leave_on_hit := false

func _initialize() -> void:
	if OS.get_cmdline_user_args().has("--client"):
		# 在首个角色加载前为本次独立进程指定唯一来源，禁止回落到旧客户端。
		var cfg := DnfRuntimeAssets.config()
		var source_root := str(cfg.get("client_root", ""))
		if source_root.is_empty() or not FileAccess.file_exists(source_root.path_join("Script.pvf")):
			print("FAIL 缺少有效的 client_root")
			quit(1)
			return
		cfg.npk_source = "client"
	call_deferred("run")

func check(ok: bool, reason: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", reason)

func visible_tracks(renderer: Node) -> bool:
	if not is_instance_valid(renderer):
		return false
	for track: Dictionary in renderer.get("tracks"):
		var sprite := track.get("sprite") as Sprite2D
		if is_instance_valid(sprite) and sprite.is_visible_in_tree() and sprite.texture != null:
			return true
	return false

## 构造独立来袭者，发送命中后立即移到另一侧。延迟扣血回调必须读到命中瞬间的方向。
func receive_strike(from_back: bool, protected_hit: bool = false) -> void:
	var actor := Node2D.new()
	player.get_parent().add_child(actor)
	var incoming := HitBox.new()
	actor.add_child(incoming)
	incoming.damage = 1.0
	incoming.feedback_snapshot = {"source_actor":weakref(actor), "victim_stop_ms":0.0}
	var dx := player._facing_sign() * (-80.0 if from_back else 80.0)
	actor.global_position = player.global_position + Vector2(dx, 0.0)
	var hurt: HurtBox = player._hurt_box_node()
	var invincible := hurt.invincible_time
	hurt.invincible_time = 0.0
	var hp := player.stats.hp
	hurt.receive_hit(incoming)
	hurt.invincible_time = invincible
	actor.global_position.x -= 2.0 * dx
	await process_frame
	actor.queue_free()
	check(player.current_state == player.State.Damage1 and player.stats.hp == hp - float(not protected_hit),
		"反击前仅强化保护可免伤，均保留硬直 " + str([from_back, protected_hit, hp, player.stats.hp]))

func prepare_hitback(key: String) -> void:
	bar.call("trigger_slot", SLOT)
	check(not casts.has(key) and not player.is_skill_hotbar_enabled(key), "待机不能使用逆转反击")
	await receive_strike(false)
	bar.call("trigger_slot", SLOT)
	check(not casts.has(key) and not player.is_skill_hotbar_enabled(key), "正面受击不能反击")
	player._change_state(player.State.Stay)
	player.animated_sprite.flip_h = not mirror
	player.playable.facing_right = mirror
	await receive_strike(true, int(player.config.passive_levels.hitbackex) > 0)
	check(player.is_skill_hotbar_enabled(key), "背击硬直期间开放反击")

func check_damage_window(anim: String) -> void:
	var frame := player.animated_sprite.frame
	var enabled := 0
	for shape: Node in player._hurt_box_node().get_children():
		if shape is CollisionShape2D and not shape.disabled:
			enabled += 1
	var expected := player.box_painter.damage_rects(anim, frame, player._facing_sign()).size()
	check(enabled == expected, "%s 第 %d 帧受击盒数 %d，原始帧 %d" % [anim, frame, enabled, expected])

func replay(key: String, expected_chain: int = 0, short_reach: int = -1, accepted: Array = [], rejected: Array = []) -> void:
	var slug: String = key.get_file().get_basename()
	var recorded_combo := slug == "weaponcombo" and expected_chain > 0
	var slot := "skill_s" if slug == "weaponcombo" else ("skill_h" if slug == "flowmind" else SLOT)
	contact_status.clear()
	dummy.ailments.clear()
	if DisplayServer.get_name() != "headless":
		root.title = "剑魂技能回放 · %s  %s" % [str(player._get_skills_json()[key].name), slug]
	player.position = Vector2(984 if mirror else 135, 350)
	player.playable.facing_right = not mirror
	player.animated_sprite.flip_h = mirror
	var distance: float = 385.0 if far else 90.0
	if slug == "backstepcutter" and not far:
		distance = 45.0 # 后跳会继续后撤，近靶需在本体与剑气的交集。
	var old_clamp: bool = player.playable.viewport_clamp
	if rapid_cap > 0:
		# 还原道场墙角，使用原有视口边界，只限制身体位移。沙包留在初始位置。
		player.playable.viewport_clamp = true
		player.position.x = 40.0 if mirror else player.get_viewport_rect().size.x - 40.0
		distance = -30
	if short_reach >= 0:
		# 靶左沿 157，越过本体最远 154，只有前两段精通盒和三次独立剑气能触及。
		distance = 183.0
	if slug == "chargecrash" and not far:
		# 前方沙包，位移约 142.5px 后仍在斩击与冲击波的交集。
		distance = 220
	if slug == "flowmindone" and not far:
		distance = 150.0
	if slug == "flowmindtwo" and not far:
		# 固定沙包在跃的落点前方，覆盖空中挥击与钝器落地波的交集。
		distance = 310.0
	# 流星落爆炸第 2 帧下沿达 268px，沙包又高出原点约 160px；须让整个受击盒处于攻击范围外。
	dummy.position = player.position + Vector2(distance * player._facing_sign(), 47 + (520 if miss else 0))
	player.stats.mp = 0.0
	root.get_node("SkillManager").get("_cooldowns").clear()
	await physics_frame
	await process_frame
	check(player.assign_hotbar_skill(slot, key), slug + " 无法绑定")
	casts.clear()
	if slug == "hitback":
		await prepare_hitback(key)
	elif slug == "backstepcutter":
		player._start_backstep()
		await process_frame
	hits.clear()
	ratios.clear()
	hit_sources.clear()
	combo_objects.clear()
	impulses.clear()
	sounds.clear()
	swing_frames.clear()
	end_swings.clear()
	combo_voices.clear()
	voices.clear()
	total_objects = 0
	wind_ticks.clear()
	wave_count = 0
	shock_count = 0
	wave_y = 0.0
	wave_interval = 0.0
	tick = 0
	var phases: Array[String] = []
	var boxes: Array[String] = []
	var effect_frames: int = 0
	var additional_stab_fx := false
	var objects: int = 0
	var peak_height := 0.0
	var draw_extent := 0.0
	var draw_scale := 0.0
	var draw_faded := false
	var idle: int = 0
	var follow: int = 0
	var combo_stages := expected_chain if recorded_combo else int(COMBO_STAGES.get(player._get_weapon_type(), 0))
	var dust_started := -1
	var dust_visible := false
	var checked_layers: Dictionary = {}
	var rain_tick: int = 0
	var meteor_hits: Dictionary = {}
	var falling_sword := false
	var rain_start := -1
	var explosion_start := -1
	var knockback: Dictionary = {}
	var finish_tick := -1
	var flash_layers := false
	var darkened := false
	var mind_flashes := 0
	var mind_dark := false
	var white_flash := false
	var charge_spin := false
	var camera: Camera2D
	var shakes: Array[Vector2i] = []
	if slug in ["swordman_flashcut", "swordman_swordofmind"]:
		camera = Camera2D.new()
		camera.position = Vector2(570, 300)
		player.get_parent().add_child(camera)
		camera.make_current()
	var release_frame := 1
	match slug:
		"momentaryslashex": release_frame = 40 if extra_input else draw_hold_frames
		"chargecrash": release_frame = crash_hold_frames
		"swordman_swordofmind":
			if mind_hold_frames > 0:
				release_frame = mind_hold_frames
				Input.action_press(slot)
	bar.call("trigger_slot", slot)
	check(casts.has(key), slug + " 快捷栏未触发")
	if slug in ["momentaryslash", "momentaryslashex"]:
		var serial := int(player.get("_swordsoul").get("_draw_charge_serial"))
		check((serial >= 0) == (slug == "momentaryslashex"), "只有破空拔刀有独立蓄力声")
	if slug == "hitback":
		check(player.animated_sprite.flip_h == mirror, "反击应转向来袭者")
		if int(player.config.passive_levels.hitbackex) > 0:
			var hp_before := player.stats.hp
			player._on_damage_received(1.0, Vector2.ZERO)
			check(player.stats.hp == hp_before and player.current_state == player.State.SkillActive, "强化反击期间免伤不中断")
	for i in 720:
		tick = i
		if slug == "flowmind" and i == 240:
			check(str(player.animated_sprite.animation) == "flowmindstay", "流心驻留超过3秒仍保持")
			bar.call("trigger_slot", slot)
			bar.call("release_slot", slot)
			check(player.current_state == player.State.Stay and casts.count(key) == 1, "流心快捷键再次按下收势")
		if leave_on_hit and not hits.is_empty():
			dummy.position.y = 1000.0
		if i == release_frame:
			if slug == "swordman_swordofmind" and mind_hold_frames > 0:
				check(voices.is_empty() and sounds == [0] and hits.is_empty(), "破空斩按住期间只播蓄力音")
				Input.action_release(slot)
			bar.call("release_slot", slot)
		if slug == "momentaryslashex" and i <= 40:
			var charging := player._charging_skill_key == key
			var audible := int(player.get("_swordsoul").get("_draw_charge_serial")) >= 0
			check(audible == charging, "破空拔刀蓄力声应在松键或满蓄自动出刀时停止 " + str(i))
		if extra_input and slug == "momentaryslash" and i in [45, 60]:
			bar.call("trigger_slot", SLOT)
			bar.call("release_slot", SLOT)
		if extra_input and slug == "illusionslash" and i in [10, 21, 32, 43, 54]:
			Input.action_press("attack")
		if slug == "flowmindtwo" and i in [17, 29]:
			Input.action_press("attack")
		if slug == "flowmindone" and extra_input and i == 20:
			Input.action_press("skill_z")
		if recorded_combo:
			if i > 0 and (i in accepted or i in rejected):
				bar.call("trigger_slot", slot)
				bar.call("release_slot", slot)
				check(player._skill_combo_step == accepted.bsearch(i, false) - 1, "里鬼实机连按节奏 %d 帧" % i)
		elif slug == "weaponcombo" and player._skill_combo_timer > 0 and follow < combo_stages - 1:
			follow += 1
			bar.call("trigger_slot", slot)
			bar.call("release_slot", slot)
		var anim := str(player.animated_sprite.animation)
		if slug in ["swordman_flashcut", "swordman_swordofmind"]:
			var ctrl: RefCounted = player.get("_swordsoul")
			var shake := camera.get_node_or_null("CombatCamera") as CombatCamera
			if is_instance_valid(shake) and shake.amplitude > 0:
				var sample := Vector2i(shake.amplitude, int(shake.duration_ms))
				if shakes.is_empty() or shakes.back() != sample:
					shakes.append(sample)
			var tint: Polygon2D = ctrl.get("_mind_flash" if slug == "swordman_swordofmind" else "_skill_flash")
			if slug == "swordman_swordofmind":
				if is_instance_valid(tint) and not mind_dark:
					check(is_equal_approx(tint.color.a, 0.4), "破空斩暗场初始透明度")
					mind_flashes += 1
				mind_dark = is_instance_valid(tint)
			if is_instance_valid(tint) and tint.visible:
				darkened = darkened or (tint.color.r == 0.0 and tint.color.a >= 0.35)
				white_flash = white_flash or (tint.color.r == 1.0 and tint.color.a >= 0.90)
			var stripe: Node2D = ctrl.get("_flash_background")
			if is_instance_valid(stripe) and not stripe.is_queued_for_deletion():
				var rendered := 0
				for track: Dictionary in stripe.get("renderer").get("tracks"):
					if track.sprite.visible and track.sprite.texture != null:
						rendered += 1
				# 屏幕震动在技能更新之后写入相机，允许一个震幅的帧差。
				flash_layers = flash_layers or (rendered == 2 and absf(stripe.get_global_transform_with_canvas().origin.x - player.get_viewport_rect().get_center().x) <= 16.0)
			if not charge_spin and slug == "swordman_swordofmind" and i < 10:
				for node: Node in player.get_children():
					if not node is ComboVisual or node.is_queued_for_deletion():
						continue
					for track: Dictionary in node.get("renderer").get("tracks"):
						if str(track.definition.ani).ends_with("charge_spin_eff.ani") and track.sprite.visible and track.sprite.texture != null:
							charge_spin = true
		if anim == "meteorsworddrop" and rain_start < 0:
			rain_start = tick
		if anim == "meteorswordexplosion" and explosion_start < 0:
			explosion_start = tick
		if anim.begins_with("meteorsword") or anim.begins_with("flashcut") or anim.begins_with("hundredsword") \
				or anim in ["chargecrashfinish", "swordofmindchargeattack"]:
			check_damage_window(anim)
		if wave_direction != 0 and anim == "illusionslashfinal" and wave_count == 0:
			Input.action_press("up" if wave_direction < 0 else "down")
		if wave_direction != 0 and wave_count > 0:
			Input.action_release("up" if wave_direction < 0 else "down")
		if rapid_cap > 1 and anim.begins_with("rapidmoveslashmove") and player._skill_combo_step == follow * 2 + 1:
			follow += 1
			bar.call("trigger_slot", SLOT)
			bar.call("release_slot", SLOT)
		if slug == "tripleslash" and anim.begins_with("basic_tripleslash"):
			# 跟随靶用于检查各段有无独立受击事件，避免冲出固定靶的范围。
			dummy.position = player.position + Vector2(72.0 * player._facing_sign(), 47.0)
			if player.animated_sprite.frame == 1 and follow == player._skill_combo_step:
				follow += 1
				bar.call("trigger_slot", SLOT)
				bar.call("release_slot", SLOT)
		if extra_input and slug == "swordman_meteorsword" and anim == "meteorsworddrop":
			rain_tick += 1
			if rain_tick % 10 == 1:
				Input.action_press("attack")
		peak_height = maxf(peak_height, player.jump_z)
		if phases.is_empty() or phases.back() != anim:
			phases.append(anim)
		var area: HitBox = player._attack_box_node()
		if anim == "meteorswordexplosion" and area._segment_active:
			check(is_equal_approx(area.damage, player.stats.attack * 2.0), "流星落轻点落地与起跳的比例")
		if area._segment_active and not boxes.has(anim):
			boxes.append(anim)
			knockback[anim] = area.knockback
		if anim == "chargecrashfinish" and finish_tick < 0:
			finish_tick = tick
		if anim.begins_with("hundredswordmove") or anim == "hundredswordfinish" or anim == "chargecrashfinish" or anim == "weaponcomboblunt3":
			var frame: int = player.animated_sprite.frame
			var sample := anim + str(frame)
			if not checked_layers.has(sample):
				checked_layers[sample] = true
				check_layer_frame(anim, frame)
		var rendered: bool = visible_tracks(player._native_effect_player)
		if slug == "weaponcombo" and player._get_weapon_type() == "club":
			for child: Node in player.get_children():
				if child is ComboVisual and not child.tracks.is_empty() \
						and str(child.tracks[0].ani).ends_with("/reslash_blunt03_dust01.ani"):
					if dust_started < 0:
						dust_started = player.animated_sprite.frame
					dust_visible = dust_visible or visible_tracks(child.renderer)
		if anim == "flowmindoneadd" and rendered:
			additional_stab_fx = true
		var active_objects: int = 0
		for obj: Node in player.get_children():
			if obj is AttackObject and not obj.finished:
				active_objects += 1
				if slug == "weaponcombo":
					var wind: bool = str(obj.definition.source_ani).ends_with("/ura_ls_wind_05.ani")
					var offset: float = (obj.origin.x - player.global_position.x) * obj.facing
					check(is_equal_approx(offset, 100.0 if wind else 0.0), "里鬼对象原点和朝向")
					var opening := 120.0 if wind else 180.0
					var closing := 420.0 if wind else 380.0
					check(obj.hit_box._segment_active == (obj.age_ms >= opening and obj.age_ms < closing),
						"里鬼独立攻击窗 " + str(obj.age_ms))
				if slug == "swordman_meteorsword":
					var attack := str(obj.definition.attacks[0].source).get_file()
					var travel: float = obj.global_position.y - obj.origin.y
					if attack == "meteorsword.atk" and obj.age_ms < 80.0:
						falling_sword = falling_sword or travel > 0.0
						check(not obj.hit_box._segment_active and is_equal_approx(travel, obj.age_ms * 12.5),
							"普通剑首帧匀速下落且没有命中")
					if obj.hit_box._segment_active:
						if attack in ["meteorsword.atk", "stateoflimitmeteorsword.atk"]:
							check(is_equal_approx(travel, 1000.0), "落剑到地面才有攻击框")
						if not meteor_hits.has(obj.get_instance_id()):
							meteor_hits[obj.get_instance_id()] = attack
							var kind := player._get_weapon_type()
							var expected_callbacks := int(attack == "stateoflimitmeteorsword.atk" or
								(attack == "meteorsword.atk" and kind == "katana"))
							check(obj.struck.get_connections().size() == expected_callbacks,
								"异常仅绑定天剑和太刀普通剑，不附加到冲击波 " + kind + "/" + attack)
							var rate: float = {"meteorswordsub.atk":1036, "meteorsword.atk":222,
								"stateoflimitmeteorsword.atk":4248 if kind == "hsword" else 3861,
								"stateoflimitmeteorswordshockwave.atk":2587 if kind == "club" else 2018}[attack]
							check(is_equal_approx(obj.hit_box.damage, player.stats.attack * rate / 1036.0),
								"流星落分段攻击力 " + kind + "/" + attack)
				if wave_direction != 0 and str(obj.definition.get("source_ani", "")).ends_with("/illusionslashwave.ani"):
					wave_y = obj.global_position.y - obj.origin.y
				rendered = rendered or visible_tracks(obj.renderer)
				if obj.hit_box._segment_active and not boxes.has("object"):
					boxes.append("object")
				if slug == "momentaryslashex" and is_instance_valid(obj.renderer):
					draw_scale = maxf(draw_scale, obj.renderer.scale.x)
					if obj.hit_box._segment_active:
						for shape: CollisionShape2D in obj.hit_box.get_children():
							if shape.disabled:
								continue
							var extent: float = (shape.global_position.x - obj.origin.x) * obj.facing + shape.shape.size.x * 0.5
							draw_extent = maxf(draw_extent, extent)
					elif not obj.renderer.tracks.is_empty():
						var alpha: float = obj.renderer.tracks[0].sprite.modulate.a
						draw_faded = draw_faded or (alpha > 0.0 and alpha < 1.0)
		objects = maxi(objects, active_objects)
		if rendered:
			effect_frames += 1
		idle = idle + 1 if player.current_state == player.State.Stay and active_objects == 0 else 0
		if idle > 60:
			break
		# 固定帧回放快于墙钟，避免受击顿帧计时器阻塞其余测试。
		if player._hitstop_timer != null:
			player._hitstop_timer.stop()
		player._hitstop_until_ms = 0
		player._refresh_anim_speed()
		await process_frame
		if extra_input and slug == "swordman_meteorsword" and Input.is_action_pressed("attack"):
			Input.action_release("attack")
		if extra_input and slug == "illusionslash" and i in [10, 21, 32, 43, 54]:
			Input.action_release("attack")
		if slug == "flowmindtwo" and i in [17, 29]:
			Input.action_release("attack")
		if slug == "flowmindone" and extra_input and i == 20:
			Input.action_release("skill_z")
	if wave_direction != 0:
		Input.action_release("up" if wave_direction < 0 else "down")
	check(idle > 60, slug + " 未收招或未清理")
	if is_instance_valid(camera):
		var expected_shakes := [Vector2i(8, 100), Vector2i(8, 150), Vector2i(15, 150)] if slug == "swordman_flashcut" else [Vector2i(4, 150)]
		if slug == "swordman_swordofmind":
			if limit_enabled and not miss and not far:
				expected_shakes.append(Vector2i(7, 150))
			check(mind_flashes == expected_shakes.size() and not mind_dark, "破空斩出刀、十字独立暗场与清理")
		check(shakes == expected_shakes, slug + " 按脚本顺序触发震屏 " + str(shakes))
		camera.free()
	check(not miss or hits.is_empty(), slug + " 异轴误中")
	if slug in ["weaponcombo", "momentaryslash", "momentaryslashex"]:
		if slug == "weaponcombo":
			var extra := int(player._get_weapon_type() == "hsword" and combo_stages == 2)
			check(swing_frames == voices and combo_voices == voices and voices.size() == combo_stages + extra,
				"里鬼 A 组挥击与随机喊声同步 " + str(swing_frames))
			if extra and voices.size() == 3:
				check(voices[2] - voices[1] in range(5, 9), "巨剑第二段额外声间隔 " + str(voices))
		elif slug == "momentaryslashex":
			check(voices.size() == 4 and swing_frames == [voices[3]], "破空拔刀松键挥击 " + str(swing_frames))
		else:
			var expected_swings: Array[int] = []
			for idx in range(1, voices.size(), 2):
				expected_swings.append(voices[idx])
			check(swing_frames == expected_swings, "拔刀及追击音应与出刀喊声同步 " + str(swing_frames))
	if slug == "weaponcombo":
		var weapon := player._get_weapon_type()
		var expected: Array = {"ssword":["short_new_03_wave.ani", "short_new_03_wave.ani", "short_new_01_wave.ani"],
			"hsword":["ura_ls_wind_05.ani"]}.get(weapon, [])
		expected = expected.slice(0, combo_stages)
		check(combo_objects == expected and total_objects == expected.size(), "里鬼独立对象顺序 " + str(combo_objects))
		if weapon == "club":
			check(checked_layers.has("weaponcomboblunt31"), "必须采到钝器里鬼第三段第二帧")
			check(dust_started == 4 and dust_visible, "里鬼钝器收招第4帧扬尘 " + str(dust_started))
		if far or miss:
			check(hits.is_empty(), "里鬼范围外无命中 " + weapon)
		else:
			var short_hits := hit_sources.count("weaponshortswordsub.atk")
			var wind_hits := hit_sources.count("weaponcomboheavywind.atk")
			check(short_hits == (combo_stages if weapon == "ssword" else 0) and wind_hits == (1 if weapon == "hsword" else 0),
				"短剑每段一次剑气，巨剑首段一次风压 " + str(hit_sources))
			if short_hits > 0:
				check(impulses["weaponshortswordsub.atk"] == Vector2(-100 if mirror else 100, -30),
					"短剑剑气击退按方向镜像")
			var melee_count := hits.size() - short_hits - wind_hits
			var melee_expected := int({"katana":8, "club":6, "beamsword":2 * combo_stages}.get(weapon, combo_stages))
			if recorded_combo:
				check(voices.slice(0, combo_stages) == accepted, "实测 S 喊声时机 " + str(voices))
			if weapon == "beamsword":
				for i in range(1, combo_stages + 1):
					check(hit_sources.count("weaponcombolight%d.atk" % i) == 2, "光剑里鬼第%d段双击 " % i + str(hit_sources))
			check(melee_count == (short_reach if short_reach >= 0 else melee_expected), "里鬼本体命中 " + str(hit_sources))
			if weapon == "katana" or weapon == "club":
				var prefix := "weaponcomboblade" if weapon == "katana" else "weaponcomboblunt"
				var per_stage := [2,2,2,2] if weapon == "katana" else [1,1,3,1]
				for j in per_stage.size():
					check(hit_sources.count(prefix + str(j + 1) + ".atk") == per_stage[j],
						"标记100/101应在正确招式重置 " + str(hit_sources))
				var launch := Vector2(40, -80) if weapon == "katana" else Vector2(70, -64)
				launch.x *= -1 if mirror else 1
				check(impulses.get(prefix + "4.atk") == launch, "里鬼收招击退和浮空 " + str(impulses))
	if not miss and not far:
		check(not sounds.is_empty() or not voices.is_empty(), slug + " 没有音频事件")
		if slug == "flowmind":
			check(effect_frames == 0 and boxes.is_empty() and hits.is_empty(), "架势不提前播放刺的残影或攻击判定")
			check(sounds.size() == 1 and voices.size() == 1, "架势只播放身体 ANI 的两条声音")
		elif slug == "backstepcutter":
			var soul: RefCounted = player.get("_swordsoul")
			var extras := int(soul.call("has_limit")) + int(player._get_weapon_type() == "club" and int(soul.call("mastery_level")) >= 3)
			check(total_objects == extras and hits.size() == 1 + extras, "后跳斩本体与被动分开命中 " + str(hits))
			check(extras == 0 or effect_frames > 0, "后跳斩附加对象可见")
		elif slug not in ["hitback", "weaponcombo"]:
			check(effect_frames > 0, slug + " 没有可见特效")
		if slug != "flowmind":
			check(not hits.is_empty(), slug + " 同轴未命中")
		if slug == "tripleslash":
			var repeats := 2 if int(player.config.passive_levels.tripleslashex) > 0 else 0
			check(boxes.size() == expected_chain - repeats and hits.size() == expected_chain, "三段斩 %d 段 %s %s" % [expected_chain, boxes, hits])
			check(voices.size() == 3 + repeats, "三段斩避免控制器与帧事件双播 " + str(voices))
		if slug == "weaponcombo":
			var group: String = player.WEAPONCOMBO_GROUPS[player._get_weapon_type()]
			for stage in range(1, combo_stages + 1):
				check(phases.count(group + str(stage)) == 1, "里鬼动作段数 " + str(phases))
			check(effect_frames > 0, group + " 缺少原生特效")
		if slug in ["hundredsword", "swordman_flashcut"]:
			var expected: Dictionary = {"hundredsword":26, "swordman_flashcut":8}
			check(hits.size() == expected[slug], slug + " 段数异常")
			if slug == "hundredsword" and hits.size() == 26:
				check(checked_layers.has("hundredswordmoveready10") and checked_layers.has("hundredswordmoveslash10") \
					and checked_layers.has("hundredswordfinish0"), "暴风式准备、连斩、收招均检查装备层")
				check(hits[1] - hits[0] > 40 and hits[25] > hits[24], "暴风式插剑独立于后续25连击")
		if slug in ["flowmindone", "flowmindtwo", "flowmindthree"]:
			var weapon := player._get_weapon_type()
			var fast := weapon in ["beamsword", "katana"]
			var extra_stab := slug == "flowmindone" and extra_input and weapon in ["hsword", "ssword"]
			var flow_counts := {
				"flowmindone":4 if fast else 2 + int(extra_stab),
				"flowmindtwo":2 if weapon in ["ssword", "katana", "club"] else 1,
				"flowmindthree":2 if fast else 1,
			}
			var expected_hits: int = 1 if leave_on_hit else flow_counts[slug]
			check(hits.size() == expected_hits, "%s %s 应命中%d次，实际%s" % [weapon,slug,expected_hits,hits])
			if slug == "flowmindtwo":
				check(total_objects == int(weapon == "club"), "只有钝器跃攻击落地产生冲击波")
				check(phases.count("flowmindtwoattack1") + phases.count("flowmindtwoattack2") == 1 and
					phases.has("flowmindtwoattack2") == (weapon in ["ssword", "katana"]), "跃按武器择一斩击，连按不能叠播")
				check(voices.size() == 2 and phases.has("flowmindtwolanding"), "跃起跳与砍击各一声，落地接收招")
			elif slug == "flowmindone":
				check(additional_stab_fx == extra_stab and boxes.has("flowmindoneadd") == extra_stab,
					"刺追加下斩特效与攻击盒同步 " + weapon)
				check(voices.size() == 1 + int(extra_stab) and phases.has("flowmindoneadd") == extra_stab,
					"刺仅短剑和巨剑允许追加下斩 " + weapon)
			else:
				check(voices.size() == 1, "多段攻击不能重复喊声 " + slug)
	if far and not miss and slug in ["illusionslash", "swordman_flashcut"]:
		check(objects > 0 and not hits.is_empty(), slug + " 远端对象未命中")
	if slug == "swordman_flashcut":
		check(flash_layers and darkened and white_flash, "瞬斩居中双层刀光、暗场与白闪 " + str([flash_layers, darkened, white_flash]))
		if not miss:
			check(ratios.size() == 8 and is_equal_approx(ratios[0], 1.0) and is_equal_approx(ratios[7], 20381.0 / 9716.0), "瞬斩首击与终结倍率 " + str(ratios))
			for j in range(1, mini(7, ratios.size())):
				check(is_equal_approx(ratios[j], 1570.0 / 9716.0), "瞬斩延时攻击按副本第二段倍率")
			check(impulses.get("flashcutdelayattackfinish.atk") == Vector2(-200 if mirror else 200, -60), "瞬斩末击按初始方向击退")
		check(voices.size() == 1 and voices[0] > 0, "瞬斩攻击首帧仅触发一次人物喊声 " + str(voices))
		check(is_equal_approx(absf(player.position.x - (984 if mirror else 135)), 370.0), "瞬斩位移")
	if slug == "swordman_meteorsword":
		if not miss:
			check(impulses.get("meteorswordsub.atk") == Vector2(-50 if mirror else 50, -60), "流星落起跳冲击波浮空")
			if impulses.has("meteorsword.atk"):
				check(impulses["meteorsword.atk"] == Vector2(-10 if mirror else 10, -10), "普通剑的轻击退与起跳冲击波分开")
		var sky: int = 3 if limit_enabled and extra_input else 0
		var waves := sky if player._get_weapon_type() in ["club", "beamsword"] else 0
		check(total_objects == 39 + sky + waves and meteor_hits.size() == total_objects,
			"流星落各对象都需要独立攻击窗 %s/%s" % [meteor_hits.size(),total_objects])
		check(falling_sword and meteor_hits.values().count("meteorsword.atk") == 38, "流星落38把普通剑都有落地判定")
		check(meteor_hits.values().count("stateoflimitmeteorsword.atk") == sky and
			meteor_hits.values().count("stateoflimitmeteorswordshockwave.atk") == waves, "仅钝器、光剑天剑另有冲击波")
		check(voices.size() == 2 and voices[0] == 0 and voices[1] > 0, "流星落起手和投剑两次喊声")
		check(rain_start >= 0 and explosion_start - rain_start in range(147, 152), "流星落黑场至白闪约2.48秒")
		if miss:
			check(sounds.size() == 40 and sounds.back() > explosion_start, "空放只有升空、38次落剑及爆炸音 " + str(sounds))
		check(peak_height == 1000.0 and is_zero_approx(player.jump_z), "流星落升空和落地")
		check(not phases.has("meteorswordchargefinish"), "流星落轻点误用满蓄力动画")
	if slug == "chargecrashex":
		check(phases.front() == "chargecrashexshoulder" and not phases.has("chargecrashdash"), "破军斩龙击混入普通破军")
		check(voices.size() == 3 and voices[0] == 0 and voices[1] > voices[0] and voices[2] > voices[1],
			"破军斩龙击各段应分别触发一次人声 " + str(voices))
		if player._get_weapon_type() == "beamsword":
			check(sounds.size() == hits.size() + 4, "光剑破军斩龙击的移动、收招和命中声 " + str(sounds))
		if not miss and not far:
			check(hits.size() == 3, "破军斩龙击应有冲撞、穿刺与上挑")
	if slug == "chargecrash":
		var weapon := player._get_weapon_type()
		var slam := crash_hold_frames > 1 and not low_mastery and weapon in ["hsword", "club"]
		var wave := slam and weapon == "club"
		check(phases.has("chargecrashfinish") == slam, "下捶须持巨剑或钝器、精通达标并保持按键")
		if slam:
			check(checked_layers.has("chargecrashfinish1") and checked_layers.has("chargecrashfinish2"), "破军蓄势双帧必须实际播放")
		check(total_objects == int(limit_enabled) + int(wave), "破军极神剑术与钝器落地冲击波分别生成")
		check(voices.size() == 2 + int(slam), "破军起手/上斩/下捶人声 " + str(voices))
		if slam and voices.size() == 3:
			check(voices.back() > finish_tick and voices.back() < crash_hold_frames + 12, "破军蓄力释放时序")
		if not miss and not far:
			var expected := 3 + int(limit_enabled) + int(slam) + int(wave)
			check(hits.size() == expected, "破军 " + weapon + " 期望 %d 次，实际 %s" % [expected, hits])
			check(knockback.get("chargecrashupper", Vector2.ZERO).y == -80.0, "破军上斩的浮空值")
			if slam:
				check(knockback.get("chargecrashfinish", Vector2.ZERO).y == 60.0, "破军下捶的击落值")
	if slug == "hitback":
		check(hits.size() == int(not miss and not far) and voices.size() == 1, "反击仅命中回身攻击范围内的目标")
		check(not player.is_skill_hotbar_enabled(key), "反击收招后不保留背击资格")
	if slug in ["chargecrash", "swordman_swordofmind"]:
		check(swing_frames.is_empty() and end_swings.is_empty(), slug + " 不叠加推测的挥击声")
	if slug == "swordman_swordofmind":
		check(charge_spin and darkened, "破空斩起手旋光、出刀暗场 " + str([charge_spin, darkened]))
		check(phases.has("swordofmindchargeattract") == (player._get_weapon_type() == "ssword"), "仅短剑使用吸附动作")
	if slug == "swordman_swordofmind" and mind_hold_frames > 0:
		check(voices.size() == 1 and voices[0] in [release_frame, release_frame + 1] and sounds.has(voices[0]), "破空斩松键才播人声和出刀声")
	if slug == "swordman_swordofmind" and not miss and not far:
		check(impulses.get("swordofmind.atk") == Vector2(-50 if mirror else 50, -10) and
			impulses.get("swordofmindexp.atk") == Vector2(-200 if mirror else 200, -60), "破空斩延迟攻击和末击使用各自ATK")
		if limit_enabled:
			check(impulses.get("swordofmindthirdphase.atk") == Vector2(0, -30), "极限十字保留水平零击退")
		var pulses := 6 if player._get_weapon_type() in ["beamsword", "katana"] else 5
		if ratios.size() >= pulses + 2:
			var scale := 1.1 if player._get_weapon_type() == "hsword" and mind_hold_frames >= 12 else 1.0
			for j in range(1, ratios.size()):
				var expected := scale * (1.0 if j <= pulses else 8176.0 / 2448.0)
				check(is_equal_approx(ratios[j], expected), "破空斩追击、爆炸和极限十字倍率 " + str(ratios))
		check(hits.size() == pulses + 2 + int(limit_enabled), "破空斩首击、武器追击、终结与被动十字 " + str(hits))
		if hits.size() >= pulses + 2:
			check(hits[1] >= 11 and absf(hits[pulses + 1] - hits[1] - pulses * 7.2) <= 1.0, "破空斩追击时序")
		if limit_enabled and hits.size() == pulses + 3:
			check(hits.back() - hits[-2] in [7, 8], "极限十字应在下一个120ms事件触发")
	if slug == "rapidmoveslash":
		var segments := maxi(1, rapid_cap)
		check(total_objects == int(limit_enabled) * segments, slug + " 被动对象数 " + str(total_objects))
		check(voices.size() == segments and voices.front() == 0, "猛龙每段只在准备时喊一次 " + str(voices))
		var weapon := player._get_weapon_type()
		check(swing_frames.size() == segments, "猛龙每段一次对应武器挥击 " + weapon + str(swing_frames))
		for j in mini(swing_frames.size(), voices.size()):
			check(swing_frames[j] - voices[j] in [11, 12], "猛龙挥击跟随突进首帧 " + str(swing_frames))
		if rapid_cap > 0:
			player.playable.viewport_clamp = old_clamp
			check(phases.count("rapidmoveslashmove1") == (segments - 1 if segments > 1 else 1) and phases.count("rapidmoveslashmove2") == int(segments > 1), "猛龙只在完整末段浮空 " + str(phases))
			for i in range(1, voices.size()):
				check(voices[i] - voices[i-1] in range(27, 34), "猛龙续按不应等待完整收招 " + str(voices))
			var expected := 0 if miss else (int(not leave_on_hit) + 1 + int(limit_enabled)) * segments
			check(hits.size() == expected, "猛龙贴墙期望 %d 次，实际 %s" % [expected, hits])
			if hits.size() >= 3 and limit_enabled:
				check(hits[2] - hits[0] in [8,9,10], "猛龙追加攻击时序")
	if slug == "momentaryslash":
		check(voices.size() == (4 if extra_input and not low_mastery else 2) and voices[1] > 26, "拔刀斩过早出刀或缺人声")
		if player._get_weapon_type() == "ssword":
			var enhanced := int(player.config.passive_levels.shortswordmastery) >= 7
			var expected := 0 if miss else int(not far) + int(enhanced)
			check(total_objects == int(enhanced) and hits.size() == expected, "短剑拔刀剑气 " + str(hits))
			if hits.size() == 2:
				check(hits[1] - hits[0] in [10,11,12], "拔刀本体与剑气应分时命中")
		elif extra_input:
			check(hits.size() == (1 if low_mastery else 2), "光剑与太刀拔刀追击须精通7级")
			if player._get_weapon_type() == "beamsword":
				check(contact_status == ([""] if low_mastery else ["", "lightning"]), "光剑拔刀只在追加斩感电 " + str(contact_status))
	if slug == "momentaryslashex":
		check(voices.size() == 4 and voices[0] == 0 and voices[1] == 0 and voices[3] > voices[2],
			"破空拔刀起手、松键的四段人声 " + str(voices))
		check(player.get("_swordsoul").get("_draw_charge_serial") == -1, "破空拔刀收招残留蓄力声")
	if slug == "momentaryslashex" and not miss:
		var expected := 0 if far and not extra_input and draw_hold_frames == 1 else 1
		check(hits.size() == expected, "破空拔刀范围或同段去重异常 %s" % [hits])
		check(draw_faded, "破空拔刀判定结束后应有消散阶段")
		if extra_input and not far:
			check(not hits.is_empty() and hits.front() in [30, 31, 32, 33], "破空拔刀蓄力上限")
		if extra_input:
			check(draw_scale > 4.0 and draw_extent > 940, "蓄满的破空拔刀未扩展到远端")
		elif draw_hold_frames == 1:
			check(draw_scale < 1.6 and draw_extent > 260 and draw_extent < 355, "轻点的破空拔刀范围错误")
		else:
			check(draw_scale > 2.3 and draw_scale < 3.4 and draw_extent > 510 and draw_extent < 790, "半蓄的剑气应落在两端之间")
		print("DRAW EX scale=", draw_scale, " extent=", draw_extent, " hits=", hits)
	if slug == "illusionslash":
		var weapon := player._get_weapon_type()
		var amount := 12 if extra_input else 10
		if weapon in ["beamsword", "katana"] and not low_mastery:
			amount *= 2
		var shock := int(weapon == "club" and not low_mastery)
		check(phases.count("illusionslashfinal") == 1 and voices.size() == amount + 1, weapon + " 起手、续斩及收招声 " + str(voices))
		check(swing_frames == voices.slice(0, amount), weapon + " 剑舞逐刀挥击与喊声同步 " + str(swing_frames))
		check(end_swings.is_empty(), "剑舞终结不叠加推测挥击 " + weapon)
		check(shock_count == shock and wave_count == 1 - shock and total_objects == 1 + wind_ticks.size(), "剑气、钝器冲击波和被动风刃分开计数")
		check((wind_ticks.size() > 0) == limit_enabled, "极神剑术开关未生效")
		if shock == 0:
			check(wave_interval == (60.0 if weapon == "ssword" else 128.0), weapon + " 剑气命中间隔")
		if wave_direction != 0:
			check(wave_direction * wave_y > 100.0, "收招按上下锁定剑气方向，松键后保持 " + str(wave_y))
		elif not miss and not far and not extra_input and limit_enabled and not low_mastery:
			# 固定靶前方 90px、极神剑术开启、默认攻速。总数只用于回归，不作为运行时上限。
			var expected: int = {"beamsword":28, "katana":28, "hsword":18, "club":14}.get(weapon, -1)
			if expected > 0:
				check(hits.size() == expected, weapon + " 幻影剑舞贴身实测 %d，实际 %s" % [expected, hits])
		for i in wind_ticks.size():
			check(absi(wind_ticks[i] - 27 * (i + 1)) <= 2, "幻影风刃应独立每450ms一次")
	if slug in ["momentaryslashex", "swordman_flashcut"]:
		check(total_objects == 1, slug + " 独立攻击对象重复或缺失")
	count += 1
	print("REPLAY ", slug, " fx=", effect_frames, " sfx=", sounds.size(), " voice=", voices.size(),
		" hits=", hits, " objs=", objects, " total=", total_objects, " boxes=", boxes, " phases=", phases,
		" sound_frames=", sounds, " voice_frames=", voices)

func check_layer_frame(anim: String, frame: int) -> void:
	if anim == "weaponcomboblunt3":
		check(player._image_pos_delta(anim) == Vector2(-20.0 if frame == 1 else 0.0, 0.0), "里鬼第三段逐帧姿势偏移")
		return
	var layers: Dictionary = player._equip_layer_sprites.get("weapon", {})
	check(not layers.is_empty(), "测试角色应有装备层 " + anim)
	for layer: String in layers:
		var sprite: Sprite2D = layers[layer]
		if anim.begins_with("hundredswordmove"):
			check(not sprite.visible and sprite.texture == null, "暴风式使用剑阵武器，隐藏原装备 " + anim + layer)
			continue
		var expected := int(player._anim_clips_data[anim].frames[frame])
		if anim == "chargecrashfinish" and player._get_weapon_type() == "hsword" and layer.begins_with("c") and frame in [1, 2]:
			expected = 205
		var texture: Texture2D = player._equip_layer_textures.weapon[layer].get(expected)
		check(sprite.texture == texture and sprite.visible == (texture != null), "武器贴图帧 %s %s f%d IMG%d" % [anim, layer, frame, expected])

func run() -> void:
	var filters := OS.get_cmdline_user_args()
	if filters.has("--client"):
		filters.remove_at(filters.find("--client"))
	print("SWORDSOUL SOURCE ", DnfRuntimeAssets.npk_source())
	var suite: bool = filters.has("--suite")
	if suite and filters.size() > 1:
		print("FAIL --suite 请单独使用")
		quit(1)
		return
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	dummy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
	holder.add_child(dummy)
	for i in 120:
		await process_frame
	player.set_growtype(1)
	if suite:
		# 只换内存装备。不依赖用户上次退出时选中的武器，不写入角色 JSON。
		var equips := ConfigStore.read_dict("res://main/player/GhostKnight_male/equipment.json")
		for item: String in equips.weapon:
			var models := player.box_painter.dirs_for_weapon_item(item, "weaponcomboheavy1")
			check(not models.is_empty() and models == player.box_painter.dirs_for_weapon_item(item, "Attack1"), "转职技能与普攻应使用同一 EQU 声明 " + item)
		player.config = player.config.duplicate(true)
		player.config.passive_levels = {
			"shortswordmastery":7, "blademastery":7, "heavyswordmastery":7,
			"bluntmastery":7, "lightswordmastery":7, "weaponmasteryup":0,
			"swordman_stateoflimit":1, "illusionslashexp":0, "momentaryslashexp":0, "tripleslashex":0, "hitbackex":0,
		}
		player.switch_equip_part("weapon", "101040374")
	player.child_entered_tree.connect(func(child: Node) -> void:
		if child is AttackObject:
			total_objects += 1
			classify_object.call_deferred(child, tick)
	)
	player.skill_used.connect(func(key: String) -> void: casts.append(key))
	player._attack_box_node().hit_resolved.connect(func(target: Node, _amount: float, _feedback: Dictionary) -> void:
		if target == dummy.hurt_box:
			var active: Dictionary = dummy.ailments.active
			contact_status.append("lightning" if active.has("lightning") else "bleeding" if active.has("bleeding") else ""))
	dummy.hurt_box.damage_received.connect(func(amount: float, kb: Vector2) -> void:
		hits.append(tick)
		# 受击信号在本次施加新异常前发出。只比较原始攻击倍率，单独扣除旧感电附伤。
		ratios.append((amount - dummy.ailments.hit_bonus()) / player.stats.attack)
		var atk := str(dummy.hurt_box.current_hit_feedback.get("source_atk", ""))
		hit_sources.append(atk.get_file())
		if "/attackinfo/weaponcombo" in atk:
			impulses[atk.get_file()] = kb
		if atk.begins_with("passiveobject/"):
			impulses[atk.get_file()] = kb
			if atk.ends_with("momentaryslashwave.atk") or atk.ends_with("momentaryslashexwave.atk"):
				check(kb == Vector2.ZERO, "拔刀剑气保留原生零击退 " + atk))
	var bus: Node = root.get_node("EventBus")
	if DisplayServer.get_name() == "headless":
		# 无声快进时只验证已解码的流事件，不让混音线程积压数十秒的声部。
		var manager: Node = root.get_node("AudioManager")
		for event: String in ["sfx_play_stream", "voice_play_stream"]:
			var listener := Callable(manager, "_on_" + event)
			if bus.is_connected(event, listener):
				bus.disconnect(event, listener)
	var prefixes := {"beamsword":"beamswda", "katana":"kata", "ssword":"minswda", "club":"sticka", "hsword":"sqrswda"}
	for weapon: String in prefixes:
		var variants := 2 if weapon in ["club", "hsword"] else 3
		for i in range(1, variants + 1):
			var filename := "%s_0%d.ogg" % [prefixes[weapon], i]
			var stream := DnfRuntimeAssets.packed_sound_stream("sounds_char_swordman_weapon.npk", filename, "GhostKnight_male")
			check(stream != null, "A 组原声可解码 " + filename)
			swing_sources[stream] = weapon
	for i in range(1, 4):
		var voice := DnfRuntimeAssets.packed_sound_stream("sounds_char_swordman.npk", "sm_atk_0%d.ogg" % i, "GhostKnight_male")
		check(voice != null, "里鬼随机喊声可解码 " + str(i))
		combo_voice_sources.append(voice)
	for filename: String in ["beamswdb.ogg", "katb.ogg", "minswdb.ogg", "sqrswdb.ogg", "stickb_01.ogg"]:
		var stream := DnfRuntimeAssets.packed_sound_stream("sounds_char_swordman_weapon.npk", filename, "GhostKnight_male")
		check(stream != null, "B 组原声可解码 " + filename)
		end_sources.append(stream)
	bus.connect("sfx_play_stream", func(stream: AudioStream, _volume: float, _pan: float) -> void:
		sounds.append(tick)
		if swing_sources.has(stream):
			check(swing_sources[stream] == player._get_weapon_type(), "挥击不得串用其他武器音效")
			swing_frames.append(tick)
		elif stream in end_sources:
			end_swings.append(tick))
	bus.connect("voice_play_stream", func(stream: AudioStream, _volume: float, _pan: float) -> void:
		voices.append(tick)
		if stream in combo_voice_sources:
			combo_voices.append(tick))
	var hud: Node = root.get_node("GameHUD")
	hud.call("ensure_bound", player)
	bar = hud.get_node("SkillBar")
	if suite:
		await batch([])
		await batch(["--mirror"])
		await batch(["--miss"])
		player.config.passive_levels.hitbackex = 5
		await batch(["hitback"])
		check(ratios.size() == 1 and is_equal_approx(ratios.front(), 1.5), "逆转反击副本强化每级10%")
		var soul: RefCounted = player.get("_swordsoul")
		var remaining := float(soul.get("_backstrike_protection_ms"))
		check(remaining > 26000.0 and remaining < 30000.0, "背击保护独立计时30秒")
		await receive_strike(true)
		player._change_state(player.State.Stay)
		soul.call("process", 30.0)
		await receive_strike(true, true)
		player._change_state(player.State.Stay)
		player.config.passive_levels.hitbackex = 0
		await batch(["--far", "swordman_flashcut", "illusionslash", "momentaryslashex"])
		wave_direction = -1
		await batch(["illusionslash"])
		wave_direction = 1
		await batch(["--mirror", "illusionslash"])
		wave_direction = 0
		await check_meteor_target(false)
		await check_meteor_target(true)
		await check_array_entry()
		await check_draw_interrupt()
		mind_hold_frames = 7
		await batch(["swordman_swordofmind"])
		await batch(["--miss", "swordman_swordofmind"])
		mind_hold_frames = 0
		draw_hold_frames = 15
		await batch(["--far", "momentaryslashex"])
		draw_hold_frames = 1
		extra_input = true
		await batch(["--far", "--mirror", "momentaryslashex"])
		await batch(["illusionslash", "momentaryslash", "momentaryslashex", "swordman_meteorsword"])
		limit_enabled = false
		player.config.passive_levels.swordman_stateoflimit = 0
		low_mastery = true
		player.config.passive_levels.lightswordmastery = 6
		await batch(["illusionslash", "momentaryslash", "swordman_meteorsword"])
		extra_input = false
		await batch(["illusionslash", "swordman_swordofmind", "rapidmoveslash", "chargecrash"])
		player.config.passive_levels.lightswordmastery = 5
		player.config.passive_levels.weaponmasteryup = 1
		low_mastery = false
		await batch(["illusionslash"])
		var strike_end: int = voices.back()
		player.config.passive_levels.illusionslashexp = 5
		await batch(["illusionslash"])
		check(voices.back() < strike_end, "TP 应加快剑舞但不改变斩击数")
		check(is_equal_approx(ratios.front(), 1.5 * 0.75) and is_equal_approx(ratios.back(), 1.5 * 546 / 464),
			"剑舞精通只减斩击，TP同时增强剑气 " + str(ratios))
		extra_input = true
		await batch(["illusionslash"])
		check(is_equal_approx(ratios.back(), 1.5 * 774 / 464), "剑舞满段剑气改用上限列 " + str(ratios))
		extra_input = false
		player.config.passive_levels.illusionslashexp = 0
		await batch(["momentaryslash"])
		var release_frame: int = hits.front()
		player.config.passive_levels.momentaryslashexp = 5
		await batch(["momentaryslash"])
		check(hits.size() == 1 and hits.front() - release_frame in [11, 12, 13], "拔刀TP5应延长200ms")
		check(is_equal_approx(ratios.front(), 1.6), "拔刀强化每级12% " + str(ratios))
		player.config.passive_levels.momentaryslashexp = 0
		for slug: String in ["flowmindtwo", "flowmindthree", "chargecrash", "rapidmoveslash"]:
			var feature := slug + ("exp" if slug == "chargecrash" else "ex")
			player.config.passive_levels[feature] = 5
			await batch([slug])
			check(not ratios.is_empty() and is_equal_approx(ratios.front(), 1.5), slug + " 强化后基础倍率 " + str(ratios))
			if slug == "chargecrash":
				check(is_equal_approx(ratios.back(), 2.25), "破军上斩单独取第二列 " + str(ratios))
			player.config.passive_levels.erase(feature)
		await check_cross_range(holder)
		limit_enabled = true
		leave_on_hit = true
		await batch(["flowmindone", "flowmindthree"])
		leave_on_hit = false
		var levels: Dictionary = player.config.passive_levels
		await replay("skill/swordman/weaponcombo.skl", 2, -1, [0, 25], [13, 39])
		await replay("skill/swordman/weaponcombo.skl", 3, -1, [0, 22, 46])
		# 用副本原表的必定感电等级核对实际命中回调，独立飓风不加入本体的命中记录。
		levels.lightswordmastery = 29
		await batch(["rapidmoveslash"])
		check(not contact_status.is_empty() and contact_status.front() == "lightning", "猛龙突进首击附加感电 " + str(contact_status))
		levels.weaponmasteryup = 0
		levels.lightswordmastery = 4
		await replay("skill/swordman/tripleslash.skl", 3)
		levels.tripleslashex = 1
		await replay("skill/swordman/tripleslash.skl", 5)
		levels.lightswordmastery = 5
		await replay("skill/swordman/tripleslash.skl", 7)
		levels.tripleslashex = 5
		await replay("skill/swordman/tripleslash.skl", 7)
		levels.tripleslashex = 0
		await replay("skill/swordman/tripleslash.skl", 5)
		for equipment: String in ["101020036", "101000027", "101010036", "101030041"]:
			player.switch_equip_part("weapon", equipment)
			if player._get_weapon_type() == "hsword":
				await batch(["momentaryslash"])
				mind_hold_frames = 54
				await batch(["swordman_swordofmind"])
				mind_hold_frames = 0
			await batch(["flowmindone", "flowmindtwo", "flowmindthree", "weaponcombo", "illusionslash", "swordman_swordofmind"])
			if player._get_weapon_type() == "club":
				levels.flowmindtwoex = 5
				await batch(["flowmindtwo"])
				check(ratios.size() == 2 and is_equal_approx(ratios[0], 1.5) and is_equal_approx(ratios[1], 1.5 * 472 / 755),
					"流心跃钝器冲击波按独立攻击列继承TP " + str(ratios))
				levels.erase("flowmindtwoex")
			await batch(["--mirror", "weaponcombo"])
			await batch(["--miss", "weaponcombo"])
			await batch(["--far", "weaponcombo"])
			extra_input = true
			await batch(["--mirror", "flowmindone"])
			await batch(["illusionslash", "swordman_meteorsword"])
			extra_input = false
			if player._get_weapon_type() in ["hsword", "club"]:
				if player._get_weapon_type() == "hsword":
					await replay("skill/swordman/weaponcombo.skl", 2, -1, [0, 28])
					await replay("skill/swordman/weaponcombo.skl", 1, -1, [0], [23])
				else:
					await replay("skill/swordman/weaponcombo.skl", 4, -1, [0, 31, 61, 92])
				await batch(["momentaryslash", "momentaryslashex"])
				rapid_cap = 4
				await batch(["rapidmoveslash"])
				rapid_cap = 0
				var mastery := "heavyswordmastery" if player._get_weapon_type() == "hsword" else "bluntmastery"
				levels[mastery] = 7
				await batch(["chargecrash"])
				crash_hold_frames = 108
				await batch(["--mirror", "chargecrash"])
				await batch(["--miss", "chargecrash"])
				crash_hold_frames = 60
				await batch(["chargecrash"])
				if player._get_weapon_type() == "hsword":
					player.switch_equip_part("weapon", "101010045")
					await batch(["chargecrash"])
					player.switch_equip_part("weapon", "lswd0900")
					check(player._equipment_config.weapon.id == "lswd0900", "切换到巨剑别名条目")
					await batch(["chargecrash", "rapidmoveslash", "weaponcombo"])
					player.switch_equip_part("weapon", equipment)
				low_mastery = true
				levels[mastery] = 6
				await batch(["chargecrash"])
				levels[mastery] = 7
				low_mastery = false
				crash_hold_frames = 1
			if player._get_weapon_type() in ["katana","club"]:
				var field := "blademastery" if player._get_weapon_type() == "katana" else "bluntmastery"
				low_mastery = true
				levels[field] = 6
				await batch(["illusionslash"])
				levels[field] = 7
				low_mastery = false
			if player._get_weapon_type() == "katana":
				await replay("skill/swordman/weaponcombo.skl", 4, -1, [0, 23, 47, 70])
				await batch(["momentaryslashex", "chargecrash"])
				rapid_cap = 4
				await batch(["rapidmoveslash"])
				rapid_cap = 0
				# 原表七级为912/1000，概率边界由控制测试覆盖。仅本次内存回放将概率置满。
				var controller: RefCounted = player.get("_swordsoul")
				var original: Dictionary = controller.get("_passive_rules")
				var forced := original.duplicate(true)
				for row: Array in forced.mastery_status.katana.momentaryslash.levels:
					row[0] = 1000
				controller.set("_passive_rules", forced)
				extra_input = true
				await batch(["momentaryslash"])
				extra_input = false
				controller.set("_passive_rules", original)
				check(contact_status == ["", "bleeding"], "太刀拔刀只在追加斩出血 " + str(contact_status))
				await replay("skill/swordman/tripleslash.skl", 5)
			if player._get_weapon_type() == "ssword":
				await replay("skill/swordman/weaponcombo.skl", 2, -1, [0, 17], [34])
				await replay("skill/swordman/weaponcombo.skl", 2, -1, [0, 39], [16])
				await replay("skill/swordman/weaponcombo.skl", 2, -1, [0, 28], [14])
				await replay("skill/swordman/weaponcombo.skl", 2, -1, [0, 19], [38])
				await replay("skill/swordman/weaponcombo.skl", 3, -1, [0, 21, 42])
				await batch(["momentaryslashex"])
				await replay("skill/swordman/tripleslash.skl", 3)
				levels.shortswordmastery = 6
				await batch(["momentaryslash"])
				rapid_cap = 4
				await batch(["rapidmoveslash"])
				levels.shortswordmastery = 7
				rapid_cap = 5
				levels.rapidmoveslashex = 5
				await batch(["--mirror", "rapidmoveslash"])
				check(is_equal_approx(ratios.back(), 1.5 * 529 / 265), "猛龙第五段取终结上斩列 " + str(ratios))
				levels.erase("rapidmoveslashex")
				rapid_cap = 1
				await batch(["rapidmoveslash"])
				leave_on_hit = true
				await batch(["rapidmoveslash"])
				leave_on_hit = false
				await batch(["--miss", "rapidmoveslash"])
				levels.swordman_stateoflimit = 0
				limit_enabled = false
				await batch(["rapidmoveslash"])
				levels.swordman_stateoflimit = 1
				limit_enabled = true
				rapid_cap = 0
				await batch(["--mirror", "momentaryslash"])
				await batch(["--far", "momentaryslash"])
				await batch(["--miss", "momentaryslash"])
				await batch(["momentaryslash"])
				levels.shortswordmastery = 2
				await batch(["weaponcombo"])
				await replay("skill/swordman/weaponcombo.skl", 0, 0)
				levels.shortswordmastery = 3
				await replay("skill/swordman/weaponcombo.skl", 0, 2)
				levels.shortswordmastery = 0
				levels.weaponmasteryup = 1
				await replay("skill/swordman/weaponcombo.skl", 0, 2)
				levels.weaponmasteryup = 0
	else:
		await batch(filters)
	hud.call("clear_player")
	for node: Node in root.get_node("AudioManager").find_children("*", "AudioStreamPlayer", true, false):
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
	holder.queue_free()
	await process_frame
	await process_frame
	print("SWORDSOUL REPLAY count=", count, " DONE fail=", fails)
	quit(0 if fails == 0 else 1)

func check_draw_interrupt() -> void:
	var key := "skill/swordman/momentaryslashex.skl"
	var control: RefCounted = player.get("_swordsoul")
	var manager := root.get_node("AudioManager")
	root.get_node("SkillManager").get("_cooldowns").clear()
	check(player.assign_hotbar_skill(SLOT, key), "破空拔刀快捷栏")
	bar.call("trigger_slot", SLOT)
	var serial := int(control.get("_draw_charge_serial"))
	var source: AudioStreamPlayer
	for slot: Dictionary in manager.get("_poly_pan_slots").get(&"sfx", []):
		if slot.id == serial:
			source = slot.player
	check(is_instance_valid(source) and source.playing, "破空拔刀应在按下时开始蓄力声")
	player._change_state(player.State.Damage1)
	check(is_instance_valid(source) and not source.playing and control.get("_draw_charge_serial") == -1,
		"受击中断必须立即停止蓄力声")
	bar.call("release_slot", SLOT)
	player._change_state(player.State.Stay)
	await process_frame
	count += 1

func check_array_entry() -> void:
	# 先留在外侧，插剑落下后再进入最外层盒，随后离开。沙包不能因不参与抓取而免伤。
	var key := "skill/swordman/hundredsword.skl"
	player.position = Vector2(240, 350)
	player.playable.facing_right = true
	player.animated_sprite.flip_h = false
	var center := player.position + Vector2(150, 47)
	var outside := center + Vector2(450, 0)
	# 训练沙包的实际受击下沿在根上方35px，最外盒上沿只有31px，向下12px才相交。
	var rim := center + Vector2(258, 12)
	dummy.position = outside
	root.get_node("SkillManager").get("_cooldowns").clear()
	await physics_frame
	await process_frame
	hits.clear()
	check(player.assign_hotbar_skill(SLOT, key), "暴风式快捷栏")
	bar.call("trigger_slot", SLOT)
	bar.call("release_slot", SLOT)
	var entered := false
	var left := false
	var field_seen := false
	var control: RefCounted = player.get("_swordsoul")
	var circle_position := Vector2.ZERO
	var moved := false
	var pulse := false
	var dim := false
	var flash := false
	for i in 620:
		tick = i
		var anim := str(player.animated_sprite.animation)
		var field: AttackObject = control.get("_array_field")
		var tint: Polygon2D = control.get("_skill_flash")
		if is_instance_valid(tint) and tint.visible:
			if anim.begins_with("hundredswordmove"):
				pulse = pulse or (tint.material is CanvasItemMaterial and tint.color.a > 0.1)
			elif anim == "hundredswordfinish":
				dim = dim or (tint.color.r == 0.0 and tint.color.a > 0.25)
				flash = flash or (dim and tint.color.r == 1.0 and tint.color.a > 0.25)
		if is_instance_valid(field) and field.frame_index == 1 and not entered:
			check(hits.is_empty(), "暴风式阵外没有插剑伤害")
			check(field.hit_box.get_child_count() == 3 and field.renderer.tracks.size() == 2 \
				and visible_tracks(field.renderer), "原生地阵应有三块攻击盒和两层光圈")
			field_seen = true
			circle_position = field.renderer.tracks[0].sprite.global_position
			dummy.position = rim
			entered = true
		if entered and is_instance_valid(field) and anim.begins_with("hundredswordmove"):
			moved = moved or player.visual_root.position.distance_to(control.get("_array_origin")) > 50.0
			var circle: Sprite2D = field.renderer.tracks[0].sprite
			check(circle.global_position.distance_to(circle_position) < 0.01, "地阵不得跟随连斩位移")
		if entered and not left and hits.size() >= 2:
			check(dummy.position == rim, "暴风式不能拖动固定沙包")
			dummy.position = outside
			left = true
		if entered and anim == "Stay":
			break
		player._hitstop_until_ms = 0
		if player._hitstop_timer != null:
			player._hitstop_timer.stop()
		player._refresh_anim_speed()
		await process_frame
	check(field_seen and left and hits.size() == 2, "暴风式进出阵边沿应仅命中两次 " + str(hits))
	check(moved and pulse and dim and flash, "连斩短闪与终结压暗、闪白 " + str([moved, pulse, dim, flash]))
	check(not is_instance_valid(control.get("_array_field")) and not is_instance_valid(control.get("_skill_flash")), "暴风式场地和闪光收回")
	count += 1

func check_meteor_target(left: bool) -> void:
	var key := "skill/swordman/swordman_meteorsword.skl"
	var control: RefCounted = player.get("_swordsoul")
	var direction := "left" if left else "right"
	var origin := Vector2(560, 350)
	var delta_x: float = -294.0 if left else 294.0
	var target := origin + Vector2(delta_x, 0.0)
	player.position = origin
	dummy.position = target + Vector2.DOWN * 47.0
	root.get_node("SkillManager").get("_cooldowns").clear()
	await physics_frame
	await process_frame
	check(player.assign_hotbar_skill(SLOT, key), "流星落快捷栏")
	hits.clear()
	Input.action_press(SLOT)
	bar.call("trigger_slot", SLOT)
	var aimed := 0
	var marker_seen := false
	var dimmed := false
	var landing := false
	var flash_seen := false
	var halfway := false
	var hit_at_landing := false
	var charged := false
	for i in 400:
		tick = i
		var anim := str(player.animated_sprite.animation)
		if i == 67:
			Input.action_release(SLOT)
			bar.call("release_slot", SLOT)
		if anim == "meteorswordchargefinish":
			charged = true
		var marker: Node2D = control.get("_meteor_marker")
		if anim == "meteorswordup" and is_instance_valid(marker):
			marker_seen = marker_seen or visible_tracks(marker.get("renderer"))
			if aimed < 42:
				Input.action_press(direction)
				aimed += 1
			else:
				Input.action_release(direction)
		if anim == "meteorsworddrop" and float(control.get("_meteor_ms")) > 250.0:
			check(not is_instance_valid(marker), "开始剑雨后及时收回准星")
			var tint: Polygon2D = control.get("_skill_flash")
			dimmed = dimmed or (is_instance_valid(tint) and tint.color.r == 0.0 and tint.color.a > 0.58)
			halfway = halfway or (player.position.is_equal_approx(origin) and absf(CombatCamera.follow_x(player) - origin.x - delta_x * 0.5) < 0.5)
		if anim == "meteorswordexplosion":
			landing = true
			var tint: Polygon2D = control.get("_skill_flash")
			flash_seen = flash_seen or (is_instance_valid(tint) and tint.color.r == 1.0 and tint.color.a > 0.58)
			if player._attack_box_node()._segment_active:
				check(is_equal_approx(player._attack_box_node().damage, player.stats.attack * 2.0 * 1.25), "满蓄力地面冲击波增伤")
				hit_at_landing = hit_at_landing or (not hits.is_empty() and hits.back() >= tick - 1)
		if landing and player.current_state == player.State.Stay:
			check_damage_window(anim)
			break
		if player._hitstop_timer != null:
			player._hitstop_timer.stop()
		player._hitstop_until_ms = 0
		player._refresh_anim_speed()
		await process_frame
	Input.action_release(direction)
	Input.action_release(SLOT)
	check(charged and marker_seen and aimed == 42, "流星落满蓄力、准星可见和方向选择 " + direction)
	check(dimmed and halfway and flash_seen, "剑雨压暗、镜头中点及落地闪光 " + direction)
	check(landing and hit_at_landing and player.position.distance_to(target) < 0.5, "流星落冲击判定与落点 " + str(player.position))
	check(not is_instance_valid(control.get("_skill_flash")) and not player._has_skill_super_armor(), "流星落收招清理")
	count += 1

func check_cross_range(holder: Node2D) -> void:
	# 主靶在玩家前方 90。第二靶位于 300 且 HP 更高。再后两靶不在初击内，
	# 分处第二靶前方 280/325，十字半宽 286 + 受击半宽 26，应仅第三靶额外命中。
	var other: Array[BaseEnemy] = []
	var received := [0, 0, 0]
	for i in 3:
		var target: BaseEnemy = load("res://main/enemy/TrainingDummy/TrainingDummy.tscn").instantiate()
		holder.add_child(target)
		target.position = Vector2(135 + [300, 580, 625][i], 397)
		target.stats.hp_max = 100.0
		target.stats.hp = 100.0
		target.hurt_box.damage_received.connect(func(_damage: float, _force: Vector2) -> void: received[i] += 1)
		other.append(target)
	limit_enabled = true
	player.config.passive_levels.swordman_stateoflimit = 1
	await batch(["swordman_swordofmind"])
	check(received == [9, 1, 0], "十字应锁定高血量标记者并按自身范围命中，实际 " + str(received))
	for target: BaseEnemy in other:
		target.queue_free()

func classify_object(child: Node, frame: int) -> void:
	if not is_instance_valid(child):
		return
	var source: String = child.get("definition").get("source_ani", "")
	if "/weaponcomboheavywind/" in source or "/weaponshortswordsub/" in source:
		combo_objects.append(source.get_file())
	if "illusion_wind_meele" in source:
		wind_ticks.append(frame)
	if source.ends_with("/illusionslashwave.ani"):
		wave_count += 1
		wave_interval = float(child.definition.hit_interval_ms)
	if source.ends_with("/illusionslashsub/1_shockwave_dodge.ani"):
		shock_count += 1

func batch(filters: PackedStringArray) -> void:
	var before: int = count
	miss = filters.has("--miss")
	far = filters.has("--far")
	mirror = filters.has("--mirror")
	for flag: String in ["--miss", "--far", "--mirror"]:
		if filters.has(flag):
			filters.remove_at(filters.find(flag))
	print("REPLAY weapon=", player._get_weapon_type(), " miss=", miss, " far=", far, " mirror=", mirror)
	var skills: Dictionary = player.get_native_skill_catalog().skills
	for key: String in skills:
		var owners: Array = skills[key].get("professions", [])
		if not owners.has(1.0) or owners.has(0.0) or not player.is_skill_available(key):
			continue
		if not filters.is_empty() and not filters.has(key.get_file().get_basename()):
			continue
		await replay(key)
	check(count - before >= 16 if filters.is_empty() else count - before == filters.size(), "有技能未回放")
