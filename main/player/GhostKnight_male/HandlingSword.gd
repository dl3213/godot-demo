extends RefCounted
## 万剑归宗。首次施放播立绘和起势，附加状态期间命中追击，再按同键或到期收剑。
const KEY := "skill/swordman/swordman_handlingsword.skl"
const ObjectAttack := preload("res://main/player/GhostKnight_male/MaleNativeAttackObject.gd")
const Visual := preload("res://main/player/NativeSkillEffects.gd")
const Buffs := preload("res://main/player/SkillBuffs.gd")
var actor: BasePlayerCharacter
var buffs: Buffs
var data: Dictionary
var orbit: Array[Visual] = []
var age := 0.0
var interval := 0.0

func _init(player: BasePlayerCharacter, active: Buffs, source: Dictionary) -> void:
	actor = player
	buffs = active
	data = source
	buffs.expired.connect(_expired)
	buffs.removed.connect(_removed)

func begin() -> void:
	age = 0.0
	interval = 0.0
	buffs.apply("handlingsword",float(data.level_one[0]),1.0,0.0,KEY)
	for layer: Array in data.standby:
		var fx := Visual.new()
		actor.add_child(fx)
		fx.use_texture_cache(actor._native_effect_player.get("_cache"))
		fx.play_tracks(actor,layer)
		fx.set_process(false)
		orbit.append(fx)
	tick(0.0)

func tick(delta: float) -> void:
	if orbit.is_empty():
		return
	age += delta * 1000.0
	interval = maxf(0.0, interval - delta * 1000.0)
	for i in orbit.size():
		# 五把剑在角色身后展开，原 ANI 在附加状态有效期内循环。间隔和排列为工程映射。
		orbit[i].position = Vector2((i-2) * 26.0, -90.0 + absf(i - 2.0)*12.0)
		orbit[i].update_at(fmod(age,1080.0))

func landed(target: Node) -> void:
	if orbit.is_empty() or interval > 0.0 or not is_instance_valid(target) or not target is Node2D:
		return
	interval = float(data.level_one[6])
	_spawn(data.flying,(target as Node2D).global_position - Vector2.DOWN * 64.0,0.0)

func _spawn(spec: Dictionary, point: Vector2, delay: float) -> void:
	var obj := ObjectAttack.new()
	actor.add_child(obj)
	obj.setup(actor,spec,point,actor._facing_sign(),delay)

func finish() -> void:
	buffs.remove("handlingsword")
	if not actor.is_inside_tree() or actor.current_state == actor.State.Dead:
		return
	var origin := actor.global_position
	var facing := actor._facing_sign()
	var distance := 520.0
	var point := origin + Vector2(145.0*facing,0.0)
	for node: Node in actor.get_tree().get_nodes_in_group("enemy"):
		var mob := node as BaseEnemy
		if not is_instance_valid(mob) or mob._dead or mob.is_queued_for_deletion():
			continue
		var pos := mob.global_position - Vector2.DOWN * 47.0
		var dx := (pos.x - origin.x) * facing
		if dx >= 0 and dx < distance and absf(pos.y - origin.y) < 50.0:
			point = pos
			distance = dx
	_spawn(data.first,point,0.0)
	_spawn(data.second,point,1650.0)

func _expired(id: String) -> void:
	if id == "handlingsword":
		finish()

func _removed(id: String) -> void:
	if id == "handlingsword":
		for fx: Visual in orbit:
			if is_instance_valid(fx):
				fx.stop()
				fx.queue_free()
		orbit.clear()
