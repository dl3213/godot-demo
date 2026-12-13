@tool
extends BasePlayerCharacter
## 三个 DNF 角色共用觉醒、换装、预览和个人穿戴恢复。技能与战斗状态仍由各角色管理。
const JobAppearance := preload("res://main/player/JobAppearance.gd")
var _job_effects: JobAppearance
var _personal_equipment: Dictionary = {}
var _stage_preset: String = ""
## 仅保留最近三套的已解码纹理，随玩家释放。不缓存手动换上的散件和武器。
var _outfit_cache: Dictionary = {}
var awakening_stage: int:
	get:
		if not JobAppearance.supports(_char_name, growtype_index):
			return 0
		var saved: Variant = _skill_loadout.awakening_stages.get(str(growtype_index), 0)
		return clampi(int(saved), 0, 2) if saved is int or saved is float else 0

func _rebuild_equip_nodes() -> void:
	_select_job_layers()
	super._rebuild_equip_nodes()
	_refresh_job_effects()

func _resolve_equipment_ids() -> void:
	super._resolve_equipment_ids()
	# 首次进入场景时，快捷栏存档的职业和觉醒阶段已就绪。手动换预设不再走自动套装。
	if _personal_equipment.is_empty() and not Engine.is_editor_hint() and _use_equip:
		_personal_equipment = _equipment_config.duplicate()
		_select_job_outfit()
	_select_job_layers()

func _select_job_outfit() -> void:
	_stage_preset = ""
	if JobAppearance.supports(_char_name, growtype_index):
		# 普通转职穿各角色的初始套装，觉醒名直接对应角色 JSON 中的整套预设。
		var preset: String = get_job_display_name() if awakening_stage > 0 else JobAppearance.BASE_PRESET[_char_name]
		var outfit := _resolve_equipment_preset(preset)
		if not outfit.is_empty():
			_stage_preset = preset
			_equipment_config = outfit
			return
	# 回到未转职时恢复个人穿戴，不更换途中选择的武器。
	var weapon: Variant = _equipment_config.get("weapon")
	_equipment_config = _personal_equipment.duplicate()
	_equipment_config.erase("weapon")
	if weapon is Dictionary:
		_equipment_config.weapon = weapon

func _equipment_for_save() -> Dictionary:
	# 只换武器时不要把自动套装写成个人穿戴。主动选择其他时装时仍保存整套。
	var preset: Dictionary = config.get("_presets", {}).get(_stage_preset, {})
	for part: String in EQUIP_RENDER_ORDER:
		if part in ["growtype", "weapon"]:
			continue
		if preset.is_empty() or str(_equipment_config.get(part, {}).get("id", "")) != str(preset.get(part, "")):
			_personal_equipment = _equipment_config.duplicate()
			_stage_preset = ""
			break
	var saved := _personal_equipment.duplicate()
	saved.erase("weapon")
	if _equipment_config.has("weapon"):
		saved.weapon = _equipment_config.weapon
	return saved

func _select_job_layers() -> void:
	if Engine.is_editor_hint() or not _use_equip:
		return
	# 转职槽由角色驱动，旧预设中残留的 growtype 不能覆盖当前职业。
	_equipment_config.erase("growtype")
	if not JobAppearance.supports(_char_name, growtype_index) or _equipment_config.get("skin", {}).get("id", "body") != "body":
		return
	_equipment_config["growtype"] = JobAppearance.compose(_char_name, _get_equip_db().get("growtype", {}), growtype_index, awakening_stage)

func _refresh_job_effects() -> void:
	if Engine.is_editor_hint() or not has_node("Equipment"):
		return
	var effects: Dictionary = _equipment_config.get("growtype", {}).get("effects", {})
	if not is_instance_valid(_job_effects):
		if effects.is_empty():
			return
		_job_effects = JobAppearance.new()
		_job_effects.name = "JobEffects"
		$Equipment.add_child(_job_effects)
	_job_effects.refresh(self, effects)

func append_job_preview_layers(layers: Array[Dictionary]) -> void:
	if is_instance_valid(_job_effects):
		_job_effects.append_preview_layers(layers)

