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

	show()


# ═══════════════════════════════════════════════════════
# 信号响应
# ═══════════════════════════════════════════════════════

func _on_hp_changed(_old: float, new_val: float, max_val: float) -> void:
	pass  # 留空等你加填充/数字节点后扩展


func _on_mp_changed(_old: float, new_val: float, max_val: float) -> void:
	pass


func _on_sp_changed(_old: float, new_val: float, max_val: float) -> void:
	pass


func _on_player_died() -> void:
	pass
