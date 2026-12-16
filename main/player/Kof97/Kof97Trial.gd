extends Control
## 独立试玩，不创建正式玩家，不写入角色或城镇进度。
const Character := preload("res://main/player/Kof97/Kof97Character.gd")
const Sparring := preload("res://main/player/Kof97/Kof97Character.tscn")
const DRILL_HINT := "陪练   1 高位   2 低位   ·   空格 鵺摘"
const TITLES := {
	"idle": "待机", "walk": "行走", "run": "奔跑", "rise": "起跳", "backstep": "后跳",
	"fall": "下落", "air_attack": "空中踢", "attack": "地面普攻", "hurt": "受击", "skill": "技能",
}

@onready var actor: Character = %Fighter
@onready var dummy: BaseEnemy = %TrainingDummy
var hit_count: int = 0
var total_damage: float = 0.0
var _popup: Tween
var _move_key: String = ""
var return_set: int = 0
var return_act: int = 0
var partner: Character
var _drill_act: int = -1
var _delay: float = 0.0


func _ready() -> void:
	# 背景独立绘制在判定框下方，角色和特效仍沿用原来的绘制层。
	%Backdrop.draw.connect(_draw_deck)
	%Backdrop.queue_redraw()
	%Inspect.pressed.connect(_inspect)
	%Reset.pressed.connect(_reset)
	%Drill.text = DRILL_HINT
	# 只控制本场景的调试图层，保留沙包原有形状、全局调试开关与物理层。
	dummy.get_node("CollisionShape2D").hide()
	# 训练场直接显示累计伤害，隐藏会挡住出招指令的无限血条。
	dummy.get_node("HealthBar").modulate.a = 0.0
	_show_boxes(false)
	actor.combat.hit.hit_resolved.connect(_on_hit)
	actor.special.hit.hit_resolved.connect(_on_hit)
	if actor.error.is_empty():
		# 训练场已有独立战报，F3 按需展开调试面板。陪练不挂第二份。
		actor._create_debug_node()
		actor.debug_node.hide()
		actor.combat.visibility_changed.connect(_sync_target_boxes)
		%Power.bind(actor)
		if actor.config.has("training"):
			%Name.text = actor.config.training.title
			%Drill.text = actor.config.training.hint
			%Techniques.text = actor.config.training.keys
	if not actor.error.is_empty():
		%Error.text = actor.error
		%Reset.disabled = true
		set_process(false)
	elif not actor.skills.missing.is_empty():
		%Error.text = actor.skills.missing[0]


func _update_moves() -> void:
	var facing: bool = actor.playable.facing_right
	var repeat_open := actor.can_start_skill(actor.skill_id)
	var key := "%s/%d/%s/%s/%d/%s/%s" % [actor.state, actor.act_id, facing, actor.skill_connected, actor.buffered_skill, repeat_open, actor.grab.active]
	if key == _move_key:
		return
	_move_key = key
	%Techniques.visible = actor.state in ["idle", "walk", "run"]
	var choices: Array = actor.skills.next_ids.get(actor.skill_id, [])
	if actor.skill_id < 0 and actor.config.has("training"):
		choices = choices.filter(func(id: int) -> bool: return not actor.skills.by_id[id].action.begins_with("kof_"))
	%Moves/Hint.text = "起手招式\n命中可派生" if actor.skill_id < 0 else "等待命中\n可接下列招式"
	if actor.skill_id < 0 and actor.config.has("training"):
		%Moves/Hint.text = "独立招式\n按键或指令"
	elif actor.is_charging():
		%Moves/Hint.text = "大蛇薙蓄力\n松开释放"
	elif actor.skill_id >= 0 and actor.skills.by_id[actor.skill_id].has("power_cost"):
		%Moves/Hint.text = "超必杀\n施放中"
	elif actor.is_guarding():
		%Moves/Hint.text = "鵺摘接招中\n高龙射 · 低虎伏"
	elif actor.skill_id >= 0 and actor.skills.by_id[actor.skill_id].has("auto"):
		%Moves/Hint.text = str(actor.skills.by_id[actor.skill_id].auto) + "\n自动触发"
	elif repeat_open:
		var entry := actor.skills.by_id[actor.skill_id]
		var key_name := InputMap.action_get_events(entry.action)[0].as_text().get_slice(" ", 0)
		%Moves/Hint.text = "追加攻击\n再按 %s 或 Z" % key_name
	elif actor.grab.active:
		%Moves/Hint.text = "近身投技\n已抓住" if actor.grab.spec.has("anchors") else "已抓住\n等待引爆"
	elif actor.skill_id >= 0 and actor.skills.by_id[actor.skill_id].get("fixed", false):
		%Moves/Hint.text = "特殊技\n施放中" if actor.grab.spec.is_empty() else "投技\n收招中"
	elif actor.skill_id >= 0 and actor.skills.by_id[actor.skill_id].has("strikes"):
		%Moves/Hint.text = "独立招式\n施放中"
	elif choices.is_empty():
		%Moves/Hint.text = "终结技\n等待收招"
	elif actor.buffered_skill >= 0:
		%Moves/Hint.text = "已缓存\n" + str(actor.skills.by_id[actor.buffered_skill].name).get_slice("·", 1)
	elif actor.skill_connected:
		%Moves/Hint.text = "已命中\n可接下一招"
	for i in range(%Moves.get_child_count() - 1):
		var label := %Moves.get_child(i + 1) as Label
		label.visible = i < choices.size()
		if not label.visible:
			continue
		var id := int(choices[i])
		var entry := actor.skills.by_id[id]
		var shortcut := InputMap.action_get_events(entry.action)[0].as_text().get_slice(" ", 0)
		label.text = "%s   %s\n%s" % [shortcut, entry.get("caption", str(entry.name).get_slice("·", 1)), actor.Skills.command_text(entry, facing)]
		if entry.has("counter"):
			label.text = "空格   鵺摘\n高低位反击"
		label.self_modulate = Color("ffcb73") if actor.can_start_skill(id) or id == actor.buffered_skill else Color("95a7b8")


