extends RefCounted
## 血之狂暴、鬼影步四击与暗天波动眼三击共用接段、取消与声音路由。各组动画与攻击数据独立。
## 原 CHR 索引57..60与188..209身体指纹见 native_frenzy_normal.json；不改普通三刀数据。
const DATA_PATH := "res://main/player/GhostKnight_male/native_frenzy_normal.json"
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const SKILL_KEY := "skill/swordman/frenzy.skl"

var player: BasePlayerCharacter
var data: Dictionary
var eye_stages: Array[Dictionary] = []
var spirit_stages: Array[Dictionary] = []
var dash_strike := false
var renderer: Node2D
var _last_audio_frame: String = ""
var _rebind_after_equipment: bool = false

func _init(owner_player: BasePlayerCharacter) -> void:
	player = owner_player
	data = ConfigStore.read_dict(DATA_PATH)

func set_spirit_stages(source: Dictionary) -> void:
	for entry: Dictionary in source.get("ghost", {}).get("stages", []):
		var stage := entry.duplicate()
		stage.tracks = source.animations[entry.animation]
		spirit_stages.append(stage)

func set_eye_stages(source: Dictionary) -> void:
	for entry: Dictionary in source.eye.stages:
		var stage := entry.duplicate()
		stage.tracks = source.animations[entry.animation]
		eye_stages.append(stage)
		var clip: Dictionary = player._anim_clips_data[stage.animation].duplicate()
		clip.native_normal_collision = {"enabled": true, "damage_pct": entry.damage_pct}
		player._anim_clips_data[stage.animation] = clip

func enabled() -> bool:
	var buffs: RefCounted = player.get("_buffs")
	if player.growtype_index == 4:
		return eye_stages.size() == 3 and buffs.has("waveeye")
	if player.growtype_index == 2:
		return spirit_stages.size() == 5 and buffs.has("ghoststep")
	return player.growtype_index == 3 and buffs != null and bool(buffs.call("has", "frenzy"))

func animation_for(state: BasePlayerCharacter.State) -> String:
	if not enabled():
		return ""
	var index: int = [player.State.Attack1, player.State.Attack2, player.State.Attack3, player.State.Attack4].find(state)
	var stages: Array = spirit_stages if player.growtype_index == 2 else data.get("stages", [])
	if player.growtype_index == 4:
		stages = eye_stages
	if player.growtype_index == 2 and dash_strike and index == 0:
		index = 4
	return str(stages[index].animation) if index >= 0 and index < stages.size() else ""

func stage_of(animation: String) -> Dictionary:
	var stages: Array = spirit_stages if animation.begins_with("spirit") else data.get("stages", [])
	if animation.begins_with("waveeyeattack"):
		stages = eye_stages
	for stage: Dictionary in stages:
		if str(stage.animation) == animation:
			return stage
	return {}

func is_current() -> bool:
	return is_instance_valid(player.animated_sprite) and player.current_state in player._get_attack_states() \
		and not stage_of(str(player.animated_sprite.animation)).is_empty()

func animation_started() -> void:
	stop()
	if not is_current():
		return
	var stage: Dictionary = stage_of(str(player.animated_sprite.animation))
	if not is_instance_valid(renderer):
		renderer = Renderer.new()
		renderer.name = "FrenzyNormalEffects"
		player.add_child(renderer)
		if is_instance_valid(player._native_effect_player):
			renderer.call("use_texture_cache", player._native_effect_player.get("_cache"))
	var use_kalla: bool = stage.has("kalla_tracks") and player.get("_buffs").has("kalla")
	renderer.call("play_tracks", player, stage.kalla_tracks if use_kalla else stage.get("tracks", []))

func stop() -> void:
	_rebind_after_equipment = false
	if is_instance_valid(renderer):
		renderer.call("stop")

