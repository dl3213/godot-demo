class_name GameHUD extends CanvasLayer

## DNF 风格 HUD 战斗界面
##
## UI 节点在 GameHUD.tscn 中预制，编辑器里可视调整。

# ═══════════════════════════════════════════════════════
# 持久化单例
# ═══════════════════════════════════════════════════════

static var instance: GameHUD

# ═══════════════════════════════════════════════════════
# 引用
# ═══════════════════════════════════════════════════════

var _player: Node  # duck-typed, 必须含 stats + hp_changed 信号

# 场景节点引用
@onready var _hp_frame: TextureRect = $HpBar/HpFrame
@onready var _mp_frame: TextureRect = $MpBar/MpFrame
@onready var _sp_fill: TextureRect = $SpBar/SpFill

# 动态填充条（HP/MP 底框贴图之上叠加，tscn 未预制）
var _hp_fill: ColorRect
var _mp_fill: ColorRect

# ═══════════════════════════════════════════════════════
# 生命周期
# ═══════════════════════════════════════════════════════

func _ready() -> void:
	instance = self
	_build_fill_bars()
	hide()


func _build_fill_bars() -> void:
	# HP 填充：对齐 HpFrame（280x56 底框），左侧开始，宽度随 hp 比例
	_hp_fill = ColorRect.new()
	_hp_fill.color = Color(0.85, 0.12, 0.12, 0.9)
	_hp_fill.position = Vector2(3, 3)
	_hp_fill.size = Vector2(_hp_frame.size.x - 6, 12)
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$HpBar.add_child(_hp_fill)

	_mp_fill = ColorRect.new()
	_mp_fill.color = Color(0.15, 0.4, 0.9, 0.9)
	_mp_fill.position = Vector2(3, 3)
	_mp_fill.size = Vector2(_mp_frame.size.x - 6, 12)
	_mp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$MpBar.add_child(_mp_fill)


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

	show()


# ═══════════════════════════════════════════════════════
# 信号响应
# ═══════════════════════════════════════════════════════

func _on_hp_changed(_old: float, new_val: float, max_val: float) -> void:
	if max_val <= 0:
		return
	var ratio := clampf(new_val / max_val, 0.0, 1.0)
	_hp_fill.size.x = (_hp_frame.size.x - 6) * ratio
	_hp_fill.visible = ratio > 0.0


func _on_mp_changed(_old: float, new_val: float, max_val: float) -> void:
	if max_val <= 0:
		return
	var ratio := clampf(new_val / max_val, 0.0, 1.0)
	_mp_fill.size.x = (_mp_frame.size.x - 6) * ratio
	_mp_fill.visible = ratio > 0.0


func _on_sp_changed(_old: float, new_val: float, max_val: float) -> void:
	if max_val <= 0:
		return
	_sp_fill.scale.x = clampf(new_val / max_val, 0.0, 1.0)


func _on_player_died() -> void:
	_hp_fill.visible = false
	_mp_fill.visible = false
	_sp_fill.visible = false
