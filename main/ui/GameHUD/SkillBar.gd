class_name SkillBar extends Control
## 技能快捷栏：12 槽对应键盘 Q W E R T Y（上排）/ A S D F G H（下排）。
## 当前阶段只做「按键 → 槽位事件」绑定：按键触发本槽的 skill_triggered 信号 + 高亮反馈。
## 技能施放逻辑后续完善（消费方 connect skill_triggered 即可）。

## 槽位按键触发时发出（action = 输入动作名如 "skill_q"；slot = 对应槽节点）
signal skill_triggered(action: String, slot: Control)

## 槽位按键松开时发出（蓄力技能需要"按住蓄力 / 松开施放"，如拔刀斩按 F）
signal skill_released(action: String, slot: Control)

## 输入动作 → 槽节点名（顺序对应 6 列 × 2 行）
const KEY_SLOTS: Dictionary = {
	"skill_q": "SlotQ", "skill_w": "SlotW", "skill_e": "SlotE",
	"skill_r": "SlotR", "skill_t": "SlotT", "skill_y": "SlotY",
	"skill_a": "SlotA", "skill_s": "SlotS", "skill_d": "SlotD",
	"skill_f": "SlotF", "skill_g": "SlotG", "skill_h": "SlotH",
}


func _ready() -> void:
	set_process_unhandled_input(true)


func _unhandled_input(event: InputEvent) -> void:
	for action: String in KEY_SLOTS:
		if event.is_action_pressed(action, false):
			trigger_slot(action)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_released(action):
			release_slot(action)
			get_viewport().set_input_as_handled()
			return


## 触发指定槽（输入路径与其他系统均可调用）
func trigger_slot(action: String) -> void:
	var slot_name: String = KEY_SLOTS.get(action, "")
	var slot := get_node_or_null("Slots/%s" % slot_name) as Control
	skill_triggered.emit(action, slot)
	if slot != null:
		_flash(slot)


## 松开指定槽（蓄力技能"松开施放"）：只发事件，不做高亮
func release_slot(action: String) -> void:
	var slot_name: String = KEY_SLOTS.get(action, "")
	var slot := get_node_or_null("Slots/%s" % slot_name) as Control
	skill_released.emit(action, slot)


## 触发反馈：槽短暂高亮
func _flash(slot: Control) -> void:
	var tw := slot.create_tween()
	slot.modulate = Color(1.5, 1.5, 0.9, 1.0)
	tw.tween_property(slot, "modulate", Color.WHITE, 0.12)
