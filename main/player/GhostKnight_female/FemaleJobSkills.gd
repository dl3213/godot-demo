extends RefCounted
## 女鬼剑五转职共用基类的施放门禁、动作队列和帧音。这里处理职业特有的生命周期。
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Cutin := preload("res://main/player/AwakeningCutin.gd")
var cutin: Cutin
const ArraySkill := preload("res://main/player/GhostKnight_female/JackCatch.gd")
const Thunder := preload("res://main/player/GhostKnight_female/ThunderSlash.gd")
const Blade := preload("res://main/player/GhostKnight_female/BladeMovement.gd")
var blade: Blade
const Magic := preload("res://main/player/GhostKnight_female/MagicSword.gd")
const DRAGON := "skill/atswordman/dragonupex.skl"
const Devil := preload("res://main/player/GhostKnight_female/DevilSlash.gd")
const Buffs := preload("res://main/player/SkillBuffs.gd")
const COUNTER := "skill/atswordman/counterslash.skl"
const HANGOVER := "skill/atswordman/hangover.skl"
const GUARD := "skill/atswordman/guard.skl"
const LOOP_STAGES := ["blooddanceloop", "wildwhip2"]
const TIMELINE := "res://main/player/GhostKnight_female/native_skill_effects.json"

var player: BasePlayerCharacter
var buffs: Buffs
var devil: Devil
var sword_field: ArraySkill
var thunder: Thunder
var catharsis_hit := false
var dragon_start := 0.0
var dragon_speed := 0.0
var frame_objects: Array = []
var objects: Array[AttackObject] = []
var pending: Array[AttackObject] = []
var definitions: Dictionary
var counter_ms := 0.0
var guard_action := ""
var guard_push_ms := 0.0
const Dark := preload("res://main/player/GhostKnight_female/DarkTemplerSkills.gd")
var dark: Dark
const Vegabond := preload("res://main/player/GhostKnight_female/VegabondSkills.gd")
var vegabond: Vegabond
var guard_config: Dictionary
var magic: Magic
var element: String:
	get: return magic.element
var stage_name := ""
var spin_count := 0
var stage_ms := 0.0
var hanging := false
var hang_origin := Vector2.ZERO
var hang_distance := 0.0
var hang_start_x := 0.0
var hidden_layers: Dictionary = {}
var source_warned: Dictionary = {}
var dance_loops := 0
var loop_serial := -1

func select_stages(id: String, available: Array) -> Array:
	if player.growtype_index == 2:
		return vegabond.select(id, available)
	if id == Magic.CHANGE:
		return magic.select(buffs.has("changesword"))
	if id.ends_with("/magicswordshoot.skl"):
		return available.filter(func(anim: String) -> bool: return anim.begins_with("magicswordshot_" + element + "_"))
	return available

func _init(actor: BasePlayerCharacter, effects: Buffs) -> void:
	player = actor
	cutin = actor.get_node("AwakeningCutin")
	buffs = effects
	definitions = player._native_skill_timeline(TIMELINE).get("skills", {})
	vegabond = Vegabond.new(actor, definitions)
	dark = Dark.new(actor, definitions, _spawn)
	guard_config = definitions[COUNTER].guard
	blade = Blade.new(player, definitions)
	sword_field = ArraySkill.new(player, definitions.get(ArraySkill.ID, {}).get("field", {}))
	magic = Magic.new(player, definitions.get(Magic.SHOOT, {}), _spawn)
	thunder = Thunder.new(player, definitions.get(Thunder.ID, {}).get("pursuit", {}))
	devil = Devil.new(player, definitions.get(Devil.ID, {}), _spawn)
	player._attack_box_node().hit_resolved.connect(_check_dash)
	buffs.removed.connect(_remove_bonus)
	player.tree_exiting.connect(clear)

func _check_dash(_area: Node, _damage: float, _feedback: Dictionary) -> void:
	# 基类播放动画时已同步采样第零帧，这时 start_stage 还未收到新阶段。
	if player.current_state == player.State.SkillActive and player.animated_sprite.animation == &"catharsisdashattack_body":
		catharsis_hit = true

func branch() -> void:
	if not vegabond.stage.is_empty():
		vegabond.advance(vegabond.duration)
	thunder.branch()
	if stage_name == "catharsisdashattack_body" and not catharsis_hit:
		# 悬丝风暴首段未命中时，原机直接结束，不生成牵引和终结旋风。
		player._skill_anim_queue.resize(1)
		player._skill_anim_total = 1

func supports(id: String) -> bool:
	return definitions.has(id) and player._get_skills_json().get(id, {}).has("native_job")

