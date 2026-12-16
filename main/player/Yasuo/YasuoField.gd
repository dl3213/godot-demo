extends RefCounted
## 工程映射。敌人根节点保留行走带坐标，显示高度独立于纵深。
## 保存每个受控对象原有开关，落地、死亡、换人、过图都能释放。
var lifts: Dictionary = {}
var marks: Dictionary = {}
var wall_time := 0.0
var wall_origin := Vector2.ZERO
var wall_sign := 1.0
var wall_x := 0.0
var _positions: Dictionary = {}
var blocked := 0
var last_block := Vector2.ZERO


static func valid(mob: BaseEnemy) -> bool:
	return is_instance_valid(mob) and mob.is_inside_tree() and not mob.is_queued_for_deletion() \
		and not mob._dead and is_instance_valid(mob.hurt_box) and mob.hurt_box.monitorable


func nearest(player: Node2D, facing: float, airborne: bool) -> BaseEnemy:
	var best: BaseEnemy
	var best_behind := true
	var score := INF
	for node: Node in player.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not valid(mob) or mob.hurt_box.is_invincible():
			continue
		var diff := mob.global_position - player.global_position
		if airborne:
			if mob.airborne_height <= 0 or absf(diff.x) > 580 or absf(diff.y) > 95:
				continue
		elif marks.has(mob) or absf(diff.y) > 46 or diff.x * facing < -4 or absf(diff.x) > 202:
			continue
		var cost := absf(diff.x) + 2.0 * absf(diff.y)
		# 方向键代替鼠标选择追击方向。前方没有浮空目标时仍可追身后。
		var behind := airborne and diff.x*facing < 0.
		if (best_behind and not behind) or (behind == best_behind and cost < score):
			best_behind = behind
			score = cost
			best = mob
	return best


func lift(mob: BaseEnemy, held: bool = false, duration: float = 1.0) -> void:
	if not valid(mob) or not is_instance_valid(mob.animated_sprite):
		return
	if not lifts.has(mob):
		lifts[mob] = {"pos":mob.animated_sprite.position, "base":mob.airborne_height,
			"physics":mob.is_physics_processing(),
			"ai":is_instance_valid(mob.ai_state_machine) and mob.ai_state_machine.is_processing()}
		mob.set_physics_process(false)
		if is_instance_valid(mob.ai_state_machine):
			mob.ai_state_machine.set_process(false)
		if is_instance_valid(mob.hit_box):
			mob.hit_box.set_attack_segment(false, "")
	var entry: Dictionary = lifts[mob]
	if entry.get("held",false) and not held:
		return
	entry.held = held
	entry.duration = duration
	entry.time = 0.0
	entry.start = mob.airborne_height
	_height(mob, maxf(1, mob.airborne_height))


func _height(mob: BaseEnemy, value: float) -> void:
	var entry: Dictionary = lifts[mob]
	mob.airborne_height = value
	mob.animated_sprite.position = Vector2(entry.pos) + Vector2.UP * (value - float(entry.base))


func _release(mob: BaseEnemy) -> void:
	var entry: Dictionary = lifts[mob]
	if is_instance_valid(mob.animated_sprite):
		_height(mob, entry.base)
	if not mob._dead:
		mob.set_physics_process(entry.physics)
		if is_instance_valid(mob.ai_state_machine):
			mob.ai_state_machine.set_process(entry.ai)
	lifts.erase(mob)


func release(held_only: bool = false) -> void:
	for key: Variant in lifts.keys():
		if not is_instance_valid(key):
			lifts.erase(key)
		elif not held_only or lifts[key].held:
			_release(key)


func wall(origin: Vector2, facing: float) -> void:
	wall_time = 4.0
	wall_origin = origin
	wall_sign = facing
	wall_x = origin.x
	_positions.clear()


func _guard(tree: SceneTree, delta: float) -> void:
	var previous := wall_x
	wall_time = maxf(0,wall_time-delta)
	# 横版投影距离。前 0.6 秒推出，剩余时间继续缓慢向前漂移。
	var elapsed := 4.0-wall_time
	var distance := 95.0*minf(1.0,elapsed/0.6)+14.0*maxf(0.0,elapsed-0.6)/3.4
	wall_x = wall_origin.x + wall_sign * distance
	var next: Dictionary = {}
	for node: Node in tree.get_nodes_in_group("enemy_projectiles"):
		var bullet := node as Node2D
		if not is_instance_valid(bullet) or bullet.is_queued_for_deletion():
			continue
		var p := bullet.global_position
		var last: Vector2 = _positions.get(bullet,p)
		# 相对运动线段检测，同时覆盖风障起手前推和高速飞行物跨帧穿越。
		var a := last.x-previous
		var b := p.x-wall_x
		var weight := clampf(a/(a-b),0,1) if not is_equal_approx(a,b) else 1.0
		var y := lerpf(last.y,p.y,weight)-wall_origin.y
		if (a*b <= 0 or absf(b) < 13) and y >= -169 and y <= 39:
			if bullet is HitBox:
				bullet.set_attack_segment(false,"")
			bullet.queue_free()
			last_block = Vector2(lerpf(previous,wall_x,weight),wall_origin.y+y)
			blocked += 1
		else:
			next[bullet] = p
	_positions = next if wall_time > 0.0 else {}


func tick(tree: SceneTree, delta: float) -> void:
	if wall_time > 0.0:
		_guard(tree,delta)
	for key: Variant in marks.keys():
		marks[key] -= delta
		if not is_instance_valid(key) or marks[key] <= 0.0:
			marks.erase(key)
	for key: Variant in lifts.keys():
		if not is_instance_valid(key):
			lifts.erase(key)
			continue
		var mob := key as BaseEnemy
		var entry: Dictionary = lifts[key]
		entry.time += delta
		var t := float(entry.time)/float(entry.duration)
		if not valid(mob) or (not entry.held and t >= 1.0):
			_release(mob)
		elif entry.held:
			_height(mob, lerpf(entry.start,102.0,minf(1.0,t*8)))
		else:
			_height(mob, 420.0*t*(1.0-t))
