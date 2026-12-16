extends CanvasLayer
## 底部战斗 HUD（70 版样式：HP球+物品栏+菜单+技能栏+MP 球）—— **autoload（2026-10-03 收口）**。
## 节点全静态（GameHUD.tscn），本脚本负责玩家绑定、显隐管理，以及 HP/MP 数值显示。
## 数值经玩家属性 API 读取（get_hp/get_hp_max/get_mp/get_mp_max），并订阅 hp_changed/mp_changed 实时刷新。
##
## 旧实现：`main.gd` 手动 instantiate 挂 tree.root + `static var instance` 当单例（第 4 种单例机制）；
## 现改为 autoload scene（`project.godot` 指向 GameHUD.tscn）：引擎启动即常驻，各场景直接 `GameHUD.ensure_bound(player)`。

var _player: Node = null
## 快捷栏映射（action 名如 "skill_q" → skill key），随玩家绑定刷新
var _hotbar: Dictionary = {}
var _pressed_skills: Dictionary = {}
var _buff_bar: Control = null

const BuffBarScene := preload("res://main/ui/GameHUD/BuffBar.gd")

@onready var _hp_label: Label = $HPGroup/Socket/Value
@onready var _mp_label: Label = $MPGroup/Socket/Value
@onready var _skill_bar: Node = $SkillBar


func _ready() -> void:
	# autoload 启动时没有玩家；F6 独立实例保留 HUD 预览。
	var preview := get_tree().root.get_node_or_null("GameHUD") != self
	visible = preview
	_skill_bar.set_process_unhandled_input(preview)
	if _skill_bar != null and _skill_bar.has_method("refresh_hotbar"):
		_skill_bar.refresh_hotbar({})
	_refresh_values()


## 场景生成玩家后调用（_player 可为 null，容错）
func bind_player(player: Node) -> void:
	clear_player()
	_player = player
	if not is_instance_valid(_player):
		return
	_player.tree_exiting.connect(clear_player)
	if _player.has_signal("hp_changed"):
		_player.hp_changed.connect(_on_hp_changed)
	if _player.has_signal("mp_changed"):
		_player.mp_changed.connect(_on_mp_changed)
	if _player.has_signal("hotbar_changed"):
		_player.hotbar_changed.connect(_refresh_hotbar)
	if _player.has_method("get_hotbar"):
		_hotbar = _player.get_hotbar()
	if _skill_bar != null and _skill_bar.has_method("refresh_hotbar"):
		_skill_bar.refresh_hotbar(_hotbar, _player)
	if _skill_bar != null and _skill_bar.has_signal("skill_triggered") \
			and not _skill_bar.skill_triggered.is_connected(_on_skill_triggered):
		_skill_bar.skill_triggered.connect(_on_skill_triggered)
	if _skill_bar != null and _skill_bar.has_signal("skill_released") \
			and not _skill_bar.skill_released.is_connected(_on_skill_released):
		_skill_bar.skill_released.connect(_on_skill_released)
	show()
	$NpcDialogue.bind_player(_player)
	_skill_bar.set_process_unhandled_input(true)
	_bind_buff_bar()
	_refresh_values()


## 增益图标条：首次绑定时创建，换角/重绑只重新 setup（不重复建节点）。
func _bind_buff_bar() -> void:
	if _buff_bar == null or not is_instance_valid(_buff_bar):
		_buff_bar = BuffBarScene.new()
		add_child(_buff_bar)
		_buff_bar.position = Vector2(150, 18)
	_buff_bar.call("setup", _player)
	_buff_bar.show()


## 场景入口（唯一）：绑定玩家。收口为 autoload 后本节点即常驻 HUD，不再需要"取/建单例"分支。
func ensure_bound(player: Node) -> void:
	if player and is_instance_valid(player):
		bind_player(player)