func begin_guard() -> void:
	guard_action = ""
	for action: String in player.get_hotbar():
		if player.get_hotbar()[action] == GUARD and Input.is_action_pressed(action):
			guard_action = action
			return
	if Input.is_action_pressed("attack"):
		guard_action = "attack"

func holding_guard() -> bool:
	return not guard_action.is_empty() and Input.is_action_pressed(guard_action)

func guarding() -> bool:
	return player.current_state == player.State.SkillActive and player.current_skill_data != null \
		and player.current_skill_data.skill_id == GUARD and player.animated_sprite.animation == &"guard_ex"

func guard_hit(incoming: Dictionary) -> bool:
	if player.current_state in [player.State.Dead, player.State.Damage1, player.State.Down]:
		return false
	# 优先用接触瞬间的方向，延迟结算时攻击者可能已穿身或离场。
	if not is_zero_approx(float(incoming.get("backstrike_side", 0.0))):
		return false
	if not incoming.has("backstrike_side"):
		var source := HitFeedback.source_actor(incoming) as Node2D
		if is_instance_valid(source) and (source.global_position.x - player.global_position.x) * player._facing_sign() < 0.0:
			return false
	var manual := guarding()
	if not manual:
		if player.growtype_index != 1 or not buffs.has("autoguard") or player.skill_playing:
			return false
		var levels: Array = definitions["skill/atswordman/autoguard.skl"].level_one
		if randf() * 100.0 >= float(levels[0]):
			return false
	if player.growtype_index == 1:
		counter_ms = float(guard_config.window_ms)
	if manual:
		# 工程映射：原脚本受击后重进持防，按住时在半个动作周期后停止后退。
		guard_push_ms = float(player._anim_clips_data.guard_ex.delay[0]) * (0.5 if holding_guard() else 1.0)
	player._emit_skill_audio_id("GUARD_SWD")
	return true

func guarded_damage(damage: float, incoming: Dictionary) -> float:
	# 当前取招架 1 级，项目无攻击类型的普通来袭按物理处理。
	var magical: bool = incoming.get("visual", {}).get("attack_type") == "[magic]"
	var reduction := float(guard_config.magical if magical else guard_config.physical)
	return damage * (1.0 - reduction / 100.0)

func start_stage(id: String, anim: String) -> void:
	if stage_name in LOOP_STAGES and anim != stage_name:
		stop_dance()
	if stage_name.trim_suffix("_magic") == "dragonupexdash" and id == DRAGON:
		_dragon_step(1.0)
	frame_objects.clear()
	spin_count = spin_count + 1 if anim == "revolvingswordspin" else 0
	stage_name = anim
	stage_ms = 0.0
	if id in [Blade.NAIL, Blade.SLICE]:
		blade.begin(anim, buffs.has("trace"))
	var definition: Dictionary = definitions[id]
	if player.growtype_index == 2:
		vegabond.begin(anim, definition)
	if player.growtype_index == 4:
		dark.begin(anim)
	if not source_warned.has(id):
		if definition.get("missing_cast_voice", false):
			push_warning("女鬼剑未找到独立施放人声，仅播放已核对的音效 " + id)
		var missing: Array = definition.get("missing_source_animations", [])
		if not missing.is_empty():
			push_warning("%s 源客户端缺少 %d 条 ANI 引用，跳过对应图层。详见 native_job_skills.manifest.json" % [id, missing.size()])
		source_warned[id] = true
	if anim in LOOP_STAGES:
		dance_loops += 1
		if dance_loops == 1 and definition.has("loop_audio"):
			loop_serial = AttackObject.play_loop(player, definition.loop_audio)
	if id == COUNTER:
		counter_ms = 0.0
	if anim == "rtransformation_body":
		# 诸神献祭原脚本清空角色本体。只隐藏穿戴，保留独立变身层。
		for part: Dictionary in player._equip_layer_sprites.values():
			for layer: Sprite2D in part.values():
				hidden_layers[layer] = layer.self_modulate
				layer.self_modulate.a = 0.0
	if id in [Magic.CHANGE, Magic.SHOOT]:
		magic.begin(anim)
		return
	if anim == "groupdance":
		_group_dance(definition)
		return
	if anim.trim_suffix("_magic") == "excalibur3":
		_sword_rain(definition, anim)
		return
	if id == Thunder.ID:
		thunder.begin(anim)
	if anim.trim_suffix("_magic") == "dragonupexdash":
		dragon_start = player.global_position.x
		dragon_speed = float(definition.dash.velocity)
	if id == HANGOVER:
		if anim == "hangoverhang_body":
			hanging = true
			hang_origin = player.visual_root.position
			hang_distance = float(definition.static_data[0])
			hang_start_x = player.global_position.x
		elif anim == "hangoverattack_body":
			# 动作时钟可在同一帧跨过落地，先完成剩余位移再让主斩对象出生。
			_land_hangover(1.0)
			_finish_hangover()
	if id == ArraySkill.ID:
		sword_field.begin(anim)
	if id == Devil.ID:
		devil.begin(anim, element)
		return
	for spec: Dictionary in definition.objects.get(anim, []):
		if spec.has("requires_mastery") and (player._get_weapon_type() != "katana" or int(player.config.get("passive_levels", {}).get(spec.requires_mastery, 0)) <= 0):
			continue
		if spec.has("body_frame"):
			frame_objects.append(spec)
		else:
			_spawn(spec)
	frame_changed()

