extends RefCounted
## 玩家技能控制器基类（2026-11-21）。
##
## 只收敛每个控制器**完全一样**的骨架：资源/职业门禁、扣 MP 与冷却、进入 SkillActive、
## 收招、按住键动作解析、身体时钟推进。阶段机、位移、抓取、独立对象仍留在各自子类——
## MaleBasicSkills 与 SwordSoulSkills 的流程差异太大，强行合并会把两套状态机缠在一起。
##
## 子类约定：
##  - `supports(key)` 返回本控制器是否接管该技能
##  - 自己的 `begin(skill)` 里做状态门禁，然后调 `_check_and_pay(skill)` + `_enter_skill_active(skill)`
##  - `finish()` 先做自己的清理，最后 `super.finish(change_state)`

const SkillObjectScene := preload("res://main/player/SkillObject.gd")

var player: BasePlayerCharacter
var active: bool = false
var key: String = ""
var stage: int = 0
var elapsed_ms: float = 0.0
var queued: bool = false

func _init(owner_player: BasePlayerCharacter) -> void:
	player = owner_player

func supports(_skill_key: String) -> bool:
	return false

## 资源/职业门禁 → 空串=通过。子类可覆盖追加条件（如抓取/蓄力前置）。
func _resource_error(skill: SkillData) -> String:
	if not player.is_skill_available(skill.skill_id):
		return "当前转职/实现门禁不通过"
	if not player._skill_has_body_anim(skill):
		return "身体动画缺失"
	if player.stats.mp < skill.mp_cost:
		return "MP 不足"
	var manager: Node = player._skill_manager()
	if manager != null and manager.is_on_cooldown(skill.skill_id):
		return "冷却中"
	return ""

## 校验 + 扣费。warn=true 时把拒绝原因 push_warning（剑魂控制器用，基础技能保持静默）。
func _check_and_pay(skill: SkillData, warn: bool = false) -> bool:
	if skill == null:
		return false
	var error := _resource_error(skill)
	if not error.is_empty():
		if warn:
			push_warning("技能控制器：%s 未施放（%s）" % [skill.skill_id, error])
		return false
	var manager: Node = player._skill_manager()
	var old_mp: float = player.stats.mp
	player.stats.mp -= skill.mp_cost
	player.mp_changed.emit(old_mp, player.stats.mp, player.stats.mp_max)
	if manager != null:
		manager.start_cooldown(skill.skill_id, skill.cooldown)
	return true

## 进入 SkillActive 并装载技能声明的动画队列（阶段机随后可覆盖队列）。
func _enter_skill_active(skill: SkillData) -> void:
	key = skill.skill_id
	active = true
	stage = 0
	elapsed_ms = 0.0
	queued = false
	player.current_skill_data = skill
	player._skill_anim_queue.assign(skill.animation_names)
	player._skill_anim_total = skill.animation_names.size()
	player._skill_combo_step = 0
	player.skill_playing = true
	player._change_state(player.State.SkillActive)

func _advance_body(delta: float) -> void:
	player._advance_body_animation(delta)

## 生成一个"世界锚点"的独立特效对象（地面法阵/墓碑/召唤阵）。对象自己走时钟，播完自毁。
func spawn_skill_object(definitions: Array, point: Vector2, facing: float = 1.0) -> Node2D:
	if definitions.is_empty():
		return null
	var object: Node2D = SkillObjectScene.new()
	player.add_child(object)
	object.call("setup", player, definitions, point, facing)
	return object

func _new_stage_tint(node_name: String) -> Polygon2D:
	var overlay := Polygon2D.new()
	overlay.name = node_name
	overlay.top_level = true
	overlay.z_as_relative = false
	overlay.z_index = -1
	player.add_child(overlay)
	var screen: Rect2 = player.get_viewport_rect().grow(32.0)
	overlay.polygon = PackedVector2Array([screen.position, Vector2(screen.end.x, screen.position.y),
		screen.end, Vector2(screen.position.x, screen.end.y)])
	return overlay

