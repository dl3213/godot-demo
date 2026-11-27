extends Node2D

const TownScenes := preload("res://common/TownScenes.gd")
const TownArrival := preload("res://common/TownArrival.gd")

## 赫顿玛尔场景（T0-3 子包骨架 + T0-4 场景搭建）
## 场景树（层分组/视差组/相机）在 HendonMyre.tscn 中预制——静态节点建于 tscn（无本地 BGM 节点，T0-7 定案）；
## 内容子精灵（平铺 32 + 视差底图 + 摆件 58）由本脚本 _build_scene_content() 读 manifest 运行时生成：
##   单一事实源 = assets/manifest.json（T0-2 产物）；组/坐标/z 全部来自数据，缺素材 push_warning 不建（铁律 A9）。
##   ⚠️ 不走「场景生成器」（scene/AGENTS 禁止，曾覆盖用户编辑器调整）；**B（2026-10-08）起内容已离线烘焙进各 tscn**
##     （`tools/dnf/bake_hendonmyre_scene.gd`：owner=根 + `set_meta("baked")` + pack/save）→ 编辑器里**直接可见/可微调**
##     这些节点；运行期 `has_meta("baked")` 则跳过现建（仅 `_wire_baked_signals()` 补信号连线，tscn 存不了 bind dict）。
##     ⚠️ 改本文件的 builder（TILE_Y/填充/摆件/出口）后须重跑烘焙工具，否则 tscn 与 builder 脱节。
## T0-5 已完成（2026-10-07）：行走带/相机 limit/相机跟随标定，spawn 的 viewport_clamp 改 false（见下方 T0-5 常量块与 _process）。
## T0-6 已完成（2026-10-07）：8 个 NPC（5 村民站立循环 + 3 雕像静态）→ _build_npcs() 挂 tscn NpcContainer，
##   精灵 + 头顶 NameTag + 朝向 flip_h；依据链见 _build_npcs 注释与 素材来源.md §6。
## T0-7 已完成（2026-10-08）：BGM → AudioManager.start_playlist 单曲 hendonmyre_new.ogg（_start_bgm），
##   离场停 → tree_exiting 守卫 stop_playlist（_on_before_exit）；tscn $BGM 占位节点已删（单一路由）；
##   依据链见 _start_bgm 注释与 素材来源.md §2。
## T0-8 已完成（2026-10-08）：出口触发框架（数据驱动）——main/scene/HendonMyre/hendonmyre_areas.json（11 区 + movable 六列
##   + 出生点 + gate 数据；PVF 原值零篡改，工程性回程行标 source=engineered 带 reason/entry_from）
##   → _setup_exits() 运行期建 Area2D（Elvengard 门区同范式，rect 与 config 逐项等值）；出生点 SPAWN_POS
##   数据化（_config_spawn 读 config，A9 缺失退本常量）；分发 exit_action（goto 回艾尔文防线 / goto_area 同镇跨区
##   真传送（T1-3）/ D3 占位 toast 绝不跳转 / to.town=-1 skip）；依据链见 _setup_exits 注释与 素材来源.md §7。
## T0-9 已完成（2026-10-08）：入口双向接线（D1 定稿）——
##   ① Elvengard 左缘出口：HM_EXIT_ZONE Rect2(0,328,96,172)（Elvengard.gd，0.15s 延时接线 +
##     _hm_transitioning 防重入）→ SceneManager.goto(本场景实例, "hendonmyre")；
##   ② 本场景回程 _goto_elvengard goto 前写 Global.player_spawn_override =
##     return_spawn_override(_areas_cfg)（config engineered 行 entry_from.spawn=(368,328)，
##     已按 ≥1 格(224px) 校订；A9 缺字段 → (-1,-1) 不写走 Elvengard 默认出生点，不猜坐标）。
##   互触发三查 (a)(b)(c) 与 rect 依据见 Elvengard.gd HM_EXIT_ZONE 注释 + 素材来源.md §7。
## T1-3 已完成（2026-10-08）：区间传送通路 area0↔{area1, area5}（P1 范围）——
##   ① AREA_SCENES 已建成区注册表（兼白名单，P2 加区只改常量一处）；
##   ② exit_action 新增 "goto_area"（town==2 且 area ∈ 注册表）→ _goto_area 真传送
##     （scene_id：area0="hendonmyre" / 其余 "hendonmyre_area{N}"，SceneManager.goto）；
##   ③ 落点三级优先 land（→area0 两行实测 (1591,280)/(1446,369)）→ 目标区 spawn → A9 不猜；
##   ④ 未建区（2/3/4/6/7/8/9/10）与跨城（3/5/8）保持占位；验收见 素材来源.md §11 与 .tmp/t13_smoke.gd。
## T1-4 已完成（2026-10-08）：副本门全占位（D2 定稿）——踩门原地 toast「<副本名>：副本暂未开放」，
##   不开 DungeonSelectWindow / 不切场景 / 城镇 BGM 不断；门位 = 本区 movable 里 to=(-1,-1) 那一行
##   （PVF 原生：实证 5 个 dungeon_gate 非空区各恰 1 条、6 个无门区全 0），area0 = (450,160,40,59)；
##   依据链见 _setup_dungeon_gate_areas 注释与 素材来源.md §12。
## 后续任务：
##   （T0-9 / T1-3 / T1-4 已完成；跨城与未建区跳转留 P2，副本真接入留将来）
##
## 层分组（tscn 静态节点，组名=PVF 层标签，勿自创同义词）+ 权威 z 映射（T0-4 定稿，tscn 头注释有全表）：
##   far(-40)/middle(-35)/near(+10) 视差组 Parallax2D ← far/middle/near scroll 50/90/110（scroll_scale=scroll/100）
##   distantback(-40)/middleback(-35)/tile(-30)/closeback(-20)/bottom(-10)/below(-5)/normal(0)

## ── T0-5 行走带 + 相机 limit（独立标定：只认 continents.json area0 real_rect + 本图 virtual movable，不抄 Elvengard 2688）──
## 换算链（实证，详见 素材来源.md §2 与 learnings T0-5）：
##   continents.json 赫顿玛尔 area0 real_rect [9,167,3564,474]
##     = 本图 [virtual movable area] 7 矩形的 bbox（主矩形 9 226 3555 220 ＋ 1180 167 106 62 …并集 → (9,167)-(3564,474)）；
##     map 坐标 = 场景坐标（T0-4 已证 placements 直接落场景、墙基线 222，无偏移无翻转）。
##   横向：real_rect x [9,3564] ＝ 主行走带 x 全图宽 → 相机 limit_left/right 与玩家 x clamp 同值。
##   纵向行走带 [226,446] ＝ 主矩形 y，语义 = **实体原点（角色中心）**（Elvengard WALK_BOUNDARY_Y=328 同为空间，
##     直接夹 position.y，不再减半高）——三条实证：① 底部转场 town movable (1396,456,100,40)：原点带 [226,446]
##     → 身体 AABB 底 446+53=499 ≥ 456 可达 ✓；若当脚底带则 AABB 底 446 < 456 永不可达 ✗（数据自证原点语义）；
##     ② [NPC] y 184..210 ＋ 半高≈53 → 脚底 237..263 落墙基线 222 内侧 ✓（脚底语义则 NPC 飘墙上 ✗）；
##     ③ Elvengard 交叉：其 map 带 (10,196,1548,142) ＋ 场景位移≈+132 → 场景带 328..500 ＝ 其常量值（同构）。
##   纵向相机不能拿real_rect走带充当画幅。2026-10-13原版确认：广场纵向跟随，其他区固定；
##     config area0.camera_follow_y将玩家地面原点保持在画面约400，画幅限制为-120..600。
const WALK_LEFT := 9.0
const WALK_RIGHT := 3564.0
const WALK_TOP := 226.0
const WALK_BOTTOM := 446.0
## 未单独标定区域的固定纵向取景默认值；广场/城市区由config覆写。
const VIEW_TOP := 0
const VIEW_BOTTOM := 600

## 出生点（D1 入口在艾尔文防线左缘方向 → 靠左落位；y=446 = 行走带下沿——原 480 出带 34px，T0-5 对齐）
## T0-8 数据化：权威 = main/scene/HendonMyre/hendonmyre_areas.json areas[scene_area].spawn（_config_spawn() 读取）；
## 本常量 = 迁入 config 前的 T0-5 原值，仅 config 缺失/字段缺失（A9）时兜底 → 行为与 T0-5 完全一致。
const SPAWN_POS := Vector2(160.0, 446.0)

## ── T0-8 出口框架：config 是出口/分区数据唯一事实源（11 区 + movable 六列 + 出生点 + gate；读取必经 ConfigStore）──
const AREAS_CONFIG_PATH := "res://main/scene/HendonMyre/hendonmyre_areas.json"
## P0 goto 目标之一 = 艾尔文防线（engineered 回程行；跨城 3/5/8 与同镇未建区仍 D3 占位）
const TOWN_ELVENGARD := 1
## T1-3 同镇（赫顿玛尔）判据（= config 顶层 scene_town，t08_smoke 对拍同值）
const TOWN_HENDONMYRE := 2
const TOWN_WESTCOAST := 3
## T0-10 斯顿雪域（town5；PVF 原生双向：斯顿 area0 (2,8) ↔ 本城 area8 左缘 (13,225,23,103)→town5）
const TOWN_STORMPASS := 5

## ── T1-3 区间传送通路（2026-10-08）：已建成区注册表 aid → 目标场景 tscn ──
## 兼作**已建成区白名单**：to.town==2 且 to.area ∈ 此表 → exit_action 返回 "goto_area" 真传送；
## 不在表内（2/3/4/6/7/8/9/10）与跨城（3/5/8）→ 照旧 D3 占位 toast「建设中」绝不跳转。
## **P2 加区只改这一处**（config _comment ③a 同步声明）。
## scene_id 约定：area0 沿用 "hendonmyre"（与 T0-9 Elvengard→本场景同名），其余 "hendonmyre_area{N}"。
const AREA_SCENES := {
	0: "res://main/scene/HendonMyre/HendonMyre.tscn",
	1: "res://main/scene/HendonMyre/HendonMyre_area1.tscn",
	5: "res://main/scene/SeriasRoom/SharedSeriasRoom.tscn",
	10: "res://main/scene/HendonMyre/HendonMyre_area10.tscn",
	7: "res://main/scene/HendonMyre/HendonMyre_area7.tscn",
	6: "res://main/scene/HendonMyre/HendonMyre_area6.tscn",
	8: "res://main/scene/HendonMyre/HendonMyre_area8.tscn",
	9: "res://main/scene/HendonMyre/HendonMyre_area9.tscn",
	2: "res://main/scene/HendonMyre/HendonMyre_area2.tscn",
	3: "res://main/scene/HendonMyre/HendonMyre_area3.tscn",
	4: "res://main/scene/HendonMyre/HendonMyre_area4.tscn",
}

