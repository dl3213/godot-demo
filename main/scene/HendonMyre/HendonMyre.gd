extends Node2D

## 赫顿玛尔场景（T0-3 子包骨架 + T0-4 场景搭建）
## 场景树（层分组/视差组/相机/BGM 节点）在 HendonMyre.tscn 中预制——静态节点建于 tscn；
## 内容子精灵（平铺 32 + 视差底图 + 摆件 58）由本脚本 _build_scene_content() 读 manifest 运行时生成：
##   单一事实源 = assets/manifest.json（T0-2 产物）；组/坐标/z 全部来自数据，缺素材 push_warning 不建（铁律 A9）。
##   ⚠️ 不走「场景生成器」（scene/AGENTS 禁止，曾覆盖用户编辑器调整）→ 节点在运行期建，编辑器里看到的是分组骨架。
## T0-5 已完成（2026-10-07）：行走带/相机 limit/相机跟随标定，spawn 的 viewport_clamp 改 false（见下方 T0-5 常量块与 _process）。
## 后续任务：
##   T0-6 NPC 摆位（manifest.references.npc 8 条，本任务不消费）
##   T0-7 BGM（decisions.md 定稿：AudioManager.start_playlist 单曲 hendonmyre_new.ogg）
##   T0-8 出口触发框架（config/hendonmyre_areas.json → Area2D，Elvengard 门区同范式）+ 出生点数据化
##   T0-9 Elvengard 左缘出口接线（D1）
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
##   纵向相机：real_rect y 跨度 307 < 视口高 600 —— 那是**行走带不是取景带**（拿它当 limit 会把视野裁到 307px）；
##     相机 y 固定 300（tscn）→ 视野 0..600 覆盖地面内容 222..559，底部 560..600 被 HUD 底栏遮挡（t04 截屏逐像素取样无灰边）→ 锁 0/600。
const WALK_LEFT := 9.0
const WALK_RIGHT := 3564.0
const WALK_TOP := 226.0
const WALK_BOTTOM := 446.0
## 相机纵向取景（视口 1119×600、相机 y 固定 300 → 0..600；非 real_rect y）
const VIEW_TOP := 0
const VIEW_BOTTOM := 600

## 出生点（D1 入口在艾尔文防线左缘方向 → 靠左落位；y=446 = 行走带下沿——原 480 出带 34px，T0-5 对齐）
## TODO(T0-8): 改读 config/hendonmyre_areas.json 的出生点（数据=笔记 §3）
const SPAWN_POS := Vector2(160.0, 446.0)

## ── T0-4 内容子精灵：唯一数据源 manifest（T0-2 产物）──
const MANIFEST_PATH := "res://main/scene/HendonMyre/assets/manifest.json"

## tile 落位（实证 + 工程性假设，依据链见 素材来源.md §2/§3 与 learnings）：
##   [tile] hm01×16      → y=-120（hmtile 内容带 342..519 → 场景 222..399，对齐墙基线 222）
##   [extended tile]×16  → y=400（=-120+520，hmtileex/brtile03 全不透明 160 高 → 400..559）
##   x = occurrence order × 224（16×224=3584；wall00 15 处摆放交叉验证偏差 0）
const TILE_Y := -120.0
const EXT_TILE_Y := 400.0
const TILE_W := 224.0
const MAP_W := 3584.0
const VIEW_W := 1119.0  # 视口宽（视差底图铺满地图宽 + 一屏）

@onready var _player_container: Node2D = $PlayerContainer
@onready var _camera: Camera2D = $Camera2D

var _player_instance: Node = null


func _ready() -> void:
	log.info("HendonMyre._ready: T0-3 骨架开始, 子节点={}", get_child_count())

	# 显式激活相机（scene/AGENTS 约定：每个场景 _ready 里 make_current）
	_camera.make_current()

	# T0-5 相机 limit（Elvengard:57-58 同范式，取值独立标定：横向 real_rect x，纵向视口取景）
	_camera.limit_left = int(WALK_LEFT)
	_camera.limit_right = int(WALK_RIGHT)
	_camera.limit_top = VIEW_TOP
	_camera.limit_bottom = VIEW_BOTTOM

	# 内容子精灵（tile 平铺/视差底图/摆件）——必须先于 _play_animations（后者扫 AnimatedSprite2D）
	_build_scene_content()

	# 动画节点统一播 idle（T0-4 起扫到摆件的 AnimatedSprite2D）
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


