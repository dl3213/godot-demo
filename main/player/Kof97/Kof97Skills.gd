extends Node
## 招式、动作片段和前置关系来自角色配置。四方向 + Z 是本项目的指令映射。
const Assets := preload("res://main/player/Kof97/Kof97Assets.gd")
const Effect := preload("res://main/player/Kof97/Kof97Effect.gd")
const SuperGlow := preload("res://main/player/Kof97/Kof97SuperGlow.gdshader")

## 工程映射：按连段和招式类型选用本地 KOF97 通用打击音，编号来自 audio_index.by_id。
const LIGHT_HIT := 96
const MEDIUM_HIT := 97
const HEAVY_HIT := 98
const SPECIAL_HIT := 99
const SUPER_HIT := 104
const IMPACT_SOUNDS := [LIGHT_HIT, MEDIUM_HIT, HEAVY_HIT, SPECIAL_HIT, SUPER_HIT]
## 投技落点还会直接引用 1a17 和 1a21，保留原声，按帧和对象表预载。
const BURST_SOUNDS := [HEAVY_HIT, SPECIAL_HIT, 107, 117]

var entries: Array = []
var by_id: Dictionary[int, Dictionary] = {}
var next_ids: Dictionary = {}
var attack_ids: Array[int] = []
var command_facing: int = 0
var pressed_action: String = ""
var missing: Array[String] = []
var _assets: Assets
var _input := DnfSkillInput.new()
var _commands: Dictionary = {}
var _window: float
var _remaining: float = 0.0
var _streams: Dictionary[int, AudioStream] = {}
var _effects: Dictionary[int, Texture2D] = {}
var _effect_acts: Dictionary[int, Dictionary] = {}
var _shared := Assets.new()
var _glow_material := ShaderMaterial.new()
var _throws := Assets.new()
var _impact := Assets.new()
var _roster := Assets.new()
var _variant_effects: Assets
var _extra_layers: Dictionary[int, Array] = {}
var _object_sounds: Dictionary[int, Array] = {}
var _shake: Dictionary = {}
@onready var _bus: Node = get_tree().root.get_node("EventBus")


## 一个招式可有不同前置对应的起手、打击和收招片段。预检与加载共用清单。
static func clip_ids(rows: Array) -> Array:
	var ids: Array = []
	for entry: Dictionary in rows:
		ids.append(int(entry.act))
		if entry.has("flight") and entry.flight.has("impact"):
			ids.append(int(entry.flight.impact))
		for layers: Array in entry.get("layers", {}).values():
			for layer: Array in layers:
				if int(layer[1]) not in ids:
					ids.append(int(layer[1]))
		if entry.has("recovery"):
			ids.append(int(entry.recovery))
		for sequence: Array in entry.get("clips", {}).values():
			for number: Variant in sequence:
				if not ids.has(int(number)):
					ids.append(int(number))
	return ids


static func command_text(entry: Dictionary, right: bool = true) -> String:
	if entry.has("auto"):
		return str(entry.auto) + "（自动）"
	if entry.action == "skill_space":
		return "空格"
	if entry.get("fixed", false):
		var key := InputMap.action_get_events(entry.action)[0].as_text().get_slice(" ", 0)
		return ("近身 " if entry.has("grab") else ("空中 " if entry.get("air", false) else "地面 ")) + key
	var symbols := {"D": "↓", "U": "↑", "R": "→" if right else "←", "L": "←" if right else "→"}
	var result: PackedStringArray = []
	for direction: String in entry.dirs:
		result.append(symbols[direction])
	return " ".join(result) + " + Z"


