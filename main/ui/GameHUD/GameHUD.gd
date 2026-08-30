class_name GameHUD extends CanvasLayer
## 底部战斗 HUD（70 版样式：HP球+物品栏+菜单+技能栏+MP 球）
## 节点全静态（GameHUD.tscn），本脚本只做绑定与数值刷新。

static var instance: GameHUD

var _player: Node = null


func _ready() -> void:
	instance = self
	# 保持可见（F6 单独运行 GameHUD.tscn 直接显示）；绑定后由玩家生命周期控制显示/隐藏


## 场景生成玩家后调用（_player 可为 null，容错）
func bind_player(player: Node) -> void:
	_player = player
	if not is_instance_valid(_player):
		return
	show()
	_update_values()


func _process(_delta: float) -> void:
	if _player == null:
		return  # 未绑定（含单独预览）：保持可见
	if not is_instance_valid(_player):
		hide()
		_player = null
		return
	_update_values()


func _update_values() -> void:
	var stats = _player.get("_stats") if is_instance_valid(_player) else null
	if stats == null:
		return
	var lvl := get_node_or_null("HPGroup/Level") as Label
	if lvl:
		lvl.text = "Lv.%d" % int(stats.get("level", 1))
	var count := get_node_or_null("Items/ItemCount") as Label
	if count:
		count.text = "%d/%d" % [int(stats.get("hp", 0)), int(stats.get("hp_max", 0))]