## ── T0-4 内容子精灵：唯一数据源 manifest（T0-2 产物）──
const MANIFEST_PATH := "res://main/scene/HendonMyre/assets/manifest.json"

## tile 落位（A 2026-10-08 重定标：垂直铺满 + 地平线比例）：
##   [tile] hmtile      → y=-42（hmtile 内容带 342..519 → 场景 300..477；地面内容顶=300=视口中心 →
##                        「远景:地板 ≈ 1:1」；旧值 -120 时 222..399，地面偏高且止于 400 留灰带）
##   [extended tile]    → y=TILE_Y+520=478（hmtileex/brtile03 160 高 → 478..638）
##                        **锚点跟着 [tile] 底边走**：hmtileex 顶端菱形本为无缝续接 hmtile 底边，整体下移后仍无缝
##   通用地面延伸（无 [extended tile] 的区，见 _build_ground_fill）：用 area0 的 hmtileex 从各区地面底边
##                        继续铺到 y≥600 → 消除旧「400/480..600 灰带」
##   x = occurrence order × 224（16×224=3584；wall00 15 处摆放交叉验证偏差 0）
const TILE_Y := -42.0
const BASE_TILE_H := 520.0  # [tile] 基准高度（hmtile 224×520）；[extended tile] 锚点 = TILE_Y + 本值
const EXT_TILE_Y := TILE_Y + BASE_TILE_H
const TILE_W := 224.0
const MAP_W := 3584.0
const VIEW_W := 1119.0  # 视口宽（视差底图铺满地图宽 + 一屏）
## A 通用地面延伸：area0 的 hmtileex（224×160，顶端菱形续接 hmtile 底）；无 extended 的区据此补到视口底。
const GROUND_FILL_TEX := "res://main/scene/HendonMyre/assets/tex_hmtileex_0000.tres"
const GROUND_FILL_H := 160.0
const GROUND_FILL_BOTTOM := 600.0  # = VIEW_BOTTOM（视口底；补到 ≥ 此值即无灰带）
## A2（2026-10-08）：背景顶对齐视口顶 y=0（**Elvengard 同范式**：Far/Mid at y=0 + 地面顶 at y=300）。
## 旧实现用 .ani `imagePos.y`（far -80 / mid -50）→ 背景整体偏高，与下移后的地面（顶=300）之间露出中景自带的
## 前景地面带 → 「远景/地板割裂感」。顶对齐 0 后：背景内容铺满 0..300，被地面在 300 处盖住 → 远景:地板=1:1 且无缝。
const BG_Y := 0.0
## A3（2026-10-08）：地图整体纵向偏移 = map `[background pos]`。DNF map 的 props/NPC 是**相对地图基准**放的，
## 渲染需 +该值；各 Hendon 区 `[background pos]=80`（manifest mapMeta.backgroundPos）。**旧 builder 漏加** →
## props/NPC 整体比地面高 80px（用户对比原版截图：建筑悬空、中景门面填充缝隙）。地面经 TILE_Y 已含此偏移，
## 背景经 BG_Y 顶对齐 → 补上 props/NPC 的 +80 后三者对齐（对齐原版：建筑坐在地面 300 上）。
const MAP_Y := 80.0

## ── T1-1 多区参数化（2026-10-08）：area_id 分发行走带/manifest/BGM/出生点/出口 ──
## area0（默认 0，HendonMyre.tscn 不动）行为与参数化前完全一致（walk=常量、manifest=area0、BGM=BGM_LIST）；
## area1 = HendonMyre_area1.tscn（area_id=1，T1-2）；area5 = HendonMyre_area5.tscn（area_id=5）；
## 未注册区 → A9 告警 + 退 area0 常量/不建内容/不播 BGM。
@export var area_id := 0

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D

var _player_instance: Node = null
var _swap_window: CanvasLayer
## T0-8 出口 config（_ready 里 load_areas() 读取，先于 _spawn_player）；缺/空 = A9 只告警不建出口
var _areas_cfg: Dictionary = {}
## T1-1 行走带（_resolve_walk_rect 解析；初值 = area0 常量，area0 路径逐值等价）
var _walk_rect := Rect2(WALK_LEFT, WALK_TOP, WALK_RIGHT - WALK_LEFT, WALK_BOTTOM - WALK_TOP)
## T1-3 行走并集（PVF [virtual movable area] 多矩形；area0=config walk_rects 7 条，其余区=[walk_rect] 单矩形）
## 玩家 y clamp 用并集（_clamp_to_walk）；相机 limit/x clamp 仍用 _walk_rect 主矩形
var _walk_rects: Array[Rect2] = []
## 出口跳转防重入（Lorien _transitioning 先例）：goto 后旧场景帧末才释放，防同帧重复触发
var _transitioning := false
## 占位 toast 单槽（新替旧，_show_exit_toast）
var _toast_layer: CanvasLayer = null
## T1-4 副本门去抖（真读：进区置位、出区复位，防 zone 内抖动连发；勿学 Elvengard 的死标志）
var _dungeon_gate_inside := false
## T3-4 跨城 gate 去抖
var _town_gate_inside := false
## B 烘焙态（离线工具 tools/dnf/bake_hendonmyre_scene.gd 置 true）：跳过信号连线，
## 避免把 `body_entered.bind(row)` 这类带参 Callable 写进 tscn（PackedScene 存不了 bind 参数）。
var _baking := false
var _rgba_sprites: Array[AnimatedSprite2D] = []
var _shonan_travel: Dictionary = {}
var _shonan_travel_menu: PopupMenu


func _ready() -> void:
	log.info("HendonMyre._ready: T0-3 骨架开始, 子节点={}", get_child_count())

	# 显式激活相机（scene/AGENTS 约定：每个场景 _ready 里 make_current）
	_camera.make_current()

	# T1-1 多区：config 先读（行走带/出生点/出口都依赖）+ 行走带解析（area0=WALK_* 常量零变化）；
	# 原时序「config 在 _spawn_player 前即可」放宽为最早——limit/clamp 都要 _walk_rect
	_areas_cfg = load_areas(AREAS_CONFIG_PATH)
	_resolve_walk_rect()
	if _walk_rects.is_empty():
		return

	# 画幅与走带分开；只有广场配置camera_follow_y，其余区域固定纵向取景。
	var area := _scene_area_dict(_areas_cfg)
	var camera_x: Array = area["camera_x"]
	_camera.limit_left = int(camera_x[0])
	_camera.limit_right = int(camera_x[1])
	var sight: Dictionary = area["sight"]
	for name in ["far", "middle", "near"]:
		(get_node(NodePath(name)) as Parallax2D).scroll_scale = Vector2(float(sight[name])/100.0, 1.0)
	var view_y: Array = area.get("view_y", [VIEW_TOP, VIEW_BOTTOM])
	_camera.limit_top = int(view_y[0])
	_camera.limit_bottom = int(view_y[1])
	_camera.position.y = (float(view_y[0]) + float(view_y[1])) * 0.5

	# B（2026-10-08）：已烘焙场景（tscn 静态持有 tile/背景/摆件/NPC/出口区/门区）→ 跳过现建，
	# 仅按名补信号连线（exit 的 `body_entered.bind(row)` 存不进 tscn）；未烘焙 → 原运行期现建路径逐字不变。
	var baked := has_meta("baked")
	if baked:
		_wire_baked_signals()
	else:
		# 内容子精灵（tile 平铺/视差底图/摆件）——必须先于 _play_animations（后者扫 AnimatedSprite2D）
		_build_scene_content()
	_ensure_room_floor_fill()
	_apply_native_graphics()
	if area.has("tile_y"):
		RenderingServer.frame_pre_draw.connect(_snap_parallax_offsets)

	# 动画节点统一播 idle（扫摆件 + T0-6 村民 NPC 的 AnimatedSprite2D）
	_play_animations()
	_setup_shonan_travel()

	# 玩家生成（含 Global.player_spawn_override 取用即复位，Elvengard._spawn_player 同范式）
	# 首次从任意区进入城镇播插画；同城与回程不重复。
	_spawn_player()
	if area.has("camera_follow_y"):
		_update_camera_position()
		_camera.reset_smoothing()

	# HUD 绑定错峰：等 root 装载完成后一帧
	call_deferred("_bind_hud")

	# BGM（T0-7 实现）+ 离场停接线 + 出口框架（T0-8：config → Area2D）
	_start_bgm()
	tree_exiting.connect(_on_before_exit)
	if not baked:
		_setup_exits()
		_setup_dungeon_gate_areas()  # T1-4：副本门占位区（D2，不接入副本）
		_setup_town_gate_area()      # T3-4：跨城 gate 占位（西海岸等，D3）
	_connect_training_approach()
	if not Global.has_meta("hendonmyre_title_seen"):
		Global.set_meta("hendonmyre_title_seen", true)
		_play_entering_title()  # T3-1

	log.info("HendonMyre._ready: 骨架就绪, 子节点={}", get_child_count())


func _play_animations() -> void:
	var names: Dictionary = _areas_cfg.get("npc_names", {})
	for npc in $NpcContainer.get_children():
		var id := str(int(npc.get_meta("npc_id", -1)))
		if names.has(id) and npc.has_node("NameTag"):
			npc.get_node("NameTag").text = names[id]
			npc.set_meta("display_name", names[id])
	var mf := ConfigStore.read_dict_optional(_manifest_path())
	var offsets_by_product: Dictionary = {}
	var rgba_by_product: Dictionary = {}
	var interpolation_by_product: Dictionary = {}
	for entry in _refs(mf, "ani").values():
		var frames: Array = entry.get("frames", [])
		var offsets: Array[Vector2] = []
		var origin := _image_pos(entry)
		var colors: Array[Color] = []
		var interpolation: Array[bool] = []
		var has_rgba := false
		for frame in frames:
			var pos: Variant = frame.get("imagePos")
			offsets.append(Vector2(float(pos[0]), float(pos[1])) - origin if pos is Array and pos.size() >= 2 else Vector2.ZERO)
			var rgba: Array = frame.get("rgba", [255,255,255,255])
			colors.append(Color(float(rgba[0])/255.0,float(rgba[1])/255.0,float(rgba[2])/255.0,float(rgba[3])/255.0))
			interpolation.append(bool(frame.get("interpolation",false)))
			has_rgba = has_rgba or frame.has("rgba")
		offsets_by_product[_product_path(entry.get("product"))] = offsets
		if has_rgba:
			rgba_by_product[_product_path(entry.get("product"))] = colors
			interpolation_by_product[_product_path(entry.get("product"))] = interpolation
	_rgba_sprites.clear()
	for child in find_children("*", "AnimatedSprite2D", true, false):
		var sprite := child as AnimatedSprite2D
		var product := sprite.sprite_frames.resource_path
		if rgba_by_product.has(product) and rgba_by_product[product].size() == sprite.sprite_frames.get_frame_count("idle"):
			sprite.set_meta("rgba_colors",rgba_by_product[product])
			sprite.set_meta("rgba_interpolation",interpolation_by_product[product])
			_rgba_sprites.append(sprite)
		var offsets: Array = offsets_by_product.get(sprite.sprite_frames.resource_path, [])
		if offsets.size() == sprite.sprite_frames.get_frame_count("idle"):
			sprite.set_meta("frame_offsets", offsets)
			sprite.set_meta("frame_base_offset", sprite.offset)
			sprite.frame_changed.connect(_sync_frame_offset.bind(sprite))
			_sync_frame_offset(sprite)
		child.play("idle")