## 群魔乱舞 157。先给范围内每个目标分配一个分身，未满五个时按原脚本补给 2 % 目标数。
## 距离用脚底平面，分身贴图相对玩家原点的高度为项目映射，离体后不追踪目标。
func _group_dance(definition: Dictionary) -> void:
	var rule: Dictionary = definition.summon
	var center := player.global_position + Vector2.DOWN * 47.0
	var targets: Array[BaseEnemy] = []
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not is_instance_valid(mob) or mob.is_queued_for_deletion() or mob._dead or mob.stats == null or mob.stats.hp <= 0:
			continue
		if not is_instance_valid(mob.hurt_box) or mob.hurt_box.is_invincible() or not mob.hurt_box.monitorable:
			continue
		if center.distance_to(mob.global_position) < float(rule.radius):
			targets.append(mob)
			if targets.size() == int(rule.count):
				break
	if targets.is_empty():
		return
	for template: Dictionary in definition.objects.groupdance:
		var idx := int(template.clone)
		var target := targets[idx if idx < targets.size() else 2 % targets.size()]
		var facing := 1.0 if target.animated_sprite.flip_h else -1.0
		var spec := template.duplicate()
		spec.point = target.global_position + Vector2(facing * (float(spec.get("offset_x", 0.0)) - float(rule.offset)), -47.0)
		spec.facing = facing
		var layers: Array = []
		for layer: Dictionary in template.tracks:
			var copy := layer.duplicate()
			copy.flip_h_override = facing < 0.0
			layers.append(copy)
		spec.tracks = layers
		_spawn(spec)

## 雷鸣千军破常规分支。135/10 的三个随机区间按事件序号轮换。
## 工程映射为按朝向镜像的局部坐标。剑阵离体后，即使角色受击，已经发出的剑也会爆炸。
func _sword_rain(definition: Dictionary, anim: String) -> void:
	var rain: Dictionary = definition.rain
	var bands: Array = rain.bands
	var depth := int(rain.depth)
	var facing := player._facing_sign()
	for i in int(definition.static_data[4]):
		var lane := (i + 1) % 3
		var x := int(rain.offset) + randi_range(int(bands[lane]), int(bands[lane + 1]))
		var point := player.global_position + Vector2(x * facing, randi_range(-depth, depth))
		for template: Dictionary in definition.objects[anim]:
			var spec := template.duplicate()
			spec.point = point
			spec.detached = true
			spec.start_ms = float(template.start_ms) + i * float(rain.interval)
			if float(template.start_ms) > 0.0 and buffs.has("changesword"):
				spec.tracks = template.tracks + definition.rain_elements[element]
			_spawn(spec)

func frame_changed() -> void:
	if vegabond != null and not vegabond.stage.is_empty():
		vegabond.frame()
	if frame_objects.is_empty() or stage_name != str(player.animated_sprite.animation):
		return
	for spec: Dictionary in frame_objects.duplicate():
		if int(spec.body_frame) == player.animated_sprite.frame:
			frame_objects.erase(spec)
			_spawn(spec)

func _dragon_step(progress: float) -> void:
	var dash: Dictionary = definitions[DRAGON].dash
	var facing := player._facing_sign()
	if Input.is_action_pressed("left" if facing > 0.0 else "right"):
		dragon_speed = 0.0
	elif Input.is_action_pressed("right" if facing > 0.0 else "left"):
		dragon_speed = float(dash.forward)
	var sec := progress * float(dash.duration_ms) * 0.001
	var dest := dragon_start + facing * sec * (dragon_speed + float(dash.acceleration) * sec * 0.5)
	player.playable.move_native_horizontal(facing, (dest - player.global_position.x) * facing)

