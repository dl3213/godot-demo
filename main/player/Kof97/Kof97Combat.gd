extends BoxPainter
## 独立的归档帧输入端，复用 BoxPainter 的逐盒形状池和绘制画布。
## 类型含义与持续方式仅限当前试玩映射，检视器仍逐条显示原始写入。

const Attack := preload("res://main/player/Kof97/Kof97HitBox.gd")

@onready var hit: Attack = $AttackBoxes/HitArea
@onready var hurt: HurtBox = get_node_or_null("DamageBoxes/HurtArea")

var _serial: int = 0
var _boxes: Array = []
var _damage: Dictionary = {}
var _body_slots: Dictionary = {}
var _attacking: bool = false
var _window: int = 0
var _last_strike: int = -2
var ground_reach_y: float = -INF
var world_debug_style: bool = false
var _guard_bodies: Array[Rect2] = []
var _guarding: bool = false


func _ready() -> void:
	# 由角色时钟主动通知，不使用父类的 DNF 精灵轮询。
	set_process(false)
	# 由 BoxGroup 按攻防颜色绘制，不叠加引擎统一的蓝色调试矩形。
	hit.hide()
	if hurt != null:
		hurt.hide()
	hit.segment_ledger = true
	hit.guard_current_shapes = true


func configure(actor: CharacterBody2D, config: Dictionary, attacks: Array, acts: Dictionary) -> String:
	hit.fighter = actor
	hit.depth_limit = float(config.get("depth_limit", 0))
	_damage = config.get("damage", {})
	if hit.depth_limit <= 0:
		return "缺少试玩纵深范围"
	for value: Variant in attacks:
		var key := str(int(value))
		if float(_damage.get(key, 0)) <= 0:
			return "缺少试玩伤害配置  ACT " + key
		var found := false
		for box: Dictionary in acts[key].get("hitboxes", []):
			if int(box.type) == 0 and BoxGeometryScript.preview_rect(box).has_area():
				found = true
		if not found:
			return "缺少有效攻击盒  ACT " + key
	return ""


func configure_guard(stances: Array, acts: Dictionary) -> void:
	# 工程适配：两个短姿势共用起始身体盒，允许同一窗口内接住高低两路。
	# 姿势中的 0 号检测盒不作为伤害盒派发。
	_guard_bodies.clear()
	for id: Variant in stances:
		for box: Dictionary in acts[str(int(id))].hitboxes:
			if int(box.frame) == 0 and int(box.type) in [1, 2, 3]:
				_guard_bodies.append(BoxGeometryScript.preview_rect(box))


func begin_action(act: Dictionary, attacking: bool, guarding: bool = false, impact_sound: int = -1) -> void:
	_guarding = guarding
	_serial += 1
	_window = 0
	_last_strike = -2
	_boxes = act.get("hitboxes", [])
	_body_slots.clear()
	_attacking = attacking
	hit.set_attack_segment(false, "")
	if attacking:
		var id := int(act.act)
		hit.damage = float(_damage[str(id)])
		hit.set_impact(id, impact_sound)


func frame_changed(index: int, sustain_opening: bool = false) -> void:
	# 0 号攻击盒默认只在明确写入的帧生效。八稚女突进按工程配置沿用首帧盒，
	# 不改变原始矩形和单段命中账本。1~3 号身体槽在动作内分别沿用，
	# 直到同槽更新或进入下个动作。无尺寸记录清除该槽。
	var strikes: Array[Rect2] = []
	for box: Dictionary in _boxes:
		var slot := int(box.type)
		var source_frame := 0 if slot == 0 and sustain_opening else index
		if int(box.frame) != source_frame:
			continue
		var rect := BoxGeometryScript.preview_rect(box)
		if slot == 0:
			if _attacking and rect.has_area():
				strikes.append(BoxGeometryScript.ground_reach(rect, ground_reach_y))
		elif slot in [1, 2, 3]:
			if rect.has_area():
				_body_slots[slot] = rect
			else:
				_body_slots.erase(slot)
	var vulnerable: Array[Rect2] = []
	vulnerable.assign(_body_slots.values())
	if _guarding:
		for rect: Rect2 in _guard_bodies:
			if not vulnerable.has(rect):
				vulnerable.append(rect)
	_publish("attack", strikes, Color("ff625a"))
	if hurt != null:
		_publish("damage", vulnerable, Color("4abfff"))
	# 工程映射：连续攻击帧共用一次结算，隔着空帧的下一段重新计数。
	if not strikes.is_empty():
		if index > _last_strike + 1:
			_window += 1
		_last_strike = index
	hit.set_attack_segment(not strikes.is_empty(), "%d/%d" % [_serial, _window])


func _publish(group: String, rects: Array[Rect2], color: Color) -> void:
	_drive_shapes(group, rects, false)
	var items: Array = []
	for rect: Rect2 in rects:
		if world_debug_style:
			items.append(_attack_item(rect) if group == "attack" else _damage_item(rect, items.size()))
		else:
			items.append(_item(rect, Color(color, 0.16), color, 0.85))
	_push_group(group, items)