func _apply_native_graphics() -> void:
	var mf := ConfigStore.read_dict_optional(_manifest_path())
	if not mf.has("calibration_20261013"):
		return
	for path in _refs(mf, "ani"):
		var entry: Dictionary = _refs(mf, "ani")[path]
		var frames: Array = entry.get("frames", [])
		var additive := not frames.is_empty()
		var rgba: Array = frames[0].get("rgba", [255,255,255,255]) if not frames.is_empty() else [255,255,255,255]
		for frame in frames:
			if frame.get("effect") != "LINEARDODGE":
				additive = false
		for placement in entry.get("placements", []):
			if placement.get("kind") != "animation":
				continue
			var group := _group_for(str(placement["layer"]))
			var name := "%s_%02d" % [str(path).get_file().get_basename(), int(placement["order"])]
			var node := group.get_node_or_null(NodePath(name)) as CanvasItem
			if node == null:
				continue
			node.self_modulate = Color(float(rgba[0])/255.0, float(rgba[1])/255.0, float(rgba[2])/255.0, float(rgba[3])/255.0)
			if (entry.get("product") as Dictionary).get("full_canvas", false) and node is AnimatedSprite2D:
				(node as AnimatedSprite2D).sprite_frames = load(_product_path(entry["product"])) as SpriteFrames
			if additive:
				var material := CanvasItemMaterial.new()
				material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				node.material = material


func _snap_parallax_offsets() -> void:
	var left := _camera.get_screen_center_position().x - get_viewport_rect().size.x * 0.5
	for name in ["far", "middle", "near"]:
		var layer := get_node(NodePath(name)) as Parallax2D
		layer.scroll_offset.x = fposmod(left * layer.scroll_scale.x, 1.0)


func _sync_frame_offset(sprite: AnimatedSprite2D) -> void:
	var offsets: Array = sprite.get_meta("frame_offsets", [])
	if sprite.frame < offsets.size():
		sprite.offset = sprite.get_meta("frame_base_offset", Vector2.ZERO) + offsets[sprite.frame]
	_sync_frame_color(sprite)


func _sync_frame_color(sprite: AnimatedSprite2D) -> void:
	var colors: Array = sprite.get_meta("rgba_colors", [])
	if colors.is_empty():
		return
	var index := sprite.frame
	var color: Color = colors[index]
	var interpolate: Array = sprite.get_meta("rgba_interpolation", [])
	if interpolate[index]:
		var next := index+1
		if next >= colors.size():
			next = 0 if sprite.sprite_frames.get_animation_loop(sprite.animation) else index
		color = color.lerp(colors[next], sprite.frame_progress)
	sprite.self_modulate = color


func _ensure_room_floor_fill() -> void:
	if area_id != 5 or $tile.has_node("RoomFloorFill"):
		return
	var mf := ConfigStore.read_dict_optional(_manifest_path())
	for path in _refs(mf, "ani"):
		if not str(path).ends_with("/backgruond.ani"):
			continue
		var entry: Dictionary = _refs(mf, "ani")[path]
		var source := _product_texture(entry.get("product"))
		if source == null:
			return
		var placement: Dictionary = entry["placements"][0]
		var origin := Vector2(float(placement["x"]), float(placement["y"]) + MAP_Y) + _image_pos(entry)
		var bottom := origin.y + source.get_height()
		var height := minf(VIEW_BOTTOM - bottom, source.get_height())
		if height <= 0.0:
			return
		var texture := AtlasTexture.new()
		texture.atlas = source
		texture.region = Rect2(0, source.get_height() - height, source.get_width(), height)
		texture.filter_clip = true
		var sprite := Sprite2D.new()
		sprite.name = "RoomFloorFill"
		sprite.texture = texture
		sprite.centered = false
		sprite.position = Vector2(origin.x, bottom)
		$tile.add_child(sprite)
		return


## 全11区读取PVF原生矩形与包络；相机使用独立画幅，不由走带决定。
func _resolve_walk_rect() -> void:
	var area := _scene_area_dict(_areas_cfg)
	var bounds: Array = area.get("walk_rect", [])
	_walk_rects.clear()
	if bounds.size() != 4:
		push_error("HendonMyre: 原生行走边界缺失 → area%d" % area_id)
		return
	_walk_rect = Rect2(float(bounds[0]), float(bounds[1]), float(bounds[2])-float(bounds[0]), float(bounds[3])-float(bounds[1]))
	for raw in area.get("walk_rects", []):
		var r: Array = raw
		if r.size() == 4:
			_walk_rects.append(Rect2(float(r[0]), float(r[1]), float(r[2])-float(r[0]), float(r[3])-float(r[1])))


## 每个x仅取覆盖它的原生y区间，选择最近合法点，不填满矩形之间的空白。
func _clamp_to_walk(p: Vector2) -> Vector2:
	var x := clampf(p.x, _walk_rect.position.x, _walk_rect.end.x)
	var closest_y := p.y
	var distance := INF
	for r in _walk_rects:
		if x < r.position.x or x > r.end.x:
			continue
		var y := clampf(p.y, r.position.y, r.end.y)
		if absf(y-p.y) < distance:
			closest_y = y
			distance = absf(y-p.y)
	return Vector2(x, closest_y)


## 场景级原生行走带夹取；水平跟随和仅广场启用的纵向跟随。
func _process(_delta: float) -> void:
	for sprite in _rgba_sprites:
		if is_instance_valid(sprite):
			_sync_frame_color(sprite)
	if is_instance_valid(_player_instance):
		# 玩家 position（原点=角色中心）clamp 至行走带（T1-3 起 y 走并集 _clamp_to_walk：
		# area0 顶部出口平台为合法站位；area1/5 回落单矩形 = 旧 clamp 逐值等价）
		_player_instance.position = _clamp_to_walk(_player_instance.position)
		_update_camera_position()


func _update_camera_position() -> void:
	_camera.position.x = _player_instance.position.x
	var follow: Dictionary = _scene_area_dict(_areas_cfg).get("camera_follow_y", {})
	if follow.is_empty():
		return
	# 用玩家地面原点，跳跃视觉高度不参与取景；边缘停止滚动避免露出画幅外。
	var half_height := get_viewport_rect().size.y * 0.5
	var target: float = _player_instance.position.y + half_height - float(follow["anchor_y"])
	_camera.position.y = clampf(target, _camera.limit_top + half_height, _camera.limit_bottom - half_height)


## ── T0-4：内容子精灵（读 manifest 运行期建；A9 = 缺素材 push_warning 不建，不回落不占位）──
## 坐标公式（实证）：图左上 = placement(x,y) + frames[0].imagePos ——
##   wall00（139+(-139)=0）与 hmbrltile01（108-108=0, 350-128=222）双点归零验证；imgPosVar=1 全量单一 imagePos。
## placement.z（map 第5列）忽略：语义未验证（hmbgbox02 同 xy z=0/28），忽略无视觉差异 → manifest.notes.placement_z。
## background_animation 无 x/y（仅 kind/layer/order:"below"）→ 位置 = imagePos + 横向平铺（order:"below" 由组 z 落实）。
## T1-1：manifest 路径按 area_id 分发（_manifest_path；area0=assets/manifest.json、area1=manifest_a1.json、area5=manifest_a5.json）。
func _build_scene_content() -> void:
	var mpath := _manifest_path()
	if mpath.is_empty():
		return  # 未注册区告警在 _manifest_path（A9 内容不建）
	var mf := ConfigStore.read_dict_optional(mpath)
	if mf.is_empty():
		push_warning("HendonMyre: manifest 缺失/为空，场景内容未建 → " + mpath)
		return
	var n_tile := _build_tiles(mf)
	var n_bg := _build_backgrounds(mf)
	var n_prop := _build_props(mf)
	var n_npc := _build_npcs(mf)
	_ensure_room_floor_fill()
	log.info("HendonMyre: 内容就绪 tile={} 背景={} 摆件={} NPC={}", n_tile, n_bg, n_prop, n_npc)


## T1-1 manifest 分发（area0/1/5 已注册；未注册 → "" + A9 告警，内容不建不猜）。
func _manifest_path() -> String:
	match area_id:
		0:
			return MANIFEST_PATH
		1:
			return "res://main/scene/HendonMyre/assets/manifest_a1.json"
		5:
			return "res://main/scene/HendonMyre/assets/manifest_a5.json"
		10:
			return "res://main/scene/HendonMyre/assets/manifest_a10.json"
		7:
			return "res://main/scene/HendonMyre/assets/manifest_a7.json"
		6:
			return "res://main/scene/HendonMyre/assets/manifest_a6.json"
		8:
			return "res://main/scene/HendonMyre/assets/manifest_a8.json"
		9:
			return "res://main/scene/HendonMyre/assets/manifest_a9.json"
		2:
			return "res://main/scene/HendonMyre/assets/manifest_a2.json"
		3:
			return "res://main/scene/HendonMyre/assets/manifest_a3.json"
		4:
			return "res://main/scene/HendonMyre/assets/manifest_a4.json"
	push_warning("HendonMyre: area_id=%d 未注册 manifest（A9 内容不建）" % area_id)
	return ""


func _build_tiles(mf: Dictionary) -> int:
	# T1-1：manifest.layout.tile_art=false（area5 [tile] 全 dummy.til 占位无图）→ 不建 tile 层；
	# area0 manifest 无 layout 键 → get 得 null → 不进本分支，行为不变。
	var layout_v: Variant = mf.get("layout")
	if layout_v is Dictionary and not bool((layout_v as Dictionary).get("tile_art", true)):
		return 0
	var til := _refs(mf, "til")
	# A 第一遍：统计元数据——base 列数（决定通用延伸列数）、base 高度（决定延伸起点）、是否已有 extended。
	var max_order := -1
	var base_h := 0.0
	var has_ext := false
	var grid_h := 0.0
	var tile_y := float(_scene_area_dict(_areas_cfg).get("tile_y", TILE_Y))
	for path in til:
		var t: Dictionary = til[path]
		var rect_h := _til_rect_h(t)
		for occ in (t.get("occurrences", []) as Array):
			var section := str(occ.get("section", ""))
			if section == "tile":
				max_order = maxi(max_order, int(occ.get("order", -1)))
				base_h = maxf(base_h, rect_h)
				grid_h = maxf(grid_h, float((t.get("pass", {}) as Dictionary).get("rows", 0)) * 16.0)
			elif section == "extended_tile":
				has_ext = true
	var count := 0
	for path in til:
		var t: Dictionary = til[path]
		var tex := _product_texture(t.get("product"))
		if tex == null:
			push_warning("HendonMyre: tile 素材缺失（A9 跳过）→ " + str(path))
			continue
		for occ in (t.get("occurrences", []) as Array):
			var section := str(occ.get("section", ""))
			var prefix := ""
			var y := 0.0
			if section == "tile":
				prefix = "tile_"
				y = tile_y
			elif section == "extended_tile":
				prefix = "xtile_"
				y = tile_y + grid_h
			else:
				push_warning("HendonMyre: 未知 tile section（A9 跳过）→ " + section)
				continue
			var order := int(occ.get("order", -1))
			if order < 0:
				push_warning("HendonMyre: occurrence 缺 order（A9 跳过）→ " + str(path))
				continue
			var s := Sprite2D.new()
			s.name = prefix + "%02d" % order
			s.texture = tex
			s.centered = false
			s.position = Vector2(order * TILE_W, y)
			$tile.add_child(s)
			count += 1
	# A 第二遍：无 [extended tile] 的区（area1..）→ 通用地面延伸从 base 底边补到 ≥600（消除灰带）。
	# area0 已有 extended（锚点已随 TILE_Y 下移）→ 不重复铺，避免叠图。
	if not has_ext and max_order >= 0 and base_h > 0.0:
		count += _build_ground_fill(max_order, base_h)
	return count