func _spawn(spec: Dictionary) -> AttackObject:
	var point := player.global_position + Vector2.RIGHT * player._facing_sign() * float(spec.get("offset_x", 0.0))
	if spec.get("at_target", false):
		if not thunder._valid():
			return null
		point = thunder.target.global_position - Vector2.DOWN * 47.0
	var object := AttackObject.new()
	player.add_child(object)
	objects.append(object)
	if float(spec.start_ms) > 0.0 and not spec.get("detached", false):
		pending.append(object)
	if player.growtype_index == 4 and spec.get("independent", false):
		var key := str(spec.get("soul_key", player.current_skill_data.skill_id if player.current_skill_data != null else ""))
		object.struck.connect(dark.on_strike.bind(key))
	object.setup(player, spec, spec.get("point", point), float(spec.get("facing", player._facing_sign())), float(spec.start_ms))
	return object

func complete(id: String) -> void:
	var slug := id.get_file().get_basename()
	var level: Array = definitions[id].level_one
	match slug:
		"congest":
			buffs.apply(slug, float(level[1]), 1.0 + float(level[0]) / 1000.0, 0.0, id, float(level[1]) <= 0.0)
		"fivecircle":
			buffs.apply(slug, float(level[0]), 1.0, 0.0, id, float(level[0]) <= 0.0)
			player.set_speed_bonus_percent(id, {"attack speed": float(level[2]) / 10.0, "move speed": float(level[3]) / 10.0})
		"autoguard":
			buffs.apply(slug, float(level[1]), 1.0, 0.0, id)
		"trace":
			# SKL 的 level property 将千分值显示为百分数，攻强沿用共用增益的工程映射。
			buffs.apply(slug, 0.0, 1.0 + float(level[0]) / 1000.0, 0.0, id, true)
			player.set_speed_bonus_percent(id, {"move speed": float(level[1]) / 10.0})
		"atfrenzy":
			buffs.apply(slug, 0.0, 1.0 + float(level[9]) / 1000.0, 0.0, id, true)
			player.set_speed_bonus_percent(id, {"move speed": float(level[0]) / 10.0, "attack speed": float(level[1]) / 10.0})
		"changesword":
			magic.element = magic.pending
			buffs.apply(slug, 0.0, 1.0, 0.0, id, true)
		"overdrive":
			buffs.apply(slug, 0.0, 1.0, 0.0, id, true)

func _remove_bonus(slug: String) -> void:
	if slug in ["trace", "atfrenzy", "fivecircle"]:
		player.remove_speed_bonus("skill/atswordman/" + slug + ".skl")

func apply_attrs(attrs: Dictionary) -> void:
	# 人剑合一只追加暴击相关属性。共用伤害流程尚无暴击结算，不把暴伤折为每击固定增伤。
	if buffs.has("fivecircle"):
		attrs["critical damage"] = float(attrs.get("critical damage", 0.0)) + float(definitions[Vegabond.FIVE].level_one[4]) / 10.0
	if buffs.has("overdrive"):
		var level: Array = definitions["skill/atswordman/overdrive.skl"].level_one
		attrs["physical critical hit"] = float(attrs.get("physical critical hit", 0.0)) + float(level[2])
		attrs["critical damage"] = float(attrs.get("critical damage", 0.0)) + float(level[1]) / 10.0

func repeat_stage() -> bool:
	if stage_name == "revolvingswordspin":
		return spin_count < int(definitions[player.current_skill_data.skill_id].spin.count) and not Input.is_action_pressed("jump")
	if devil.repeat_stage():
		return true
	if stage_name == "wildwhip2":
		# 蛇腹剑·灭中段结束时 WildwhipC 为 0 才重复一次。
		return dance_loops < 2
	if stage_name != "blooddanceloop":
		return false
	var data: Array = definitions[player.current_skill_data.skill_id].static_data
	# 7 帧循环的第 0、4 帧分别重开一次判定。按住攻击时使用 SKL 追加段数。
	return dance_loops * 2 < int(data[2 if Input.is_action_pressed("attack") else 1])

func stop_dance() -> void:
	if loop_serial >= 0 and is_instance_valid(player._audio_manager()):
		player._audio_manager().stop_scoped_sfx(loop_serial)
	loop_serial = -1
	dance_loops = 0

func tick(delta: float) -> void:
	magic.update(delta, buffs)
	dark.tick(delta)
	if stage_name in LOOP_STAGES and Input.is_action_pressed("jump") and not Input.is_action_pressed("attack"):
		if is_instance_valid(player._native_effect_player):
			player._native_effect_player.stop()
		player._change_state(player.State.Stay)
	buffs.tick(delta)
	counter_ms = maxf(0.0, counter_ms - 1000.0 * delta)
	for i in range(objects.size() - 1, -1, -1):
		if not is_instance_valid(objects[i]) or objects[i].finished:
			objects.remove_at(i)