func configure(assets: Assets, skills: Array, window: float) -> String:
	_assets = assets
	_glow_material.shader = SuperGlow
	_shared.directory = Assets.ROOT + "_shared/effects/super/"
	_shared.acts = ConfigStore.read_dict_optional(_shared.directory + "manifest.json").get("acts", {})
	_throws.directory = Assets.ROOT + "_shared/effects/throws/"
	_throws.acts = ConfigStore.read_dict_optional(_throws.directory + "manifest.json").get("acts", {})
	_impact.directory = Assets.ROOT + "_shared/effects/impact/"
	_impact.acts = ConfigStore.read_dict_optional(_impact.directory + "manifest.json").get("acts", {})
	_roster.directory = Assets.ROOT + "_shared/effects/roster/"
	_roster.acts = ConfigStore.read_dict_optional(_roster.directory + "manifest.json").get("acts", {})
	entries = skills
	_window = window
	if entries.is_empty() or window <= 0.0:
		return "缺少训练场招式或指令窗口"
	for sid: int in IMPACT_SOUNDS:
		_prepare_indexed_sound(sid)
	for entry: Dictionary in entries:
		var id := int(entry.act)
		if by_id.has(id) or (not entry.has("auto") and not InputMap.has_action(entry.action)):
			return "招式配置无效  " + str(entry.name)
		by_id[id] = entry
		for strike: Variant in entry.get("strikes", [id]):
			attack_ids.append(int(strike))
		for ids: Array in entry.get("sounds", {}).values():
			for value: Variant in ids:
				_prepare_indexed_sound(int(value))
	for entry: Dictionary in entries:
		var id := int(entry.act)
		if entry.has("auto"):
			continue
		if entry.has("counter"):
			for branch: String in ["high", "low"]:
				if not by_id.get(int(entry.counter[branch]), {}).has("auto"):
					return "反击分支配置无效 " + str(entry.name)
		var fixed := bool(entry.get("fixed", false))
		if fixed and InputMap.action_get_events(entry.action).is_empty():
			return "固定招式缺少按键 " + str(entry.name)
		if entry.get("air", false) and not entry.has("recovery"):
			return "空中招式缺少落地动作 " + str(entry.name)
		var grab_spec: Dictionary = entry.get("grab", {})
		if grab_spec.has("anchors"):
			var last := int(grab_spec.get("burst_frame", -1))
			var frame_count := int(assets.acts.get(str(id), {}).get("frames", 0))
			if int(grab_spec.get("burst_act", -1)) != id or last < 0 or last >= frame_count or grab_spec.anchors.size() != last + 1:
				return "投技落点帧或锚点数量无效 " + str(entry.name)
			if grab_spec.has("windup"):
				var windup_id := str(int(entry.clips["-1"][0]))
				if grab_spec.windup.size() != int(assets.acts.get(windup_id, {}).get("frames", 0)):
					return "投技起手锚点数量无效 " + str(entry.name)
			for anchor: Array in grab_spec.anchors + grab_spec.get("windup", []):
				if anchor.size() != 2:
					return "投技锚点坐标无效 " + str(entry.name)
		if not fixed and entry.action != "skill_space" and entry.get("dirs", []).is_empty():
			return "缺少招式指令 " + str(entry.name)
		var seq := "Space" if entry.action == "skill_space" else ",".join(entry.get("dirs", [])) + ",Z"
		var mirror := seq.replace("R", "_").replace("L", "R").replace("_", "L")
		var sources: Array = [-1] if entry.after.is_empty() else entry.after
		for source: Variant in sources:
			var parent_id := int(source)
			if parent_id != -1 and not by_id.has(parent_id):
				return "前置招式不存在 " + str(entry.name)
			if not next_ids.has(parent_id):
				next_ids[parent_id] = []
				_commands[parent_id] = {}
			next_ids[parent_id].append(id)
			if not fixed:
				_commands[parent_id][seq] = str(id)
			# 方向指令可能以向后结束。记录匹配的是正向还是镜像，避免琴月阳反向冲刺。
			if seq != mirror:
				_commands[parent_id][mirror] = str(-id)
			var sequence: Array = entry.get("clips", {}).get(str(parent_id), [id])
			if sequence.is_empty():
				return "招式缺少动作 " + str(entry.name)
			if not entry.has("strikes") and not attack_ids.has(int(sequence.back())):
				attack_ids.append(int(sequence.back()))
	for id: int in clip_ids(entries):
		if not assets.acts.has(str(id)):
			return "缺少招式片段 ACT %d" % id
		for frame: Dictionary in assets.acts[str(id)].frame_list:
			for sound: Dictionary in assets.frame_sounds(frame):
				_prepare_sound(int(sound.id), str(sound.path))
			for cmd: Dictionary in frame.commands:
				if cmd.kind == "spawn":
					_prepare_effect(cmd)
	return ""


func _prepare_indexed_sound(sid: int) -> void:
	var file := str(_assets.sounds.get(str(sid), {}).get("file", ""))
	_prepare_sound(sid, Assets.ROOT + "_shared/audio/" + file if not file.is_empty() else "")


func _prepare_sound(sid: int, path: String) -> void:
	if _streams.has(sid):
		return
	_streams[sid] = load(path) as AudioStream if not path.is_empty() and ResourceLoader.exists(path, "AudioStream") else null
	if _streams[sid] == null:
		_missing("缺少招式声音 %d" % sid)