## A（2026-10-08）：通用地面延伸——area0 的 hmtileex 从 base 底边（TILE_Y+base_h）逐行（step 160）铺到 ≥600。
## 起点贴 base 底边 = hmtileex 顶端菱形无缝续接 [tile]（与 area0 extended 同锚点语义）；列数 = base 列数
## （order 0..max_order，x=order×224）。素材读不到 → A9 告警不补（不回落）。返回新增 Sprite2D 数。
func _build_ground_fill(max_order: int, base_h: float) -> int:
	var tex := load(GROUND_FILL_TEX) as Texture2D
	if tex == null:
		push_warning("HendonMyre: 通用地面延伸素材缺失（A9 不补，仍可能留灰带）→ " + GROUND_FILL_TEX)
		return 0
	var count := 0
	var row := 0
	var area := _scene_area_dict(_areas_cfg)
	var view_y: Array = area.get("view_y", [VIEW_TOP, VIEW_BOTTOM])
	var y := float(area.get("tile_y", TILE_Y)) + base_h
	while y < float(view_y[1]):
		for col in (max_order + 1):
			var s := Sprite2D.new()
			s.name = "gfill_%02d_%02d" % [row, col]
			s.texture = tex
			s.centered = false
			s.position = Vector2(col * TILE_W, y)
			$tile.add_child(s)
			count += 1
		row += 1
		y += GROUND_FILL_H
	return count


## A：til 条目的贴图高度（manifest rect.h；缺 → 0 → 调用方按 A9 不补）。
static func _til_rect_h(t: Dictionary) -> float:
	var r: Variant = t.get("rect")
	if r is Dictionary:
		return float((r as Dictionary).get("h", 0.0))
	return 0.0


func _build_backgrounds(mf: Dictionary) -> int:
	var count := 0
	var ani := _refs(mf, "ani")
	for path in ani:
		var a: Dictionary = ani[path]
		var placements: Array = a.get("placements", [])
		var is_bg := false
		for p in placements:
			if str(p.get("kind", "")) == "background_animation":
				is_bg = true
				break
		if not is_bg:
			continue
		var tex := _product_texture(a.get("product"))
		if tex == null:
			push_warning("HendonMyre: 背景底图缺失（A9 跳过）→ " + str(path))
			continue
		var w := float(tex.get_width())
		if w <= 0.0:
			push_warning("HendonMyre: 背景底图宽为 0（A9 跳过）→ " + str(path))
			continue
		var base := str(path).get_file().get_basename()
		var img_pos := _image_pos(a)
		# 铺满地图宽 + 一屏（far 640px / mid 895px 单张 < 3584）
		var copies := int(ceil((MAP_W + VIEW_W) / w))
		for p in placements:
			if str(p.get("kind", "")) != "background_animation":
				continue
			var parent := _group_for(_bg_group_name(str(p.get("layer", ""))))
			if parent == null:
				continue
			for i in copies:
				var s := Sprite2D.new()
				s.name = "%s_%02d" % [base, i]
				s.texture = tex
				s.centered = false
				# 背景基准独立于地板；600高整幅地板与520高室外地板不能共用tile_y。
				var area := _scene_area_dict(_areas_cfg)
				var y := float(area.get("background_y", area.get("tile_y", TILE_Y))) + img_pos.y if area.has("tile_y") else BG_Y
				s.position = Vector2(img_pos.x + i * w, y)
				parent.add_child(s)
				count += 1
	return count


func _build_props(mf: Dictionary) -> int:
	var count := 0
	var ani := _refs(mf, "ani")
	for path in ani:
		var a: Dictionary = ani[path]
		var placements: Array = a.get("placements", [])
		var is_prop := false
		for p in placements:
			if str(p.get("kind", "")) == "animation":
				is_prop = true
				break
		if not is_prop:
			continue  # background_animation / npc_field_animation 各由 _build_backgrounds/_build_npcs 建
		var frames: Array = a.get("frames", [])
		if frames.is_empty():
			push_warning("HendonMyre: ani 无帧（A9 跳过）→ " + str(path))
			continue
		var base := str(path).get_file().get_basename()
		var img_pos := _image_pos(a)
		for p in placements:
			if str(p.get("kind", "")) != "animation":
				continue
			var parent := _group_for(str(p.get("layer", "")))
			if parent == null:
				continue
			var node := _make_prop_node(a)
			if node == null:
				continue
			node.name = "%s_%02d" % [base, int(p.get("order", 0))]
			node.position = Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0)) + MAP_Y) + img_pos
			parent.add_child(node)
			count += 1
	return count


## ── T0-6：NPC ×8（静态精灵/站立循环 + 头顶 NameTag + 朝向）──
## 数据源唯一 = manifest.references.ani 中 placements.kind=="npc_field_animation"（8 条）+ references.npc 对账；
##   审计权威 = .tmp/hendonmyre_asset_audit.md §4（落位）/§5（朝向）。
## 落位（与摆件同一实证公式，T0-4 双点归零验证）：画布左上 = placement(x,y) + frames[0].imagePos；
##   根节点取「内容（裁切帧）左上」= 画布左上 + imgFrame.canvas 偏移，精灵退 -canvas → NameTag 以内容为基准。
## 组：tscn 静态 NpcContainer（z=0，树序在 normal 之后、PlayerContainer 之前）——画在墙面摆件之上、
##   被玩家（同 z0、树序更后）遮挡；NameTag z_index=10（DJ/Seria 先例实值）恒在最上。
## 朝向：map [NPC] facing(left/right) → 约定「原始美术默认朝右」→ flip_h=(facing=="left")：
##   5 个城镇 NPC 翻转、3 雕像不翻（保台座等距透视不镜像）；依据与 T0-10 可复核性见 素材来源.md §6。
## 名字：manifest npcName；雕像 npcName=null → 回退 "雕像"（计划 T0-6 称谓；PVF [name] 空串实测）。
const NPC_ANON_NAME := "雕像"
## NameTag 样式实值（main/npc/DJ/DJ.tscn + Seria.tscn：金字+黑描边 14px，宽 140 高 22）
const NAMETAG_W := 140.0
const NAMETAG_H := 22.0
const NAMETAG_GAP := 4.0  # 标签底边 → 内容（头顶）顶边的间隙


func _build_npcs(mf: Dictionary) -> int:
	var count := 0
	var ani := _refs(mf, "ani")
	for path in ani:
		var a: Dictionary = ani[path]
		var npc_ps := []
		for p in (a.get("placements", []) as Array):
			if str(p.get("kind", "")) == "npc_field_animation":
				npc_ps.append(p)
		if npc_ps.is_empty():
			continue  # 摆件/背景已分别建
		var frames: Array = a.get("frames", [])
		if frames.is_empty():
			push_warning("HendonMyre: NPC ani 无帧（A9 跳过）→ " + str(path))
			continue
		var fr0: Dictionary = frames[0]
		var img_pos := _image_pos(a)
		var canvas_off := _frame_canvas_offset(fr0)
		var content := _frame_content_size(fr0)
		for p in npc_ps:
			var node := _make_npc_node(a, p as Dictionary, img_pos, canvas_off, content)
			if node == null:
				continue
			$NpcContainer.add_child(node)
			count += 1
	return count


static func _make_npc_node(a: Dictionary, p: Dictionary, img_pos: Vector2, canvas_off: Vector2, content: Vector2) -> Node2D:
	var npc_id := str(p.get("npcId", ""))
	var raw_name: Variant = p.get("npcName")
	var display := NPC_ANON_NAME if raw_name == null else str(raw_name)
	if display.is_empty():
		display = NPC_ANON_NAME
	var facing := str(p.get("facing", ""))
	var sprite := _make_prop_node(a, "NPC")
	if sprite == null:
		return null
	var root := Node2D.new()
	root.name = "npc_" + npc_id
	root.set_meta("npc_id", npc_id)
	root.set_meta("facing", facing)
	root.set_meta("display_name", display)
	# 根 = 内容（裁切帧）左上；精灵纹理是画布（含透明边）→ 退 canvas 偏移
	root.position = Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0)) + MAP_Y) + img_pos + canvas_off
	sprite.name = "Sprite"
	sprite.position = -canvas_off
	sprite.flip_h = (facing == "left")
	root.add_child(sprite)
	root.add_child(_make_nametag(display, content.x))
	return root


## 头顶 NameTag（DJ/Seria 先例实值：金字 Color(1,0.92,0.6,1) + 黑描边 0.9/5 + 14px + 居中 + ignore mouse）
static func _make_nametag(display: String, content_w: float) -> Label:
	var tag := Label.new()
	tag.name = "NameTag"
	tag.z_index = 10
	tag.position = Vector2(content_w * 0.5 - NAMETAG_W * 0.5, -(NAMETAG_H + NAMETAG_GAP))
	tag.size = Vector2(NAMETAG_W, NAMETAG_H)
	tag.text = display
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_color_override("font_color", Color(1, 0.92, 0.6, 1))
	tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tag.add_theme_constant_override("outline_size", 5)
	tag.add_theme_font_size_override("font_size", 14)
	return tag


static func _frame_canvas_offset(fr: Dictionary) -> Vector2:
	var imgf: Variant = fr.get("imgFrame")
	if imgf is Dictionary:
		var cv: Variant = (imgf as Dictionary).get("canvas")
		if cv is Dictionary:
			return Vector2(float((cv as Dictionary).get("x", 0.0)), float((cv as Dictionary).get("y", 0.0)))
	return Vector2.ZERO


static func _frame_content_size(fr: Dictionary) -> Vector2:
	var imgf: Variant = fr.get("imgFrame")
	if imgf is Dictionary:
		return Vector2(float((imgf as Dictionary).get("w", 0.0)), float((imgf as Dictionary).get("h", 0.0)))
	return Vector2.ZERO


