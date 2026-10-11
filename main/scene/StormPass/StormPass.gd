extends Node2D
# 斯顿雪域（StormPass）—— 第五个城镇子包（4 区 area0-3；PVF `(r)stormpass` 系 map 复刻）
#
# T0-5（本文件）：area0 内容 builder——消费 assets/manifest.json（T0-2）+ raw map 原文
# （`assets/raw/stormpass.map`，PVF map 段落文本；T2-3 自 .tmp/stormpass_raw/ 出清），向 tscn 既有分组填充
# extended tile 平铺 + 视差背景 + 摆件。area1-3 内容 = P1 按赫顿多区范式派生（本任务不建）。
# T0-6/T0-7（同文件追加）：行走带 clamp（config walk_rects 并集）+ 相机 limit 独立标定（内容实测
#   0..1558：top=视差顶对齐 / bottom=tile 8 行末；2026-10-11 问题③ 曾改 997 藏带下淡块、同日二修
#   回滚——997 把相机 y 上限压到 697，下半区「相机不跟随」实锤为该修复引入的回归；详见常量注释）
#   + 玩家生成（config spawn 三级范式）+ area0 NPC×4（manifest references.npc，
#   NameTag/朝向/HendonMyre._make_npc_node 同款落位公式）。
# T0-8b/T0-9（同文件追加）：BGM+环境音（config sound/env 的音频 id 经 SOUND_OGG 映射表 →
#   AudioManager 单曲 playlist 轮播=循环 + EventBus.ambient_play 第 4 通道，离场停带双守卫）+
#   出口框架（config movable → ExitArea_0..3 rect 零 mutation + exit_action 四态分发）。
# P1（2026-10-11）：多区泛化——area1-3 tscn（StormPass_area{N}.tscn）+ AREA_SCENES 四区注册表 +
#   区间传送 _goto_area（落点三级 land→目标 spawn→门行 door_land，绝不猜坐标）+ 副本门占位
#   （config dungeon_gates 名表 + town==-1 movable 行 → DungeonGateArea → toast「猛毒雷鸣废墟：副本暂未开放」）+
#   逐区 raw map/camera/BGM/NPC（AREA_RAW_MAP/AREA_VIEW_Y per-area 字典；SPAWN_POS/VIEW_TOP/BOTTOM 仅 area0）。
#   exit_action 四态：skip（town==-1 副本门行）/ goto_area（town==5 且 AREA_SCENES.has）/
#   goto_town（跨城白名单 CROSS_TOWNS=[2] 赫顿玛尔）/ placeholder（公会大厅 town==8 等占位）。
# 范式 = `main/scene/HendonMyre/HendonMyre.gd`（无 class_name，extends Node2D，@export area_id 多区分发；
#   manifest helpers/_make_prop_node/_play_animations 逐函数复刻，A9 语义不变）。
#
# ⚠️ 摆位事实源 = raw map 原文（**不是** manifest.placements）：manifest placements 跨全 4 区、
#   不带 area 字段（t05_probe2 实测 gates 4 条摆放跨 (125,967)/(158,527)/(130,547)×2），
#   area0 逐条坐标只有 raw map 的 [extended tile]/[animation]/[background animation] 段可信；
#   manifest 只负责 references.til|ani → product（贴图/帧表）解析。
# ⚠️ raw 路径在 assets/raw/（T0-1 自 pvfUtility 抽取，原在 .tmp/stormpass_raw/、T2-3 出清；
#   assets/ 本地保留 git 忽略）。烘焙态（tscn 带 baked meta）运行期**不读 raw**——仅未烘焙/重跑
#   builder 时消费；assets 缺失时 builder 降级为「无内容 + push_warning」（A9 单路不回落）。

@export var area_id: int = 0

## ── T0-6：行走带/相机/出生点 config（areas[area_id] 是行走带/出口/出生点唯一事实源）──
const AREAS_CONFIG_PATH := "res://config/stormpass_areas.json"
## T0-6 相机纵向 limit（⚠️ 独立标定，绝不抄赫顿 0/600）：内容实测——
##   bg far01 顶对齐 BG_Y=0 覆盖 0..999 → limit_top=0（bg 内容顶）。
##   VIEW_BOTTOM=1558（tile 8 行末 278+8×160；2026-10-11 二修回滚）：问题③ 曾改 997 想藏带下
##     row4-5 淡块，结果相机 y 上限 = 997−300 = 697 → 玩家下行过 697 后相机冻结、角色沉向屏底
##     （y915=屏 518=HUD 顶，半身入 HUD）——用户复报「这片区域相机不跟随」实锤为该修复引入的回归。
##     回滚后相机 y=clampf(player.y,300,1258)：玩家 ≤1258 恒 = player.y 全程跟随居中（q2c 修前实测）；
##     行走带 2026-10-11 用户授权扩至 1558（config 第 8 矩形 [40,915,2203,1558]，PVF 原底=915）
##     → 1258..1558 段相机钉 1258、view 底 = 1558 恰贴 tile 底不露灰，玩家沉向屏底/HUD 带
##     （带底取舍：屏幕 600=底边，q3_bottom_1558 待人工对照；如观感不佳收第 8 条底值即可
##     ——全身位于 HUD 顶之上的极值 = 1476，改 config 一处 + 门禁复跑）。
##   带下 997..1215 条带（row4-5 雪地接缝/淡块）重新可见——用户已拍「算了地板先这样」接受。
##   viewport 极值校验：x=[40,2203] ⊆ tile 全宽 0..2240；y 跟随 clamp [300,1258] →
##     实际相机 ≤1258 → view ∈ [54,654]..[958,1558] ⊆ bg[0,999]∪tile[278,1558] → 不露灰。
##   band y 跨 1204（354..1558，扩界后）+ 头顶 NameTag/脚下余量 ≈1264 > 视口 600 → 固定 y 取景不可行 →
##   相机 y 垂直跟随玩家（_process，clamp [半视口, VIEW_BOTTOM-半视口]）。
const VIEW_TOP := 0
const VIEW_BOTTOM := 1558
## 视口高（project.godot 1119×600）；垂直跟随半高 = VIEW_H/2（相机 y clamp 内缩量）
const VIEW_H := 600.0
## T0-6 出生点 A9 兜底（config spawn 缺失才用；与 config area0 spawn 同值，推导链见 config spawn_note）
const SPAWN_POS := Vector2(1966, 804)

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D

## T0-6 出口/行走带/出生点 config（load_areas 读取；缺 = A9 告警 + 各自兜底）
var _areas_cfg: Dictionary = {}
## T0-6 行走带包络（_resolve_walk_rect 从 config walk_rect；x clamp + 相机 limit x 同源）
var _walk_rect := Rect2(0, 0, 1, 1)
## T0-6 行走并集（config walk_rects 7 条；y clamp 按「覆盖该 x 的矩形 y 并集」；缺字段回落 [walk_rect]）
var _walk_rects: Array[Rect2] = []
## T0-6 玩家实例（_spawn_player 产出；_process clamp/跟随消费）
var _player_instance: Node = null
## ── T0-9：出口跳转防重入（HendonMyre `_transitioning` 同款：goto 后旧场景帧末才释放，防同帧重复触发）
var _transitioning := false
## T0-9 占位 toast 单槽（HendonMyre._show_exit_toast 同款：新替旧）
var _toast_layer: CanvasLayer = null
## T0-9 出口行/Area 配对缓存（_setup_exits 收集，_connect_exits 0.15s 后批量接线——
##   body_entered.bind(row) 必须带 config 原行，故行要随区存）
var _exit_rows: Array = []
var _exit_areas: Array[Area2D] = []
var _exits_wired := false
## P1：逐区相机纵向 limit 实值（AREA_VIEW_Y[area_id] → _ready 赋值；_process clamp 消费）
var _view_top := 0.0
var _view_bottom := 1558.0
## P1：烘焙侧标记（bake_build 置 true → 副本门 Area2D 不连线——连接随 pack 存进 tscn 语义不稳，
##   统一由运行时 _wire_baked_signals 补；与出口区「本就不连线」同思路不同机制）
var _baking := false
## P1：副本门占位防重入（玩家驻留门区时只 toast 一次；HendonMyre 同款护栏）
var _dungeon_gate_inside := false

## ── 数据源（唯一）──
const MANIFEST_PATH := "res://main/scene/StormPass/assets/manifest.json"
# raw map 按区查 AREA_RAW_MAP（P1 四区四图；无独立常量——消费方 area_id 分发）