func _attach_status(hurt: HurtBox, tracks: Array, kind: String) -> Node2D:
	var actor := hurt.get_parent() as BaseEnemy
	var top := 0.0
	for child: Node in hurt.get_children():
		if child is CollisionShape2D and not child.disabled and child.shape != null:
			var bounds: Rect2 = (actor.global_transform.affine_inverse() * child.global_transform) * child.shape.get_rect()
			top = minf(top, bounds.position.y)
	var effect := spawn_skill_object(tracks, actor.global_position, 1.0)
	if is_instance_valid(effect):
		effect.reparent(actor, false)
		effect.top_level = false
		# 工程映射：束缚跟随脚底，出血和感电对准受击区域中部。
		effect.position = Vector2(0, top * 0.5)
		if kind == "stun":
			effect.position.y = top - 12.0
		elif kind == "hold":
			effect.position.y = 0.0
	return effect

## 预热：只解每个技能**首段身体动画**的轨道（首次施放不现场解 IMG），并按共享缓存的剩余额度截断。
func prewarm_first_segments(timeline_path: String, skill_keys: Array, cap: int = 160) -> void:
	if not is_instance_valid(player._native_effect_player):
		return
	var cache: Dictionary = player._native_effect_player.get("_cache")
	if cache == null:
		return
	var budget: int = mini(cap, maxi(0, 500 - cache.size()))
	if budget <= 0:
		return
	var timeline: Dictionary = player._native_skill_timeline(timeline_path)
	var skills: Dictionary = timeline.get("skills", {})
	var unique: Dictionary = {}
	var tracks: Array = []
	for key: String in skill_keys:
		var node: Dictionary = skills.get(key, {})
		var animations: Dictionary = node.get("animations", {})
		if animations.is_empty():
			continue
		var first_body: String = String(animations.keys()[0])
		for track: Dictionary in animations[first_body]:
			if unique.size() >= budget:
				break
			var added := false
			for frame: Dictionary in track.get("frames", []):
				if not frame.get("img"):
					continue
				var k: String = "%s|%d|%d" % [frame.img, int(frame.get("index", 0)), int(frame.get("blend", 0))]
				if unique.has(k):
					continue
				unique[k] = true
				added = true
			if added:
				tracks.append(track)
	if not tracks.is_empty():
		player._native_effect_player.call("prepare_tracks", player, tracks)

## 预热一个技能的**全部身体动画**轨道（用于蓄力/释放分段都很重的技能，如无双波）。
## 同样按共享纹理缓存的剩余额度截断，不撑爆 512。
func prewarm_skill_animations(timeline_path: String, skill_key: String, cap: int = 120) -> void:
	if not is_instance_valid(player._native_effect_player):
		return
	var cache: Dictionary = player._native_effect_player.get("_cache")
	if cache == null:
		return
	var budget: int = mini(cap, maxi(0, 500 - cache.size()))
	if budget <= 0:
		return
	var timeline: Dictionary = player._native_skill_timeline(timeline_path)
	var node: Dictionary = timeline.get("skills", {}).get(skill_key, {})
	var animations: Dictionary = node.get("animations", {})
	if animations.is_empty():
		return
	var unique: Dictionary = {}
	var tracks: Array = []
	for body: String in animations.keys():
		for track: Dictionary in animations[body]:
			if unique.size() >= budget:
				break
			var added := false
			for frame: Dictionary in track.get("frames", []):
				if not frame.get("img"):
					continue
				var k: String = "%s|%d|%d" % [frame.img, int(frame.get("index", 0)), int(frame.get("blend", 0))]
				if unique.has(k):
					continue
				unique[k] = true
				added = true
			if added:
				tracks.append(track)
		if unique.size() >= budget:
			break
	if not tracks.is_empty():
		player._native_effect_player.call("prepare_tracks", player, tracks)

## 按住蓄力的输入动作：优先当前按下的快捷栏槽，其次手搓 Z。
func _find_hold_action(skill_key: String) -> String:
	var hotbar: Dictionary = player.get_hotbar()
	for action: String in hotbar:
		if str(hotbar[action]) == skill_key and Input.is_action_pressed(action):
			return action
	return "skill_z"

func release(_skill_key: String) -> void:
	pass

func frame_changed() -> void:
	pass

func animation_finished() -> bool:
	return active

func finish(change_state: bool = true) -> void:
	if not active:
		return
	active = false
	key = ""
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_anim_queue.clear()
	player._skill_anim_total = 0
	player._skill_combo_step = 0
	if change_state:
		player._change_state(player.State.Jump if player.is_jumping else player.State.Move if player._has_move_input() else player.State.Stay)