func _show_boxes(value: bool) -> void:
	actor.set_debug_boxes_visible(value)
	_sync_target_boxes()


func _sync_target_boxes() -> void:
	var value := actor.combat.visible
	dummy.hurt_box.visible = value
	if is_instance_valid(partner):
		partner.set_debug_boxes_visible(value)
	%Mode.text = "F1  关框    F3  调试" if value else "F1  开框    F3  调试"


func _reset() -> void:
	if is_instance_valid(partner):
		partner.process_mode = Node.PROCESS_MODE_DISABLED
		partner.hide()
		partner.queue_free()
		partner = null
	dummy.process_mode = Node.PROCESS_MODE_INHERIT
	dummy.show()
	%Drill.text = actor.config.get("training", {}).get("hint", DRILL_HINT)
	actor.reset()
	hit_count = 0
	total_damage = 0.0
	if _popup != null:
		_popup.kill()
	%Damage.hide()


func _start_drill(high: bool) -> void:
	_reset()
	dummy.hide()
	dummy.process_mode = Node.PROCESS_MODE_DISABLED
	partner = Sparring.instantiate() as Character
	partner.position = actor.position + Vector2(120, 0)
	%Deck.add_child(partner)
	%Deck.move_child(partner, actor.get_index())
	partner.body.modulate = Color("ffad9b")
	# 工程陪练复用角色原本的动作时钟与攻防盒。单独推进，避免跟随玩家输入。
	partner.set_physics_process(false)
	partner.playable.facing_right = false
	partner._sync_visual()
	partner.set_debug_boxes_visible(actor.combat.visible)
	partner.combat.hit.collision_layer = CombatLayers.ENEMY_ATTACK
	partner.combat.hit.collision_mask = CombatLayers.PLAYER_HURT
	partner.combat.hurt.collision_layer = CombatLayers.ENEMY_HURT
	partner.combat.hurt.collision_mask = CombatLayers.PLAYER_ATTACK
	_drill_act = 81 if high else 179
	_delay = 0.72


func _physics_process(delta: float) -> void:
	if not is_instance_valid(partner):
		return
	if partner._hurt_pending or partner.state == "hurt":
		partner._hurt(delta)
		_delay = -1.0
		%Drill.text = "命中陪练   ·   1 / 2 再练   ·   退格返回"
		return
	if _delay > 0.0:
		_delay -= delta
		var level := "高位" if _drill_act == 81 else "低位"
		%Drill.text = "%s来袭   %.2f 秒后按空格" % [level, maxf(0.0, _delay)]
		if _delay <= 0.08:
			%Drill.text = "%s来袭    ·    现在按空格！" % level
		if _delay <= 0.0:
			partner._play("attack", _drill_act)
			return
	partner.clock.advance(delta)
	if _delay <= 0.0 and partner.state == "attack" and partner.clock.index >= (1 if _drill_act == 81 else 4):
		%Drill.text = "1 / 2  再练    ·    退格  返回沙包"
	if partner.clock.ended:
		partner._play("idle")


