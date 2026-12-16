extends "res://main/player/Kof97/Kof97Character.gd"
## 正式角色适配。动作、图集与输入共享训练场，外层复用项目的属性、快捷栏、存档和死亡回城。
## 生命、法力和攻击纵向范围为工程配置。专属招式用项目图标，后跳共用 DNF 通用图标。

var _pending_skill: int = -1
var _keys: Dictionary[int, String] = {}
var _icons: Dictionary[String, Texture2D] = {}
@onready var _name_tag: Label = $NameTag


func _ready() -> void:
	# 首次待机帧在父类初始化时就会推送。训练场保留原来的红蓝配色。
	for painter: Combat in [combat, special]:
		painter.world_debug_style = true
	super._ready()
	if not error.is_empty():
		return
	_char_name = character_id
	_chr_attributes = config.world.chr_attributes
	stats = BaseStats.new()
	_apply_chr_stats()
	combat.hurt.owner_stats = stats
	combat.ground_reach_y = float(config.world.ground_reach_y)
	energy = int(config.power.start)
	_skill_loadout.setup(character_id)
	_build_catalog()
	$Meter/Power.bind(self)
	_find_skillshop_ui()
	_skillshop_ui.visibility_changed.connect(_sync_meter)
	_name_tag.text = _get_growtype_names()[0]
	_create_debug_node()
	set_debug_boxes_visible(debug_node.visible)
	_update_anim_bar()


## 按图集的上边缘放置名字和进度条，随起跳抬升，不继承精灵的左右镜像。
func _update_anim_bar() -> void:
	super._update_anim_bar()
	var top := visual.position.y + body.position.y * visual.scale.y
	var delta_y := roundf(top) - 4.0 - _name_tag.offset_bottom
	if not is_zero_approx(delta_y):
		_name_tag.position.y += delta_y
		_anim_bar_bg.position.y += delta_y
		_anim_bar_fill.position.y += delta_y
		_anim_bar_name.position.y += delta_y


## 按当前 ACT 的真实帧时长加权。切片、循环和蓄力都跟随角色自己的时钟。
func _animation_progress() -> float:
	if clock.frames.is_empty():
		return -1.0
	if clock.ended:
		return 1.0
	var elapsed := clock.elapsed_ms
	for i in clock.index:
		elapsed += float(clock.frames[i].duration_ms)
	return clampf(elapsed / float(assets.acts[str(act_id)].duration_ms), 0.0, 1.0)


func _sync_meter() -> void:
	$Meter.visible = not _skillshop_ui.visible


func _sync_playable() -> void:
	# 正式场景的行走带与相机由各场景管理，不套用 DNF 职业速度公式。
	if playable != null:
		playable.viewport_clamp = _use_viewport_clamp
		stats.move_speed = playable.speed


func get_body_shape_size() -> Vector2:
	return ($BodyShape.shape as RectangleShape2D).size


func _build_catalog() -> void:
	_skills_json_loaded = true
	_hotbar_json_loaded = true
	for entry: Dictionary in skills.entries:
		var id := int(entry.act)
		var key := "%s/%d" % [character_id, id]
		_keys[id] = key
		var slot := str(entry.get("slot", entry.get("action", "")))
		if slot in DnfSkillLoadout.ACTIONS:
			_hotbar_json[slot] = key
		var stage := "起手" if entry.get("after", []).is_empty() else ("派生" if skills.next_ids.has(id) else "终结")
		var next: Array = skills.next_ids.get(id, [])
		if entry.has("counter"):
			next = [int(entry.counter.high), int(entry.counter.low)]
		elif entry.has("auto"):
			stage = "派生"
		elif entry.has("power_cost"):
			stage = "终结"
		elif entry.get("fixed", false):
			stage = "特技"
		elif entry.has("strikes"):
			stage = "独立"
		var damage: PackedStringArray = []
		for strike: Variant in entry.get("strikes", [id]):
			damage.append(str(int(config.combat.damage[str(int(strike))])))
		if entry.has("grab"):
			damage.append(str(int(entry.grab.burst_damage)))
		var layout := {"index": id, "position": entry.position, "next": next,
			"stage": entry.get("stage", stage), "caption": entry.get("caption", str(entry.name).get_slice("·", 1))}
		_skills_json[key] = {"type": "[active]", "name": entry.name, "growtype": [0],
			"command": Skills.command_text(entry) + ("（面左反向）" if entry.has("dirs") else ""),
			"explain": entry.explain, "mp_cost": 0, "automatic": entry.has("auto"),
			"skill_tree": {"0": layout},
			"parameter_note": "无直接伤害" if damage.is_empty() else "每段伤害 %s（项目设定）" % " / ".join(damage)}
		if entry.has("power_cost"):
			_skills_json[key].command = InputMap.action_get_events(entry.action)[0].as_text().get_slice(" ", 0) + "  /  " + str(_skills_json[key].command)
			_skills_json[key].parameter_note = "消耗 %d 能量（项目设定）" % int(entry.power_cost)
		# 目录、拖拽和 HUD 共用同一枚图标。图标缺失不影响动作或技能施放。
		_icons[key] = skills.load_icon(entry)
	# 后跳是共通移动技能，不占招式 ACT 编号和默认快捷槽，也不参与连招图。
	_backstep_key = character_id + "/backstep.skl"
	_skills_json[_backstep_key] = {
		"type": "[active]", "name": "后跳", "growtype": [0], "mp_cost": 0,
		"command": "按住 ↓ + C", "explain": "保持朝向向后小跳。可以中断地面普通攻击。",
		"parameter_note": "不消耗能量，可拖入快捷栏。",
		"skill_tree": {"0": {"index": -1, "position": [452, 214], "next": [], "caption": "后跳"}}
	}
	# 项目内通用包的固定副本。与 DNF 三职业的后跳共用同一 IMG 第 0 帧。
	_icons[_backstep_key] = DnfRuntimeAssets.img_frame_texture("Character/Common/SkillIcon.img", 0, "GhostKnight_male")


