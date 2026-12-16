extends RefCounted
## 恶即斩。按 SKL 的蓄力档位和追加上限控制连斩，派发仍由女鬼剑的共用对象队列负责。
const ID := "skill/atswordman/devilslash.skl"
const DASH := "devilslashdash"
const MULTI := "devilslashmultiattack"
const FINISH := "devilslash3degree"

var player: BasePlayerCharacter
var definition: Dictionary
var spawn: Callable
var stage := ""
var element := "nothing"
var action := ""
var dash_origin := 0.0
var dash_stopped := false
var charge_ms := 0.0
var count := 0
var limit := 0
var maximum := 0
var released := false

func _init(actor: BasePlayerCharacter, data: Dictionary, create: Callable) -> void:
	player = actor
	definition = data
	spawn = create

func begin(anim: String, selected: String) -> void:
	stage = anim.trim_suffix("_magic")
	element = selected if anim.ends_with("_magic") else "nothing"
	if stage == "devilslashcharge1":
		count = 0
		charge_ms = 0.0
		released = false
		action = "skill_z"
		var hotbar := player.get_hotbar()
		for key: String in hotbar:
			if hotbar[key] == ID and Input.is_action_pressed(key):
				action = key
				break
		_set_level(0)
	elif stage == DASH:
		dash_origin = player.global_position.x
		dash_stopped = false
	elif stage == MULTI:
		if count == 0:
			_dash(1.0)
			# 原脚本 136/1 在进入连斩时只发一次 24383，对象独立走完六个攻击窗。
			# 追加挥刀只延续身体和刀光，不能重发伤害对象。
			spawn.call(definition.objects[anim][0])
			for sound: String in definition.slash_voice:
				player._emit_skill_audio_id(sound)
		_cut(0)

func _set_level(index: int) -> void:
	var values: Array = definition.static_data
	limit = int(values[4 + 2 * index])
	maximum = int(values[5 + 2 * index])

## 工程映射：三帧等长的冲刺按身体进度积分，反向制动后不补走余程。
func sync_dash() -> void:
	var sprite := player.animated_sprite
	_dash((float(sprite.frame) + sprite.frame_progress) / float(sprite.sprite_frames.get_frame_count(sprite.animation)))

func _dash(progress: float) -> void:
	var facing := player._facing_sign()
	if Input.is_action_pressed("left" if facing > 0.0 else "right"):
		dash_stopped = true
	if dash_stopped:
		return
	var data: Dictionary = definition.dash
	var sec := float(data.duration_ms) * 0.001 * progress
	var target := dash_origin + facing * sec * (float(data.velocity) + 0.5 * sec * float(data.acceleration))
	player.playable.move_native_horizontal(facing, (target - player.global_position.x) * facing)

func advance(delta: float) -> void:
	if not stage.begins_with("devilslashcharge") or not player._body_can_advance():
		return
	var values: Array = definition.static_data
	var held := not released and Input.is_action_pressed(action)
	if held:
		charge_ms += 1000.0 * delta
		_set_level(2 if charge_ms >= float(values[2]) else (1 if charge_ms >= float(values[1]) else 0))
	# 工程映射：第一个阈值切至第二具蓄力姿势，松手或满蓄进入冲刺。
	if not held or charge_ms >= float(values[2]):
		if stage == "devilslashcharge1" and player._skill_anim_queue.size() > 1:
			player._skill_anim_queue.remove_at(1)
			player._skill_anim_total -= 1
		player._on_anim_finished(player.State.SkillActive)
	elif stage == "devilslashcharge1" and charge_ms >= float(values[0]):
		player._on_anim_finished(player.State.SkillActive)

func frame_changed() -> void:
	var anim := str(player.animated_sprite.animation)
	var frame := player.animated_sprite.frame
	if frame == 0 or anim.trim_suffix("_magic") != stage:
		return
	if stage == MULTI and frame % 2 == 0:
		if count >= limit:
			player._on_anim_finished(player.State.SkillActive)
		else:
			_cut(frame)
	elif stage == FINISH:
		var last: Dictionary = definition.objects[anim][0]
		if frame == int(last.trigger_frame):
			spawn.call(last)

func _cut(frame: int) -> void:
	var spec := {"trigger_frame":frame, "start_ms":0, "frames":[], "tracks":[]}
	var duration := 0.0
	for source: Dictionary in definition.slash_tracks[element]:
		if int(source.binding.frame) != frame:
			continue
		var track := source.duplicate()
		track.start_ms = 0
		spec.tracks.append(track)
		var length := 0.0
		for sample: Dictionary in track.frames:
			length += float(sample.delay)
		duration = maxf(duration, length)
	spec.life_ms = duration
	for sound: String in definition.swing:
		player._emit_skill_audio_id(sound)
	if duration > 0.0:
		spawn.call(spec)
	count += 1
	# 按攻击追加，按挥刀采样使 30/60/144 FPS 下的次数上限一致。
	if Input.is_action_pressed("attack"):
		limit = mini(maximum, limit + 1)

func repeat_stage() -> bool:
	return stage == MULTI and count < limit

func finish() -> void:
	stage = ""
	action = ""
