extends RefCounted
## 死亡抗拒和狂气涌动各自计时。护血线只限制扣血，不把技能成本当成敌人攻击。
const Renderer := preload("res://main/player/NativeSkillEffects.gd")
const AttackObject := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const DIEHARD := "skill/swordman/diehard.skl"
const DEFANE := "skill/swordman/defaneblood.skl"

var player: BasePlayerCharacter
var _heal: Dictionary
var _guard: Dictionary
var _heal_ms := 0.0
var _heal_duration := 0.0
var _heal_amount := 0.0
var _healed := 0.0
var _audio := -1
var _guard_percent := -1
var _guard_triggered := false
var _aura: Renderer
var _impact: Renderer
var _green: Renderer

func _init(actor: BasePlayerCharacter, timeline: Dictionary) -> void:
	player = actor
	_heal = timeline[DIEHARD]
	_guard = timeline[DEFANE]
	actor.get("_buffs").removed.connect(_on_removed)

func prepare() -> void:
	for tracks: Array in [_heal.heal_tracks, _guard.aura_tracks, _guard.hit_tracks]:
		player._native_effect_player.call("prepare_tracks", player, tracks)

func _tp() -> int:
	return clampi(int(player.config.get("passive_levels", {}).get("diehardex", 0)), 0, int(_heal.buff.tp.max_level))

func can_heal() -> bool:
	var threshold := float(_heal.buff.static_data[0]) + _tp() * float(_heal.buff.tp.threshold)
	return player.stats.hp > 0.0 and player.stats.hp * 100.0 <= player.stats.hp_max * threshold

func _play(tracks: Array, duration: float = 0.0) -> Renderer:
	var effect := Renderer.new()
	player.add_child(effect)
	effect.position.y = 47.0
	effect.follow_owner_clock = false
	if is_instance_valid(player._native_effect_player):
		effect.use_texture_cache(player._native_effect_player.get("_cache"))
	var local := tracks.duplicate(true)
	for track: Dictionary in local:
		track.object_space = true
		if duration > 0.0:
			track.lifetime_ms = duration
	effect.play_tracks(player, local)
	return effect

func _discard(effect: Renderer) -> void:
	if is_instance_valid(effect):
		effect.stop()
		effect.queue_free()

## diehardex.skl：附加力量按主动等级查表，强化等级决定百分比。
func start_heal(row: Array, row_index: int) -> float:
	var tp := _tp()
	var bonus: Dictionary = _heal.buff.tp
	_heal_amount = floorf(float(row[0]) * (100.0 + float(bonus.heal_pct) * tp) / 100.0)
	_heal_ms = float(row[1])
	_heal_duration = _heal_ms
	_healed = 0.0
	_green = _play(_heal.heal_tracks)
	_audio = AttackObject.play_loop(player, _heal.heal_audio)
	if tp == 0:
		return 0.0
	return floorf(float(bonus.strength[row_index]) * (100.0 + float(bonus.strength_pct) * tp) / 100.0)

func tick(delta: float) -> void:
	if _heal_ms <= 0.0 or player.stats.hp <= 0.0:
		return
	# 道场 20 级从 948 恢复至 9240，按累计时间取整，不丢掉每帧不足 1HP 的余数。
	_heal_ms = maxf(0.0, _heal_ms - delta * 1000.0)
	if _heal_ms < 0.00001:
		_heal_ms = 0.0
	var target := floorf(_heal_amount * (1.0 - _heal_ms / _heal_duration))
	var old: float = player.stats.hp
	player.stats.hp = minf(player.stats.hp_max, old + target - _healed)
	_healed = target
	if _heal_ms == 0.0:
		_end_heal()
	if player.stats.hp != old:
		if _guard_percent >= 0 and player.stats.hp > _floor_hp():
			_guard_triggered = false
		player.hp_changed.emit(old, player.stats.hp, player.stats.hp_max)

func _end_heal() -> void:
	_heal_ms = 0.0
	if _audio >= 0:
		var manager := player._audio_manager()
		if is_instance_valid(manager):
			manager.stop_scoped_sfx(_audio)
		_audio = -1

func activate_guard() -> void:
	var duration := float(_guard.buff.static_data[0])
	var levels: Dictionary = player.config.get("skill_levels", {})
	var level := clampi(int(levels.get("defaneblood", 1)), 1, _guard.buff.rows.size())
	var cap := int(_guard.buff.rows[level - 1][0])
	player.get("_buffs").call("apply", "defaneblood", duration, 1.0, 0.0, DEFANE)
	_guard_percent = mini(cap, floori(player.stats.hp * 100.0 / player.stats.hp_max))
	_guard_triggered = false
	_aura = _play(_guard.aura_tracks, duration)

func _floor_hp() -> float:
	return floorf(player.stats.hp_max * _guard_percent / 100.0)

## ap_defaneblood.onSetHp：先截取施放时的百分比整数，再按当前最大生命值取整。
func limit_hp(proposed: float, incoming: Dictionary = {}, hit: bool = false) -> float:
	if _guard_percent < 0 or player.stats.hp <= 0.0 or incoming.get("ignore_die_hard", false):
		return proposed
	var limit := _floor_hp()
	_guard_triggered = proposed <= limit
	if _guard_triggered and hit:
		_discard(_impact)
		_impact = _play(_guard.hit_tracks)
	# 低于 1% 时原式会得到 0，不额外保证免死。已有的技能成本保底 1HP 不变。
	return maxf(proposed, minf(limit, player.stats.hp))

func add_resistance(attrs: Dictionary) -> void:
	if _guard_triggered:
		attrs["all status resistance"] = float(attrs.get("all status resistance", 0)) + 1000.0

func _on_removed(id: String) -> void:
	match id:
		"diehard":
			_end_heal()
			_discard(_green)
			_green = null
		"defaneblood":
			_guard_percent = -1
			_guard_triggered = false
			_discard(_aura)
			_discard(_impact)
			_aura = null
			_impact = null
