extends "res://main/player/SkillControllerBase.gd"
## 雷神降世。状态10至15由同一个独立对象播放。小剑无攻击盒，落下和回收不另算伤害。
const SKILL := "skill/swordman/swordman_lightninggod.skl"
var data: Dictionary
var _thunder: RefCounted
var _cycles: Array[Dictionary] = []

func _init(actor: BasePlayerCharacter, source: Dictionary, thunder: RefCounted) -> void:
	super._init(actor)
	data = source
	_thunder = thunder

func _bonus(hurt: HurtBox, _snapshot: Dictionary) -> float:
	var target := hurt.get_parent() as BaseEnemy
	return 1.0 + float(data.row[8]) * 0.01 if target != null and target.ailments.active.has("lightning") else 1.0

func summon() -> void:
	var facing := player._facing_sign()
	var point := player.global_position + Vector2(facing * float(data.forward), 47.0)
	var source: Dictionary = data.main.duplicate()
	var row: Array = data.row
	source.damage_multipliers = [row[0] * 0.01, row[1] * 0.01, row[6] * 0.01, row[7] * 0.01]
	source.target_multiplier = _bonus
	var obj: Node2D = _thunder.call("_launch", source, point, facing, row.slice(2, 6))
	var top := player.get_canvas_transform().affine_inverse() * Vector2.ZERO
	var banner := spawn_skill_object(data.cutin, top, 1.0)
	var shade := _new_stage_tint("JudgmentShade")
	shade.color = Color.TRANSPARENT
	var cycle := {"ref": weakref(obj), "center": point, "shade": shade, "banner": banner,
		"roared": false, "blasted": false, "swords": []}
	for values: Array in data.order:
		var drop := float(data.starts[1]) + float(values[2]) * 120.0
		var rise := float(data.starts[2]) + (int(values[3]) + 1) * 100.0
		var place := point + Vector2(facing * float(values[0]), values[1])
		var layers: Array = []
		var times := [drop, drop + 290.0, rise, rise + 490.0, rise + 790.0]
		for i in 4:
			for track: Dictionary in data.columns[i]:
				var part := track.duplicate()
				if i == 1 or i == 3:
					part.lifetime_ms = maxf(1.0, float(times[i+1]) - float(times[i]) - float(part.start_ms))
					part.loop = true
				part.start_ms += float(times[i])
				layers.append(part)
		var visual := spawn_skill_object(layers, place, facing)
		visual.set_process(false)
		cycle.swords.append({"visual": visual, "origin": place, "land": drop + 290.0, "rise": rise + 490.0, "landed": false})
	_cycles.append(cycle)

func tick() -> void:
	if _cycles.is_empty():
		return
	for cycle: Dictionary in _cycles.duplicate():
		var obj := cycle.ref.get_ref() as Node2D
		if not is_instance_valid(obj) or obj.finished:
			_release(cycle)
			_cycles.erase(cycle)
			continue
		var now := float(obj.age_ms)
		if now >= 560.0 and not cycle.roared:
			cycle.roared = true
			CombatCamera.request(player, "lightninggod_roar")
		if now >= float(data.starts[5]) and not cycle.blasted:
			cycle.blasted = true
			CombatCamera.request(player, "lightninggod_blast")
		_shade(cycle.shade, now)
		for sword: Dictionary in cycle.swords:
			var visual := sword.visual as Node2D if is_instance_valid(sword.visual) else null
			if visual == null or visual.is_queued_for_deletion():
				continue
			if now >= float(sword.land) and not sword.landed:
				sword.landed = true
				CombatCamera.request(player, "lightninggod_fall")
			if now >= float(sword.rise):
				var t := clampf((now - float(sword.rise)) / 300.0, 0, 1)
				visual.global_position = sword.origin.lerp(cycle.center + Vector2.UP * 500, t*t)
			visual.call("update_at", now)

func _shade(shade: Polygon2D, now: float) -> void:
	var top := player.get_canvas_transform().affine_inverse() * Vector2.ZERO
	shade.global_position = top
	var starts: Array = data.starts
	if now >= float(starts[5]):
		shade.color = Color(0,0,0,0.98 * clampf(1.0 - (now - float(starts[5]) - 490.0) / 560.0, 0.0, 1.0))
	elif now >= float(starts[4]):
		shade.color = Color(1,1,1,0.667 * minf(1, (now - float(starts[4])) / 200.0))
	elif now >= float(starts[2]):
		shade.color = Color(0,0,0,0.588 * minf(1, (now - float(starts[2])) / 100.0))
	else:
		shade.color = Color(1,1,1,0.588 * clampf(minf((now - 420.0) / 200.0, (820.0 - now) / 100.0), 0.0, 1.0))

func _release(cycle: Dictionary) -> void:
	for item: Dictionary in cycle.swords:
		if is_instance_valid(item.visual):
			item.visual.queue_free()
	if is_instance_valid(cycle.shade):
		cycle.shade.queue_free()
	if is_instance_valid(cycle.banner):
		cycle.banner.queue_free()

func clear() -> void:
	for cycle: Dictionary in _cycles:
		_release(cycle)
	_cycles.clear()
