class_name GameHUD extends CanvasLayer
## 底部战斗 HUD（70 版样式：HP球+物品栏+菜单+技能栏+MP 球）
## 节点全静态（GameHUD.tscn），本脚本负责玩家绑定、显隐管理，以及 HP/MP 数值显示。
## 数值经玩家属性 API 读取（get_hp/get_hp_max/get_mp/get_mp_max），并订阅 hp_changed/mp_changed 实时刷新。

static var instance: GameHUD

var _player: Node = null

@onready var _hp_label: Label = $HPGroup/Socket/Value
@onready var _mp_label: Label = $MPGroup/Socket/Value


func _ready() -> void:
	instance = self
	# 保持可见（F6 单独运行 GameHUD.tscn 直接显示）；绑定后由玩家生命周期控制显示/隐藏
	_refresh_values()


## 场景生成玩家后调用（_player 可为 null，容错）
func bind_player(player: Node) -> void:
	_disconnect_player()
	_player = player
	if not is_instance_valid(_player):
		return
	if _player.has_signal("hp_changed"):
		_player.hp_changed.connect(_on_hp_changed)
	if _player.has_signal("mp_changed"):
		_player.mp_changed.connect(_on_mp_changed)
	show()
	_refresh_values()


## 静态入口：取/建单例并绑定玩家（收敛各场景 _bind_hud 重复逻辑，2026-09-02）
static func ensure_bound(player: Node) -> void:
	var hud = instance if is_instance_valid(instance) else null
	if hud == null:
		hud = preload("res://main/ui/GameHUD/GameHUD.tscn").instantiate()
		player.get_tree().root.add_child(hud)
	if player and is_instance_valid(player):
		hud.bind_player(player)


func _disconnect_player() -> void:
	if not is_instance_valid(_player):
		return
	if _player.has_signal("hp_changed") and _player.hp_changed.is_connected(_on_hp_changed):
		_player.hp_changed.disconnect(_on_hp_changed)
	if _player.has_signal("mp_changed") and _player.mp_changed.is_connected(_on_mp_changed):
		_player.mp_changed.disconnect(_on_mp_changed)


func _on_hp_changed(_old_value: float, new_value: float, max_value: float) -> void:
	_set_value(_hp_label, new_value, max_value)


func _on_mp_changed(_old_value: float, new_value: float, max_value: float) -> void:
	_set_value(_mp_label, new_value, max_value)


## 从玩家属性 API 拉取一次 HP/MP 并刷新（绑定/重绑时调用）
func _refresh_values() -> void:
	if not is_instance_valid(_player):
		return
	var hp := 0.0
	var hp_max := 0.0
	var mp := 0.0
	var mp_max := 0.0
	if _player.has_method("get_hp"):
		hp = _player.get_hp()
		hp_max = _player.get_hp_max()
	if _player.has_method("get_mp"):
		mp = _player.get_mp()
		mp_max = _player.get_mp_max()
	_set_value(_hp_label, hp, hp_max)
	_set_value(_mp_label, mp, mp_max)


func _set_value(label: Label, value: float, max_value: float) -> void:
	if label == null:
		return
	label.text = "%d/%d" % [roundi(value), roundi(max_value)]


func _process(_delta: float) -> void:
	if _player == null:
		return  # 未绑定（含单独预览）：保持可见
	if not is_instance_valid(_player):
		hide()
		_player = null
