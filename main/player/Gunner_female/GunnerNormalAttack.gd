extends RefCounted
## 86 CNGunner STATE8 地面普攻。源ANI的10000ms是控制hold，不是素材时长。
## 只控制地面；空射由GunnerAirAttack复用普通弹/枪表，早按X保留项目单次预输入。
const Speed := preload("res://common/DnfSpeed.gd")
const Visual := preload("res://main/player/Gunner_female/GunnerShotVisual.gd")
var projectile_assets: Dictionary = {}
var player: BasePlayerCharacter
var config: Dictionary
var gun: Dictionary = {}
var active: bool = false
var phase: int = 0
var shots: int = 0
var age_ms: float = 0.0
var frame_ms: float = 0.0
var pre_ms: int = 0
var input_ms: int = 0
var expiry_ms: int = 0
var fired: bool = false
var queued: bool = false
var audio_age_ms: float = 0.0
var pending_audio: Array[Dictionary] = []

func _init(owner: BasePlayerCharacter) -> void:
	player = owner
	config = ConfigStore.read_dict("res://main/player/Gunner_female/Gunner_female.json").get("native_normal_attack", {})
	for weapon: String in config.get("projectiles", {}):
		for aim: String in config.projectiles[weapon]:
			var definition: Dictionary = config.projectiles[weapon][aim]
			projectile_assets[weapon + "/" + aim] = {"bullet":Visual.prepare(definition.tracks[0].frames), "flash":Visual.prepare(definition.flash_tracks[0].frames)}
	player._get_audio_map()
	var ids: Array = ["GUN_GRAB", "BOWGUN_GRAB", "R_FG_FINALSHOT"]
	for events: Array in config.get("audio_groups", {}).values():
		for event: Dictionary in events:
			ids.append(event.id)
	for id: String in ids:
		for event: Dictionary in player._animation_audio_events.get(id, []):
			if not bool(event.get("silent", false)):
				DnfRuntimeAssets.packed_sound_stream(str(event.npk), str(event.file), player._char_name)

func max_hits() -> int:
	var row: Dictionary = config.get("defaults", {}).get(player._get_weapon_type(), {})
	# First shot is always normal; the next input selects final when shots >= limit-1.
	return maxi(2, int(row.get("integer", [2])[0]))

func begin() -> void:
	gun = config.get("defaults", {}).get(player._get_weapon_type(), {}).duplicate(true)
	active = not gun.is_empty()
	phase = 0
	shots = 0
	queued = false
	player._shell_count = 0

func stop(clear_audio: bool = false) -> void:
	active = false
	queued = false
	if clear_audio:
		pending_audio.clear()

static func f32(value: float) -> float:
	return PackedFloat32Array([value])[0]

func rates() -> Dictionary:
	var values: Array = gun.integer
	var raw: float = player.get_speed_raw("attack speed")
	var attack_rate: float = f32(f32(raw) * f32(0.001))
	var draw: int = maxi(1, int(f32(f32(float(values[9]) * attack_rate) * float(config.coefficients["at gun draw speed rate"]))))
	var reload: int = maxi(1, int(f32(float(values[5]) * attack_rate)))
	var delay_rate: float = f32(f32(1000.0 / raw) * float(config.coefficients["at gun shoot delay rate"]))
	return {"draw": draw, "reload": reload, "pre": int(f32(float(values[3]) * delay_rate)), "post": int(f32(float(values[4]) * delay_rate))}

func play() -> void:
	age_ms = 0.0
	frame_ms = 0.0
	fired = false
	var rate: Dictionary = rates()
	var animation: String
	var speed: float = 1.0
	match phase:
		0, 2:
			animation = "Attack1" if phase == 0 else "Attack2"
			speed = float(rate.draw) / 1000.0
		1, 3:
			var down: bool = Input.is_action_pressed("down") or player._get_move_dir().y > 0.0
			animation = ("attack1shoot" if phase == 1 else "attack2shoot") + ("down" if down else "up")
			shots += 1
			player._attack_hit = shots
			player.combo_step = shots
			pre_ms = int(rate.pre)
			input_ms = pre_ms + int(rate.post)
			expiry_ms = input_ms + (maxi(250000 / int(rate.reload), 125) if phase == 1 else 100000 / int(rate.reload))
			# c21b50..c21bd9仅首发或末发握枪，中间连射不重复。
			if shots == 1 or phase == 3:
				player._emit_skill_audio_id("BOWGUN_GRAB" if int(gun.sub_type) == 4 else "GUN_GRAB")
		4:
			animation = "normal_reload"
			speed = float(rate.reload) / 1000.0
			player._emit_skill_audio_id("R_FG_FINALSHOT")
	var sprite: AnimatedSprite2D = player.animated_sprite
	sprite.play(animation)
	sprite.set_frame_and_progress(0, 0.0)
	player._body_clock.restart(sprite)
	player._set_anim_speed(speed)
	player._on_animated_frame_changed()
	player.combo_timer = 0.0