## ── tile 落位（y 锚点定夺 2026-10-11，双重验证）──
## EXT_ROW0_Y=278 = 赫顿 [tile] 锚点 TILE_Y(-42) + 斯顿 [tile] emptytile 的 passGrid 20×16=320：
##   验证① area2（同构 2 行 ext）行走带 y 353..583 ⊇ 行窗 278..598；A=-42 与 D=478 均不可行
##   验证② area0 行窗 278..1558 ⊇ 行走带（PVF 354..915 → 2026-10-11 扩界 354..1558，恰与行窗底齐平）；
##     地面接缝 918≈915(3px)、438≈444(6px)（PVF 带底时代的标定记录，接缝事实不变）
## 残留 gap（写报告不阻塞）：行窗口分析 [284,287]、col9 未调和区 ≤213px、hm01 passGrid≠图高、C=300 备选。
## 网格 = row-major，cols = raw [tile] 段条数（area0 实测 10；「base 列数决定延伸列数」赫顿同语义）；
##   行主序 i → row=i/cols col=i%cols；单格 224×160（manifest til rect 实测全 224×160）。
const TILE_W := 224.0
const TILE_H := 160.0
const EXT_ROW0_Y := 278.0
## map `[background pos]`（raw L3-4 实测 80；manifest mapMeta."0".backgroundPos 同值）——
##   props 相对地图基准，渲染 +MAP_Y（HendonMyre A3 同款公式）。
const MAP_Y := 80.0
## 背景顶对齐 y=0（HendonMyre A2 同范式）：far01 高 999 → 覆盖 0..999；walk 扩界后 354..1558
##   超出 bg 的 999..1558 段由 tile 层 278..1558 遮挡（bg 只承担上半视差；tile 已知缝隙在低取景
##   会透缺口 → P3 目检项）。若用 .ani imagePos.y=-200 → 底 799 更窄（报告记录此取舍）。
const BG_Y := 0.0
## 视差底图铺满「地图宽 + 一屏」（HendonMyre 同值 1119 = project.godot viewport 宽）
const VIEW_W := 1119.0

## ── T0-8b：BGM + 环境音常量 ──
## 音频 id → ogg 散文件唯一映射表（config 只存 PVF [sound]/env 的 id，绝不存路径；config JSON 零改动）：
##   M_STORMPASS → 客户端根 audio.xml `MUSIC ID=M_STORMPASS FILE=music\storm_pass.ogg`
##     （散文件不打包 NPK——Lorien 素材来源.md「BGM 破案」同规律）→ assets/bgm/storm_pass.ogg；
##   AMB_SNOWWIND_01 → 客户端 SoundPacks 抽出散文件 → assets/bgm/amb_snowwind_01.ogg（计划 A5 口径）。
## A9 单路：id 不在表/文件缺失 → push_warning 不播不回落（该音轨静默）。
const SOUND_OGG := {
	"M_STORMPASS": "res://main/scene/StormPass/assets/bgm/storm_pass.ogg",
	# P1：area1 门区 BGM（PVF gate_storm.map [sound] 唯一 id；客户端 music\gate_new.ogg
	#   ——赫顿 A5（BGM_PATH_A5）/西海岸 同文件各存一份，斯顿自包含同款复制入 assets/bgm/）
	"M_GATE_NEW": "res://main/scene/StormPass/assets/bgm/gate_new.ogg",
	"AMB_SNOWWIND_01": "res://main/scene/StormPass/assets/bgm/amb_snowwind_01.ogg",
}
## 淡入秒数 = 洛兰/HendonMyre._start_bgm 同值 1.5（环境音 -14dB 目标音量在 AudioManager._on_ambient_play 内写死）
const BGM_FADE_IN := 1.5
## 离场停带淡出 = HendonMyre._on_before_exit 同值 0.5
const BGM_FADE_OUT := 0.5

## ── T2-2 进城插画 + 标题（首次进入 area0 时叠加 ~2s，非跨城/跨区传送落位；HendonMyre T3-1 逐点复刻）──
## 素材溯源（PVF 原文）：town/stormpass.twn `[cutscene image]` → `Map/CutScene/StormPass.img` 帧 0
##   + town/title/stormpass.ani `[FRAME000][IMAGE]` → `Map/Title/Townstormpass.img` 帧 0（[FRAME MAX] 1）
## 提取链（.tmp/extract_t22.gd，extract_t31.gd 范式）：客户端 ImagePacks2
##   sprite_map_cutscene_output/…/stormpass.img + sprite_map_title_output/…/townstormpass.img
##   → DnfImgDecoder 逐帧 PNG → assets/cutscene/cutscene_png|title_png/（各 1 帧）。
## A9 单路：文件缺失/解码失败 → push_warning 跳过，无回落（该次进城无插画）。
const CUTSCENE_PNG := "res://main/scene/StormPass/assets/cutscene/cutscene_png/cutscene_f000.png"
const TITLE_PNG := "res://main/scene/StormPass/assets/cutscene/title_png/title_f000.png"

## ── T0-9：出口分发常量 ──
## 本城 id（config scene_town；"goto_town" 分发判据——town != 本城 = 跨城）
const TOWN_STORMPASS := 5
## ── T0-10：跨城真跳（赫顿玛尔 area8；PVF 原生双向 (2,8)↔(5,0)）──
## 目标场景 = HendonMyre_area8.tscn（同一 HendonMyre.gd、@export area_id=8 分发；**不是** area0 的
##   HendonMyre.tscn——落点 override (200,290) 是赫顿 areas[8].spawn，落 area0 会把人放错城区；
##   路径注册 = HendonMyre.AREA_SCENES[8] 同值）；scene_id = "hendonmyre_area8"
##   （HendonMyre._area_scene_id 同约定：area0 才叫 "hendonmyre"，其余 "hendonmyre_area{N}"）。
const HENDON_AREA8_SCENE := "res://main/scene/HendonMyre/HendonMyre_area8.tscn"
## 落点 spawn 事实源 = 赫顿自己的 config（跨城落点只能读目标城 config——WestCoast._return_spawn
##   读本城行 land 字段、HendonMyre.area_land_override 读目标区 spawn；本城 (2,8) 行无 land
##   → 走「目标区 spawn」同语义：读 hendonmyre_areas.json areas[to.area].spawn，绝不硬编码）。
const HENDON_AREAS_CONFIG_PATH := "res://config/hendonmyre_areas.json"
## 本城已建区注册表（HendonMyre.AREA_SCENES 同位范式；P1 四区全注册 → "goto_area" 真传送）。
## scene_id 约定：area0="stormpass"、其余 "stormpass_area{N}"（_area_scene_id 同款赫顿约定）。
const AREA_SCENES: Dictionary = {
	0: "res://main/scene/StormPass/StormPass.tscn",
	1: "res://main/scene/StormPass/StormPass_area1.tscn",
	2: "res://main/scene/StormPass/StormPass_area2.tscn",
	3: "res://main/scene/StormPass/StormPass_area3.tscn",
}
## P1：跨城真跳白名单（town 值；town==TOWN_STORMPASS 之外只有白名单里的才 goto_town，
##   其余——公会大厅 town==8 等——一律 placeholder 占位，area1 (8,1) 行即此例）。
const CROSS_TOWNS: Array[int] = [2]  # 2=赫顿玛尔（(2,8)↔(5,0) PVF 原生双向，T0-10）
## P1：逐区 raw map（四区四图，绝不共用；缺条目 = A9 告警不建内容）：
##   area1 gate_storm.map（门区，Seria 房改造）/ area2 d_stormpass.map / area3 d_stormpass2.map（副本门区）。
const AREA_RAW_MAP := {
	0: "res://main/scene/StormPass/assets/raw/stormpass.map",
	1: "res://main/scene/StormPass/assets/raw/gate_storm.map",
	2: "res://main/scene/StormPass/assets/raw/d_stormpass.map",
	3: "res://main/scene/StormPass/assets/raw/d_stormpass2.map",
}
## P1：逐区相机纵向 limit（area0=VIEW_TOP/VIEW_BOTTOM 内容实测 0/1558（T0-6 二修定稿）；
##   area1-3 门区/副本门区视差高 ≤600 → 0/600（赫顿同款）。⚠️ 绝不把 area0 的 0/1558 复用到其他区
##   ——area1 walk 底 382、area2/3 walk 底 583，1558 会让相机钉在内容带下方露灰。
const AREA_VIEW_Y := {
	0: [VIEW_TOP, VIEW_BOTTOM],
	1: [0, 600],
	2: [0, 600],
	3: [0, 600],
}


