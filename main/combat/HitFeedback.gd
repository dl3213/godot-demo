class_name HitFeedback extends RefCounted
## 同次真实命中的反馈快照。ATK原件与控制适配分列，不把顿帧当无敌/硬直。
static var _data: Dictionary = {}

static func data() -> Dictionary:
	if _data.is_empty(): _data = ConfigStore.read_dict("res://config/dnf_hit_feedback.json")
	return _data

static func for_player(player: Node, animation: String, source_atk: String = "", independent: bool = false) -> Dictionary:
	var role: String = player.get_script().resource_path.get_base_dir().get_file()
	var config: Dictionary = data().get("roles", {}).get(role, {})
	var path: String = source_atk if not source_atk.is_empty() else str(config.get("aliases", {}).get(animation, ""))
	var attack: Dictionary = data().get("attacks", {}).get(path, {})
	if attack.is_empty(): return {}
	var weapon: String = player.call("_get_weapon_type")
	var profile: Dictionary = config.get("weapons", {}).get(weapon, {})
	var duration: int = int(attack.hitstop_ms)
	if duration == -1:
		if profile.is_empty(): return {} # 缺武器继承源，不能伪造0或90。
		duration = int(profile.hitstop_ms)
	var id: String = str(attack.hit_audio)
	if not bool(attack.audio_override):
		var groups: Dictionary = config.get("normal_hit_groups", {})
		var value: Variant = groups.get(animation, groups.get("normal", groups.get(weapon, "")))
		if value is Array and not value.is_empty(): id = str(value[mini(1, value.size()-1) if animation == "Attack3" else 0])
		elif value is String: id = value
	return {"native": true, "source_atk": path, "weapon": weapon, "animation": animation,
		"skill_key": str(player.current_skill_data.skill_id) if player.current_skill_data != null else "",
		"attacker_stop_ms": 0 if independent else maxi(0, duration), "victim_stop_ms": maxi(0, duration),
		"hit_audio": id, "audio_owner": weakref(player), "source_actor": weakref(player),
		"visual": visual_info(attack, profile), "facing": float(player.call("_facing_sign")),
		"duration_policy": "raw source milliseconds; unresolved R scaling not guessed"}

static func for_enemy(role: String, actor: Node, independent: bool = false, source_atk: String = "") -> Dictionary:
	var entries: Array = data().get("enemies", {}).get(role, [])
	var path: String = source_atk if not source_atk.is_empty() else (str(entries[0]) if not entries.is_empty() else "")
	var attack: Dictionary = data().get("attacks", {}).get(path, {})
	if attack.is_empty() or int(attack.hitstop_ms) < 0: return {}
	return {"native": true, "source_atk": path, "attacker_stop_ms": 0 if independent else int(attack.hitstop_ms),
		"victim_stop_ms": int(attack.hitstop_ms), "hit_audio": str(attack.hit_audio),
		"source_actor": weakref(actor), "visual": visual_info(attack),
		"facing": -1.0 if actor is Node2D and actor.get("animated_sprite") != null and actor.animated_sprite.flip_h else 1.0,
		"duration_policy": "raw source milliseconds; no guessed R"}

static func visual_info(attack: Dictionary, weapon: Dictionary = {}) -> Dictionary:
	var material := str(attack.get("hit_material", ""))
	var blood := str(attack.get("blood", ""))
	return {"material": material if not material.is_empty() else str(weapon.get("material", "")),
		"blood": blood if not blood.is_empty() else str(weapon.get("blood", "")),
		"direction": str(attack.get("attack_direction", "")),
		"attack_type": str(attack.get("attack_type", "")), "elements": attack.get("elements", []).duplicate()}

static func stop_ms(snapshot: Dictionary, victim: bool, legacy_ms: float) -> float:
	return float(snapshot.get("victim_stop_ms" if victim else "attacker_stop_ms", legacy_ms))

static func source_actor(snapshot: Dictionary) -> Node:
	var ref: Variant = snapshot.get("source_actor")
	return ref.get_ref() if ref is WeakRef else null

static func impact_point(hit_box: Area2D, hurt_box: Area2D) -> Vector2:
	# 当前二维形状交叠中心，既有全局47px和原六元组不变；不是原生XYZ交集复刻。
	for a: Node in hit_box.get_children():
		if not a is CollisionShape2D or a.disabled or a.shape == null: continue
		for b: Node in hurt_box.get_children():
			if not b is CollisionShape2D or b.disabled or b.shape == null: continue
			if not a.shape.collide(a.global_transform, b.shape, b.global_transform): continue
			var first: Rect2 = a.global_transform * a.shape.get_rect()
			var second: Rect2 = b.global_transform * b.shape.get_rect()
			return first.intersection(second).get_center()
	return hurt_box.global_position