## T0-5 场景级行走带 + 相机跟随（Elvengard.gd:114-122 同范式；取值独立标定，见顶部 T0-5 常量块）
func _process(_delta: float) -> void:
	if is_instance_valid(_player_instance):
		# 玩家 position（原点=角色中心）clamp 至行走带（real_rect 主矩形 9,226..3564,446）
		_player_instance.position = _player_instance.position.clamp(
			Vector2(WALK_LEFT, WALK_TOP),
			Vector2(WALK_RIGHT, WALK_BOTTOM)
		)
		# 相机水平跟随玩家（垂直固定 tscn y=300，limit 0/600 锁取景）
		_camera.position.x = _player_instance.position.x


## ── T0-4：内容子精灵（读 manifest 运行期建；A9 = 缺素材 push_warning 不建，不回落不占位）──
## 坐标公式（实证）：图左上 = placement(x,y) + frames[0].imagePos ——
##   wall00（139+(-139)=0）与 hmbrltile01（108-108=0, 350-128=222）双点归零验证；imgPosVar=1 全量单一 imagePos。
## placement.z（map 第5列）忽略：语义未验证（hmbgbox02 同 xy z=0/28），忽略无视觉差异 → manifest.notes.placement_z。
## background_animation 无 x/y（仅 kind/layer/order:"below"）→ 位置 = imagePos + 横向平铺（order:"below" 由组 z 落实）。
func _build_scene_content() -> void:
	var mf := ConfigStore.read_dict_optional(MANIFEST_PATH)
	if mf.is_empty():
		push_warning("HendonMyre: manifest 缺失/为空，场景内容未建 → " + MANIFEST_PATH)
		return
	var n_tile := _build_tiles(mf)
	var n_bg := _build_backgrounds(mf)
	var n_prop := _build_props(mf)
	log.info("HendonMyre: 内容就绪 tile={} 背景={} 摆件={}", n_tile, n_bg, n_prop)


func _build_tiles(mf: Dictionary) -> int:
	var count := 0
	var til := _refs(mf, "til")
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
				y = TILE_Y
			elif section == "extended_tile":
				prefix = "xtile_"
				y = EXT_TILE_Y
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
	return count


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
				s.position = img_pos + Vector2(i * w, 0.0)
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
			continue  # background_animation 已建；npc_field_animation 留给 T0-6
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
			node.position = Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0))) + img_pos
			parent.add_child(node)
			count += 1
	return count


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
## → AnimatedSprite2D；播放统一交给 _play_animations()（_ready 在建完后调一次）。
static func _make_prop_node(a: Dictionary) -> Node2D:
	var product: Variant = a.get("product")
	var ppath := _product_path(product)
	if ppath.is_empty():
		push_warning("HendonMyre: 摆件无 product（A9 跳过）")
		return null
	var ptype := ""
	if product is Dictionary:
		ptype = str((product as Dictionary).get("type", ""))
	if ptype == "atlas_texture":
		var tex := load(ppath) as Texture2D
		if tex == null:
			push_warning("HendonMyre: 摆件纹理缺失（A9 跳过）→ " + ppath)
			return null
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		return s
	var sf := load(ppath) as SpriteFrames
	if sf == null:
		push_warning("HendonMyre: 摆件 SpriteFrames 缺失（A9 跳过）→ " + ppath)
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
	var pos := SPAWN_POS
	# 覆盖出生点（从其他场景带坐标过来时用完即复位）
	if Global.player_spawn_override != Vector2(-1, -1):
		pos = Global.player_spawn_override
		Global.player_spawn_override = Vector2(-1, -1)
	# viewport_clamp=false：T0-5 起场景级行走带 clamp + 相机跟随接管（Elvengard/Lorien 范式，骨架期兜底已退役）
	_player_instance = PlayerFactory.spawn_player(cid, _player_container, pos, false)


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