func _ready() -> void:
	_camera.make_current()  # scene/AGENTS：每个场景 _ready 显式激活相机
	# T0-6：config → 行走带 → 相机 limit（x=包络同源 / y=逐区标定 AREA_VIEW_Y[area_id]）→ 内容+NPC → 玩家生成
	_areas_cfg = load_areas(AREAS_CONFIG_PATH)
	_resolve_walk_rect()
	_camera.limit_left = int(_walk_rect.position.x)
	_camera.limit_right = int(_walk_rect.end.x)
	var vy: Array = AREA_VIEW_Y.get(area_id, [VIEW_TOP, VIEW_BOTTOM])
	_view_top = float(vy[0])
	_view_bottom = float(vy[1])
	_camera.limit_top = int(_view_top)
	_camera.limit_bottom = int(_view_bottom)
	# T2-3 烘焙分流（HendonMyre/WestCoast 同款）：tscn 带 baked meta → 内容/出口区已在场景里，
	#   只补出口连线（0.15s 延迟护栏与 _setup_exits 同值，防落地即触）；无 meta → 运行期现建（P0 原路）。
	var baked := has_meta("baked")
	if baked:
		get_tree().create_timer(0.15).timeout.connect(_wire_baked_signals, CONNECT_ONE_SHOT)
	else:
		_build_scene_content()  # T0-5 内容（tile/背景/摆件）+ T0-7 NPC×4（_build_npcs）
	_play_animations()      # 摆件 + NPC 的 AnimatedSprite2D 统一播 idle（烘焙态同样需要：tscn 只存帧不存播放态）
	# T2-2：进区前捕获 override（非 (-1,-1) = 从别的斯顿区/赫顿玛尔传送来 → 不播进城插画；
	#   HendonMyre._ready 同款语义——flag 存放处 = Global.player_spawn_override，_spawn_player 取用即复位）
	var came_with_override := Global.player_spawn_override != Vector2(-1, -1)
	_spawn_player()         # T0-6：override → config spawn → SPAWN_POS（三级范式）
	call_deferred("_bind_hud")
	# T0-8b：BGM（config sound[0] id → SOUND_OGG → AudioManager 单曲 playlist 轮播=循环）
	#   + 环境音（config env id → EventBus.ambient_play 第 4 通道）；音频只在 _ready 末段（内容/玩家就绪后）
	_start_bgm()
	tree_exiting.connect(_on_before_exit)  # 离场停带守卫（HendonMyre 同款：只停仍是本场景那条流）
	# T0-9：出口框架（config movable → ExitArea；0.15s 延迟接线防落地即触，Elvengard HM_EXIT_ZONE 先例）
	#   + P1 副本门占位（config dungeon_gate → DungeonGateArea；area0/1 无此字段自然跳过）
	if not baked:
		_setup_exits()
		_setup_dungeon_gate_areas()
	if area_id == 0 and not came_with_override:
		_play_entering_title()  # T2-2（HendonMyre._ready 同位：BGM/出口接线之后、_ready 末段）


func _build_scene_content() -> void:
	var mf := ConfigStore.read_dict_optional(MANIFEST_PATH)
	if mf.is_empty():
		push_warning("StormPass: manifest 缺失/为空，场景内容未建 → " + MANIFEST_PATH)
		return
	var raw_path := str(AREA_RAW_MAP.get(area_id, ""))
	if raw_path.is_empty():
		push_warning("StormPass: area%d 无 raw map 注册（A9 内容不建）" % area_id)
		return
	var raw := ConfigStore.read_text_optional(raw_path)
	if raw.is_empty():
		push_warning("StormPass: raw map 缺失/为空，场景内容未建 → " + raw_path)
		return
	var parsed := _parse_raw_map(raw)
	var n_tile := _build_tiles(mf, parsed)
	var n_bg := _build_background(mf, parsed)
	var n_prop := _build_props(mf, parsed)
	var n_npc := _build_npcs(mf)  # T0-7：manifest references.npc area==0（raw [NPC] L193-196 对账一致）
	log.info("StormPass: 内容就绪 tile={} 背景={} 摆件={} NPC={}", n_tile, n_bg, n_prop, n_npc)


## ── raw map 解析（PVF map 段落文本 → 结构化数据）──
## 只取 T0-5 需要的四段：[tile]（计数→cols）/ [extended tile]（80 条 ref 序列）/
##   [background animation]（嵌套 [ani info]：ref + layer）/ [animation]（31 摆件行）。
## 段切换规则：顶层 [x] 开新段（隐式闭合前段）；[/x] 闭合（仅与当前段同名才清）；
##   bg 段内嵌套标签（[ani info]/[filename]…）整体忽略——只认反引号值行。
## 其余段（NPC/sound/movable…）由后续任务消费，此处不解析。
static func _parse_raw_map(text: String) -> Dictionary:
	# P1：bg 改数组（area2 [background animation] 实测两条 [ani info]：far01-200[distantback]+
	#   mid00[middleback]；旧单值口径会覆盖丢条——area0 仍恰 1 条行为不变）。
	var out := {"cols": 0, "ext": [], "anim": [], "bg": []}
	var bg_ref := ""
	var bg_layer := ""
	var section := ""
	for ln in text.split("\n"):
		var t := ln.strip_edges()
		if t.is_empty():
			continue
		if t.begins_with("["):
			if section == "background animation":
				# bg 段嵌套（[ani info]/[filename]/[layer]/[order] 及其闭合）：只放行顶层闭合
				if t == "[/background animation]":
					section = ""
				continue
			if t.begins_with("[/"):
				if t.substr(2, t.length() - 3) == section:
					section = ""
				continue
			var name := t.substr(1, t.length() - 2)
			if name in ["tile", "extended tile", "background animation", "animation"]:
				section = name
			else:
				section = ""  # 非目标段（含 [NPC]/[sound]/[type]…）→ 值行全部忽略
			continue
		if not t.begins_with("`"):
			continue  # 非反引号值行（raw 段值全部带反引号；裸数字行走带等不属本任务）
		match section:
			"tile":
				out["cols"] = int(out["cols"]) + 1  # [tile] 10× emptytile 全跳，只用条数定列数
			"extended tile":
				(out["ext"] as Array).append(t.replace("`", ""))
			"background animation":
				var v := t.replace("`", "")
				if v.ends_with(".ani"):
					if not bg_ref.is_empty() and not bg_layer.is_empty():
						(out["bg"] as Array).append({"ref": bg_ref, "layer": bg_layer})
					bg_ref = v
					bg_layer = ""
				elif v.begins_with("[") and v.ends_with("]") and bg_layer.is_empty():
					bg_layer = v.substr(1, v.length() - 2)  # [distantback]；[below] 因非空跳过
			"animation":
				var parts := t.split("\t")
				if parts.size() >= 4:
					(out["anim"] as Array).append({
						"ref": parts[0].replace("`", ""),
						"layer": parts[1].replace("`", "").replace("[", "").replace("]", ""),
						"x": parts[2].strip_edges().to_float(),
						"y": parts[3].strip_edges().to_float(),
						# parts[4]=placement.z：语义未验证（backedge3 z=840 异常）→ 忽略，HendonMyre 同决策
					})
	# bg 收尾 flush（最后一条 [ani info]）
	if not bg_ref.is_empty() and not bg_layer.is_empty():
		(out["bg"] as Array).append({"ref": bg_ref, "layer": bg_layer})
	return out


## raw 引用 → manifest references 键的路径归一化（t05_reconcile 实测 area0 全量 0 miss）：
##   `Tile/sp28.til` → map/stormpass/tile/sp28.til（PVF 目录名大小写混用 → 统一 lower）
##   `../Elvengard/Animation/SeriaLight01.ani` → map/elvengard/animation/serialight01.ani
##     （`../` = 相对 map/stormpass/ 回退到 map/ 根——manifest 键实测 `map/elvengard/...`）
static func _norm_key(ref: String) -> String:
	var s := ref.strip_edges().replace("`", "").to_lower()
	if s.begins_with("../"):
		s = "map/" + s.substr(3)
	if not s.begins_with("map/"):
		s = "map/stormpass/" + s
	return s


