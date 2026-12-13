extends RefCounted
## 技能增益层：给控制器登记限时增益或显式 persistent 的开关增益。
##
## 只承担三件事：剩余时间、到期移除、攻击力倍率的施加/还原。
## 不做 UI 图标、不做层数叠加、不做装备/被动加成——那些仍归各自系统。
##
## ⚠️ 攻击力倍率以"施放瞬间的 stats.attack"为基准，同一角色同时只应有**一个**
## 攻击倍率增益；多个会互相覆盖基准。需要叠加时再改成加法/乘区模型。

var player: BasePlayerCharacter
var _active: Dictionary = {}
## 职业自己的扣血保护，仅对需要消耗生命的增益生效。
var limit_drain: Callable
signal removed(id: String)
signal expired(id: String)

func _init(owner_player: BasePlayerCharacter) -> void:
	player = owner_player
	owner_player.tree_exiting.connect(clear)

func tick(delta: float) -> void:
	if _active.is_empty():
		return
	for id: String in _active.keys():
		# HP 变化和增益移除信号可能同步清掉后续条目，或刷新同名增益。
		var buff: Dictionary = _active.get(id, {})
		if buff.is_empty():
			continue
		var persistent: bool = bool(buff.get("persistent", false))
		var active_ms: float = maxf(0.0, delta * 1000.0)
		if not persistent:
			active_ms = minf(active_ms, maxf(0.0, float(buff.left_ms)))
			buff.left_ms = float(buff.left_ms) - delta * 1000.0
		var drain: float = float(buff.get("drain_per_sec", 0.0))
		if drain > 0.0 and player.stats != null:
			var interval: float = float(buff.get("drain_interval_ms", 0.0))
			var drain_seconds: float = active_ms * 0.001
			if interval > 0.0:
				var accumulated: float = float(buff.get("drain_elapsed_ms", 0.0)) + active_ms
				var ticks: int = floori((accumulated + 0.000001) / interval)
				buff["drain_elapsed_ms"] = maxf(0.0, accumulated - float(ticks) * interval)
				drain_seconds = float(ticks) * interval * 0.001
			var old_hp: float = player.stats.hp
			if old_hp > 1.0 and drain_seconds > 0.0:
				var next_hp := maxf(1.0, old_hp - drain * drain_seconds)
				player.stats.hp = float(limit_drain.call(next_hp)) if limit_drain.is_valid() else next_hp
				if not is_equal_approx(old_hp, player.stats.hp):
					player.hp_changed.emit(old_hp, player.stats.hp, player.stats.hp_max)
			# 按结算周期判定。HP 信号可能同步刷新同名增益，不能删掉新条目。
			if drain_seconds > 0.0 and buff.end_on_hp_floor and player.stats.hp <= 1.0 and is_same(buff, _active.get(id)):
				_remove(id)
				continue
		if not persistent and float(buff.left_ms) <= 0.0 and is_same(buff, _active.get(id)):
			_remove(id)
			expired.emit(id)

## persistent 独立于 duration_ms；开关增益直到 remove/clear，不使用超大时长冒充永久。
## drain_interval_ms >0 时按该周期结算，drain_hp_per_sec仍是每秒折算值；不在帧间平摊周期扣血。
func apply(id: String, duration_ms: float, attack_mult: float = 1.0, drain_hp_per_sec: float = 0.0,
		icon_skill_key: String = "", persistent: bool = false, drain_interval_ms: float = 0.0,
		end_on_hp_floor: bool = false) -> void:
	if _active.has(id):
		_remove(id)
	var stats := player.stats
	var base_attack: float = stats.attack if stats != null else 0.0
	var buff := {
		"left_ms": 0.0 if persistent else duration_ms,
		"duration_ms": 0.0 if persistent else duration_ms,
		"persistent": persistent,
		"attack_mult": attack_mult,
		"base_attack": base_attack,
		"drain_per_sec": drain_hp_per_sec,
		"drain_interval_ms": maxf(0.0, drain_interval_ms),
		"drain_elapsed_ms": 0.0,
		"end_on_hp_floor": end_on_hp_floor,
		"icon_skill_key": icon_skill_key,
	}
	_active[id] = buff
	if stats != null and not is_equal_approx(attack_mult, 1.0):
		stats.attack = base_attack * attack_mult

## 给 HUD 用：当前所有增益的快照（含总时长与图标技能 key），按加入顺序。
func active_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _active.keys():
		var buff: Dictionary = _active[id]
		result.append({
			"id": id,
			"left_ms": maxf(0.0, float(buff.left_ms)),
			"duration_ms": float(buff.get("duration_ms", 0.0)),
			"persistent": bool(buff.get("persistent", false)),
			"icon_skill_key": str(buff.get("icon_skill_key", "")),
		})
	return result

func has(id: String) -> bool:
	return _active.has(id)

func remaining_ms(id: String) -> float:
	if not _active.has(id):
		return 0.0
	if bool(_active[id].get("persistent", false)):
		return INF
	return maxf(0.0, float(_active[id].left_ms))

func remove(id: String) -> void:
	_remove(id)

func clear() -> void:
	for id: String in _active.keys():
		_remove(id)

func _remove(id: String) -> void:
	if not _active.has(id):
		return
	var buff: Dictionary = _active[id]
	var stats := player.stats
	if stats != null and not is_equal_approx(float(buff.attack_mult), 1.0):
		stats.attack = float(buff.base_attack)
	_active.erase(id)
	removed.emit(id)
