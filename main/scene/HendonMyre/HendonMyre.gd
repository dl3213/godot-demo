extends Node2D

## 赫顿玛尔场景（T0-3 子包骨架）
## 场景树（层分组/相机/BGM 节点）在 HendonMyre.tscn 中预制——静态节点建于 tscn，本脚本只管行为。
## 骨架只给 _ready 时序与钩子占位，内容由后续任务填充：
##   T0-4 场景搭建（tile 平铺/摆件落位/视差接入；「层标签→z_index 映射表」定稿回填 tscn 与素材来源.md）
##   T0-5 行走带 + 相机 limit/跟随标定（接管后 spawn 的 viewport_clamp 改回 false）
##   T0-6 NPC 摆位
##   T0-7 BGM（decisions.md 定稿：AudioManager.start_playlist 单曲 hendonmyre_new.ogg）
##   T0-8 出口触发框架（config/hendonmyre_areas.json → Area2D，Elvengard 门区同范式）+ 出生点数据化
##   T0-9 Elvengard 左缘出口接线（D1）
##
## 层分组（tscn 静态节点，组名=PVF 层标签，勿自创同义词）：
##   视差组 far / middle / near（scroll 50/90/110，manifest mapMeta）
##   层标签组 distantback / middleback / closeback / bottom / below / normal（z_index 均为暂定值）

## 出生点（**暂定占位**：D1 入口在艾尔文防线左缘方向 → 靠左落位，y 待行走带标定）
## TODO(T0-5): y 对齐行走带标定值
## TODO(T0-8): 改读 config/hendonmyre_areas.json 的出生点（数据=笔记 §3）
const SPAWN_POS := Vector2(160.0, 480.0)

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D

var _player_instance: Node = null


func _ready() -> void:
	log.info("HendonMyre._ready: T0-3 骨架开始, 子节点={}", get_child_count())

	# 显式激活相机（scene/AGENTS 约定：每个场景 _ready 里 make_current）
	_camera.make_current()

	# 动画节点统一播 idle（当前骨架无 AnimatedSprite2D，T0-4 加摆件后生效）
	_play_animations()

	# 玩家生成（含 Global.player_spawn_override 取用即复位，Elvengard._spawn_player 同范式）
	_spawn_player()

	# HUD 绑定错峰：等 root 装载完成后一帧
	call_deferred("_bind_hud")

	# BGM / 出口钩子占位（未实现 → push_warning 可见）
	_start_bgm()
	_setup_exits()

	# TODO(计划未列，待补): 反引号 ` 换角色窗口（Elvengard.gd:_unhandled_input 同范式）
	log.info("HendonMyre._ready: 骨架就绪, 子节点={}", get_child_count())


func _play_animations() -> void:
	for child in find_children("*", "AnimatedSprite2D", true, false):
		child.play("idle")


func _spawn_player() -> void:
	var cid := PlayerFactory.current_cid()
	var pos := SPAWN_POS
	# 覆盖出生点（从其他场景带坐标过来时用完即复位）
	if Global.player_spawn_override != Vector2(-1, -1):
		pos = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	# viewport_clamp=true 为骨架期兜底（相机跟随/行走带未标定，防走出首屏）；
	# TODO(T0-5): 场景级 clamp + 相机跟随接管后改 false（Elvengard/Lorien 范式）
	_player_instance = PlayerFactory.spawn_player(cid, _player_container, pos, true)


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


func _start_bgm() -> void:
	# TODO(T0-7): decisions.md 定稿 = AudioManager.start_playlist 单曲
	#   hendonmyre_new.ogg（散文件路径按洛兰 forest01_new.ogg 先例）；离场/切区停。
	#   tscn 的 $BGM 为计划所列本地占位节点（无流不自播），T0-7 实现时定去留。
	push_warning("HendonMyre: BGM 未实现 (TODO T0-7)")


func _setup_exits() -> void:
	# TODO(T0-8): 读 config/hendonmyre_areas.json 生成出口 Area2D（body_entered，Elvengard 门区同范式）；
	#   P0 接 D1「回艾尔文防线」与 D3 占位提示（不跳转不删数据），跨区跳转留 P1。
	push_warning("HendonMyre: 出口未实现 (TODO T0-8)")