## [extended tile] → tile 层平铺（Sprite2D，centered=false；emptytile/emptytileex 跳过计数）。
## area0 实测 80 条 → 跳 10 EMP → 实铺 70（计划口径 84，差异写报告）。
func _build_tiles(mf: Dictionary, parsed: Dictionary) -> int:
	var til := _refs(mf, "til")
	var cols: int = int(parsed.get("cols", 0))
	if cols <= 0:
		push_warning("StormPass: raw [tile] 段为空（无法定列数），tile 不建")
		return 0
	var count := 0
	var row := 0
	var col := 0
	for ref in (parsed.get("ext", []) as Array):
		var r := str(ref)
		if r.to_lower().contains("emptytile"):
			# emptytile（[tile] 基准）/emptytileex（[extended tile] 占位）均无图（T0-1 结案）——跳过计数
			pass
		else:
			var key := _norm_key(r)
			var t: Variant = til.get(key)
			if t == null:
				push_warning("StormPass: tile 不在 manifest（A9 跳过）→ " + r)
			else:
				var tex := _product_texture((t as Dictionary).get("product"))
				if tex == null:
					push_warning("StormPass: tile 纹理缺失（A9 跳过）→ " + r)
				else:
					var s := Sprite2D.new()
					s.name = "xtile_%02d_%02d" % [row, col]
					s.texture = tex
					s.centered = false
					s.position = Vector2(col * TILE_W, EXT_ROW0_Y + row * TILE_H)
					$tile.add_child(s)
					count += 1
		# 行主序推进（row=i/cols col=i%cols 等价；避免 INTEGER_DIVISION 警告）
		col += 1
		if col >= cols:
			col = 0
			row += 1
	return count


## [background animation] → 视差底图逐条平铺（P1：bg 数组循环——area0 1 条 [distantback]→far 行为不变；
##   area2 两条 far[distantback]→far + mid[middleback]→middle；area3 一条 far01-380→far）。
## 横铺满地图宽+一屏（VIEW_W）；顶对齐 BG_Y=0。
func _build_background(mf: Dictionary, parsed: Dictionary) -> int:
	var count := 0
	var ani := _refs(mf, "ani")
	var cols: int = int(parsed.get("cols", 0))
	var map_w := float(cols) * TILE_W
	for bd in (parsed.get("bg", []) as Array):
		if not (bd is Dictionary):
			continue
		var bg_ref := str((bd as Dictionary).get("ref", ""))
		if bg_ref.is_empty():
			continue
		var key := _norm_key(bg_ref)
		var a: Variant = ani.get(key)
		if a == null:
			push_warning("StormPass: 背景 ani 不在 manifest（A9 跳过）→ " + bg_ref)
			continue
		var tex := _product_texture((a as Dictionary).get("product"))
		if tex == null:
			push_warning("StormPass: 背景纹理缺失（A9 跳过）→ " + bg_ref)
			continue
		var w := float(tex.get_width())
		if w <= 0.0:
			push_warning("StormPass: 背景宽为 0（A9 跳过）→ " + bg_ref)
			continue
		var parent := _group_for(_bg_group_name(str((bd as Dictionary).get("layer", ""))))
		if parent == null:
			continue
		var img_pos := _image_pos(a as Dictionary)
		var copies := int(ceil((map_w + VIEW_W) / w))
		var base := key.get_file().get_basename()
		for i in copies:
			var s := Sprite2D.new()
			s.name = "%s_%02d" % [base, i]
			s.texture = tex
			s.centered = false
			s.position = Vector2(img_pos.x + i * w, BG_Y)  # 顶对齐 BG_Y=0（忽略 imagePos.y，见常量注释）
			parent.add_child(s)
			count += 1
	return count


## [animation] → 摆件（31 条：normal 26 + closeback 5；product 分派走 _make_prop_node）。
## 落位公式 = HendonMyre:490 实证同款：画布左上 = placement(x, y + MAP_Y) + frames[0].imagePos。
## 节点名 = 基名_原始行序（同基名多摆：WolfTotem/CowTotem/FrozenTree1/Gate 系×2，行序保证唯一）。
func _build_props(mf: Dictionary, parsed: Dictionary) -> int:
	var count := 0
	var ani := _refs(mf, "ani")
	var idx := -1
	for pd in (parsed.get("anim", []) as Array):
		idx += 1
		var p := pd as Dictionary
		var ref := str(p.get("ref", ""))
		var key := _norm_key(ref)
		var a: Variant = ani.get(key)
		if a == null:
			push_warning("StormPass: 摆件 ani 不在 manifest（A9 跳过）→ " + ref)
			continue
		var ad := a as Dictionary
		var parent := _group_for(str(p.get("layer", "")))
		if parent == null:
			continue
		var node := _make_prop_node(ad)
		if node == null:
			continue
		node.name = "%s_%02d" % [key.get_file().get_basename(), idx]
		node.position = Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0)) + MAP_Y) + _image_pos(ad)
		parent.add_child(node)
		count += 1
	return count


## ── manifest helpers（HendonMyre :599-663 逐函数复刻；仅告警前缀改 StormPass）──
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


## 摆件节点：product.type=atlas_texture → 单帧 Sprite2D；否则（spriteframes/elvengard_reuse）
## → AnimatedSprite2D；播放统一交给 _play_animations()。area0 实测分派 22/7/2（对账 miss=0）；
## elvengard_reuse 的 product.path 直指 Elvengard 帧表 tres（t05_probe2）→ 落 else 分支天然兼容。
## missing → A9 不建不回落（area0 实测 0 条，保留通用分支）。
static func _make_prop_node(a: Dictionary, what := "摆件") -> Node2D:
	var product: Variant = a.get("product")
	var ppath := _product_path(product)
	if ppath.is_empty():
		push_warning("StormPass: " + what + "无 product（A9 跳过）")
		return null
	var ptype := ""
	if product is Dictionary:
		ptype = str((product as Dictionary).get("type", ""))
	if ptype == "missing":
		push_warning("StormPass: " + what + "素材为客户端缺口（A9 跳过）→ " + str((product as Dictionary).get("reason", "")))
		return null
	if ptype == "atlas_texture":
		var tex := load(ppath) as Texture2D
		if tex == null:
			push_warning("StormPass: " + what + "纹理缺失（A9 跳过）→ " + ppath)
			return null
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		return s
	var sf := load(ppath) as SpriteFrames
	if sf == null:
		push_warning("StormPass: " + what + " SpriteFrames 缺失（A9 跳过）→ " + ppath)
		return null
	var asd := AnimatedSprite2D.new()
	asd.sprite_frames = sf
	asd.centered = false
	return asd


## 层标签 → tscn 静态组（组名=PVF 层标签；z 由组节点持有）
func _group_for(layer: String) -> Node2D:
	var n := get_node_or_null(NodePath(layer))
	if n is Node2D:
		return n as Node2D
	push_warning("StormPass: 未知层组（A9 跳过）→ " + layer)
	return null


## 背景动画层标签 → 视差组：distantback→far、middleback→middle
## （static distantback/middleback 组留空 = StormPass.tscn 注释定案；area0 实测仅 [distantback]）。
static func _bg_group_name(layer: String) -> String:
	if layer == "distantback":
		return "far"
	if layer == "middleback":
		return "middle"
	return layer


## 扫全部 AnimatedSprite2D 播 idle（HendonMyre:211 同款；帧表 tres 动画名实测 &"idle"
## —— cow_frames.tres L90 / Elvengard reuse 帧表同惯例）。
func _play_animations() -> void:
	for child in find_children("*", "AnimatedSprite2D", true, false):
		child.play("idle")


## ── T0-6：行走带 / 相机跟随 / 玩家生成（WestCoast/HendonMyre 范式；area0 独立标定）──
func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		_player_instance.position = _clamp_to_walk(_player_instance.position)
		# 相机：x 恒随玩家（limit 与 clamp 同源包络）；y 跟随 + 半视口内缩（band 跨 561+头顶余量
		# ≈703 > 视口 600，固定 y 取景不可行——常量注释有完整推导）
		_camera.position.x = _player_instance.position.x
		_camera.position.y = clampf(_player_instance.position.y,
			_view_top + VIEW_H * 0.5, _view_bottom - VIEW_H * 0.5)


## 行走带解析（config areas[area_id]：walk_rect 包络 + walk_rects 多矩形并集；缺 → A9 告警不夹）
func _resolve_walk_rect() -> void:
	var area := _scene_area_dict(_areas_cfg)
	var wr: Variant = area.get("walk_rect")
	if wr is Array and (wr as Array).size() >= 4:
		var w := wr as Array
		_walk_rect = Rect2(float(w[0]), float(w[1]), float(w[2]) - float(w[0]), float(w[3]) - float(w[1]))
	else:
		push_warning("StormPass: area=%d 缺 walk_rect（A9 不夹取）" % area_id)
	_walk_rects = [_walk_rect]
	var wrs: Variant = area.get("walk_rects")
	if wrs is Array and not (wrs as Array).is_empty():
		var arr: Array[Rect2] = []
		for r in (wrs as Array):
			if r is Array and (r as Array).size() >= 4:
				var q := r as Array
				arr.append(Rect2(float(q[0]), float(q[1]), float(q[2]) - float(q[0]), float(q[3]) - float(q[1])))
		if not arr.is_empty():
			_walk_rects = arr