## 白牙落斩升空和下落各为单帧 ANI。工程映射为身体时钟的帧进度，避免另计秒表漂移。
## hangover.nut 子状态 1 允许在悬挂中修改目的地，下优先于前。Z 只抬显示层。
func sync_hangover() -> void:
	var progress := player.animated_sprite.frame_progress
	if stage_name == "hangoverhang_body":
		if Input.is_action_pressed("down"):
			hang_distance = 0.0
		elif Input.is_action_pressed("right" if player._facing_sign() > 0 else "left"):
			hang_distance = float(definitions[HANGOVER].static_data[1])
		player.visual_root.position = hang_origin + Vector2.UP * (180.0 * progress)
	elif stage_name == "hangoverfall_body":
		_land_hangover(progress)

func _land_hangover(progress: float) -> void:
	if not hanging:
		return
	# 从起点求当前目标，避免小位移多次累加后误差放大，仍由 Playable 处理挡墙。
	var facing := player._facing_sign()
	var target := hang_start_x + facing * hang_distance * progress
	player.playable.move_native_horizontal(facing, (target - player.global_position.x) * facing)
	player.visual_root.position = hang_origin + Vector2.UP * (180.0 * (1.0 - progress))

func _finish_hangover() -> void:
	if hanging and is_instance_valid(player.visual_root):
		player.visual_root.position = hang_origin
	hanging = false

func advance_motion(delta: float) -> void:
	if guard_push_ms > 0.0 and guarding() and player.animated_sprite.speed_scale > 0.0:
		var step := minf(guard_push_ms, delta * 1000.0)
		guard_push_ms -= step
		player.playable.move_native_horizontal(-player._facing_sign(), float(guard_config.push_speed) * step / 1000.0)
	if not devil.stage.is_empty():
		devil.advance(delta)
		return
	if stage_name.is_empty() or not player._body_can_advance():
		return
	var before := stage_ms
	stage_ms += delta * 1000.0 * player.animated_sprite.speed_scale
	if not vegabond.stage.is_empty():
		vegabond.advance(stage_ms)
	# 工程映射：动作内按经过时间积分，控制帧不挪用角色走跑速度。
	var distance := 0.0
	if sword_field.active:
		sword_field.advance(stage_ms - before)
	if not thunder.stage.is_empty():
		thunder.advance(delta * 1000.0)
	match stage_name.trim_suffix("_magic"):
		"dragonupexdash":
			_dragon_step(player.animated_sprite.frame_progress)
		"speedslash":
			var data: Array = definitions["skill/atswordman/atspeedslash.skl"].static_data
			var a := minf(before, 500.0) / 1000.0
			var b := minf(stage_ms, 500.0) / 1000.0
			distance = (b - a) * (float(data[0]) + 0.5 * float(data[1]) * (a + b))
	if not is_zero_approx(distance):
		player.playable.move_native_horizontal(player._facing_sign(), distance)

func end_stage(interrupted: bool = false) -> void:
	guard_action = ""
	guard_push_ms = 0.0
	# 已经飞出的对象继续独立运行。只取消本次施放被打断时尚未到出生帧的对象。
	if interrupted:
		cutin.stop()
		for object: AttackObject in pending:
			if is_instance_valid(object) and not object.finished and object.age_ms < object.delay_ms:
				object.stop()
				object.queue_free()
				objects.erase(object)
	pending.clear()
	frame_objects.clear()
	catharsis_hit = false
	blade.finish()
	vegabond.finish()
	dark.finish()
	thunder.finish()
	magic.finish()
	if interrupted and devil.stage == Devil.MULTI:
		# 原生 136/1 只在连斩状态中有效。刀光按各自寿命结束。
		for object: AttackObject in objects.duplicate():
			if is_instance_valid(object) and str(object.definition.get("source_ani", "")).ends_with("/atdevilslash/devilslashmultiattack.ani"):
				object.stop()
				object.queue_free()
				objects.erase(object)
	devil.finish()
	sword_field.finish()
	_finish_hangover()
	stop_dance()
	stage_name = ""
	for layer: Variant in hidden_layers:
		if is_instance_valid(layer):
			layer.self_modulate = hidden_layers[layer]
	hidden_layers.clear()

func clear() -> void:
	if is_instance_valid(cutin):
		cutin.stop()
	end_stage()
	buffs.clear()
	vegabond.form = -1
	dark.clear()
	magic.element = "fire"
	counter_ms = 0.0
	for object: AttackObject in objects:
		if is_instance_valid(object):
			object.stop()
			object.queue_free()
	objects.clear()
