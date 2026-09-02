class_name GameHUD extends CanvasLayer
## 底部战斗 HUD（70 版样式：HP球+物品栏+菜单+技能栏+MP 球）
## 节点全静态（GameHUD.tscn），本脚本只做玩家绑定与显隐管理。
## 数值显示暂不做（2026-08-31 移除 Lv/SP/经验条）；原 _update_values 死代码已删（2026-09-02）。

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


func _process(_delta: float) -> void:
	if _player == null:
		return  # 未绑定（含单独预览）：保持可见
	if not is_instance_valid(_player):
		hide()
		_player = null