func before_equipment_rebuild() -> void:
	var resume: bool = is_current() and is_instance_valid(renderer) and not (renderer.get("tracks") as Array).is_empty()
	stop() # rear层在Equipment下；必须先清轨道，再允许装备树释放旧节点。
	_rebind_after_equipment = resume

func rebind_equipment_if_needed() -> void:
	if not _rebind_after_equipment:
		return
	_rebind_after_equipment = false
	if not is_current() or not enabled():
		return
	animation_started()
	var delays: Array = player._anim_clips_data.get(str(player.animated_sprite.animation), {}).get("delay", [])
	var frame: int = player.animated_sprite.frame
	var age: float = 0.0
	for i in mini(frame, delays.size()):
		age += float(delays[i])
	if frame < delays.size():
		age += float(delays[frame]) * player.animated_sprite.frame_progress
	renderer.call("update_at", age)

## 起手音不套旧三刀。原身体无PLAY SOUND，实际挥击组在首次出现原武器盒的帧派发。
## 原CHR只声明五武器A/B声音组，前三A/末击B的段位与首盒帧挂接属于工程映射。
func frame_audio() -> bool:
	if not is_current():
		return false
	var animation: String = str(player.animated_sprite.animation)
	var frame: int = player.animated_sprite.frame
	var key: String = "%d:%s:%d" % [player._melee_play_id, animation, frame]
	if key == _last_audio_frame:
		return true
	_last_audio_frame = key
	for id: String in player._anim_clips_data.get(animation, {}).get("sounds", {}).get(str(frame), []):
		player._emit_skill_audio_id(id)
	var first: int = _active_boundary(animation, false)
	if first >= 0 and frame == first:
		if animation.begins_with("waveeyeattack"):
			player._emit_skill_audio_id("ASURA_SWORD_0" + animation.right(1))
			return true
		var group: Array = data.get("weapon_wav", {}).get(player._get_weapon_type(), [])
		var index: int = 1 if animation in ["frenzy4", "spiritattack4"] else 0
		if index < group.size():
			player._emit_skill_audio_id(str(group[index]))
	return true

## 只替换本组合的衔接保护：当前装备原盒结束前不能跳段，不借用旧 Attack1..3 帧窗。
func try_advance_combo() -> bool:
	if not is_current():
		return false
	if player.combo_step <= player._attack_hit or player._hitstop_scale() == 0.0:
		return true
	var last: int = _active_boundary(str(player.animated_sprite.animation), true)
	if last >= 0 and player.animated_sprite.frame > last:
		player._advance_attack_combo()
	return true

func _active_boundary(animation: String, last: bool) -> int:
	if player.box_painter == null:
		return -1
	var count: int = int(player._anim_clips_data.get(animation, {}).get("count", 0))
	var boundary: int = -1
	for frame in count:
		if not player.box_painter.attack_boxes_raw(animation, frame).is_empty() \
				or not player.get_weapon_attack_boxes_raw(animation, frame).is_empty():
			boundary = frame
			if not last:
				return boundary
	return boundary

func feedback() -> Dictionary:
	if not is_current():
		return {}
	var animation: String = str(player.animated_sprite.animation)
	var stage: Dictionary = stage_of(animation)
	var value: Dictionary = HitFeedback.for_player(player, animation, str(stage.get("attack_info", {}).get("source", "")))
	if value.is_empty():
		return value
	if animation.begins_with("waveeyeattack"):
		value.skill_key = "skill/swordman/waveeye.skl"
		return value
	value.skill_key = "skill/swordman/ghoststep.skl" if animation.begins_with("spirit") else SKILL_KEY
	# 四个原Frenzy ATK均未声明hit wav；按同一源CHR武器声组继承，第四刀用B。
	var wav: Array = data.get("weapon_wav", {}).get(player._get_weapon_type(), [])
	var index: int = 3 if animation in ["frenzy4", "spiritattack4"] else 2
	if index < wav.size():
		value.hit_audio = str(wav[index])
	return value
