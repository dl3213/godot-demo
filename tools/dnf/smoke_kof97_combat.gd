extends "res://tools/dnf/Kof97Smoke.gd"
## 实际按键 → 归档帧 → HitBox 查询 → 训练沙包 HurtBox → 反馈。测试不直接发伤害。
const Stage := preload("res://main/player/Kof97/Kof97Trial.gd")
const Fighter := preload("res://main/player/Kof97/Kof97Character.gd")
const TRIAL := preload("res://main/player/Kof97/Kof97Trial.tscn")
const CHARACTER := preload("res://main/player/Kof97/Kof97Character.tscn")

var stage: Stage
var actor: Fighter
var hits: Array[Vector2i] = []
var damage: Array[float] = []
var hit_sounds: Array[String] = []


func _on_sfx(stream: AudioStream, _volume: float, _pan: float) -> void:
	var path := stream.resource_path
	if path.begins_with("res://assets/kof97/") or path.begins_with("res://main/enemy/sound/hit/"):
		hit_sounds.append(path.get_file())


func _check(ok: bool, title: String) -> void:
	if not ok:
		fail += 1
		push_error("KOF97 %s  act=%d frame=%d hits=%s" % [title, actor.act_id, actor.clock.index, hits])


func _resolved(target: Node, amount: float, snapshot: Dictionary) -> void:
	_check(target == stage.dummy.hurt_box and HitFeedback.source_actor(snapshot) == actor, "结算来源和目标")
	_check(int(snapshot.act) == actor.act_id and Vector2(snapshot.point) != Vector2.ZERO, "动作与交叠点")
	hits.append(Vector2i(actor.act_id, actor.clock.index))
	_check(not damage.is_empty() and damage.back() == amount, "受击信号先于结算且数值一致")


func _run() -> void:
	stage = TRIAL.instantiate() as Stage
	root.get_node("SceneManager").call("goto", stage, "kof97_trial")
	actor = stage.actor
	await _ticks(2)
	_check(actor.error.is_empty() and actor.combat.hurt.find_children("*", "CollisionShape2D", false, false).size() == 2, "两个待机身体槽")
	if fail:
		quit(1)
		return
	actor.combat.hit.hit_resolved.connect(_resolved)
	root.get_node("EventBus").sfx_play_stream.connect(_on_sfx)
	stage.dummy.hurt_box.damage_received.connect(func(amount: float, _push: Vector2) -> void: damage.append(amount))
	_check(actor.combat.hit.collision_layer == CombatLayers.PLAYER_ATTACK and actor.combat.hurt.collision_layer == CombatLayers.PLAYER_HURT, "攻防层")
	await _ticks(roundi(fps * 0.5))
	_check(not actor.combat.shape_of("damage").disabled and hits.is_empty(), "待机保持身体槽且无攻击")
	_check(not actor.debug_node.visible and not actor.combat.visible, "训练场默认收起调试信息")
	await _tap_key(KEY_F3)
	_check(actor.debug_node.visible and "ACT 000" in actor.debug_node.text and actor.combat.visible and actor.special.visible and stage.dummy.hurt_box.visible, "F3 展开面板及判定框")
	var backdrop := stage.get_node("%Backdrop") as Node2D
	for painter: Node2D in [actor.combat, actor.special]:
		_check(backdrop.z_index < painter.z_index and painter.z_index < actor.body.z_index, "判定框位于训练场背景与人物之间")
	await _tap_key(KEY_F1)
	_check(actor.debug_node.visible and not actor.combat.visible and not actor.special.visible and not stage.dummy.hurt_box.visible, "F1 单独关闭判定框")
	await _tap_key(KEY_F3)
	_check(not actor.debug_node.visible and not actor.combat.visible, "F3 收起后继续验证命中")
	await _tap("attack")
	_check(hits.is_empty(), "第一拳前摇不命中")
	await _tap("attack")
	await _ticks(ceili(fps * 0.17))
	_check(stage.dummy.animated_sprite.animation == &"damage", "沙包真实受击动画")
	await _tap("attack")
	await _ticks(fps)
	_check(hits == [Vector2i(81, 1), Vector2i(91, 4), Vector2i(86, 3)], "每段只命中有效帧一次")
	_check(damage == [35.0, 55.0, 70.0] and stage.hit_count == 3 and stage.total_damage == 160, "真实三段伤害")
	_check(hit_sounds == ["1a11.wav", "1a12.wav", "1a13.wav"], "三段命中按强度选音，沙包无额外斩击声")
	hit_sounds.clear()
	_check(stage.dummy.stats.hp == stage.dummy.stats.hp_max and actor.combat.shape_of("attack").disabled, "沙包无限血与收招关盒")
	stage._reset()
	_check(stage.hit_count == 0 and stage.total_damage == 0 and not stage.get_node("%Damage").visible, "复位清空统计")
	actor.position.x -= 220
	await _tap("attack")
	await _ticks(fps)
	_check(hits.size() == 3, "远距离挥空")
	stage._reset()
	actor.position.y += actor.combat.hit.depth_limit + 1
	await _tap("attack")
	await _ticks(fps)
	_check(hits.size() == 3, "纵深错开不命中")
	stage._reset()
	actor.position.x = stage.dummy.position.x + 130
	await _tap("attack")
	await _ticks(fps)
	_check(hits.size() == 3, "背向不命中")
	_check(hit_sounds.is_empty(), "远距、纵深偏离和背向挥空不播命中音")
	stage._show_boxes(true)
	Input.action_press("left")
	await _tap("attack")
	Input.action_release("left")
	await _ticks(fps)
	_check(hits.size() == 4 and stage.total_damage == 35, "镜像命中与判定盒显示")
	stage._reset()
	await _tap("jump")
	await _tap("attack")
	await _ticks(fps)
	_check(hits.size() == 5 and hits.back() == Vector2i(97, 2) and stage.total_damage == 45, "空中踢只命中一次")
	_check(hit_sounds == ["1a11.wav", "1a12.wav"], "反向第一拳和空中踢各播一次")
	stage._reset()
	await _tap("attack")
	await _ticks(ceili(fps * 0.09) - 1)
	_check(stage.hit_count == 1, "复位前处于攻击窗")
	stage._reset()
	await _ticks(3)
	_check(stage.hit_count == 0 and actor.combat.shape_of("attack").disabled, "复位无延迟旧命中")
	await _test_interrupt()
	await _finish("COMBAT")


func _test_interrupt() -> void:
	# 仅测试场景添加第二名角色，改用敌方攻击层，仍由原动作帧和真实形状触发受击。
	var other := CHARACTER.instantiate() as Fighter
	other.position = Vector2(320, 454)
	stage.get_node("%Deck").add_child(other)
	other.combat.hit.collision_layer = CombatLayers.ENEMY_ATTACK
	other.combat.hit.collision_mask = CombatLayers.PLAYER_HURT
	actor.position = Vector2(420, 454)
	await _ticks(2)
	await _tap("attack")
	await _tap("attack")
	await _ticks(ceili(fps * 0.14))
	_check(actor.received_damage == 35 and actor.state == "hurt", "角色真实受击")
	_check(other.received_damage == 0, "攻击者不误伤自身")
	_check(actor.combo_step == 0 and not actor.queued and actor.combat.shape_of("attack").disabled, "受击中断连段并关盒")
	await _ticks(fps)
	_check(actor.state == "idle" and actor.received_damage == 35, "受击恢复且不重复承伤")
	other.queue_free()
	stage._reset()
	_check(actor.received_damage == 0, "复位清空承伤")