func _on_hit(target: Node, amount: float, feedback: Dictionary) -> void:
	if target != dummy.hurt_box and (not is_instance_valid(partner) or target != partner.combat.hurt):
		return
	hit_count += 1
	total_damage += amount
	var label: Label = %Damage
	if _popup != null:
		_popup.kill()
	label.text = "%d" % int(amount)
	label.global_position = Vector2(feedback.point) - Vector2(60, 52)
	label.modulate.a = 1.0
	label.show()
	_popup = create_tween()
	_popup.tween_property(label, "position:y", label.position.y - 42, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_popup.parallel().tween_property(label, "modulate:a", 0.0, 0.18).set_delay(0.24)
	_popup.tween_callback(label.hide)


func _process(_delta: float) -> void:
	_update_moves()
	var aligned := actor.combat.hit.in_depth(partner if is_instance_valid(partner) else dummy)
	%Stats.text = "命中  %d     总伤害  %d\n%s     承伤  %d" % [
		hit_count, int(total_damage), "同一纵深" if aligned else "纵深错开", int(actor.received_damage)]
	%Action.text = "%s    /    ACT  %03d" % [TITLES[actor.state], actor.act_id]
	var step := actor.combo_step
	if actor.skill_id >= 0:
		%Combo.text = actor.skills.by_id[actor.skill_id].name
	elif step == 0:
		%Combo.text = ""
	elif actor.queued:
		%Combo.text = "第 %d 段     下一击已缓存" % step
	elif actor.state == "idle":
		%Combo.text = "第 %d 段     X 可续段" % step
	else:
		%Combo.text = "第 %d 段" % step


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_1, KEY_2:
			if actor.error.is_empty() and actor.skills.entries.any(func(move: Dictionary) -> bool: return move.has("counter")):
				_start_drill(event.keycode == KEY_1)
		KEY_BACKSPACE: _reset()
		KEY_F1: _show_boxes(not actor.combat.visible)
		KEY_ESCAPE: _inspect()
		_: return
	get_viewport().set_input_as_handled()


func _inspect() -> void:
	var scene := load("res://main/player/Kof97/Kof97Preview.tscn") as PackedScene
	var inspector := scene.instantiate()
	get_tree().root.get_node("SceneManager").call("goto", inspector, "kof97_preview")
	inspector.call("restore_action", return_set, return_act)


## 工程绘制的练习场。背景只在画布需要重绘时生成，随机种子固定。
func _draw_deck() -> void:
	var deck: Node2D = %Backdrop
	var rng := RandomNumberGenerator.new()
	rng.seed = 97
	for i in range(64):
		var tint := Color("101d35").lerp(Color("528795"), i / 63.0)
		deck.draw_rect(Rect2(0, 64 + i * 5, 1119, 5), tint)
	deck.draw_circle(Vector2(941, 154), 62, Color("b1f6ed1d"))
	deck.draw_circle(Vector2(941, 154), 48, Color("bce7d9"))
	for layer in range(3):
		var x := -10
		while x < 1119:
			var w := rng.randi_range(35, 88)
			var y := rng.randi_range(165, 260) + 39 * layer
			var wall: Color = [Color("396077"), Color("284659"), Color("182e41")][layer]
			deck.draw_rect(Rect2(x, y, w, 380 - y), wall)
			deck.draw_rect(Rect2(x + 8, y - 9, w / 2.0, 9), wall)
			for wy in range(y + 8, 350, 12):
				for wx in range(x + 6, x + w - 6, 10):
					if rng.randf() < 0.27:
						deck.draw_rect(Rect2(wx, wy, 6, 3), Color("ffd39699") if rng.randf() < 0.18 else Color("94f4ec47"))
			x += w + rng.randi_range(1, 9)
	for x in [28, 285, 814, 1071]:
		deck.draw_rect(Rect2(x, 67, 20, 309), Color("102237"))
		deck.draw_rect(Rect2(x + 3, 67, 2, 309), Color("304761"))
		deck.draw_rect(Rect2(x + 7, 94, 6, 42), Color("7ddbd7"))
	for y in [320, 346, 366]:
		deck.draw_rect(Rect2(0, y, 1119, 6), Color("102032"))
	deck.draw_rect(Rect2(0, 370, 1119, 170), Color("213348"))
	for i in range(-12, 13):
		deck.draw_line(Vector2(560 + i * 52, 370), Vector2(560 + i * 122, 540), Color("354c62"), 2)
	for y in [379, 392, 411, 438, 475, 524]:
		deck.draw_rect(Rect2(0, y, 1119, 2), Color("354c62"))
	deck.draw_rect(Rect2(0, 371, 1119, 3), Color("5ecfc2"))
	for i in range(29):
		deck.draw_rect(Rect2(140 + 27 * i, 514, 15, 3), Color("e9b978"))
	deck.draw_rect(Rect2(0, 536, 1119, 2), Color("344556"))