func queue() -> void:
	if phase in [0, 1] and shots < max_hits():
		queued = true
		player.combo_step = mini(shots + 1, max_hits())
		transition()

func enter(next_phase: int) -> void:
	phase = next_phase
	var states: Array = [player.State.Attack1, player.State.attack1shootdown,
		player.State.Attack2, player.State.attack2shootdown, player.State.attack2shootdown]
	player._change_state(states[phase])

func transition() -> bool:
	var sprite: AnimatedSprite2D = player.animated_sprite
	var count: int = sprite.sprite_frames.get_frame_count(sprite.animation)
	if phase in [0, 2] and sprite.frame == count - 1:
		enter(phase + 1)
		return true
	if phase in [1, 3]:
		if not fired and age_ms + 0.000001 >= pre_ms:
			fired = true
			frame_ms = 0.0
			sprite.set_frame_and_progress(1, 0.0)
			play_group(str(gun.string[3 if phase == 1 else 4]))
			player._fire_normal_shot(phase == 3)
		if phase == 1 and queued and age_ms + 0.000001 >= input_ms:
			queued = false
			enter(2 if shots >= int(gun.integer[0]) - 1 else 1)
			return true
		if age_ms + 0.000001 >= expiry_ms:
			if phase == 3:
				enter(4)
			else:
				finish()
			return true
	return false

func finish() -> void:
	stop()
	player.combo_step = 0
	player._attack_hit = 0
	player._change_state(player.State.Stay)

func play_group(id: String) -> void:
	for event: Dictionary in config.audio_groups.get(id, []):
		pending_audio.append({"at": audio_age_ms + float(event.delay_ms), "id": event.id})
	advance_audio(0.0)

func advance_audio(seconds: float) -> void:
	audio_age_ms += seconds * 1000.0
	for i in range(pending_audio.size() - 1, -1, -1):
		if audio_age_ms + 0.000001 >= float(pending_audio[i].at):
			player._emit_skill_audio_id(str(pending_audio[i].id))
			pending_audio.remove_at(i)

func advance(seconds: float) -> void:
	if player._hitstop_scale() == 0.0:
		return
	var left: float = seconds * 1000.0
	var steps: int = 0
	while active and left > 0.000001 and steps < 512:
		steps += 1
		if transition():
			continue
		var sprite: AnimatedSprite2D = player.animated_sprite
		var delays: Array = player._anim_clips_data[str(sprite.animation)].delay
		var hold: bool = phase in [1, 3] and sprite.frame in [0, delays.size() - 1]
		var duration: float = float(delays[sprite.frame]) if phase in [1, 3] else float(Speed.animation_frame_ms(int(delays[sprite.frame]), sprite.speed_scale))
		var boundary: float = left
		if not hold:
			boundary = minf(boundary, duration - frame_ms)
		if phase in [1, 3]:
			boundary = minf(boundary, float(expiry_ms) - age_ms)
			if not fired:
				boundary = minf(boundary, float(pre_ms) - age_ms)
			if phase == 1 and queued:
				boundary = minf(boundary, float(input_ms) - age_ms)
		var step: float = maxf(0.0, boundary)
		age_ms += step
		frame_ms += step
		left -= step
		advance_audio(step * 0.001)
		if not hold:
			if frame_ms + 0.000001 >= duration:
				frame_ms = 0.0
				if sprite.frame + 1 < delays.size():
					sprite.set_frame_and_progress(sprite.frame + 1, 0.0)
				elif phase == 4:
					finish()
			else:
				sprite.set_frame_and_progress(sprite.frame, frame_ms / duration)
		transition()
	if left > 0.000001:
		advance_audio(left * 0.001)
