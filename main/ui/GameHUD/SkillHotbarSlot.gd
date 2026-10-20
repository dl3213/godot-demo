extends ColorRect
## 槽节点静态挂载；拖放只接受当前绑定玩家且仍可用的技能。
var player: Node = null
var action: String = ""
var skill_key: String = ""

func configure(owner_player: Node, input_action: String, key: String, texture: Texture2D) -> void:
	player = owner_player
	action = input_action
	skill_key = key
	$Icon.texture = texture
	$Icon.visible = texture != null
	tooltip_text = "拖入技能；右键移除" if key.is_empty() else "%s\n拖动交换；右键移除" % player._get_skills_json()[key].get("name", "")

func _get_drag_data(_at_position: Vector2) -> Variant:
	if not is_instance_valid(player) or not player.is_skill_available(skill_key):
		return null
	var preview := TextureRect.new()
	preview.texture = $Icon.texture
	preview.custom_minimum_size = Vector2(30, 30)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	set_drag_preview(preview)
	return {"dnf_skill_player": player.get_instance_id(), "skill_key": skill_key, "source_action": action}

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not is_instance_valid(player) or not data is Dictionary:
		return false
	if data.get("dnf_skill_player", 0) != player.get_instance_id():
		return false
	var key: String = str(data.get("skill_key", ""))
	if not player.is_skill_available(key):
		return false
	var source: String = str(data.get("source_action", ""))
	return source.is_empty() or player.get_hotbar().get(source, "") == key

func _drop_data(at_position: Vector2, data: Variant) -> void:
	if _can_drop_data(at_position, data):
		player.assign_hotbar_skill(action, str(data.skill_key), str(data.get("source_action", "")))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if is_instance_valid(player):
			player.clear_hotbar_skill(action)
		accept_event()
