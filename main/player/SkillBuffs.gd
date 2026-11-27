extends RefCounted
## 技能增益层（2026-11-21）：给控制器一个最小的"限时增益"登记表。
##
## 只承担三件事：剩余时间、到期移除、攻击力倍率的施加/还原。
## 不做 UI 图标、不做层数叠加、不做装备/被动加成——那些仍归各自系统。
##
## ⚠️ 攻击力倍率以"施放瞬间的 stats.attack"为基准，同一角色同时只应有**一个**
## 攻击倍率增益；多个会互相覆盖基准。需要叠加时再改成加法/乘区模型。

var player: BasePlayerCharacter
var _active: Dictionary = {}

func _init(owner_player: BasePlayerCharacter) -> void:
	player = owner_player

func tick(delta: float) -> void:
	if _active.is_empty():
		return
	for id: String in _active.keys():
		var buff: Dictionary = _active[id]
		buff.left_ms = float(buff.left_ms) - delta * 1000.0
		var drain: float = float(buff.get("drain_per_sec", 0.0))
		if drain > 0.0 and player.stats != null:
			var old_hp: float = player.stats.hp
			player.stats.hp = maxf(1.0, player.stats.hp - drain * delta)
			if not is_equal_approx(old_hp, player.stats.hp):
				player.hp_changed.emit(old_hp, player.stats.hp, player.stats.hp_max)
		if float(buff.left_ms) <= 0.0:
			_remove(id)

func apply(id: String, duration_ms: float, attack_mult: float = 1.0, drain_hp_per_sec: float = 0.0,
		icon_skill_key: String = "") -> void:
	if _active.has(id):
		_remove(id)
	var stats := player.stats
	var base_attack: float = stats.attack if stats != null else 0.0
	var buff := {
		"left_ms": duration_ms,
		"duration_ms": duration_ms,
		"attack_mult": attack_mult,
		"base_attack": base_attack,
		"drain_per_sec": drain_hp_per_sec,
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
			"icon_skill_key": str(buff.get("icon_skill_key", "")),
		})
	return result

func has(id: String) -> bool:
	return _active.has(id)

func remaining_ms(id: String) -> float:
	if not _active.has(id):
		return 0.0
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
