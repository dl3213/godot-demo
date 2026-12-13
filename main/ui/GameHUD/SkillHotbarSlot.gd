extends ColorRect
const Explanation := preload("res://main/ui/dnf/ExplanationTooltip.gd")
## 槽节点静态挂载；拖放只接受当前绑定玩家且仍可用的技能。
var player: Node = null
var action: String = ""
var skill_key: String = ""
var cast_enabled: bool = false
var _normal_texture: Texture2D
var _disabled_texture: Texture2D
var _flash_tween: Tween
var _configured: bool = false

func configure(owner_player: Node, input_action: String, key: String, texture: Texture2D, disabled_texture: Texture2D = null) -> void:
	_stop_flash()
	_configured = true
	player = owner_player
	action = input_action
	skill_key = key
	_normal_texture = texture
	_disabled_texture = disabled_texture
	$Icon.texture = texture
	$Icon.visible = texture != null
	Explanation.bind_skill(self,player,key)
	refresh_cast_state()

func _process(_delta: float) -> void:
	refresh_cast_state()

func refresh_cast_state() -> void:
	if not _configured:
		return  # 独立F6场景仍可显示编辑器静态预览。
	cast_enabled = is_instance_valid(player) and not skill_key.is_empty() and player.is_skill_hotbar_enabled(skill_key)
	var texture: Texture2D = _normal_texture if cast_enabled else _disabled_texture
	$Icon.self_modulate = Color(0.5, 0.5, 0.5) if not cast_enabled and texture == _normal_texture else Color.WHITE
	if not cast_enabled:
		_stop_flash()
	if $Icon.texture != texture:
		$Icon.texture = texture
	$Icon.visible = texture != null

func _stop_flash() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	modulate = Color.WHITE

func flash() -> void:
	if not cast_enabled:
		return
	_stop_flash()
	_flash_tween = create_tween()
	modulate = Color(1.5, 1.5, 0.9, 1.0)
	_flash_tween.tween_property(self, "modulate", Color.WHITE, 0.12)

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