func _missing(message: String) -> void:
	missing.append(message)
	push_warning(message)


func load_icon(entry: Dictionary) -> Texture2D:
	var path := str(entry.get("icon", ""))
	if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
		var texture := load(path) as Texture2D
		if texture != null:
			return texture
	_missing("缺少技能图标 %s %s" % [entry.name, path])
	return null


func _prepare_effect(cmd: Dictionary) -> void:
	var id := int(cmd.object)
	if _effects.has(id):
		return
	var spec: Dictionary = _assets.catalog.get("objects", {}).get(str(id), {})
	if spec.get("kind") == "shake":
		_shake[id] = spec
		return
	if spec.get("kind") == "register_write":
		return
	var branches: Array = spec.get("branches", [])
	# 工程分支：投技取普通命中和 66BA 非负条件，音效选择器取第一组。
	var condition := "always"
	match id:
		4, 5, 51, 88, 189, 190: condition = "s8(A5+0x66BA) >= 0"
		48, 49: condition = "parent[0xE0].bit4 == 0"
		44: condition = "0x0117D6 selector = 0"
		56, 57, 62, 78: condition = "parent[0x31].bit0 == 0"
	for branch: Dictionary in branches:
		if branch.when != condition:
			continue
		if branch.targets.size() == 1 and cmd.get("target_set") != null:
			var target: Dictionary = branch.targets[0]
			if int(target.set_id) != int(cmd.target_set) or int(target.act) != int(cmd.act):
				_missing("对象 %d 的动作与集合不匹配" % id)
				return
		if id in [56, 57, 62, 78]:
			# 中心闪光图集相同，两个朝向的声音分别预载。
			if branches.size() != 2 or branches[0].targets != branches[1].targets:
				break
			for side: Dictionary in branches:
				_prepare_object_sounds(side.sounds)
		else:
			_object_sounds[id] = branch.sounds
			_prepare_object_sounds(branch.sounds)
		if spec.get("kind") == "sound":
			return
		var layers: Array = []
		for target: Dictionary in branch.targets:
			var number := int(target.act)
			var source := _effect_source(int(target.set_id), number)
			var texture := source.sheet(number) if source != null else null
			if texture == null:
				_missing("对象 %d 缺图集 %02d/%03d" % [id, int(target.set_id), number])
				return
			layers.append({"act": source.acts[str(number)], "texture": texture})
		if layers.is_empty():
			break
		var first: Dictionary = layers.pop_front()
		_effects[id] = first.texture
		_effect_acts[id] = first.act
		_extra_layers[id] = layers
		return
	_missing("未加载招式对象 %d" % id)


func _prepare_object_sounds(sounds: Array) -> void:
	for sound: Dictionary in sounds:
		_prepare_sound(int(sound.sound_id), Assets.ROOT + str(sound.file))


func _effect_source(set_id: int, number: int) -> Assets:
	if set_id == _assets.set_id:
		return _assets
	if set_id == 32:
		for group: Assets in [_shared, _throws, _impact, _roster]:
			if group.acts.has(str(number)):
				return group
	# 暴走版的部分对象明确指向普通集合，只接受对象表中记载的目标。
	if set_id == {28: 27, 29: 9}.get(_assets.set_id, -1):
		if _variant_effects == null:
			_variant_effects = Assets.new()
		if _variant_effects.set_id == set_id or _variant_effects.select_set(set_id):
			return _variant_effects
	return null


func reset() -> void:
	clear_input()
	for effect: Node in get_children():
		effect.set_physics_process(false)
		effect.hide()
		effect.queue_free()


func poll(delta: float, direction: Vector2, parent_id: int, direct_keys: bool = true, airborne: bool = false) -> int:
	command_facing = 0
	pressed_action = ""
	for id: int in next_ids.get(parent_id, []):
		if bool(by_id[id].get("air", false)) != airborne:
			continue
		var action := str(by_id[id].action)
		if not direct_keys and not action.begins_with("kof_"):
			continue
		if action != "skill_space" and Input.is_action_just_pressed(action):
			pressed_action = action
			clear_input()
			return id
	if airborne or not BasePlayerCharacter.is_skill_command_enabled():
		clear_input()
		return -1
	if Input.is_action_just_pressed("skill_space"):
		clear_input()
		return int(_commands.get(parent_id, {}).get("Space", -1))
	_remaining -= delta
	if _remaining <= 0.0:
		_input.clear()
	if direction != Vector2.ZERO:
		_remaining = _window
	var finish := Input.is_action_just_pressed("skill_z")
	_input.feed(direction, finish, false, false, false)
	if not finish:
		return -1
	var key := _input.match_skill(_input.get_dir_buffer(), "Z", _commands.get(parent_id, {}))
	clear_input()
	if key.is_empty():
		return -1
	var id := absi(int(key))
	pressed_action = "skill_z"
	var dirs: Array = by_id[id].dirs
	if "L" in dirs or "R" in dirs:
		command_facing = signi(int(key))
	return id