## 行走并集夹取（HendonMyre._clamp_to_walk 同款）：x 恒夹包络；y 夹「覆盖该 x 的矩形 y 并集」
func _clamp_to_walk(p: Vector2) -> Vector2:
	var x := clampf(p.x, _walk_rect.position.x, _walk_rect.end.x)
	var y_top := _walk_rect.position.y
	var y_bot := _walk_rect.end.y
	for r in _walk_rects:
		if x >= r.position.x and x <= r.end.x:
			y_top = minf(y_top, r.position.y)
			y_bot = maxf(y_bot, r.end.y)
	return Vector2(x, clampf(p.y, y_top, y_bot))


## 玩家生成（HendonMyre._spawn_player 同范式，三级：override → config spawn → SPAWN_POS；
## viewport_clamp=false：场景级行走带 clamp + 相机跟随接管）
func _spawn_player() -> void:
	var cid := PlayerFactory.current_cid()
	var pos := _config_spawn()
	if Global.player_spawn_override != Vector2(-1, -1):
		pos = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	_player_instance = PlayerFactory.spawn_player(cid, _player_container, pos, false)


## 出生点 = config areas[area_id].spawn（权威）；缺 → ③ 门行 door_land 推导（area1-3 spawn=null，
##   与 area_land_override 同算法——standalone 开区 tscn 也能落在门内侧）→ ④ SPAWN_POS 兜底 + A9 告警
func _config_spawn() -> Vector2:
	var area := _scene_area_dict(_areas_cfg)
	var sp: Variant = area.get("spawn")
	if sp is Array and (sp as Array).size() >= 2:
		return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
	var land := _door_land_for_area(area)
	if land != Vector2(-1, -1):
		return land
	push_warning("StormPass: area=%d 缺 spawn 且无门行可推（A9 用 SPAWN_POS 兜底）" % area_id)
	return SPAWN_POS


func _bind_hud() -> void:
	GameHUD.ensure_bound(_player_instance)


## config 读取（HendonMyre.load_areas 同款：缺文件/空 → A9 告警 + 各消费方兜底）
static func load_areas(path: String) -> Dictionary:
	var cfg := ConfigStore.read_dict(path)
	if cfg.is_empty():
		push_warning("StormPass:行走带/出生点 config 缺失/为空（A9 不夹取、spawn 退 SPAWN_POS）→ " + path)
	return cfg


## 当前区字典（areas[] 按 @export area_id 找；缺 → {}）
func _scene_area_dict(cfg: Dictionary) -> Dictionary:
	var areas: Variant = cfg.get("areas")
	if not (areas is Array):
		return {}
	for a in (areas as Array):
		if a is Dictionary and int((a as Dictionary).get("id", -1)) == area_id:
			return a
	return {}


## ── T0-7：NPC ×4（巴尔雷娜/雷诺/敏泰/奥尔卡）──
## 数据链（可复核）：raw `assets/raw/stormpass.map` [NPC] L193-196（41/42/39/40 全 [left]）
##   = manifest references.npc（area==0 四条，id/name/place{x,y,facing}/ani 逐字段一致）
##   → references.ani[ani]（product=spriteframes npc_*_frames.tres、animName "idle"、frames 4）。
## ⚠️ 本 manifest 4 区 NPC 合一收录（另有 area1 门区 5 条：npc_se/postbox/storage/ggbond/event）
##   → 必须按 references.npc.area==area_id 过滤（赫顿是区分 manifest 无此问题）。
## 落位 = HendonMyre._make_npc_node 逐款复刻：根（内容左上）= place(x, y+MAP_Y) + imagePos
##   + imgFrame.canvas 偏移；精灵纹理是画布 → 退 -canvas；NameTag 以内容宽居中、头顶上方。
## 朝向：place.facing=="left" → flip_h（原始美术默认朝右，HendonMyre §6 同约定）——area0 四条全 left。
const NPC_ANON_NAME := "NPC"
const NAMETAG_W := 140.0
const NAMETAG_H := 22.0
const NAMETAG_GAP := 4.0  # 标签底边 → 内容（头顶）顶边间隙


func _build_npcs(mf: Dictionary) -> int:
	var count := 0
	var refs_v: Variant = mf.get("references")
	if not (refs_v is Dictionary):
		push_warning("StormPass: manifest 无 references（NPC 不建）")
		return 0
	var npc_v: Variant = (refs_v as Dictionary).get("npc")
	if not (npc_v is Array):
		push_warning("StormPass: manifest 无 references.npc（NPC 不建）")
		return 0
	var ani := _refs(mf, "ani")
	for e in (npc_v as Array):
		if not (e is Dictionary):
			continue
		var ed := e as Dictionary
		if int(ed.get("area", -1)) != area_id:
			continue  # 4 区合一 manifest → 只建本区（area0 恰 4 条）
		var node := _make_npc_node(ani, ed)
		if node == null:
			continue
		$NpcContainer.add_child(node)
		count += 1
	return count


func _make_npc_node(ani: Dictionary, e: Dictionary) -> Node2D:
	var akey := str(e.get("ani", ""))
	var a: Variant = ani.get(akey)
	if not (a is Dictionary):
		push_warning("StormPass: NPC ani 不在 manifest（A9 跳过）→ " + akey)
		return null
	var ad := a as Dictionary
	var frames: Variant = ad.get("frames")
	if not (frames is Array) or (frames as Array).is_empty():
		push_warning("StormPass: NPC ani 无帧（A9 跳过）→ " + akey)
		return null
	var fr0: Dictionary = (frames as Array)[0]
	var canvas_off := _frame_canvas_offset(fr0)
	var content := _frame_content_size(fr0)
	var place_v: Variant = e.get("place")
	var place: Dictionary = place_v if place_v is Dictionary else {}
	var facing := str(place.get("facing", ""))
	var raw_name: Variant = e.get("name")
	var display := NPC_ANON_NAME if raw_name == null or str(raw_name).is_empty() else str(raw_name)
	var sprite := _make_prop_node(ad, "NPC")
	if sprite == null:
		return null
	var root := Node2D.new()
	root.name = "npc_" + str(e.get("id", ""))
	root.set_meta("npc_id", str(e.get("id", "")))
	root.set_meta("facing", facing)
	root.set_meta("display_name", display)
	# 根 = 内容（裁切帧）左上；精灵纹理是画布（含透明边）→ 退 canvas 偏移（HendonMyre 同款）
	root.position = Vector2(float(place.get("x", 0.0)), float(place.get("y", 0.0)) + MAP_Y) \
		+ _image_pos(ad) + canvas_off
	sprite.name = "Sprite"
	sprite.position = -canvas_off
	sprite.flip_h = (facing == "left")
	root.add_child(sprite)
	root.add_child(_make_nametag(display, content.x))
	return root


## 头顶 NameTag（HendonMyre 先例实值：金字+黑描边 14px，宽 140 高 22）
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


## ── T0-8b：BGM + 环境音（HendonMyre._start_bgm/_on_before_exit 逐款范式）──
## 播放路由唯一 = AudioManager：BGM 走 start_playlist 单曲列表轮播=循环（不经 EventBus.bgm_play，
##   tscn 无 $BGM 节点——手册 §4.2「无本地 BGM 节点」）；环境音走 EventBus.ambient_play（第 4 通道）。
func _start_bgm() -> void:
	var bgm := _bgm_path()
	if not bgm.is_empty():
		if not FileAccess.file_exists(bgm):
			push_warning("StormPass: BGM 文件缺失（A9 无回落）→ " + bgm)
		else:
			var list: Array[String] = [bgm]
			AudioManager.start_playlist(list, BGM_FADE_IN)
	var amb := _ambient_path()
	if not amb.is_empty():
		if not FileAccess.file_exists(amb):
			push_warning("StormPass: 环境音文件缺失（A9 无回落）→ " + amb)
		else:
			EventBus.ambient_play.emit(amb, BGM_FADE_IN)


## 本区 BGM 路径 = config areas[area_id].sound[0]（PVF [sound] 首条 id）→ SOUND_OGG；
##   缺 config/缺 sound/未知 id → "" + A9 告警（调用方不播）。
func _bgm_path() -> String:
	var area := _scene_area_dict(_areas_cfg)
	var sv: Variant = area.get("sound")
	if sv is Array and (sv as Array).size() > 0:
		var ogg := str(SOUND_OGG.get(str((sv as Array)[0]), ""))
		if not ogg.is_empty():
			return ogg
	push_warning("StormPass: area%d BGM id 缺失/未映射（A9 不播）" % area_id)
	return ""