static func _refs(mf: Dictionary, key: String) -> Dictionary:
	var refs: Variant = mf.get("references")
	if refs is Dictionary and (refs as Dictionary).get(key) is Dictionary:
		return (refs as Dictionary)[key]
	return {}


static func _image_pos(a: Dictionary) -> Vector2:
	var frames: Array = a.get("frames", [])
	if frames.is_empty():
		return Vector2.ZERO
	var ip: Variant = (frames[0] as Dictionary).get("imagePos", [0, 0])
	if ip is Array and (ip as Array).size() >= 2:
		return Vector2(float((ip as Array)[0]), float((ip as Array)[1]))
	return Vector2.ZERO


static func _product_path(product: Variant) -> String:
	if product == null:
		return ""
	if product is Dictionary:
		return str((product as Dictionary).get("path", ""))
	return str(product)


static func _product_texture(product: Variant) -> Texture2D:
	var p := _product_path(product)
	if p.is_empty():
		return null
	return load(p) as Texture2D


## 摆件/NPC 节点：product.type=atlas_texture → 单帧 Sprite2D；否则（spriteframes/elvengard_reuse）
## → AnimatedSprite2D；播放统一交给 _play_animations()（_ready 在建完后调一次）。
## what = 告警措辞（"摆件"/"NPC"），A9 语义不变：缺素材 push_warning 不建、不回落。
static func _make_prop_node(a: Dictionary, what := "摆件") -> Node2D:
	var product: Variant = a.get("product")
	var ppath := _product_path(product)
	if ppath.is_empty():
		push_warning("HendonMyre: " + what + "无 product（A9 跳过）")
		return null
	var ptype := ""
	if product is Dictionary:
		ptype = str((product as Dictionary).get("type", ""))
	if ptype == "missing":
		# T1-1：客户端缺口 IMG（manifest.unresolved_imgs / product.reason）——A9 不建不回落
		push_warning("HendonMyre: " + what + "素材为客户端缺口（A9 跳过）→ " + str((product as Dictionary).get("reason", "")))
		return null
	if ptype == "atlas_texture":
		var tex := load(ppath) as Texture2D
		if tex == null:
			push_warning("HendonMyre: " + what + "纹理缺失（A9 跳过）→ " + ppath)
			return null
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		return s
	var sf := load(ppath) as SpriteFrames
	if sf == null:
		push_warning("HendonMyre: " + what + " SpriteFrames 缺失（A9 跳过）→ " + ppath)
		return null
	var asd := AnimatedSprite2D.new()
	asd.sprite_frames = sf
	asd.centered = false
	return asd


## 层标签 → tscn 静态组（组名=PVF 层标签；z 由组节点持有，子精灵 z_index=0 相对继承）
func _group_for(layer: String) -> Node2D:
	var n := get_node_or_null(NodePath(layer))
	if n is Node2D:
		return n as Node2D
	push_warning("HendonMyre: 未知层组（A9 跳过）→ " + layer)
	return null


## 背景动画的层标签 → 视差组：distantback→far、middleback→middle。
## 本图 [background animation] 只有 far00(distantback)/mid00(middleback) 两个，
## 必须进 Parallax2D 才有滚动（static distantback/middleback 组留空 = tscn 注释定案）。
static func _bg_group_name(layer: String) -> String:
	if layer == "distantback":
		return "far"
	if layer == "middleback":
		return "middle"
	return layer


func _spawn_player() -> void:
	var cid := PlayerFactory.current_cid()
	var pos := _config_spawn()
	# 覆盖出生点（从其他场景带坐标过来时用完即复位）
	if Global.player_spawn_override != Vector2(-1, -1):
		pos = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	# viewport_clamp=false：T0-5 起场景级行走带 clamp + 相机跟随接管（Elvengard/Lorien 范式，骨架期兜底已退役）
	_player_instance = PlayerFactory.spawn_player(cid, _player_container, pos, false)


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


## ── T0-7 BGM（decisions.md 定稿：AudioManager.start_playlist 单曲；散文件路径按洛兰 forest01 先例）──
## 来源链：客户端根 audio.xml `<MUSIC ID="M_HENDONMYRE" FILE="music\hendonmyre_new.ogg"/>`（实测 20214 行）
##   → 散文件 `客户端/Music/hendonmyre_new.ogg`（1,201,507 B）——BGM 是散文件不打包 NPK（Lorien 素材来源.md
##   「BGM 破案」同条规律）→ 拷 `assets/bgm/hendonmyre_new.ogg`（.gitignore:34 assets/ 任意深度忽略不入库，
##   与洛兰两 ogg 同约定，可从客户端重拷）。
## 播放：单曲列表 start_playlist 轮播 = 循环（AudioManager._on_bgm_play 里 audio.loop=true）；fade 1.5 = 洛兰/赛利亚房同值。
## A9：文件缺失 → push_warning 无 BGM，不回落不猜路径（_load_audio 会 push_error，先在这里挡掉）。
const BGM_PATH := "res://main/scene/HendonMyre/assets/bgm/hendonmyre_new.ogg"
const BGM_LIST: Array[String] = [BGM_PATH]
## T1-1 area5 城门曲：audio.xml `M_GATE_NEW → music\gate_new.ogg`（散文件同规律）→ 拷 assets/bgm/gate_new.ogg。
## ⚠️ 分区调用保持字面 `start_playlist(BGM_LIST…` 子串（t07_smoke 源码断言）。
const BGM_PATH_A5 := "res://main/scene/HendonMyre/assets/bgm/gate_new.ogg"
const BGM_LIST_A5: Array[String] = [BGM_PATH_A5]
## T1-prep area10 市政厅曲：audio.xml `M_HENDON_CITYHALL -> music\hendon_cityhall.ogg`。
const BGM_PATH_A10 := "res://main/scene/HendonMyre/assets/bgm/hendon_cityhall.ogg"
const BGM_LIST_A10: Array[String] = [BGM_PATH_A10]
## T1-prep area4 酒馆曲：audio.xml `M_TAVERN_01 -> music\tavern.ogg`（散文件同规律）→ 拷 assets/bgm/tavern.ogg。
const BGM_PATH_A4 := "res://main/scene/HendonMyre/assets/bgm/tavern.ogg"
const BGM_LIST_A4: Array[String] = [BGM_PATH_A4]
const BGM_FADE_IN := 1.5
## T3-2 环境音（城镇）：AMB_TOWN_03 → 客户端 SoundPacks/sounds_amb.npk 抽出为散文件 assets/bgm/amb_town_03.ogg。
## 播放区 = _is_reuse_bgm 集合（area0/1/2/3/6/7/8/9，其 map [sound] 均含 AMB_TOWN_03）；area4/5/10 无。
const AMB_PATH := "res://main/scene/HendonMyre/assets/bgm/amb_town_03.ogg"
## ── T3-1 进城插画 + 标题（首次从艾尔文防线进入 area0 时叠加 ~2s，非返回）──
## 素材：客户端 ImagePacks2/sprite_map_cutscene|title_NPK（_output）解出 → assets/cutscene_png|title_png/（各 1 帧）。
const CUTSCENE_PNG := "res://main/scene/HendonMyre/assets/cutscene_png/cutscene_f000.png"
const TITLE_PNG := "res://main/scene/HendonMyre/assets/title_png/title_f000.png"


## T1-1 当前区 BGM 单曲路径（0/1/5 分发；未注册 → "" + A9 告警）。_on_before_exit 的「仍是本场景曲」守卫用。
func _bgm_path() -> String:
	match area_id:
		0:
			return BGM_PATH
		1:
			return BGM_PATH  # T1-2：area1 与 area0 同曲（audio.xml M_HENDONMYRE，零新增文件）
		5:
			return BGM_PATH_A5
		10:
			return BGM_PATH_A10
		7:
			return BGM_PATH
		6:
			return BGM_PATH
		8:
			return BGM_PATH
		9:
			return BGM_PATH
		2:
			return BGM_PATH
		3:
			return BGM_PATH
		4:
			return BGM_PATH_A4
	push_warning("HendonMyre: 未注册区 BGM（A9）→ area_id=%d" % area_id)
	return ""


## P2：复用 area0 主曲（M_HENDONMYRE）的区集合；其余区（area5/4/10）在 _start_bgm 里各自分支。
static func _is_reuse_bgm(aid: int) -> bool:
	return [0, 1, 2, 3, 6, 7, 8, 9].has(aid)


func _start_bgm() -> void:
	var sounds: Array = _scene_area_dict(_areas_cfg).get("sound", [])
	if sounds.has("AMB_TOWN_03") and FileAccess.file_exists(AMB_PATH):
		EventBus.ambient_play.emit(AMB_PATH, BGM_FADE_IN)
	else:
		EventBus.ambient_stop.emit(0.5)
	# T1-1/T1-2 分区：area5 = 城门曲；area1 = area0 同曲（M_HENDONMYRE 复用，落 area0 分支同文件同列表）；
	# 未注册区 A9 不播；area0 分支与 T0-7 逐字一致
	if area_id == 5:
		if not FileAccess.file_exists(BGM_PATH_A5):
			push_warning("HendonMyre: BGM 文件缺失（A9 无回落）→ " + BGM_PATH_A5)
			return
		AudioManager.start_playlist(BGM_LIST_A5, BGM_FADE_IN)
		return
	if area_id == 10:
		if not FileAccess.file_exists(BGM_PATH_A10):
			push_warning("HendonMyre: BGM 文件缺失（A9 无回落）→ " + BGM_PATH_A10)
			return
		AudioManager.start_playlist(BGM_LIST_A10, BGM_FADE_IN)
		return
	if area_id == 4:
		if not FileAccess.file_exists(BGM_PATH_A4):
			push_warning("HendonMyre: BGM 文件缺失（A9 无回落）→ " + BGM_PATH_A4)
			return
		AudioManager.start_playlist(BGM_LIST_A4, BGM_FADE_IN)
		return
	if not _is_reuse_bgm(area_id):
		push_warning("HendonMyre: 未注册区 BGM（A9 不播）→ area_id=%d" % area_id)
		return
	if not FileAccess.file_exists(BGM_PATH):
		push_warning("HendonMyre: BGM 文件缺失（A9 无回落）→ " + BGM_PATH)
		return
	AudioManager.start_playlist(BGM_LIST, BGM_FADE_IN)