## 场景切换前/玩家出树时立即解绑，避免旧 HUD 留到下一帧或暂停期间。
func clear_player() -> void:
	$ExplanationTooltip.dismiss()
	$NpcDialogue.clear_player()
	_disconnect_player()
	if _buff_bar != null and is_instance_valid(_buff_bar):
		_buff_bar.call("clear")
		_buff_bar.hide()
	_player = null
	hide()
	_skill_bar.set_process_unhandled_input(false)


func _disconnect_player() -> void:
	_release_pressed_skills()
	if _skill_bar != null and _skill_bar.has_signal("skill_triggered") \
			and _skill_bar.skill_triggered.is_connected(_on_skill_triggered):
		_skill_bar.skill_triggered.disconnect(_on_skill_triggered)
	if _skill_bar != null and _skill_bar.has_signal("skill_released") \
			and _skill_bar.skill_released.is_connected(_on_skill_released):
		_skill_bar.skill_released.disconnect(_on_skill_released)
	_hotbar = {}
	# 清空图标，避免换角/解绑后残留上一个角色的技能图标
	if _skill_bar != null and _skill_bar.has_method("refresh_hotbar"):
		_skill_bar.refresh_hotbar({})
	if not is_instance_valid(_player):
		return
	if _player.has_signal("hotbar_changed") and _player.hotbar_changed.is_connected(_refresh_hotbar):
		_player.hotbar_changed.disconnect(_refresh_hotbar)
	if _player.tree_exiting.is_connected(clear_player):
		_player.tree_exiting.disconnect(clear_player)
	if _player.has_signal("hp_changed") and _player.hp_changed.is_connected(_on_hp_changed):
		_player.hp_changed.disconnect(_on_hp_changed)
	if _player.has_signal("mp_changed") and _player.mp_changed.is_connected(_on_mp_changed):
		_player.mp_changed.disconnect(_on_mp_changed)


func _on_hp_changed(_old_value: float, new_value: float, max_value: float) -> void:
	_set_value(_hp_label, new_value, max_value)


func _on_mp_changed(_old_value: float, new_value: float, max_value: float) -> void:
	_set_value(_mp_label, new_value, max_value)


## 技能快捷栏按键：action → skill key → 玩家施放（含 growtype 合法性判定，见玩家 try_cast_skill_key）
func _on_skill_triggered(action: String, _slot: Control) -> void:
	if not is_instance_valid(_player) or not _player.has_method("try_cast_skill_key"):
		return
	var skill_key: String = _hotbar.get(action, "")
	if skill_key.is_empty():
		return
	_pressed_skills[action] = skill_key
	_player.try_cast_skill_key(skill_key)


## 快捷栏松开：蓄力技能"松开施放"（如拔刀斩按住 F 蓄力、松开拔刀）
func _on_skill_released(action: String, _slot: Control) -> void:
	if not is_instance_valid(_player) or not _player.has_method("release_skill_key"):
		return
	var skill_key: String = _pressed_skills.get(action, "")
	_pressed_skills.erase(action)
	if skill_key.is_empty():
		return
	_player.release_skill_key(skill_key)


func _release_pressed_skills() -> void:
	if is_instance_valid(_player) and not _player.is_queued_for_deletion() and _player.has_method("release_skill_key"):
		for key: String in _pressed_skills.values():
			_player.release_skill_key(key)
	_pressed_skills.clear()


func _refresh_hotbar() -> void:
	_release_pressed_skills()
	if not is_instance_valid(_player):
		return
	_hotbar = _player.get_hotbar()
	_skill_bar.refresh_hotbar(_hotbar, _player)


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
	# 资源球宽 56px。按上限位数固定字号，受击和回复时不跳变。
	var size := 9 if max_value >= 10000.0 else (10 if max_value >= 1000.0 else 12)
	if label.get_theme_font_size("font_size") != size:
		label.add_theme_font_size_override("font_size", size)
	# 城镇展示角色尚无战斗属性，不把空值显示为耗尽的资源池。
	label.text = "%d/%d" % [roundi(value), roundi(max_value)] if max_value > 0.0 else "—"


func _process(_delta: float) -> void:
	if _player == null:
		return
	if not is_instance_valid(_player):
		clear_player()