## 本区环境音路径 = config areas[area_id].env（A5 字段）→ SOUND_OGG；缺/未知 → "" + A9。
func _ambient_path() -> String:
	var area := _scene_area_dict(_areas_cfg)
	var ev: Variant = area.get("env")
	if ev is String and not (ev as String).is_empty():
		var ogg := str(SOUND_OGG.get(ev as String, ""))
		if not ogg.is_empty():
			return ogg
	push_warning("StormPass: area%d env 缺失/未映射（A9 无环境音）" % area_id)
	return ""


## 离场停带守卫（HendonMyre._on_before_exit 同款双守卫；SeriasRoom tree_exiting → stop 范式加判据）：
## 为什么必须守卫——SceneManager.goto 是「queue_free 旧场景 → 立即 add_child 新场景（_ready 当帧
##   start_playlist 已换流）→ 帧末旧场景 tree_exiting」；无条件 stop 会误杀下一场景刚起的 BGM。
## 守卫①：当前流 resource_path 仍是本场景 BGM 才停（同帧换流即跳过）。
## 守卫②：同脚本后继区（T1 area1-3 与 area0 同曲 M_STORMPASS 时跨区接棒）→ 曲归它，不停。
## 为什么要显式停：下一站若不走播放列表（如 Elvengard $BGM autoplay），没人顶流 → 不停就双 BGM。
func _on_before_exit() -> void:
	var own := _bgm_path()
	if own.is_empty():
		return
	var cur := AudioManager.bgm_player.stream
	if cur == null or str(cur.resource_path) != own:
		return
	var cs: Node = get_tree().current_scene
	if cs != null and cs != self and cs.get_script() == get_script():
		return
	AudioManager.stop_playlist(BGM_FADE_OUT)
	EventBus.ambient_stop.emit(BGM_FADE_OUT)