## 接棒场景已选择音轨；分别检查BGM与环境音归属，避免漏停或误停。
func _setup_shonan_travel() -> void:
	# 诺羽区域传送读取同一配置；保留既有烘焙NPC位置和朝向。
	if area_id != 6:
		return
	var cfg := ConfigStore.read_dict("res://main/scene/Shonan/shonan_areas.json")
	_shonan_travel = cfg.get("travel", {})
	if area_id != int(_shonan_travel.get("hendon_area", -1)):
		return
	for npc in $NpcContainer.get_children():
		if int(float(npc.get_meta("npc_id", -1))) != int(_shonan_travel["hendon_npc"]):
			continue
		var sprite := npc.get_node("Sprite") as AnimatedSprite2D
		var texture := sprite.sprite_frames.get_frame_texture("idle", 0)
		var visible := texture.get_image().get_used_rect()
		var left := float(texture.get_width() - visible.end.x) if sprite.flip_h else float(visible.position.x)
		var hit := Control.new()
		hit.name = "TravelInteraction"
		hit.position = sprite.position + Vector2(left, float(visible.position.y))
		hit.size = Vector2(visible.size)
		hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hit.mouse_filter = Control.MOUSE_FILTER_STOP
		npc.add_child(hit)
		hit.gui_input.connect(_on_shonan_travel_input)
		npc.set_meta("npc_travel_action", _on_shonan_travel_selected.bind(0))
		npc.set_meta("npc_travel_label", "区域传送：虚祖首都·素喃")
		return
	push_warning("HendonMyre: 诺羽传送NPC缺失")


func _on_shonan_travel_input(event: InputEvent) -> void:
	if _transitioning or not (event is InputEventMouseButton):
		return
	var click := event as InputEventMouseButton
	if not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if _shonan_travel_menu == null:
		_shonan_travel_menu = PopupMenu.new()
		_shonan_travel_menu.add_item("区域传送：虚祖首都·素喃", 0)
		_shonan_travel_menu.id_pressed.connect(_on_shonan_travel_selected)
		add_child(_shonan_travel_menu)
	_shonan_travel_menu.position = get_window().position + Vector2i(get_viewport().get_mouse_position())
	_shonan_travel_menu.popup()
	get_viewport().set_input_as_handled()


func _on_shonan_travel_selected(_id: int) -> void:
	if _transitioning:
		return
	_transitioning = true
	call_deferred("_perform_shonan_travel")


func _perform_shonan_travel() -> void:
	var aid := int(_shonan_travel["shonan_area"])
	var path := "res://main/scene/Shonan/Shonan%s.tscn" % ("" if aid == 0 else "_area%d" % aid)
	var scene := load(path) as PackedScene
	if scene == null:
		push_error("HendonMyre: 素喃目标场景缺失")
		_transitioning = false
		return
	var land: Array = _shonan_travel["to_shonan"]
	Global.player_spawn_override = Vector2(float(land[0]), float(land[1]))
	SceneManager.goto(scene.instantiate(), "shonan" if aid == 0 else "shonan_area%d" % aid)


func _on_before_exit() -> void:
	var successor := get_tree().current_scene
	if successor != null and successor != self and successor.get_script() == get_script():
		return
	var cur := AudioManager.bgm_player.stream
	if cur != null and cur.resource_path == _bgm_path():
		AudioManager.stop_playlist(0.5)
	var ambient := AudioManager.ambient_player.stream
	if ambient != null and ambient.resource_path == AMB_PATH:
		EventBus.ambient_stop.emit(0.5)


## ── T0-8：出口触发框架（数据=main/scene/HendonMyre/hendonmyre_areas.json → 运行期 Area2D，Elvengard.gd:83-96 门区同范式）──
## 数据链：PVF town/HendonMyre.twn [area] 段 + 各区 map [town movable area] 六列 → .tmp/hendonmyre_twn_extract.json
##   → config（六列原值零篡改；D1 工程性回程行 source=engineered 带 reason/entry_from）→ 本函数。
## 只建 scene_area 区（本 tscn=area0）的行：rect 原值 → Area2D（layer=0 / mask=CombatLayers.PLAYER_BODY /
##   CollisionShape2D=RectangleShape2D，中心=rect 中心、尺寸=w,h）——**矩形与 config 逐项等值是 smoke 铁律**
##   （P0 不做几何扩展；可达性边界写在各行 trigger_note）。to.town=-1 → exit_action 判 skip，不建出口；
##   T1-4 起该行是「本区副本门 zone」→ 由 _setup_dungeon_gate_areas 建占位区（非出口，见其注释）。
## P0 分发（decisions.md D1/D2/D3 + T1-2 D1 复议 + T1-3）= exit_action 静态纯函数：
##   "goto"        → to.town=1 回艾尔文防线（_goto_elvengard：goto 前写落点 override，T0-9；
##                   T1-2 起含 area1 的 PVF 真实行 (3777,219)——engineered 与 pvf 不再区分 source）
##   "goto_area"   → T1-3 同镇跨区（to.town==2 且 to.area ∈ AREA_SCENES）→ _goto_area 真传送
##                   （scene_id：area0=hendonmyre / 其余 hendonmyre_area{N}；落点三级优先 land→spawn→A9）
##   "placeholder" → D3 占位 toast「建设中」**绝不跳转**（town==2 未建区与跨城 3/5/8 同路）
##   "skip"        → to.town=-1 原值行，不建不处理
## B（2026-10-08）：已烘焙场景运行期只补信号连线——tscn 存不了 `body_entered.bind(row)`（出口行是 dict）。
## 出口：按名 ExitArea_{i} 找节点，行 = config areas[area_id].movable[i]（与烘焙时同一事实源）；
## 门区：DungeonGateArea/TownGateArea 按名接线（无 bind，本可存进 tscn，但统一走运行期以免两套路径）。
## 建筑/摆件/NPC/tile 已在 tscn 静态存在，无需建。
func _wire_baked_signals() -> void:
	var area := _scene_area_dict(_areas_cfg)
	var movs: Variant = area.get("movable")
	if movs is Array:
		for i in (movs as Array).size():
			var row: Variant = (movs as Array)[i]
			if not (row is Dictionary) or exit_action(row as Dictionary) == "skip":
				continue
			var e := get_node_or_null(NodePath("ExitArea_%d" % i))
			if e is Area2D:
				(e as Area2D).body_entered.connect(_on_exit_body_entered.bind(row))
	var dg := get_node_or_null(NodePath("DungeonGateArea"))
	if dg is Area2D:
		(dg as Area2D).body_entered.connect(_on_dungeon_gate_body_entered)
		(dg as Area2D).body_exited.connect(_on_dungeon_gate_body_exited)
	var tg := get_node_or_null(NodePath("TownGateArea"))
	if tg is Area2D:
		(tg as Area2D).body_entered.connect(_on_town_gate_body_entered)
		(tg as Area2D).body_exited.connect(_on_town_gate_body_exited)


## A9：config 缺失/解析失败 → load_areas() 已 push_warning，这里不建出口、不崩、不猜。
func _setup_exits() -> void:
	var built := _build_exit_areas(_areas_cfg)
	log.info("HendonMyre: 出口 Area2D 已建 {}", built)


## ── T1-4：副本门全占位（D2 定稿，2026-10-08）——不接入副本，仅原地提示 ──
## 数据（唯一事实源 = config，PVF 原值）：
##   area.dungeon_gate = 本区所属副本 id（area0=102 / area4=8 / area6=2 / area7=14 / area9=7，其余 null）；
##   顶级 dungeon_gates = id → 副本中文名（102 普鲁兹发电站 / 8 烈焰格拉卡 / 2 洛兰深处 / 14 黑暗玄廊 / 7 格拉卡）。
##   门位 rect = 本区 movable 里 to=(-1,-1) 的那一行（PVF 原生编码）——**实证相关性**：5 个 dungeon_gate
##   非空区各恰有 1 条 to=(-1,-1) 行、6 个无门区全为 0 → 该行 = 引擎的「副本门 zone」，**非手工猜测**；
##   area0 = [450,160,40,59]（∈ walk_rects[6] 平台 (407,199..467,269) 的右上叠区，真身体可从带内走入、
##   与 area0 全部出口 rect 0 相交）。
## 行为（Q7）：玩家进 zone → `_show_exit_toast("<副本名>：副本暂未开放")`；**不**开 DungeonSelectWindow、
##   **不** stop_playlist（城镇 BGM 不断）、**不** SceneManager.goto、**不**动 dungeons.json。
##   进/出重臂（_dungeon_gate_inside 真读去抖，防 zone 内抖动连发）。
## A9：dungeon_gate 为空 → 正常不建（area1/area5）；非空但无 to=(-1,-1) 行 → push_warning 不建不猜。
## ── T3-4：跨城 gate（twn area 级 `[gate] x y` = 跨城传送点，按坐标配对；Hendon area5 (532,297) ↔ 西海岸 area2 同坐标）──
## D3 占位：踩门 → toast「<目标镇名>建设中，暂不可前往」，不切场景/不动 BGM；目标镇名来自 config areas[id].gate_to。
## 门区 = gate 点为中心的 48×96 竖带（Elvengard 门区同范式 layer=0/mask=PLAYER_BODY）。A9：无 gate/gate_to → 不建。
## T3-1：进城插画（全屏）+ 标题（顶部）叠加层：淡入 0.35 → 停 1.4 → 淡出 0.5 → 自释放；不阻塞玩法。
## 运行时 Image.load_from_file + ImageTexture（assets/ 内 PNG 无需 .import；A9 缺图不显示）。
func _play_entering_title() -> void:
	if not (FileAccess.file_exists(CUTSCENE_PNG) and FileAccess.file_exists(TITLE_PNG)):
		push_warning("HendonMyre: 进城插画/标题素材缺失（A9 不显示）")
		return
	var cut_img := load(CUTSCENE_PNG) as Texture2D
	var ttl_img := load(TITLE_PNG) as Texture2D
	if cut_img == null or ttl_img == null:
		return
	preload("res://main/scene/TownEntering.gd").show_on(self, cut_img, ttl_img)


func _setup_town_gate_area() -> void:
	var area := _scene_area_dict(_areas_cfg)
	var g: Variant = area.get("gate")
	if not (g is Array) or (g as Array).size() < 2:
		return
	var center := Vector2(float((g as Array)[0]), float((g as Array)[1]))
	var gate := Area2D.new()
	gate.name = "TownGateArea"
	gate.collision_layer = 0
	gate.collision_mask = CombatLayers.PLAYER_BODY
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(24.0, 48.0)  # 缩小：不与 area5 出生/落点 (499,250) 相交（防出生即弹 or t13 落点带 toast）
	col.shape = shape
	col.position = center
	gate.add_child(col)
	if not _baking:  # B 烘焙态不连线（运行期 _wire_baked_signals 补）
		gate.body_entered.connect(_on_town_gate_body_entered)
		gate.body_exited.connect(_on_town_gate_body_exited)
	add_child(gate)
	log.info("HendonMyre: 跨城 gate 占位区已建 center={} → {}", center, area.get("gate_to"))


func _on_town_gate_body_entered(body: Node) -> void:
	if body != _player_instance or _town_gate_inside:
		return
	_town_gate_inside = true
	var area := _scene_area_dict(_areas_cfg)
	var to_v: Variant = area.get("gate_to")
	if to_v is Dictionary:
		_show_exit_toast(_exit_label({ "to": to_v }))


func _on_town_gate_body_exited(body: Node) -> void:
	if body != _player_instance:
		return
	_town_gate_inside = false