func repeat_pressed(id: int, direct_keys: bool) -> bool:
	return (direct_keys and Input.is_action_just_pressed(by_id[id].action)) or (
		BasePlayerCharacter.is_skill_command_enabled() and Input.is_action_just_pressed("skill_z"))


func clear_input() -> void:
	_input.clear()
	_remaining = 0.0


## P-ROM 招式函数的声音按对应动作入口派发，独立于帧内声音。
func emit_clip(skill_id: int, clip: int) -> void:
	for value: Variant in by_id[skill_id].get("sounds", {}).get(str(clip), []):
		_play_sound(int(value))


func impact_id(state: String, step: int, skill: int) -> int:
	if state == "attack":
		if step >= 3:
			return HEAVY_HIT
		return MEDIUM_HIT if step == 2 else LIGHT_HIT
	if state == "air_attack":
		return MEDIUM_HIT
	var entry: Dictionary = by_id.get(skill, {})
	if entry.has("power_cost"):
		return SUPER_HIT
	return HEAVY_HIT if entry.get("fixed", false) else SPECIAL_HIT


## 投技落点的原生打击声交给实际伤害回调，避免和通用分档或帧事件重复播放。
func burst_impact_id(frame: Dictionary, skill: int) -> int:
	for cmd: Dictionary in frame.commands:
		if cmd.kind == "spawn":
			for sound: Dictionary in _object_sounds.get(int(cmd.object), []):
				if int(sound.sound_id) in BURST_SOUNDS:
					return int(sound.sound_id)
	for sound: Dictionary in _assets.frame_sounds(frame):
		if int(sound.id) in BURST_SOUNDS:
			return int(sound.id)
	return impact_id("skill", 0, skill)


func play_impact(sid: int) -> void:
	# 超杀爆音尾音较长，连续命中时为人物语音和原有特效留出余量。
	_play_sound(sid, -10.0 if sid == SUPER_HIT else -6.0)


func emit_frame(frame: Dictionary, origin: Transform2D, burst_sound: int = -1) -> void:
	for cmd: Dictionary in frame.commands:
		if cmd.kind != "spawn":
			continue
		var id := int(cmd.object)
		if _shake.has(id):
			# 项目适配：只震动本次生成的爆焰，避免改写全局城镇相机。
			for child: Node in get_children():
				if child is Effect and child.clock.index == 0:
					child.shake(_shake[id])
		for sound: Dictionary in _object_sounds.get(id, []):
			if int(sound.sound_id) != burst_sound:
				_play_sound(int(sound.sound_id))
		if not _effects.has(id):
			continue
		var effect := Effect.new()
		# 只对公共聚光对象使用加法混合，中心闪光和角色自己的图层仍按原透明度绘制。
		if id == 60:
			effect.material = _glow_material
		add_child(effect)
		var pose := origin.translated_local(Vector2(cmd.x, cmd.y))
		effect.start(_effect_acts[id], _effects[id], pose)
		for layer: Dictionary in _extra_layers.get(id, []):
			var extra := Effect.new()
			add_child(extra)
			extra.start(layer.act, layer.texture, pose)
		if id in [56, 57, 62, 78]:
			var branches: Array = _assets.catalog.objects[str(id)].branches
			# 角色图集原向左，镜像时使用 bit0=1 的声音组。
			for sound: Dictionary in branches[1 if origin.x.x < 0 else 0].sounds:
				_play_sound(int(sound.sound_id))
	for sound: Dictionary in _assets.frame_sounds(frame):
		if int(sound.id) != burst_sound:
			_play_sound(int(sound.id))


func _play_sound(id: int, volume_db: float = 0.0) -> void:
	var stream: AudioStream = _streams.get(id)
	if stream == null:
		return
	var category := str(_assets.sounds[str(id)].category)
	var channel := &"voice_play_stream" if category.begins_with("voice") else &"sfx_play_stream"
	_bus.emit_signal(channel, stream, volume_db, 0.0)
