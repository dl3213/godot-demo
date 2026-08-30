class_name GameHUD extends CanvasLayer

## DNF 风格 HUD 战斗界面
##
## 静态节点树预制于 GameHUD.tscn，脚本负责行为绑定与动态更新。
## 鸭子类型接口：bind_player(player) 需 player 含 hp_changed/mp_changed/sp_changed/died 信号 + stats 属性。

# ═══════════════════════════════════════════════════════
# 持久化单例
# ═══════════════════════════════════════════════════════

static var instance: GameHUD

# ═══════════════════════════════════════════════════════
# 引用（鸭子类型）
# ═══════════════════════════════════════════════════════

var _player: Node  # duck-typed, 必须含 stats + hp_changed 信号

# ── 填充条（动态宽度） ──
@onready var _hp_bar_slot: ColorRect = $Bar/LeftCluster/HpBarSlot
@onready var _hp_bar_fill: ColorRect = $Bar/LeftCluster/HpBarFill
@onready var _mp_bar_slot: ColorRect = $Bar/RightCluster/MpBarSlot
@onready var _mp_bar_fill: TextureRect = $Bar/RightCluster/MpBarFill
@onready var _sp_bar_slot: ColorRect = $Bar/CenterCluster/SpBarSlot
@onready var _sp_bar_fill: TextureRect = $Bar/CenterCluster/SpBarFill

# ── 数值标签 ──
@onready var _hp_value_label: Label = $Bar/LeftCluster/HpValueLabel
@onready var _mp_value_label: Label = $Bar/RightCluster/MpValueLabel
@onready var _lv_label: Label = $Bar/LeftCluster/LvLabel
@onready var _char_name_label: Label = $Bar/CenterCluster/CharNameLabel
@onready var _atk_speed_label: Label = $Bar/CenterCluster/AtkSpeedLabel

# ── 容器 ──
@onready var _buff_row: HBoxContainer = $Bar/CenterCluster/BuffRow
@onready var _skill_slot_row: HBoxContainer = $Bar/CenterCluster/SkillSlotRow

# ═══════════════════════════════════════════════════════
# 生命周期
# ═══════════════════════════════════════════════════════

func _ready() -> void:
	instance = self
	hide()


func _process(_delta: float) -> void:
	if _player and not is_instance_valid(_player):
		_player = null
		hide()


# ═══════════════════════════════════════════════════════
# 绑定玩家
# ═══════════════════════════════════════════════════════

func bind_player(player: Node) -> void:
	if not player.has_signal("hp_changed"):
		push_error("GameHUD: target has no hp_changed signal")
		return
	if not "stats" in player:
		push_error("GameHUD: target has no stats property")
		return

	# 解除旧绑定
	if _player:
		if is_instance_valid(_player):
			if _player.hp_changed.is_connected(_on_hp_changed):
				_player.hp_changed.disconnect(_on_hp_changed)
			if _player.mp_changed.is_connected(_on_mp_changed):
				_player.mp_changed.disconnect(_on_mp_changed)
			if _player.sp_changed.is_connected(_on_sp_changed):
				_player.sp_changed.disconnect(_on_sp_changed)
			if _player.died.is_connected(_on_player_died):
				_player.died.disconnect(_on_player_died)

	_player = player

	if not _player.stats:
		push_warning("GameHUD: player has no stats")
		return

	player.hp_changed.connect(_on_hp_changed)
	player.mp_changed.connect(_on_mp_changed)
	player.sp_changed.connect(_on_sp_changed)
	player.died.connect(_on_player_died)

	# 初始同步
	_on_hp_changed(0, _player.stats.hp, _player.stats.hp_max)
	_on_mp_changed(0, _player.stats.mp, _player.stats.mp_max)
	_on_sp_changed(0, _player.stats.sp, _player.stats.sp_max)

	# 等级
	var lv: int = 1
	if "level" in _player:
		lv = int(_player.level)
	_lv_label.text = "Lv %d" % lv

	# 角色名
	_char_name_label.text = str(_player.name)

	# 攻击速度
	if "attack_speed" in _player.stats:
		var spd: float = _player.stats.attack_speed
		_atk_speed_label.text = "攻速 %.0f%%" % (spd * 100.0)
	else:
		_atk_speed_label.text = "攻击速度"

	show()


# ═══════════════════════════════════════════════════════
# 信号响应
# ═══════════════════════════════════════════════════════

func _on_hp_changed(_old: float, new_val: float, max_val: float) -> void:
	if _hp_bar_fill == null or _hp_bar_slot == null:
		return
	if max_val <= 0:
		return
	var ratio := clampf(new_val / max_val, 0.0, 1.0)
	_hp_bar_fill.size.x = _hp_bar_slot.size.x * ratio
	_hp_bar_fill.visible = ratio > 0.0
	if _hp_value_label:
		_hp_value_label.text = "%d/%d" % [int(new_val), int(max_val)]


func _on_mp_changed(_old: float, new_val: float, max_val: float) -> void:
	if _mp_bar_fill == null or _mp_bar_slot == null:
		return
	if max_val <= 0:
		return
	var ratio := clampf(new_val / max_val, 0.0, 1.0)
	_mp_bar_fill.size.x = _mp_bar_slot.size.x * ratio
	_mp_bar_fill.visible = ratio > 0.0
	if _mp_value_label:
		_mp_value_label.text = "%d" % int(new_val)


func _on_sp_changed(_old: float, new_val: float, max_val: float) -> void:
	if _sp_bar_fill == null or _sp_bar_slot == null:
		return
	if max_val <= 0:
		return
	var ratio := clampf(new_val / max_val, 0.0, 1.0)
	_sp_bar_fill.size.x = _sp_bar_slot.size.x * ratio
	_sp_bar_fill.visible = ratio > 0.0


func _on_player_died() -> void:
	if _hp_bar_fill:
		_hp_bar_fill.visible = false
	if _mp_bar_fill:
		_mp_bar_fill.visible = false
	if _sp_bar_fill:
		_sp_bar_fill.visible = false


# ═══════════════════════════════════════════════════════
# Buff 管理（运行时动态增删）
# ═══════════════════════════════════════════════════════

func add_buff_icon(icon: Texture2D, tooltip: String = "") -> TextureRect:
	var tex_rect := TextureRect.new()
	tex_rect.texture = icon
	tex_rect.custom_minimum_size = Vector2(16, 16)
	tex_rect.expand_mode = 1
	tex_rect.stretch_mode = 5  # KEEP_ASPECT_CENTERED
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if tooltip != "":
		tex_rect.tooltip_text = tooltip
	_buff_row.add_child(tex_rect)
	return tex_rect


func clear_buffs() -> void:
	for child in _buff_row.get_children():
		child.queue_free()