func _refresh_job_appearance() -> void:
	if not _use_equip or not is_instance_valid(animated_sprite):
		return
	# 切换时可能仍在分帧加载其他部位。作废旧协程，避免旧职业的纹理回写。
	var loading := _equip_loading
	if loading:
		_equip_load_generation += 1
		_equip_loading = false
	var previous := _equipment_config
	_select_job_outfit()
	_select_job_layers()
	var cache_key := "%d/%s" % [growtype_index, _stage_preset]
	var cached: Dictionary = _outfit_cache.get(cache_key, {})
	# 仅重载变化的部位，不重播攻击帧事件或打断狂暴双刀。
	super._rebuild_equip_nodes()
	for part: String in EQUIP_RENDER_ORDER:
		var item: Dictionary = _equipment_config.get(part, {})
		if not loading and previous.get(part, {}) == item:
			continue
		_equip_layer_coords.erase(part)
		_equip_layer_textures.erase(part)
		if part == "skin":
			_load_equip_skin()
		elif cached.has(part):
			_equip_layer_coords[part] = cached[part].coords.duplicate()
			_equip_layer_textures[part] = cached[part].textures.duplicate()
		else:
			for id: String in item.get("layers", {}):
				_load_equip_layer(part, id, item.layers[id], item)
	if not _stage_preset.is_empty():
		for part: String in _equip_layer_coords:
			if part not in ["skin", "weapon"] and _equip_layer_textures.has(part):
				cached[part] = {"coords": _equip_layer_coords[part].duplicate(),
					"textures": _equip_layer_textures[part].duplicate()}
		_outfit_cache.erase(cache_key)
		_outfit_cache[cache_key] = cached
		if _outfit_cache.size() > 3:
			_outfit_cache.erase(_outfit_cache.keys()[0])
	_sync_equipment_frame()
	_refresh_job_effects()
	if is_instance_valid(_equip_ui):
		_equip_ui.refresh()

func set_awakening_stage(stage: int) -> void:
	if not JobAppearance.supports(_char_name, growtype_index) or stage < 0 or stage > 2 or stage == awakening_stage:
		return
	_skill_loadout.set_awakening_stage(stage)
	_refresh_job_appearance()
	_refresh_name_tag()

func cycle_awakening() -> void:
	set_awakening_stage((awakening_stage + 1) % 3)

func _unhandled_key_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not JobAppearance.supports(_char_name, growtype_index):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F6:
		cycle_awakening()
		get_viewport().set_input_as_handled()

func get_job_display_name() -> String:
	var jobs: Array = _chr_attributes.get("growtypes", [])
	if awakening_stage > 0 and growtype_index < jobs.size():
		var titles: Array = jobs[growtype_index].get("awakening_names", [])
		if titles.size() >= awakening_stage:
			return str(titles[awakening_stage - 1])
	var names: Array = _get_growtype_names()
	return str(names[growtype_index]) if growtype_index < names.size() else character_id

func _refresh_name_tag() -> void:
	var tag := get_node_or_null("NameTag") as Label
	if tag != null:
		tag.text = get_job_display_name()
	if is_instance_valid(_userinfo_ui):
		_userinfo_ui.refresh()


func _setup() -> void:
	super._setup()
	if not Engine.is_editor_hint():
		_refresh_job_effects()
		if _char_name in ["GhostKnight_female", "Gunner_female"]:
			animated_sprite.animation_looped.connect(_on_job_idle_loop)

func set_growtype(idx: int) -> void:
	var previous := growtype_index
	super.set_growtype(idx)
	if previous != growtype_index:
		_refresh_job_appearance()
		_refresh_name_tag()

## 仅在站立状态交替播放原始 Stay 和 Rest，输入或受击照常随时切走。
## 休闲动作的进入间隔是工程选择，动作内各帧仍由角色时钟控制。
func _on_job_idle_loop() -> void:
	if current_state != State.Stay or not animated_sprite.sprite_frames.has_animation("Rest"):
		return
	if animated_sprite.animation == &"Rest":
		animated_sprite.play(&"Stay")
	elif animated_sprite.animation == &"Stay" and growtype_index > 0:
		animated_sprite.play(&"Rest")
	else:
		return
	_body_clock.restart(animated_sprite)
	_sync_equipment_frame()