func skill_icon_texture(key: String) -> Texture2D:
	return _icons.get(key)


func _get_growtype_names() -> Array:
	return [str(config.get("name", "草薙京"))]


func is_skill_implemented(key: String) -> bool:
	return _skills_json.has(key)


func assign_hotbar_skill(action: String, key: String, source_action: String = "") -> bool:
	if _skills_json.get(key, {}).get("automatic", false):
		return false
	return super.assign_hotbar_skill(action, key, source_action)


func is_skill_hotbar_enabled(key: String) -> bool:
	if current_state == State.Dead or not is_skill_implemented(key):
		return false
	return _can_backstep() if key == _backstep_key else can_start_skill(int(_keys.find_key(key)))


func try_cast_skill_key(key: String) -> bool:
	if _pending_skill >= 0 or _backstep_requested or not is_skill_hotbar_enabled(key):
		return false
	# HUD 可能在物理步外触发。排队到角色时钟，避免在输入回调里发起物理查询。
	if key == _backstep_key:
		_backstep_requested = true
		return true
	_pending_skill = int(_keys.find_key(key))
	if skills.by_id[_pending_skill].has("charge"):
		skills.pressed_action = ""
		_held_by_hud = true
	return true


func release_skill_key(key: String) -> bool:
	if not _held_by_hud or key != _keys.get(_pending_skill if _pending_skill >= 0 else skill_id, ""):
		return false
	_held_by_hud = false
	return true


func _poll_repeat() -> bool:
	return _pending_skill == skill_id or skills.repeat_pressed(skill_id, false)


func _poll_skill(delta: float) -> int:
	# 十二个可换槽按键只由 GameHUD 派发。固定键和手搓走角色输入。
	if _pending_skill >= 0:
		skills.command_facing = 0
	else:
		var manual := skills.poll(delta, playable.get_just_pressed_dir(), skill_id, false, _air_time > 0.0)
		if manual >= 0 and can_start_skill(manual):
			_pending_skill = manual
	var id := _pending_skill
	_pending_skill = -1
	if id >= 0:
		skills.clear_input()
	return id


func _receive_impact(amount: float, knockback: Vector2) -> void:
	if current_state == State.Dead:
		return
	_pending_skill = -1
	super._receive_impact(amount, knockback)
	var before := stats.hp
	stats.hp = maxf(0.0, before - amount)
	hp_changed.emit(before, stats.hp, stats.hp_max)
	damage_taken.emit(amount, HitFeedback.source_actor(combat.hurt.current_hit_feedback))
	if stats.hp <= 0.0:
		current_state = State.Dead
		death_timer = DEATH_WAIT_TIME
		velocity = Vector2.ZERO
		died.emit()
		_show_death_overlay()


func _physics_process(delta: float) -> void:
	if current_state == State.Dead:
		if _hurt_pending:
			_hurt(delta)
			_sync_visual()
		clock.advance(delta)
		_update_anim_bar()
		death_timer -= delta
		if death_timer <= 0.0:
			set_physics_process(false)
			_on_death_timer_end.call_deferred()
		return
	if Input.is_action_just_pressed("ui_skillshop"):
		if _skillshop_ui.visible:
			_skillshop_ui.hide()
		else:
			_skillshop_ui.open()
	var old_skill := skill_id
	var was_backstepping := is_backstepping
	super._physics_process(delta)
	_pending_skill = -1
	facing_right = playable.facing_right
	is_jumping = is_backstepping or height > 0.0
	skill_playing = state == "skill"
	current_state = _mapped_state()
	if is_backstepping and not was_backstepping:
		skill_used.emit(_backstep_key)
	elif skill_playing and old_skill != skill_id and skill_id >= 0:
		skill_used.emit(_keys[skill_id])
	_update_anim_bar()
