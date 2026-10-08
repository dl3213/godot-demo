extends Node2D

## 艾尔文防线场景
## 场景树（背景/NPC/墙壁/BGM）在 Elvengard.tscn 中预制
## 本脚本处理运行时动态逻辑：玩家生成、行走边界、摄像机、菜单、BGM 管理

## 行走上边界 Y（玩家身体上限，脚底对齐地面 y=381）
## body_sprite 居中无 offset, 鬼剑士 64×106 半高=53 → 381-53=328
const WALK_BOUNDARY_Y: float = 328.0
## 行走下边界 Y（允许往下走一段）
const WALK_BOUNDARY_Y_BOTTOM: float = 500.0

## 场景左右边界（地块 224 网格 G0~G11/R0~R11 铺至 2688，与相机 limit_right 一致）
const SCENE_LEFT: float = 0.0
const SCENE_RIGHT: float = 2688.0

## 副本门配置（洛兰 worldmap，源自 PVF town/elvengard.twn [dungeon gate] 1）
const DUNGEON_CONFIG_PATH := "res://config/dungeons.json"
const DUNGEON_SELECT_SCENE := preload("res://main/ui/dnf/DungeonSelectWindow.tscn")
## 世界地图（N 键；节点化 tscn，取代旧 TownMap.new() 纯代码构建）
const TOWN_MAP_SCENE := preload("res://main/ui/TownMap.tscn")
## 副本门触发区（RdgHouse 前；玩家无碰撞体故用位置轮询而非 Area2D）
const DUNGEON_GATE_ZONE := Rect2(2400, 360, 160, 160)

## 赫顿玛尔出口触发区（T0-9 D1 双向接线：左缘 SCENE_LEFT=0 侧出镇去赫顿玛尔）
## rect 依据（Elvengard.tscn 左缘实测 2026-10-08，.tmp/t09_scan_left.js）：x<350 内无门洞图元——
## 只有 G0 地面(0,300)224×275、R0 路面(0,399)224×81（路面 y 399..480 横贯到 x=0）、
## Stele 石碑(30,170)tex_elvenltw 151×221（x 30..181 / y 170..391，纯装饰无碰撞）→
## 出口视觉=道路驶出场景左缘 → zone 取行走带全高 (WALK_BOUNDARY_Y..BOTTOM) × 左缘 96px：
## 不依赖精确 y 即可达，且离回程落点 (368,328) 点距 272px ≥1 格(224px)（计划风险表防互触发）。
const HM_EXIT_ZONE := Rect2(0, 328, 96, 172)
const HENDON_MYRE_SCENE := preload("res://main/scene/HendonMyre/HendonMyre.tscn")

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D
@onready var _bgm: AudioStreamPlayer = $BGM
@onready var _entrance_area: Area2D = $Decorations/TreeGate/EntranceArea

var _player_instance: Node = null
var _enter_triggered := false
var _dungeon_select_window: CanvasLayer = null
var _dungeon_gate_inside := false
## 角色切换弹窗（` 键弹出，原地换人不切场景，2026-10-05）
var _swap_window: CanvasLayer = null
## 赫顿玛尔出口防重入（同帧多 body / 重试保护，T0-9）
var _hm_transitioning := false


func _ready() -> void:
	log.info("Elvengard._ready: 开始, 子节点={}", get_child_count())

	# 显式激活相机
	_camera.make_current()
	log.info("Elvengard: 相机已激活")

	# 启动所有动画
	_play_animations()

	# 玩家
	_spawn_player()
	log.info("Elvengard: 玩家已生成 _player_instance={} 父节点={}",
		_player_instance.name if is_instance_valid(_player_instance) else "null",
		_player_instance.get_parent().name if is_instance_valid(_player_instance) and _player_instance.get_parent() else "null")

	call_deferred("_bind_hud")

	# 摄像机水平边界=场景范围（左 0 / 右 2688 草带宽度），不拍到场景外灰色
	_camera.limit_left = 0
	_camera.limit_right = 2688

	# 赛利亚房间入口（延迟 0.15 秒连接，避免从赛利亚房返回时原地触发）
	get_tree().create_timer(0.15).timeout.connect(_connect_entrance, CONNECT_ONE_SHOT)

	# 副本门触发区（Area2D body_entered/body_exited，与赛利亚房 EntranceArea 同范式）
	_setup_dungeon_gate_area()

	# 赫顿玛尔出口（T0-9）：0.15s 延迟接线——与 EntranceArea :61 同思路；
	# 防回程落点 (368,328)/默认出生点 (533,328) 落地即触发（二者与 HM_EXIT_ZONE 不相交是主保险，
	# 延时+距离双保险；互触发三查 a/b/c 见素材来源.md §7 与 HM_EXIT_ZONE 注释）
	get_tree().create_timer(0.15).timeout.connect(_setup_hm_exit_area, CONNECT_ONE_SHOT)


