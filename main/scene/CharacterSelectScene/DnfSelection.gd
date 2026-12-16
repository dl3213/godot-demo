extends Control
## 90us 的编号只用于选角展示。浏览转职不写存档，不改技能树或游戏内职业。
const GOLD := Color("ebcc8f")
const ASSET_ROOT := "res://assets/dnf90us"
const PACK := ASSET_ROOT + "/sprite_interface2_charactercreate.NPK"
const IMG_DIR := "sprite/interface2/charactercreate/"
const WEAPON := {"短剑": 0, "太刀": 1, "巨剑": 3, "光剑": 4, "左轮枪": 10, "自动手枪": 11, "步枪": 12, "手炮": 13, "手弩": 14}
const DIFFICULTY := {"新手": 9, "普通": 10, "熟练": 11}
const DAMAGE := {"物理": 12, "魔法": 13, "物理/魔法": 52}

var _reader: DnfNpkReader
var _images: Dictionary = {}
var _textures: Dictionary = {}
var _ui: Dictionary
var _base_clip := ""
var _slot := 0


func _ready() -> void:
	$Start.draw.connect(_draw_trim)
	for index in $Branches.get_child_count():
		var button := $Branches.get_child(index) as BaseButton
		button.pressed.connect(_toggle_branch.bind(index + 1))
	# 选角界面和立绘共用项目目录，不查找客户端安装路径。
	$Backdrop.asset_root = ASSET_ROOT
	_reader = DnfRuntimeAssets.npk(PACK)
	if _reader == null:
		push_warning("缺少选角界面素材包：" + PACK)
		return
	$Details/Grid.texture = _texture("charactercreate2", 8)
	$Details/Slots.texture = _texture("charactercreate2", 26)


func _texture(file: String, index: int) -> Texture2D:
	if _reader == null:
		return null
	var key := "%s:%d" % [file, index]
	if not _textures.has(key):
		if not _images.has(file):
			_images[file] = _reader.read_bytes(IMG_DIR + file + ".img")
		var frame := DnfImgDecoder.decode_frame(_images[file], index)
		# 保留 IMG 裁边前的原点，六维数值和网格共用 169×133 画布。
		_textures[key] = DnfRuntimeAssets._canvas_texture(frame)
		if _textures[key] == null:
			push_warning("选角素材缺帧：" + key)
	return _textures[key]


func _button_frames(button: TextureButton, file: String, first: int) -> void:
	button.texture_normal = _texture(file, first)
	button.texture_hover = _texture(file, first + 1)
	button.texture_pressed = _texture(file, first + 2)
	button.texture_disabled = _texture(file, first + 3)


func setup_portrait(button: TextureButton, data: Dictionary) -> void:
	_button_frames(button, "character_btn", int(data.selection_ui.portrait))


func show_character(data: Dictionary) -> void:
	_ui = data.selection_ui
	_base_clip = data.selection_background
	$Title.texture = _texture("character_title", int(_ui.title))
	# 转职顺序使用 90us 的展示顺序。女鬼剑的暗殿骑士排第二，不能直接使用技能树下标。
	for i in range(1, _ui.profiles.size()):
		var button := $Branches.get_child(i - 1) as TextureButton
		button.tooltip_text = _ui.profiles[i].name
		_button_frames(button, "character_btn_classchange", int(_ui.buttons) + (i - 1) * 4)
		$Backdrop.queue_clip(_branch_clip(i))
	$Branches/Extra.visible = _ui.has("missing_preview")
	if $Branches/Extra.visible:
		$Branches/Extra.text = _ui.missing_preview.name
		$Branches/Extra.tooltip_text = _ui.missing_preview.reason
	_show_profile(0)


func _branch_clip(slot: int) -> String:
	return "%s_%d.avi" % [_base_clip.get_basename(), slot]


func _toggle_branch(slot: int) -> void:
	_show_profile(0 if _slot == slot else slot)


func _show_profile(slot: int) -> void:
	_slot = slot
	for i in $Branches.get_child_count():
		($Branches.get_child(i) as BaseButton).set_pressed_no_signal(i + 1 == slot)
	var missing: bool = slot >= _ui.profiles.size()
	$Missing.visible = missing
	$Details.visible = not missing
	$Description.visible = not missing
	if missing:
		$Missing.text = "%s · %s" % [_ui.missing_preview.name, _ui.missing_preview.reason]
		push_warning($Missing.text)
		$Backdrop.select_clip("")
		return

	var profile: Dictionary = _ui.profiles[slot]
	var index := int(_ui.text) + slot
	$Description.texture = _texture("character_text", index)
	$Details/Status.texture = _texture("characterstatus", index)
	$Details/Difficulty.texture = _texture("charactercreate2", DIFFICULTY[profile.difficulty])
	$Details/WeaponIcon.texture = _texture("weaponicon", WEAPON[profile.weapon])
	$Details/Weapon.text = profile.weapon
	$Details/DamageIcon.texture = _texture("charactercreate2", DAMAGE[profile.damage])
	$Details/Damage.text = profile.damage if profile.damage == "物理/魔法" else profile.damage + "攻击力"
	$Backdrop.select_clip(_base_clip if slot == 0 else _branch_clip(slot), slot == 0)


func _draw_trim() -> void:
	var button: Button = $Start
	button.draw_rect(Rect2(Vector2(4, 4), button.size - Vector2(8, 8)), Color(GOLD, 0.4), false)
	for x: float in [19.0, button.size.x - 19]:
		_diamond(button, Vector2(x, button.size.y * 0.5), 3.5)


func _diamond(canvas: CanvasItem, center: Vector2, radius: float) -> void:
	var x := Vector2.RIGHT * radius
	var y := Vector2.DOWN * radius
	canvas.draw_colored_polygon(PackedVector2Array([center - x, center - y, center + x, center + y]), GOLD)
