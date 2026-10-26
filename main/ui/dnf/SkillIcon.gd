extends Button
const Explanation := preload("res://main/ui/dnf/ExplanationTooltip.gd")
## 技能目录静态格子；仅已接入且属于当前职业的主动技能可拖拽。
var player: Node = null
var skill_key: String = ""
var available: bool = false
var _disabled_material: Material = null

func configure(owner_player: Node, key: String, texture: Texture2D, enabled: bool, title: String, disabled_texture: Texture2D = null) -> void:
	player = owner_player
	skill_key = key
	available = enabled
	disabled = not enabled
	$Icon.texture = texture if enabled or disabled_texture == null else disabled_texture
	if _disabled_material == null:
		_disabled_material = $Icon.material
	$Icon.material = null if enabled or disabled_texture != null else _disabled_material
	$State.text = "可用" if enabled else "未接入"
	Explanation.bind_skill(self,player,key)

func _get_drag_data(_at_position: Vector2) -> Variant:
	if not available or not is_instance_valid(player) or not player.is_skill_available(skill_key):
		return null
	var preview := TextureRect.new()
	preview.texture = $Icon.texture
	preview.custom_minimum_size = Vector2(32, 32)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	set_drag_preview(preview)
	return {"dnf_skill_player": player.get_instance_id(), "skill_key": skill_key}