func _setup_dungeon_gate_areas() -> void:
	var area := _scene_area_dict(_areas_cfg)
	if area.is_empty():
		return
	var dg: Variant = area.get("dungeon_gate")
	if dg == null:
		return  # 本区无副本门（area1/area5 正常）
	var rect := dungeon_gate_rect(_areas_cfg, area_id)
	if rect.size == Vector2.ZERO:
		push_warning("HendonMyre: dungeon_gate=%s 但无 to=(-1,-1) 门位行（A9 不建副本门）→ %s" % [str(dg), AREAS_CONFIG_PATH])
		return
	var gate := Area2D.new()
	gate.name = "DungeonGateArea"
	gate.collision_layer = 0
	gate.collision_mask = CombatLayers.PLAYER_BODY
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	col.shape = shape
	col.position = rect.get_center()
	gate.add_child(col)
	if not _baking:  # B 烘焙态不连线（运行期 _wire_baked_signals 补）
		gate.body_entered.connect(_on_dungeon_gate_body_entered)
		gate.body_exited.connect(_on_dungeon_gate_body_exited)
	add_child(gate)
	log.info("HendonMyre: 副本门占位区已建 id={} name={} rect={}", dg, dungeon_gate_name(_areas_cfg, area_id), rect)


## T1-4 门位 rect（静态纯函数 → smoke 直测）：areas[aid].movable 里 to.town==-1 且 to.area==-1 行的 rect；
## 缺 → Rect2()（size 0，调用方按 A9 不建不猜）。
static func dungeon_gate_rect(cfg: Dictionary, aid := 0) -> Rect2:
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var movs: Variant = (a as Dictionary).get("movable")
			if not (movs is Array):
				break
			for row in (movs as Array):
				if not (row is Dictionary):
					continue
				var to_v: Variant = (row as Dictionary).get("to")
				if not (to_v is Dictionary):
					continue
				if int((to_v as Dictionary).get("town", 0)) == -1 and int((to_v as Dictionary).get("area", 0)) == -1:
					var r_v: Variant = (row as Dictionary).get("rect")
					if r_v is Array and (r_v as Array).size() >= 4:
						var q := r_v as Array
						return Rect2(float(q[0]), float(q[1]), float(q[2]), float(q[3]))
	return Rect2()


## T1-4 副本名（静态纯函数 → smoke 直测）：顶级 dungeon_gates[id]；缺 → "副本 %d"（就地拼 id 不猜名，同 _area_name 口径）。
static func dungeon_gate_name(cfg: Dictionary, aid := 0) -> String:
	var gid := -1
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var dg_v: Variant = (a as Dictionary).get("dungeon_gate")
			if dg_v != null:
				gid = int(dg_v)
			break
	if gid == -1:
		return "副本 %d" % aid
	var names: Variant = cfg.get("dungeon_gates")
	if names is Dictionary and (names as Dictionary).has(str(gid)):
		return str((names as Dictionary)[str(gid)])
	return "副本 %d" % gid


func _connect_training_approach() -> void:
	if area_id != 0: return
	var gate := get_node_or_null("DungeonGateArea") as Area2D
	if gate == null: return
	var shape: CollisionShape2D = gate.get_child(0)
	var rect: Rect2 = _player_container.transform.affine_inverse()*gate.transform*shape.transform*shape.shape.get_rect()
	# 入口在编辑器中上移后与原走带有空隙，只按实际门宽接到最近的下方走带。
	# 不改门位置、美术或PVF行走数据，其他地区不增加通道。
	var best := Rect2()
	for native: Rect2 in _walk_rects:
		if rect.get_center().x < native.position.x or rect.get_center().x > native.end.x: continue
		var left := maxf(rect.position.x,native.position.x)
		var right := minf(rect.end.x,native.end.x)
		if left < right and native.position.y > rect.get_center().y:
			var corridor := Rect2(Vector2(left,rect.get_center().y),Vector2(right-left,native.position.y-rect.get_center().y+0.1))
			if not best.has_area() or corridor.size.y < best.size.y: best = corridor
	if best.has_area(): _walk_rects.append(best)


func _on_dungeon_gate_body_entered(body: Node) -> void:
	if body != _player_instance or _dungeon_gate_inside or _transitioning:
		return
	# 用户确认风振左侧现有入口通修炼道场；其余区域副本门保留原占位。
	if area_id == 0:
		var gate: Area2D = get_node("DungeonGateArea")
		var shape: CollisionShape2D = gate.get_child(0)
		var rect := Rect2(gate.position+shape.position-shape.shape.size*0.5,shape.shape.size)
		var envelope := TownArrival._body_envelope(_player_instance)
		if not Rect2(_player_instance.position+envelope.position,envelope.size).intersects(rect):
			return  # 丢弃出生调整前缓存的碰撞，避免无意进图。
		_dungeon_gate_inside = true
		_transitioning = true
		_enter_training_room.call_deferred()
		return
	_dungeon_gate_inside = true
	_show_exit_toast("%s：副本暂未开放" % dungeon_gate_name(_areas_cfg, area_id))


func _enter_training_room() -> void:
	var gate: Area2D = get_node("DungeonGateArea")
	var shape: CollisionShape2D = gate.get_child(0)
	var rect := Rect2(gate.position+shape.position-shape.shape.size*0.5,shape.shape.size)
	var area := _scene_area_dict(_areas_cfg)
	var obstacles: Array[Rect2] = [rect]
	for i in area.movable.size():
		obstacles.append(TownArrival._portal_rect(self,i,area.movable[i]))
	var result := TownArrival.solve(area,rect,TownArrival._body_envelope(_player_instance),obstacles,0.5,"down")
	if result.is_empty():
		_transitioning = false
		push_error("赫顿玛尔修炼入口前没有可用回程位置")
		return
	var room: Node = load("res://main/scene/TrainingRoom/TrainingRoom.tscn").instantiate()
	room.set("return_position",result.position)
	room.set("return_facing_right",_player_instance.get("facing_right"))
	room.set("return_scene_path",scene_file_path)
	SceneManager.goto(room,"training_room")


func _on_dungeon_gate_body_exited(body: Node) -> void:
	if body != _player_instance:
		return
	_dungeon_gate_inside = false


## config 读取（A9 单点告警：read_dict 对缺文件 push_error，这里补 push_warning 说明后果；
## smoke 用假路径直测「返回 {} 不崩」）。
static func load_areas(path: String) -> Dictionary:
	var cfg := ConfigStore.read_dict(path)
	if cfg.is_empty():
		push_warning("HendonMyre: 出口 config 缺失/为空（A9 不建出口、出生点退 SPAWN_POS）→ " + path)
	return cfg


## 出生点（T0-8 数据化）：权威 = config areas[scene_area].spawn；config 缺/字段缺 → SPAWN_POS 原值兜底。
func _config_spawn() -> Vector2:
	var area := _scene_area_dict(_areas_cfg)
	var sp: Variant = area.get("spawn")
	if sp is Array and (sp as Array).size() >= 2:
		return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
	return SPAWN_POS


## 当前区字典（areas[] 按 id 找；缺 → {}）。
## T1-1：权威从 config 顶层 scene_area 改为 @export area_id（scene_area 键保留在 config 不删、代码不再读；
## area0 默认 0 与原值同 → 行为不变，t08_smoke 对 config scene_area=0 的断言不受影响）。
func _scene_area_dict(cfg: Dictionary) -> Dictionary:
	var areas: Variant = cfg.get("areas")
	if not (areas is Array):
		return {}
	var want := area_id
	for a in (areas as Array):
		if a is Dictionary and int((a as Dictionary).get("id", -1)) == want:
			return a
	return {}


## 出口动作分发（纯静态纯函数 → smoke 直测四类返回值；决策=decisions.md D1/D2/D3 + D1 复议 + T1-3）。
## T1-2 复议定稿：to.town==1（艾尔文防线）一律 "goto"（不再看 source）——area1 的 PVF 真实行
## (3777,219)→(town1,area0) 需真传送回艾尔文防线（原「pvf 行=占位」使该行失效）；
## area0 的 7 条 pvf 行无 town==1（实测）→ area0 行为不变；engineered 回程行照旧 "goto"。
## T1-3 复议定稿：to.town==2（赫顿玛尔）且 to.area ∈ AREA_SCENES → "goto_area" 真传送；
##   未建成区（2/3/4/6/7/8/9/10）与跨城（3/5/8）保持 "placeholder"。
## T0-10 复议定稿（斯顿雪域 T0-10，2026-10-11）：to.town==5（斯顿雪域）→ "goto_stormpass" 真跳
##   （斯顿 area0 (5,0) 行 = PVF 原生双向回程；斯顿侧 →(2,8) 同日由其 _goto_hendonmyre 接线）。
static func exit_action(exit: Dictionary) -> String:
	var town := -1
	var area := -1
	var to_v: Variant = exit.get("to")
	if to_v is Dictionary:
		town = int((to_v as Dictionary).get("town", -1))
		area = int((to_v as Dictionary).get("area", -1))
	if town == -1:
		return "skip"
	if town == TOWN_ELVENGARD:
		return "goto"
	if town == TOWN_HENDONMYRE and AREA_SCENES.has(area):
		return "goto_area"
	if town == TOWN_WESTCOAST:
		return "goto_westcoast"
	if town == TOWN_STORMPASS:
		return "goto_stormpass"
	return "placeholder"


func _build_exit_areas(cfg: Dictionary) -> int:
	var area := _scene_area_dict(cfg)
	if area.is_empty():
		return 0  # 空 config 的告警在 load_areas（A9 单点）
	var movs: Variant = area.get("movable")
	if not (movs is Array):
		return 0
	var built := 0
	for i in (movs as Array).size():
		var row: Variant = (movs as Array)[i]
		if not (row is Dictionary):
			continue
		if exit_action(row) == "skip":
			continue
		var a := _make_exit_area(row as Dictionary, i)
		if a == null:
			continue
		add_child(a)
		built += 1
	return built


## 单个出口 Area2D（Elvengard 门区同范式）。名 = ExitArea_{movable 下标} → smoke 按名回查 config 行对拍。
func _make_exit_area(row: Dictionary, idx: int) -> Area2D:
	var rect_v: Variant = row.get("rect")
	if not (rect_v is Array) or (rect_v as Array).size() < 4:
		push_warning("HendonMyre: 出口行缺 rect（A9 跳过）→ " + str(row))
		return null
	var r := rect_v as Array
	var rect := Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
	var area := Area2D.new()
	area.name = "ExitArea_%d" % idx
	area.collision_layer = 0
	area.collision_mask = CombatLayers.PLAYER_BODY
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	col.shape = shape
	col.position = rect.get_center()
	area.add_child(col)
	if not _baking:  # B 烘焙态不连线（bind dict 存不进 tscn；运行期 _wire_baked_signals 补）
		area.body_entered.connect(_on_exit_body_entered.bind(row))
	return area