func _connect_entrance() -> void:
	if _entrance_area and is_instance_valid(_entrance_area):
		_entrance_area.body_entered.connect(_on_seria_house_entered)

	# 菜单
	add_child(TownMenu.new())
	add_child(TOWN_MAP_SCENE.instantiate())
	tree_exiting.connect(_on_before_exit)
	log.info("Elvengard._ready: 完成, 子节点={}", get_child_count())


func _play_animations() -> void:
	for child in find_children("*", "AnimatedSprite2D", true, false):
		child.play("idle")


func _setup_dungeon_gate_area() -> void:
	var area := Area2D.new()
	area.name = "DungeonGateArea"
	area.collision_layer = 0
	area.collision_mask = CombatLayers.PLAYER_BODY
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = DUNGEON_GATE_ZONE.size
	col.shape = rect
	col.position = DUNGEON_GATE_ZONE.get_center()
	area.add_child(col)
	area.body_entered.connect(_on_dungeon_gate_body_entered)
	area.body_exited.connect(_on_dungeon_gate_body_exited)
	add_child(area)


func _on_dungeon_gate_body_entered(body: Node) -> void:
	if body != _player_instance:
		return
	_dungeon_gate_inside = true
	_open_dungeon_select()


# ═══════════════════════════════════════════════════════════════
# 赫顿玛尔出口（T0-9 D1 双向接线：左缘出镇 → HendonMyre）
# DUNGEON_GATE_ZONE 同范式：layer=0 / mask=玩家身体层 / body 归属过滤 + 0.15s 延时接线
# ═══════════════════════════════════════════════════════════════

func _setup_hm_exit_area() -> void:
	var area := Area2D.new()
	area.name = "HendonMyreExitArea"
	area.collision_layer = 0
	area.collision_mask = CombatLayers.PLAYER_BODY
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = HM_EXIT_ZONE.size
	col.shape = rect
	col.position = HM_EXIT_ZONE.get_center()
	area.add_child(col)
	area.body_entered.connect(_on_hm_exit_body_entered)
	add_child(area)


func _on_hm_exit_body_entered(body: Node) -> void:
	if _hm_transitioning or body != _player_instance:
		return
	_hm_transitioning = true
	log.info("Elvengard: 走入赫顿玛尔出口, 玩家位置={}", body.position)
	var hendon_myre := HENDON_MYRE_SCENE.instantiate()
	if hendon_myre == null:
		push_error("Elvengard: 实例化 HendonMyre.tscn 失败! 返回 null")
		_hm_transitioning = false
		return
	SceneManager.goto(hendon_myre, "hendonmyre")


func _on_dungeon_gate_body_exited(body: Node) -> void:
	if body != _player_instance:
		return
	_dungeon_gate_inside = false
	if _dungeon_select_window != null and _dungeon_select_window.visible:
		_dungeon_select_window.close()


func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		# 场景级边界：X 全场景范围（左右到边界），Y 行走带不变
		_player_instance.position = _player_instance.position.clamp(
			Vector2(SCENE_LEFT, WALK_BOUNDARY_Y),
			Vector2(SCENE_RIGHT, WALK_BOUNDARY_Y_BOTTOM)
		)
		# 摄像机水平跟随玩家（垂直固定）
		_camera.position.x = _player_instance.position.x


func _on_before_exit() -> void:
	_bgm.stop()


# ═══════════════════════════════════════════════════════════════
# 副本门（D_Elvengard 流程：走入触发区 → 副本选择窗口 → 进入占位副本）
# PVF 语义：D_Elvengard.map 右侧 [town movable area] -1 -1 = 触发副本选择
# 注意：2026-10-03 起改走 Area2D body_entered/body_exited（玩家已有 BodyShape 物理形状，
# 与赛利亚房 EntranceArea 同范式），原 _process 位置轮询已删
# ═══════════════════════════════════════════════════════════════

