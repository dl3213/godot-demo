extends "res://main/player/SkillControllerBase.gd"
## 暗月按释放瞬间选取敌人。凯贾由公用增益计时，另计有效受击次数。
const Field := preload("res://main/player/GhostKnight_male/GhostField.gd")
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const KEIGA := "skill/swordman/keiga.skl"
const MOON := "skill/swordman/darktoleranceup.skl"
var buffs: RefCounted
var sources: Dictionary
var remaining_hits: int
var _aura: Renderer

func _init(actor: BasePlayerCharacter, skills: Dictionary) -> void:
	super._init(actor)
	sources = {KEIGA: skills.get(KEIGA, {}).get("field", {}), MOON: skills.get(MOON, {}).get("field", {})}
	buffs = actor.get("_buffs")
	buffs.connect("removed", _removed)
	buffs.connect("expired", _expired)

func cast(id: String) -> void:
	var data: Dictionary = sources[id]
	buffs.call("apply", data.kind, data.duration_ms, 1.0, 0.0, id)
	if id == MOON:
		var foot := player.global_position + Vector2(0, 47)
		spawn_skill_object(data.moon, foot, player._facing_sign())
		player._emit_skill_audio_id("BUFF_MOONCURTAIN")
		for node: Node in player.get_tree().get_nodes_in_group("enemy"):
			var actor := node as BaseEnemy
			if actor != null and actor.stats.hp > 0 and Field.projected_distance(foot, actor.global_position) <= float(data.radius):
				actor.ailments.apply("darktoleranceup", 1, data.duration_ms, data.reduction, player, null)
		return
	remaining_hits = int(data.hits)
	player._emit_skill_audio_id("KEIGA_IN")
	var layers: Array = data.appear.duplicate(true)
	for layer: Dictionary in data.loop.duplicate(true):
		layer.start_ms += float(data.appear_ms)
		layer.loop = true
		layers.append(layer)
	for layer: Dictionary in layers:
		layer.object_space = true
	_aura = Renderer.new()
	player.add_child(_aura)
	_aura.position = Vector2(0, 47)
	_aura.use_texture_cache(player._native_effect_player.get("_cache"))
	_aura.follow_owner_clock = false
	_aura.play_tracks(player, layers)

func _removed(id: String) -> void:
	if id != "keiga":
		return
	remaining_hits = 0
	if is_instance_valid(_aura):
		_aura.stop()
		_aura.queue_free()
	_aura = null

func _expired(id: String) -> void:
	if id == "keiga":
		_exit("disappear")

func _exit(form: String) -> void:
	spawn_skill_object(sources[KEIGA][form], player.global_position + Vector2(0, 47), player._facing_sign())
	player._emit_skill_audio_id("KEIGA_OUT")

func apply_attrs(attrs: Dictionary) -> void:
	if remaining_hits > 0:
		attrs["stuck"] = float(attrs.get("stuck", 0.0)) + float(sources[KEIGA].dodge_permil)
	if buffs.has("darktoleranceup"):
		attrs["dark resistance"] = float(attrs.get("dark resistance", 0.0)) + float(sources[MOON].resistance)

func reduce(damage: float, incoming: Dictionary) -> float:
	if remaining_hits <= 0:
		return damage
	var data: Dictionary = sources[KEIGA]
	if randf() * 1000.0 < float(data.dodge_permil):
		return 0.0
	var pct := float(data.magic_pct if incoming.get("attack_type") == "[magic]" else data.physical_pct)
	return damage * (1.0 - pct * 0.01)

func on_damaged() -> void:
	if remaining_hits <= 0:
		return
	remaining_hits -= 1
	player._emit_skill_audio_id("KEIGA_ATK")
	if remaining_hits == 0:
		buffs.call("remove", "keiga")
		_exit("break")