func _on_exit_body_entered(body: Node, row: Dictionary) -> void:
	if not TownArrival.is_touching_portal(self,body,row):
		return
	if body != _player_instance or _transitioning:
		return
	match exit_action(row):
		"goto":
			_transitioning = true
			call_deferred("_goto_elvengard")
		"goto_area":
			# T1-3 区间传送（结构与 "goto" 分支镜像：先置防重入再跳，A9 失败会复位）
			_transitioning = true
			call_deferred("_goto_area", row)
		"goto_westcoast":
			_transitioning = true
			call_deferred("_goto_westcoast")
		"goto_stormpass":
			# T0-10 跨城（结构与 "goto_westcoast" 分支镜像：先置防重入再跳，A9 失败会复位）
			_transitioning = true
			call_deferred("_goto_stormpass")
		"placeholder":
			_show_exit_toast(_exit_label(row))


## 跨城：赫顿玛尔 → 西海岸（西海岸侧 T0-9 接线；走西海岸 area0 默认出生点）。
func _goto_westcoast() -> void:
	var packed := ResourceLoader.load("res://main/scene/WestCoast/WestCoast.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_warning("HendonMyre: WestCoast.tscn 加载失败，出口 goto 未执行")
		_transitioning = false
		return
	SceneManager.goto(packed.instantiate(), "westcoast")


## 跨城：赫顿玛尔 area8 → 斯顿雪域（斯顿雪域侧 T0-10 同日接线 _goto_hendonmyre；
## 结构与 _goto_westcoast 逐款镜像）。**不写 override**——斯顿 area0 config spawn (1966,804)
## 即正确落点（StormPass._spawn_player 三级取 config spawn，StormPass.gd:469；出生点距
## (2,8) 出口 rect 左缘 224px 无落地即触）。
func _goto_stormpass() -> void:
	var packed := ResourceLoader.load("res://main/scene/StormPass/StormPass.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_warning("HendonMyre: StormPass.tscn 加载失败，出口 goto 未执行")
		_transitioning = false
		return
	SceneManager.goto(packed.instantiate(), "stormpass")


## P0 唯一跳转：to.town=1 回 Elvengard（D1 + T1-2 复议：area1 pvf 真实行也走此路）；
## goto 前写落点 override（T0-9 消费 entry_from.spawn——area1 行无 entry_from → 默认出生点+A9 告警）。
## scene_id="elvengard_return" = Lorien.gd:565 回城同名（当前无消费方，仅语义记录）；
## BGM 交接：本场景只停自己的曲，艾尔文统一通过 AudioManager 接棒。
func _goto_elvengard() -> void:
	var packed := ResourceLoader.load("res://main/scene/Elvengard/Elvengard.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_warning("HendonMyre: Elvengard.tscn 加载失败，出口 goto 未执行")
		_transitioning = false
		return
	# 原生城市区与历史工程出口共用艾尔文配置中的安全回程点。
	var elven_cfg := ConfigStore.read_dict("res://main/scene/Elvengard/elvengard_areas.json")
	var arrival: Array = elven_cfg["return_spawns"]["hendonmyre"]
	Global.player_spawn_override = Vector2(arrival[0], arrival[1])
	SceneManager.goto(packed.instantiate(), "elvengard_return")


## ── T1-3：同镇跨区传送（area0↔area5↔area1）——结构完全镜像 _goto_elvengard ──
## （_transitioning 防重入、A9 失败复位不卡死、ResourceLoader.CACHE_MODE_IGNORE、
##   Global.player_spawn_override 写入即由目标区 _spawn_player 取用即复位）。
## 落点三级优先（与 config _comment ③a 同一声明）：
##   ① 源行显式 land —— 仅 →area0 两行有（(1591,280)/(1446,369)，t13_probe 实测）；
##   ② 目标区 areas[target].spawn —— area0→area1/area5 走这条（= T1-1/T1-2 已验证的出生落点）；
##   ③ 都缺 = A9 不写 override、走目标区默认出生点 + push_warning，**绝不猜坐标**。
## scene_id：目标 area0 → "hendonmyre"（T0-9 入场同名），其余 "hendonmyre_area{N}"。
## BGM 交接不用管：目标区 _start_bgm 在 add_child 当帧起曲；本场景 tree_exiting 守卫
##   只在「当前流仍是本场景曲」时停 → 新曲已顶流则自动跳过，不会误杀（_on_before_exit 注释同款）。
func _goto_area(row: Dictionary) -> void:
	var to_v: Variant = row.get("to")
	if not (to_v is Dictionary):
		push_warning("HendonMyre: 出口行缺 to（A9 不跳转）→ " + str(row))
		_transitioning = false
		return
	var target := int((to_v as Dictionary).get("area", -1))
	var tscn_path := str(AREA_SCENES.get(target, ""))
	if tscn_path.is_empty():
		push_warning("HendonMyre: 目标区未建成（A9 不跳转）→ area %d" % target)
		_transitioning = false
		return
	var packed := TownScenes.instantiate(tscn_path,2,target)
	if packed == null:
		push_warning("HendonMyre: 目标区场景加载失败，区间传送未执行 → " + tscn_path)
		_transitioning = false
		return
	var land := area_land_override(_areas_cfg, row, target)
	if land != Vector2(-1, -1):
		Global.player_spawn_override = land
	else:
		push_warning("HendonMyre: 区间落点缺失（land 与目标区 spawn 均无，A9）→ 走目标区默认出生点")
	SceneManager.goto(packed, _area_scene_id(target))


## T1-3 目标 scene_id：area0 = "hendonmyre"（与 T0-9 Elvengard→本场景同名，current_scene_id 口径一致），其余 "hendonmyre_area{N}"。
static func _area_scene_id(aid: int) -> String:
	if aid == 0:
		return "hendonmyre"
	return "hendonmyre_area%d" % aid


## T1-3：区间落点 override（静态纯函数 → smoke 直测）；三级优先见 _goto_area 注释。
## 返回 Vector2(-1,-1) 哨兵 = 无落点信息（调用方据此不写 override，A9 走目标区默认出生点，绝不猜坐标）。
static func area_land_override(cfg: Dictionary, row: Dictionary, aid := -1) -> Vector2:
	var land_v: Variant = row.get("land")
	if land_v is Array and (land_v as Array).size() >= 2:
		return Vector2(float((land_v as Array)[0]), float((land_v as Array)[1]))
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var sp: Variant = (a as Dictionary).get("spawn")
			if sp is Array and (sp as Array).size() >= 2:
				return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
	return Vector2(-1, -1)


## T0-9：回程落点 override（静态纯函数 → smoke 直测；T1-1 加 aid 参数，默认 0 = area0 原行为）。
## 值 = config areas[aid].movable 里 source=engineered 行的 entry_from.spawn；
## 缺 config/缺行/缺字段 → 返回 Vector2(-1,-1) 哨兵（调用方据此不写 override，A9 不猜坐标）。
static func return_spawn_override(cfg: Dictionary, aid := 0) -> Vector2:
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		var want := aid
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != want:
				continue
			var movs: Variant = (a as Dictionary).get("movable")
			if not (movs is Array):
				break
			for row in (movs as Array):
				if not (row is Dictionary) or str((row as Dictionary).get("source", "")) != "engineered":
					continue
				var ef_v: Variant = (row as Dictionary).get("entry_from")
				if not (ef_v is Dictionary):
					break
				var sp: Variant = (ef_v as Dictionary).get("spawn")
				if sp is Array and (sp as Array).size() >= 2:
					return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
	return Vector2(-1, -1)


## 占位 toast 文案（D3 的 UI 皮；逻辑判定全在 exit_action，headless 只需断言 toast 节点存在）。
## 目标名全来自 config 名表（towns/areas），查不到就地拼 id 不猜名。
func _exit_label(row: Dictionary) -> String:
	var to_v: Variant = row.get("to")
	if not (to_v is Dictionary):
		return "出口建设中，暂不可前往"
	var to := to_v as Dictionary
	var town_id := int(to.get("town", -1))
	var area_id := int(to.get("area", -1))
	var town_zh := "未知道镇 %d" % town_id
	var towns_v: Variant = _areas_cfg.get("towns")
	if towns_v is Dictionary and (towns_v as Dictionary).has(str(town_id)):
		town_zh = str((towns_v as Dictionary)[str(town_id)])
	if town_id == int(_areas_cfg.get("scene_town", -1)):
		return "「%s·%s」建设中，暂不可前往" % [town_zh, _area_name(_areas_cfg, area_id)]
	return "「%s」建设中，暂不可前往" % town_zh


static func _area_name(cfg: Dictionary, area_id: int) -> String:
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if a is Dictionary and int((a as Dictionary).get("id", -1)) == area_id:
				return str((a as Dictionary).get("name", "区 %d" % area_id))
	return "区 %d" % area_id


## 占位提示（单槽新替旧：重复触发只换文案不叠层）；淡入 0.15 → 停 1.4 → 淡出 0.4 → 自释放。
## T1-4 修正：旧层先 remove_child 再 queue_free（同帧新增同名节点会被 Godot 自动改名 → 节点名不确定，
##   破坏「单槽名 ExitToast」契约；同步摘除可保证新层恒名 ExitToast）。
func _show_exit_toast(msg: String) -> void:
	if _toast_layer != null and is_instance_valid(_toast_layer):
		remove_child(_toast_layer)
		_toast_layer.queue_free()
	_toast_layer = null
	var layer := CanvasLayer.new()
	layer.name = "ExitToast"
	layer.layer = 50
	var label := Label.new()
	label.text = msg
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.offset_left = -300.0
	label.offset_right = 300.0
	label.offset_top = 48.0
	label.offset_bottom = 96.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(1, 0.92, 0.6, 1))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 5)
	# ⚠️ CanvasLayer 无 modulate（SCRIPT ERROR 教训 2026-10-08）→ 淡入淡出落在 Label 上
	label.modulate = Color(1, 1, 1, 0)
	layer.add_child(label)
	add_child(layer)
	_toast_layer = layer
	var tw := layer.create_tween()
	tw.tween_property(label, "modulate:a", 1.0, 0.15)
	tw.tween_interval(1.4)
	tw.tween_property(label, "modulate:a", 0.0, 0.4)
	tw.tween_callback(layer.queue_free)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_switch_character"):
		var player := _player_instance as BasePlayerCharacter
		if _transitioning or player == null or player.current_state == BasePlayerCharacter.State.Dead:
			return
		if _swap_window == null:
			_swap_window = preload("res://main/ui/CharacterSwapWindow.tscn").instantiate()
			add_child(_swap_window)
			_swap_window.character_selected.connect(_on_character_selected)
		_swap_window.open(PlayerFactory.current_cid())
		get_viewport().set_input_as_handled()


func _on_character_selected(cid: String) -> void:
	if cid == PlayerFactory.current_cid():
		return
	var player := PlayerFactory.swap_player(_player_instance, cid, false)
	if player != null:
		Global.current_character_id = cid
		_player_instance = player
		GameHUD.ensure_bound(player)