## T2-2：进城插画（全屏）+ 标题（顶部）叠加层：淡入 0.35 → 停 1.4 → 淡出 0.5 → 自释放；不阻塞玩法。
## 运行时 Image.load_from_file + ImageTexture（HendonMyre._play_entering_title 逐点复刻，layer=90 同值）；
## A9 单路：文件缺失/解码失败 → push_warning 跳过（该次进城无插画），无回落。
## 释放：tween 链末 layer.queue_free（2.25s 后必然移除，不残留拦截）。
func _play_entering_title() -> void:
	if not (FileAccess.file_exists(CUTSCENE_PNG) and FileAccess.file_exists(TITLE_PNG)):
		push_warning("StormPass: 进城插画/标题素材缺失（A9 不显示）")
		return
	var cut_img := Image.load_from_file(ProjectSettings.globalize_path(CUTSCENE_PNG))
	var ttl_img := Image.load_from_file(ProjectSettings.globalize_path(TITLE_PNG))
	if cut_img == null or ttl_img == null:
		push_warning("StormPass: 进城插画/标题读取失败（A9 不显示）")
		return
	var layer := CanvasLayer.new()
	layer.name = "EnteringTitle"
	layer.layer = 90
	var cut := TextureRect.new()
	cut.texture = ImageTexture.create_from_image(cut_img)
	cut.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cut.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cut.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(cut)
	var ttl := TextureRect.new()
	ttl.texture = ImageTexture.create_from_image(ttl_img)
	ttl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	layer.add_child(ttl)
	add_child(layer)
	cut.modulate.a = 0.0
	ttl.modulate.a = 0.0
	var tw := layer.create_tween()
	tw.tween_property(cut, "modulate:a", 1.0, 0.35)
	tw.parallel().tween_property(ttl, "modulate:a", 1.0, 0.35)
	tw.tween_interval(1.4)
	tw.tween_property(cut, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(ttl, "modulate:a", 0.0, 0.5)
	tw.tween_callback(layer.queue_free)


## ── T0-9：出口框架（config movable → 运行期 Area2D + exit_action 分发；HendonMyre 逐款范式）──
## 数据唯一事实源 = config/stormpass_areas.json areas[area_id].movable（PVF [town movable area]
##   六列原值零篡改）；只建本区行。矩形与 config 逐项等值 = smoke 铁律。
## 分发（exit_action 静态纯函数）：
##   "skip"        → to.town==-1（副本门带；area0 无此行，area2/3 行归 T1-2/D2 副本门占位消费）
##   "goto_town"   → 跨城（area0 (2,8) → 赫顿玛尔 area8）——T0-10 已接真跳
##                   （_goto_hendonmyre：落点 override + SceneManager.goto，PVF 原生双向）
##   "goto_area"   → 本城已建区（to.area ∈ AREA_SCENES）——T1-3 接真跳；P0 空表不可达
##   "placeholder" → 本城未建区（(5,1)(5,2)(5,3)）——占位 toast，绝不跳转
## 护栏：0.15s 延迟接线（Elvengard HM_EXIT_ZONE 先例，防落地即触——出生点 (1966,804) 距最近出口
##   rect 左缘 224px 本不相交，延时+距离双保险）+ `_transitioning` 防重入 + body==player。
func _setup_exits() -> void:
	var built := _build_exit_areas(_areas_cfg)
	log.info("StormPass: 出口 Area2D 已建 {}", built)
	if built > 0:
		get_tree().create_timer(0.15).timeout.connect(_connect_exits, CONNECT_ONE_SHOT)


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
		if exit_action(row as Dictionary) == "skip":
			continue
		var a := _make_exit_area(row as Dictionary, i)
		if a == null:
			continue
		add_child(a)
		_exit_rows.append(row)
		_exit_areas.append(a)
		built += 1
	return built


## 单个出口 Area2D（Elvengard 门区/HendonMyre._make_exit_area 同范式）。
## 名 = ExitArea_{movable 下标} → smoke 按名回查 config 行逐项对拍（rect 零 mutation）。
func _make_exit_area(row: Dictionary, idx: int) -> Area2D:
	var rect_v: Variant = row.get("rect")
	if not (rect_v is Array) or (rect_v as Array).size() < 4:
		push_warning("StormPass: 出口行缺 rect（A9 跳过）→ " + str(row))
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
	return area


## 0.15s 后批量接线（建区与接线分离 = 延迟护栏；bind 的 row 用 _setup_exits 收集的 config 原行）。
func _connect_exits() -> void:
	if _exits_wired:
		return
	_exits_wired = true
	for i in _exit_areas.size():
		var a := _exit_areas[i]
		if is_instance_valid(a):
			a.body_entered.connect(_on_exit_body_entered.bind(_exit_rows[i]))


## ── T2-3：内容离线烘焙（tools/dnf/bake_stormpass_scene.gd 调用）──
## 离线烘焙入口（WestCoast.bake_build 同款）：工具不 add_child → _ready 不跑，
## 手工读 config + 建内容 + 建出口区。出口区在 _make_exit_area 里本就不连线
## （接线在 _connect_exits）→ 烘焙侧零信号，无需 _baking 抑制；bake_build 不调
## _setup_exits（其 0.15s 定时器接线对未入树节点无意义，且连线本就存不进 tscn）。
func bake_build() -> void:
	_baking = true  # 副本门 Area2D 不连线（连接存不进 tscn 语义 → 运行时 _wire_baked_signals 补）
	_areas_cfg = load_areas(AREAS_CONFIG_PATH)
	_build_scene_content()
	var built := _build_exit_areas(_areas_cfg)
	_setup_dungeon_gate_areas()
	log.info("StormPass: bake_build 内容+出口区+副本门就绪 exit={}", built)
	_baking = false


## 已烘焙场景运行期补连线（WestCoast._wire_baked_signals 同款）：
## ExitArea_{i} ↔ config movable[i]（tscn 存不了 bind 的 row）；i = 节点名后缀
## （与 _build_exit_areas 同下标，skip 行无节点 → 自然跳过）；_exits_wired 一次性护栏。
## P1：另补 DungeonGateArea 连线（bake_build 期 _baking 抑制的 body_entered/exited）。
func _wire_baked_signals() -> void:
	if _exits_wired:
		return
	_exits_wired = true
	# P1：副本门补连线（area0/1 无 DungeonGateArea 节点 → 自然跳过；防重连 is_connected）
	var dg := get_node_or_null(NodePath("DungeonGateArea"))
	if dg is Area2D:
		var dga := dg as Area2D
		if not dga.body_entered.is_connected(_on_dungeon_gate_body_entered):
			dga.body_entered.connect(_on_dungeon_gate_body_entered)
			dga.body_exited.connect(_on_dungeon_gate_body_exited)
	var movs: Variant = _scene_area_dict(_areas_cfg).get("movable")
	if not (movs is Array):
		return
	var arr := movs as Array
	var wired := 0
	for c in get_children():
		if not (c is Area2D) or not String(c.name).begins_with("ExitArea_"):
			continue
		var idx := str(c.name).trim_prefix("ExitArea_").to_int()
		if idx < 0 or idx >= arr.size() or not (arr[idx] is Dictionary):
			continue
		var a := c as Area2D
		if not a.body_entered.is_connected(_on_exit_body_entered):
			a.body_entered.connect(_on_exit_body_entered.bind(arr[idx]))
			wired += 1
	log.info("StormPass: 烘焙态出口补连线 {}/{}", wired, arr.size())


## ── P1 T2-1：副本门占位（D2 定稿：不切场景/不开窗/不动 BGM，只 toast；HendonMyre 同款）──
## 数据链：config areas[area_id].dungeon_gate（=PVF twn [gate] 配对 dungeon id）→
##   名表 config dungeon_gates（"6"→"猛毒雷鸣废墟"）；rect = movable 首条 to.town==-1 行
##   （PVF 原生忠实数据，rect 零 mutation——area2/3 各恰 1 行 [14,354,19,125]）。
static func dungeon_gate_rect(cfg: Dictionary, aid: int) -> Rect2:
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var movs: Variant = (a as Dictionary).get("movable")
			if not (movs is Array):
				break
			for r in (movs as Array):
				if not (r is Dictionary):
					continue
				var to_v: Variant = (r as Dictionary).get("to")
				if not (to_v is Dictionary):
					continue
				if int((to_v as Dictionary).get("town", 0)) != -1 or int((to_v as Dictionary).get("area", 0)) != -1:
					continue
				var rr: Variant = (r as Dictionary).get("rect")
				if rr is Array and (rr as Array).size() >= 4:
					var q := rr as Array
					return Rect2(float(q[0]), float(q[1]), float(q[2]), float(q[3]))
			break
	return Rect2()


## 副本门显示名（config dungeon_gates 名表；缺 → 拼 id 不猜名——HendonMyre._exit_label 同约定）
static func dungeon_gate_name(cfg: Dictionary, aid: int) -> String:
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var gid_v: Variant = (a as Dictionary).get("dungeon_gate")
			if gid_v == null:
				break
			var gates: Variant = cfg.get("dungeon_gates")
			if gates is Dictionary:
				var nm := str((gates as Dictionary).get(str(int(gid_v)), ""))
				if not nm.is_empty():
					return nm
				return "副本 %d" % int(gid_v)
			break
	return "未知副本"


func _setup_dungeon_gate_areas() -> void:
	var area := _scene_area_dict(_areas_cfg)
	var gid_v: Variant = area.get("dungeon_gate")
	if gid_v == null:
		return  # 本区无副本门（area0/1）
	var rect := dungeon_gate_rect(_areas_cfg, area_id)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		push_warning("StormPass: area%d dungeon_gate=%s 但无 town==-1 行（A9 不建）" % [area_id, str(gid_v)])
		return
	var a := Area2D.new()
	a.name = "DungeonGateArea"
	a.collision_layer = 0
	a.collision_mask = CombatLayers.PLAYER_BODY
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	col.shape = shape
	col.position = rect.get_center()
	a.add_child(col)
	add_child(a)
	if not _baking:
		a.body_entered.connect(_on_dungeon_gate_body_entered)
		a.body_exited.connect(_on_dungeon_gate_body_exited)
	log.info("StormPass: area{} 副本门占位 Area2D 已建 {} rect={}", area_id, dungeon_gate_name(_areas_cfg, area_id), rect)


func _on_dungeon_gate_body_entered(body: Node) -> void:
	if body != _player_instance or _dungeon_gate_inside:
		return
	_dungeon_gate_inside = true
	_show_exit_toast("%s：副本暂未开放" % dungeon_gate_name(_areas_cfg, area_id))


func _on_dungeon_gate_body_exited(body: Node) -> void:
	if body == _player_instance:
		_dungeon_gate_inside = false


## 出口动作分发（静态纯函数 → smoke 直测各返回值；P1 四态定稿）：
##   skip        = town==-1（副本门行，_build_exit_areas 过滤 + DungeonGateArea 消费）
##   goto_area   = town==5（本城）且 to.area ∈ AREA_SCENES → 真传送（area0↔area1/2/3）
##   goto_town   = 跨城白名单 CROSS_TOWNS=[2]（赫顿玛尔 (2,8)↔(5,0) PVF 原生双向）
##   placeholder = 其余全部（公会大厅 town==8 等未建城——绝不跳转，只 toast）
static func exit_action(exit: Dictionary) -> String:
	var town := -1
	var area := -1
	var to_v: Variant = exit.get("to")
	if to_v is Dictionary:
		town = int((to_v as Dictionary).get("town", -1))
		area = int((to_v as Dictionary).get("area", -1))
	if town == -1:
		return "skip"
	if town == TOWN_STORMPASS:
		return "goto_area" if AREA_SCENES.has(area) else "placeholder"
	if CROSS_TOWNS.has(town):
		return "goto_town"
	return "placeholder"


func _on_exit_body_entered(body: Node, row: Dictionary) -> void:
	# 护栏：防重入 + 只认自家玩家（HendonMyre._on_exit_body_entered 同款前两查；
	# 第三查 = 0.15s 延迟接线，见 _setup_exits）
	if body != _player_instance or _transitioning:
		return
	var act := exit_action(row)
	if act == "skip":
		return  # _build_exit_areas 已过滤；防御早退（无 toast 无跳转）
	match act:
		"goto_town":
			# T0-10 接线：真跳赫顿玛尔 area8（PVF 原生双向 (2,8)↔(5,0)）。范式 = HendonMyre._goto_westcoast
			# / WestCoast._goto_hendonmyre 逐款：先置防重入 → 落点 override → ResourceLoader.CACHE_MODE_IGNORE
			# 载 tscn → SceneManager.goto；失败路径复位 _transitioning 防卡死。
			_transitioning = true
			_goto_hendonmyre(row)
		"goto_area":
			# P1 T1-3 接线：真跳本城目标区（_goto_area：落点 override → 载 tscn → SceneManager.goto；
			#   失败路径复位 _transitioning 防卡死——HendonMyre._goto_area 同款护栏）。
			_transitioning = true
			_goto_area(row)
		"placeholder":
			_show_exit_toast(_exit_label(row))


## ── T0-10：跨城真跳 = 斯顿雪域 area0 (2,8) → 赫顿玛尔 area8（先例逐款镜像）──
## 调用链：_on_exit_body_entered（护栏：body==player + _transitioning 防重入）→ 本函数
##   （_hendon_spawn_override 解析落点写 Global.player_spawn_override → 载 area8 tscn →
##     SceneManager.goto(实例, "hendonmyre_area8")；赫顿侧 _spawn_player 三级取用即复位）。
## BGM 交接不用管：本场景 tree_exiting → _on_before_exit 流守卫（同帧流已被赫顿
##   hendonmyre_new 顶掉 → 守卫① 跳过不误杀）；赫顿 area8 _start_bgm（reuse 区 [0,1,2,3,6,7,8,9]
##   含 8）add_child 当帧起曲 + 环境音 AMB_TOWN_03；回程同链反向（赫顿守卫跳过、本场景接棒）。
func _goto_hendonmyre(row: Dictionary) -> void:
	var spawn := _hendon_spawn_override(row)
	if spawn != Vector2(-1, -1):
		# 写入即由目标场景 _spawn_player 取用即复位（HendonMyre._spawn_player 同范式 :690）
		Global.player_spawn_override = spawn
	else:
		# A9：行无 land 且赫顿 config 读不到 area spawn → 不写 override 走赫顿默认出生点，绝不猜坐标
		push_warning("StormPass: 赫顿玛尔落点缺失（行无 land 且目标区 spawn 读不到，A9）→ 走赫顿默认出生点")
	var packed := ResourceLoader.load(HENDON_AREA8_SCENE, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_warning("StormPass: HendonMyre_area8.tscn 加载失败，出口 goto 未执行")
		_transitioning = false
		return
	SceneManager.goto(packed.instantiate(), "hendonmyre_area8")


## 落点 override 解析（静态纯函数 → smoke 直测；语义 = HendonMyre.area_land_override 三级优先：
##   ① 本行显式 land（PVF 六列无此字段，现行 (2,8) 行无 → 本级不可达，留作将来 engineered 行）；
##   ② 目标区 spawn = 赫顿 config areas[to.area].spawn（area8 = [200,290]，config 原值零硬编码）；
##   ③ 都缺 → (-1,-1) 哨兵（调用方 A9 不写 override，绝不猜坐标）。
## 跨城只能读目标城 config（WestCoast._return_spawn 读本城行 land 是同语义的另一侧形态）。
static func _hendon_spawn_override(row: Dictionary) -> Vector2:
	var land_v: Variant = row.get("land")
	if land_v is Array and (land_v as Array).size() >= 2:
		return Vector2(float((land_v as Array)[0]), float((land_v as Array)[1]))
	var to_v: Variant = row.get("to")
	if not (to_v is Dictionary):
		return Vector2(-1, -1)
	var aid := int((to_v as Dictionary).get("area", -1))
	var cfg := ConfigStore.read_dict_optional(HENDON_AREAS_CONFIG_PATH)
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var sp: Variant = (a as Dictionary).get("spawn")
			if sp is Array and (sp as Array).size() >= 2:
				return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
	return Vector2(-1, -1)


## ── P1 T1-3：区间传送 _goto_area（HendonMyre._goto_area 逐款范式）──
## 调用链：_on_exit_body_entered（护栏 body==player + _transitioning 防重入）→ 本函数
##   （area_land_override 解析落点写 Global.player_spawn_override → CACHE_MODE_IGNORE 载目标区
##     tscn → SceneManager.goto(实例, _area_scene_id)；失败路径复位 _transitioning 防卡死）。
func _goto_area(row: Dictionary) -> void:
	var to_v: Variant = row.get("to")
	if not (to_v is Dictionary):
		_transitioning = false
		return
	var aid := int((to_v as Dictionary).get("area", -1))
	var path := str(AREA_SCENES.get(aid, ""))
	if path.is_empty():
		push_warning("StormPass: area%d 未注册 AREA_SCENES（A9 不跳）" % aid)
		_transitioning = false
		return
	var spawn := area_land_override(_areas_cfg, row, aid)
	if spawn != Vector2(-1, -1):
		Global.player_spawn_override = spawn
	else:
		# A9：三级全空 → 不写 override 走目标区默认出生点，绝不猜坐标
		push_warning("StormPass: area%d 落点缺失（行无 land、目标无 spawn、无门行可推，A9）→ 走目标区默认出生点" % aid)
	var packed := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_warning("StormPass: 目标区场景加载失败，goto 未执行 → " + path)
		_transitioning = false
		return
	SceneManager.goto(packed.instantiate(), _area_scene_id(aid))


## scene_id（area0="stormpass" / areaN="stormpass_area{N}"——HendonMyre._area_scene_id 同约定）
static func _area_scene_id(aid: int) -> String:
	return "stormpass" if aid == 0 else "stormpass_area%d" % aid


## 落点 override（HendonMyre.area_land_override 同范式 + 门行推导第三级；静态纯函数 smoke 直测）：
##   ① 本行显式 land（PVF 六列无此字段，现行无行命中；engineered 行留位）→
##   ② 目标区 config spawn（area0=[1966,804]）→
##   ③ 目标区门行 door_land（目标区 movable 首条 to.town==5 行 rect 推导——spawn=null 的 area1-3 用；
##      area0→area1=(499.5,300)、area0→area2/3=(1097,417)，t11_areas_smoke 断言 ∈walk ∧ ∉出口 rect）→
##   ④ (-1,-1) 哨兵（调用方 A9 不写 override，绝不猜坐标）。
static func area_land_override(cfg: Dictionary, row: Dictionary, aid := -1) -> Vector2:
	var land_v: Variant = row.get("land")
	if land_v is Array and (land_v as Array).size() >= 2:
		return Vector2(float((land_v as Array)[0]), float((land_v as Array)[1]))
	if aid == -1:
		var to_v: Variant = row.get("to")
		if to_v is Dictionary:
			aid = int((to_v as Dictionary).get("area", -1))
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if not (a is Dictionary) or int((a as Dictionary).get("id", -1)) != aid:
				continue
			var sp: Variant = (a as Dictionary).get("spawn")
			if sp is Array and (sp as Array).size() >= 2:
				return Vector2(float((sp as Array)[0]), float((sp as Array)[1]))
			return _door_land_for_area(a as Dictionary)
	return Vector2(-1, -1)


## 目标区门行落点推导（area_land_override ③ 消费；smoke 直测 (499.5,300)/(1097,417)）：
##   取该区 movable 首条 to.town==5 行 → door_land(行 rect, 区 walk_rect)；无门行/无 walk → (-1,-1)。
static func _door_land_for_area(area: Dictionary) -> Vector2:
	var movs: Variant = area.get("movable")
	if not (movs is Array):
		return Vector2(-1, -1)
	var wr: Variant = area.get("walk_rect")
	if not (wr is Array) or (wr as Array).size() < 4:
		return Vector2(-1, -1)
	var w := wr as Array
	var walk := Rect2(float(w[0]), float(w[1]), float(w[2]) - float(w[0]), float(w[3]) - float(w[1]))
	for r in (movs as Array):
		if not (r is Dictionary):
			continue
		var to_v: Variant = (r as Dictionary).get("to")
		if not (to_v is Dictionary) or int((to_v as Dictionary).get("town", -99)) != TOWN_STORMPASS:
			continue
		var rr: Variant = (r as Dictionary).get("rect")
		if rr is Array and (rr as Array).size() >= 4:
			var q := rr as Array
			return door_land(Rect2(float(q[0]), float(q[1]), float(q[2]), float(q[3])), walk)
	return Vector2(-1, -1)


## 门行落点纯函数（smoke 直测）：rect 中心沿短轴推出整个短边长，方向朝 walk_rect 包络中心
##   ——落门内侧（walk 侧）防落在墙外/出口 rect 内立即重触发。
##   area1 (355,324,289,24) walk(30,152,1019,382) → (499.5,300)；
##   area2/3 (1117,355,20,124) walk(22,353,1128,583) → (1097,417)。
static func door_land(rect: Rect2, walk: Rect2) -> Vector2:
	var center := rect.get_center()
	var walk_c := walk.get_center()
	if rect.size.x <= rect.size.y:
		var nx: float = rect.position.x - rect.size.x if walk_c.x < center.x else rect.end.x
		return Vector2(nx, center.y)
	var ny: float = rect.position.y - rect.size.y if walk_c.y < center.y else rect.end.y
	return Vector2(center.x, ny)


## 跨城/跨区占位 label（任务口径「<目标名>：暂未开放」；目标名全来自 config 名表 towns/areas，
## 查不到就地拼 id 不猜名——HendonMyre._exit_label 同约定）。
## 跨城 → 「赫顿玛尔：暂未开放」；本城未建区 → 「斯顿雪域·门区：暂未开放」。
func _exit_label(row: Dictionary) -> String:
	var to_v: Variant = row.get("to")
	if not (to_v is Dictionary):
		return "出口：暂未开放"
	var to := to_v as Dictionary
	var town_id := int(to.get("town", -1))
	var tgt_area := int(to.get("area", -1))
	var town_zh := "未知城镇 %d" % town_id
	var towns_v: Variant = _areas_cfg.get("towns")
	if towns_v is Dictionary and (towns_v as Dictionary).has(str(town_id)):
		town_zh = str((towns_v as Dictionary)[str(town_id)])
	if town_id == int(_areas_cfg.get("scene_town", -1)):
		return "%s·%s：暂未开放" % [town_zh, _area_name(_areas_cfg, tgt_area)]
	return "%s：暂未开放" % town_zh


## 区名（config areas[].name；缺 → 拼 id 不猜名——HendonMyre._area_name 同款）
static func _area_name(cfg: Dictionary, aid: int) -> String:
	var areas: Variant = cfg.get("areas")
	if areas is Array:
		for a in (areas as Array):
			if a is Dictionary and int((a as Dictionary).get("id", -1)) == aid:
				return str((a as Dictionary).get("name", "区 %d" % aid))
	return "区 %d" % aid


## 占位提示（HendonMyre._show_exit_toast 逐款复刻：单槽新替旧；淡入 0.15 → 停 1.4 → 淡出 0.4 →
## 自释放。⚠️ CanvasLayer 无 modulate → 淡入淡出落在 Label 上（HendonMyre SCRIPT ERROR 教训））。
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
	label.modulate = Color(1, 1, 1, 0)
	layer.add_child(label)
	add_child(layer)
	_toast_layer = layer
	var tw := layer.create_tween()
	tw.tween_property(label, "modulate:a", 1.0, 0.15)
	tw.tween_interval(1.4)
	tw.tween_property(label, "modulate:a", 0.0, 0.4)
	tw.tween_callback(layer.queue_free)