func _open_dungeon_select() -> void:
	var config: Dictionary = ConfigStore.read_dict(DUNGEON_CONFIG_PATH)
	var worldmap: Dictionary = {}
	for wm in config.get("worldmaps", []):
		if wm.get("town", "") == "elvengard":
			worldmap = wm
			break
	if worldmap.is_empty():
		push_warning("Elvengard: dungeons.json 无 elvengard worldmap")
		return
	if _dungeon_select_window == null:
		_dungeon_select_window = DUNGEON_SELECT_SCENE.instantiate()
		add_child(_dungeon_select_window)
		_dungeon_select_window.dungeon_selected.connect(_on_dungeon_selected)
	_dungeon_select_window.open_with(worldmap)


func _on_dungeon_selected(d: Dictionary) -> void:
	log.info("Elvengard: 进入副本 [%s]", d.get("name", "?"))
	if int(d.get("id", 0)) == 1:
		# 洛兰：副本 loading 插画 → 真实副本场景
		AudioManager.stop_playlist(0.5)
		var loading_scene := preload("res://main/scene/LoadingScene.gd")
		loading_scene.goto_with_bg(
			preload("res://main/scene/Lorien/Lorien.tscn").instantiate(),
			"dungeon_lorien",
			str(d.get("loading_bg", ""))
		)
		return
	var placeholder := _build_dungeon_placeholder(str(d.get("name", "")))
	SceneManager.goto(placeholder, "dungeon_%s" % d.get("id", 0))


func _build_dungeon_placeholder(title: String) -> Node:
	var placeholder := Node.new()
	placeholder.name = title

	var bg := ColorRect.new()
	bg.size = r.windowSize()
	bg.color = Color(0.06, 0.07, 0.1)
	placeholder.add_child(bg)

	var label := Label.new()
	label.text = "副本 [%s] 建设中…\n即将开放" % title
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 36)
	label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.95))
	label.size = r.windowSize()
	label.position = Vector2(0, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	placeholder.add_child(label)

	return placeholder


func _on_seria_house_entered(body: Node) -> void:
	if _enter_triggered:
		return
	if not body is BasePlayerCharacter:
		return
	_enter_triggered = true
	log.info("Elvengard: 进入赛利亚房间, 玩家位置={}", body.position)
	# 在 await 之前先实例化场景
	var serias_room := preload("res://main/scene/SeriasRoom/SeriasRoom.tscn").instantiate()
	if serias_room == null:
		push_error("Elvengard: 实例化 SeriasRoom.tscn 失败! 返回 null")
		return
	log.info("Elvengard: 实例化成功, 子节点={}", serias_room.get_child_count())
	AudioManager.stop_playlist(0.5)
	await get_tree().create_timer(0.55).timeout
	SceneManager.goto(serias_room, "serias_room")


func _spawn_player() -> void:
	var cid := PlayerFactory.current_cid()
	var pos := Vector2(533, WALK_BOUNDARY_Y)
	# 使用覆盖出生点（从赛利亚房间返回时在房门口）
	if Global.player_spawn_override != Vector2(-1, -1):
		pos = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	# 场景级边界自管（Playable viewport_clamp 关闭，由 _process 场景 clamp 接管）
	_player_instance = PlayerFactory.spawn_player(cid, _player_container, pos, false)
	log.info("Elvengard: 玩家已生成 cid={} 位置={}",
		cid, _player_instance.position if is_instance_valid(_player_instance) else "null")


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


# ═══════════════════════════════════════════════════════════════
# 角色切换（` 键：弹窗选人 → 原地替换玩家；场景状态不变）
# ═══════════════════════════════════════════════════════════════

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_switch_character"):
		_open_swap_window()
		get_viewport().set_input_as_handled()


func _open_swap_window() -> void:
	var player := _player_instance as BasePlayerCharacter
	if player == null or player.current_state == BasePlayerCharacter.State.Dead:
		return
	if _swap_window == null:
		_swap_window = preload("res://main/ui/CharacterSwapWindow.tscn").instantiate()
		add_child(_swap_window)
		_swap_window.character_selected.connect(_on_character_selected)
	_swap_window.open(PlayerFactory.current_cid())


func _on_character_selected(cid: String) -> void:
	if cid == PlayerFactory.current_cid():
		return  # 同角色不换
	var new_player := PlayerFactory.swap_player(_player_instance, cid, false)
	if new_player == null:
		push_error("Elvengard: 角色替换失败 cid=" + cid)
		return
	# 更新全局 + 本地引用 + 重绑 HUD/相机（场景其余状态不动）
	Global.current_character_id = cid
	_player_instance = new_player
	GameHUD.ensure_bound(_player_instance)
	log.info("Elvengard: 角色已替换为 {}", cid)
