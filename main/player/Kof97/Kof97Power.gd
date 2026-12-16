extends Panel
## 共用能量条，不改写职业 MP。蓄力时临时显示蓄力进度。
const Character := preload("res://main/player/Kof97/Kof97Character.gd")
var actor: Character
var _supers: Array[Dictionary] = []


func bind(fighter: Character) -> void:
	actor = fighter
	_supers.clear()
	for entry: Dictionary in actor.skills.entries:
		if not entry.has("power_cost"):
			continue
		var cell := get_node("Move%d" % _supers.size())
		cell.get_node("Icon").texture = actor.skills.load_icon(entry)
		var shortcut := InputMap.action_get_events(entry.action)[0].as_text().get_slice(" ", 0)
		cell.text = "%s  %s" % [shortcut, entry.get("caption", str(entry.name).get_slice("·", 1))]
		_supers.append(entry)
	_process(0.0)


func _process(_delta: float) -> void:
	if not is_instance_valid(actor):
		return
	var cap := int(actor.config.power.max)
	var charging := actor.is_charging()
	$Gauge.value = actor.charge_seconds / float(actor._charge.seconds) if charging else float(actor.energy) / cap
	$Readout.text = "蓄力  %d%%" % roundi($Gauge.value * 100) if charging else "能量  %d / %d" % [actor.energy, cap]
	for i in _supers.size():
		var skill := _supers[i]
		var active := actor.skill_id == int(skill.act)
		get_node("Move%d" % i).modulate = Color("ffcb73") if active else (Color.WHITE if actor.energy >= int(skill.power_cost) else Color("788594"))
