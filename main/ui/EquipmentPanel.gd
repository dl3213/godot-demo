class_name EquipmentPanel extends TextureRect
## 装扮栏面板：对齐 0011.png 底图上的 12 个格子（4×3），显示玩家当前穿戴的
## 装扮图标（NPK 直读 `icon_img`/`icon_index`，2026-10-03 起无图集分支），随换装/打开面板刷新。槽位 mouse_filter=IGNORE，
## 拖拽逻辑与 DraggablePanel 一致（按面板空白处拖动，不拦截子控件事件）。
## 面板下方延伸背包区：显示所有未装备物品（装备库 - 当前穿戴），8 列 × 4 行分页
## （32 格/页 + 上页/下页），图标可拖拽交换排序（order 属性写回 equipment.json），
## 右键物品装备（换装渲染 + 写回 {职业}.json 的 config.equipment）。

var _player: Node = null          # 玩家引用（BasePlayerCharacter 或其子类），由 _find_equip_ui 注入
var _slots: Dictionary = {}       # { part_name: TextureRect }

# 背包区配置：8 列 × 4 行，对齐 itemwindow.png 底图原版背包网格
# （底图格边框线 x=16..272 / y=174..302，含边框 32px 步进；格内可用 30×30）
const BAG_COLS := 8
const BAG_ROWS := 4
const BAG_CELL_STEP := Vector2(32, 32)   # 网格步进（含边框），对齐底图原版格子
const BAG_SLOT_SIZE := Vector2(30, 30)   # BagSlot 尺寸（0049.png 原始大小，格内居中）
const BAG_ICON_SIZE := 28
const BAG_START := Vector2(17, 175)      # 首格左上（边框线 +1 居中于 32px 格）
const BAG_PAGE_SIZE := 32                    # 每页 32 格（BAG_COLS × BAG_ROWS）
const BAG_ORDER_MISSING := 999999            # 无 order 属性的装备排尾部
# 分页控件横排位置（窗口底部宠物长条框区域，原版未消费；金币栏 y≈310 会重叠不可用）
const PAGINATION_Y := 362.0

var _bag_slots: Array[BagSlot] = []   # 背包格（每格 = BagSlot 控件）
var _bag_bg_tex: Texture2D = null     # 0049.png 物品格背景（懒加载）
var _bag_items: Array = []            # 未装备物品列表 [{part, eid, name, icon_frame}]（分页数据源）
var _bag_page: int = 0                # 当前页（0 起）
var _btn_prev: Button = null
var _btn_next: Button = null
var _lbl_page: Label = null

# 装扮栏 11 格布局（对齐 itemwindow.png 底图原版格子，28×28 槽居中于 32px 格）
# 底图 = DNF 客户端 iteminventorywindow.img 帧0（291×410 经典金属窗口，
# 由 tools/dnf/build_inventory_window.py 组装：中文标签 + 补画 L12/R10 预留扩展格）。
# 键 = 装备系统部位名（EQUIP_RENDER_ORDER 11 键全覆盖），值 = 槽左上角（相对面板）。
# 原版格子语义就近映射：L00上衣/L01长裤/L10鞋/L11腰带/R01项链/R11武器 直接对号；
# 头部三件套集中顶行；R12 预留（原版勋章位，aura 光环可扩展）。
const SLOT_POSITIONS: Dictionary = {
	"growtype": Vector2(18, 47),   # 转职（左块行1，原版上衣位）
	"hair":     Vector2(50, 47),   # 头部
	"cap":      Vector2(82, 47),   # 帽子
	"face":     Vector2(18, 79),   # 脸部（左块行2）
	"neck":     Vector2(50, 79),   # 胸部/项链
	"coat":     Vector2(82, 79),   # 上衣（L12 补画扩展格）
	"skin":     Vector2(178, 47),  # 皮肤（R00 补画扩展格）
	"belt":     Vector2(210, 47),  # 腰部
	"pants":    Vector2(242, 47),  # 下装（原版戒指位）
	"shoes":    Vector2(178, 79),  # 鞋（R10 补画扩展格）
	"weapon":   Vector2(210, 79),  # 武器（✅ 原版武器位）
	# "aura":   Vector2(242, 79),  # R12 预留（装备系统暂无对应键 → 不建槽）
}

# 部位中文名（空槽占位显示）
const PART_NAMES: Dictionary = {
	"growtype": "转职", "hair": "头部", "cap": "帽子", "face": "脸部",
	"neck": "胸部", "coat": "上衣", "skin": "皮肤",
	"weapon": "武器", "belt": "腰部", "pants": "下装", "shoes": "鞋",
}

var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

# 装备属性悬浮框（背包格鼠标移入显示）
var _tooltip: Panel = null
var _tooltip_label: Label = null


## 绑定玩家并构建槽位。注意：不在此刷新——_find_equip_ui() 早于 _apply_config()
## 执行，此时玩家装备配置尚未注入；刷新由 I 键显示分支 / switch_equip_part 触发。
func setup(player: Node) -> void:
	_player = player
	_build_slots()
	_build_tooltip()


## 按 SLOT_POSITIONS 创建槽位（TextureRect 28×28，对齐底图格子）。
func _build_slots() -> void:
	for child in get_children():
		if child is Control and child.name.begins_with("Slot_"):
			child.queue_free()
	_slots.clear()
	for part_name: String in SLOT_POSITIONS:
		var slot := TextureRect.new()
		slot.name = "Slot_" + part_name
		slot.position = SLOT_POSITIONS[part_name]
		slot.size = Vector2(28, 28)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(slot)
		# 空槽占位：部位名（有图标时隐藏）
		var label := Label.new()
		label.name = "Placeholder"
		label.text = String(PART_NAMES.get(part_name, part_name))
		label.add_theme_font_size_override("font_size", 9)
		label.add_theme_color_override("font_color", Color(0.45, 0.42, 0.36))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		slot.add_child(label)
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_slots[part_name] = slot
	_build_bag_slots()


## 构建背包区：32 格 BagSlot（0049.png 背景 + 图标层，支持拖拽/右键）+ 分页控件。
func _build_bag_slots() -> void:
	for child in get_children():
		if child is Control and child.name.begins_with("BagSlot_"):
			child.queue_free()
	_bag_slots.clear()
	_bag_bg_tex = load("res://assets/ui/inventory/0049.png") as Texture2D
	for i in BAG_COLS * BAG_ROWS:
		var col := i % BAG_COLS
		var row := i / BAG_COLS
		var slot := BagSlot.new()
		slot.name = "BagSlot_%d" % i
		slot.position = BAG_START + Vector2(col * BAG_CELL_STEP.x, row * BAG_CELL_STEP.y)
		slot.setup(i, _bag_bg_tex)
		slot.right_clicked.connect(_on_bag_right_clicked)
		slot.tooltip_requested.connect(_on_slot_tooltip_requested)
		slot.tooltip_hide.connect(_on_slot_tooltip_hide)
		add_child(slot)
		_bag_slots.append(slot)
	_build_bag_pagination()


## 分页控件：窗口底部宠物长条框区域横排「上页/页码/下页」（PAGINATION_Y）。
func _build_bag_pagination() -> void:
	for child in get_children():
		if child is Control and child.name.begins_with("BagPage"):
			child.queue_free()
	var btn_size := Vector2(40, 20)
	var y := PAGINATION_Y
	_btn_prev = Button.new()
	_btn_prev.name = "BagPagePrev"
	_btn_prev.text = "上页"
	_btn_prev.position = Vector2(18, y)
	_btn_prev.size = btn_size
	_btn_prev.pressed.connect(_on_prev_page)
	add_child(_btn_prev)
	_lbl_page = Label.new()
	_lbl_page.name = "BagPageLabel"
	_lbl_page.text = "1/1"
	_lbl_page.position = Vector2(70, y)
	_lbl_page.size = Vector2(160, 20)
	_lbl_page.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_page.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_lbl_page)
	_btn_next = Button.new()
	_btn_next.name = "BagPageNext"
	_btn_next.text = "下页"
	_btn_next.position = Vector2(235, y)
	_btn_next.size = btn_size
	_btn_next.pressed.connect(_on_next_page)
	add_child(_btn_next)


## 重算未装备物品列表（装备库 - 当前穿戴，按 order 排序）+ 填充当前页。
func _rebuild_bag() -> void:
	if _player == null:
		return
	_bag_items = _collect_unworn_items()
	var max_page := maxi(0, (_bag_items.size() - 1) / BAG_PAGE_SIZE)
	_bag_page = clampi(_bag_page, 0, max_page)
	_fill_bag_page()
	_update_page_label()


## 遍历装备库，收集未装备物品（排除当前穿戴 id），按 order 升序（无 order 排尾部）。
func _collect_unworn_items() -> Array:
	var items: Array = []
	if _player == null:
		return items
	var base_dir: Variant = _player.get("_packed_prefix")
	if not (base_dir is String) or (base_dir as String).is_empty():
		return items
	var db: Dictionary = _player.call("_get_equip_db") if _player.has_method("_get_equip_db") else {}
	if db.is_empty():
		return items
	var worn := _collect_worn_ids()
	for part: String in db:
		var entries: Dictionary = db[part]
		for eid: String in entries:
			if worn.has(eid):
				continue
			var e: Dictionary = entries[eid]
			items.append({
				"part": part, "eid": eid,
				"name": e.get("name", eid),
				"icon_frame": e.get("icon_frame"),
				"icon_img": e.get("icon_img"),
				"icon_index": e.get("icon_index"),
				"order": int(e.get("order", BAG_ORDER_MISSING)),
				"entry": e,  # 完整装备条目（tooltip 显示字段用）
			})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("order", BAG_ORDER_MISSING)) < int(b.get("order", BAG_ORDER_MISSING)))
	return items


## 当前穿戴的装备 id 集合（_equipment_config 的 dict.id）。
func _collect_worn_ids() -> Dictionary:
	var worn := {}
	if _player == null:
		return worn
	var cfg: Variant = _player.get("_equipment_config")
	if cfg is Dictionary:
		for k: String in cfg as Dictionary:
			var v: Variant = (cfg as Dictionary)[k]
			if v is Dictionary:
				var eid: String = str((v as Dictionary).get("id", ""))
				if not eid.is_empty():
					worn[eid] = true
	return worn


## 填充当前页 32 格（_bag_items 切片）。
func _fill_bag_page() -> void:
	var start := _bag_page * BAG_PAGE_SIZE
	var base_dir := _base_dir_str()
	for i in BAG_PAGE_SIZE:
		var slot: BagSlot = _bag_slots[i]
		var idx := start + i
		if idx < _bag_items.size():
			var item: Dictionary = _bag_items[idx]
			var tex: Texture2D = EquipIconLoader.make_icon_auto(base_dir, item)
			slot.set_icon(tex)
			slot.set_item_data(item)
		else:
			slot.set_icon(null)
			slot.set_item_data({})


func _update_page_label() -> void:
	if _lbl_page == null:
		return
	var max_page := maxi(0, (_bag_items.size() - 1) / BAG_PAGE_SIZE)
	_lbl_page.text = "%d/%d" % [_bag_page + 1, max_page + 1]


func _base_dir_str() -> String:
	var b: Variant = _player.get("_packed_prefix")
	return b as String if b is String else ""


## 背包格拖拽交换（BagSlot._drop_data 转发）：交换两个装备的 order 值并写回
## equipment.json（文本级替换 order 行），内存列表同步换位 + 重填当前页。
func _on_bag_drop(from: int, to: int) -> void:
	var from_idx := _bag_page * BAG_PAGE_SIZE + from
	var to_idx := _bag_page * BAG_PAGE_SIZE + to
	if from_idx >= _bag_items.size() or to_idx >= _bag_items.size() or from_idx == to_idx:
		return
	var a: Dictionary = _bag_items[from_idx]
	var b: Dictionary = _bag_items[to_idx]
	var order_a: int = int(a.get("order", from_idx))
	var order_b: int = int(b.get("order", to_idx))
	a["order"] = order_b
	b["order"] = order_a
	_bag_items[from_idx] = b
	_bag_items[to_idx] = a
	# 写回交换后的 order 值（a 现在持有 order_b，b 持有 order_a）
	_persist_bag_order([
		{"part": str(a.get("part")), "eid": str(a.get("eid")), "order": int(a["order"])},
		{"part": str(b.get("part")), "eid": str(b.get("eid")), "order": int(b["order"])},
	])
	_fill_bag_page()


## 文本级替换 equipment.json 中指定装备的 "order" 行（不重写整个文件，避免格式/浮点差异）。
## changes: [{part, eid, order}]，按装备 id 定位条目块内 order 行替换。
func _persist_bag_order(changes: Array) -> void:
	var base_dir := _base_dir_str()
	if base_dir.is_empty():
		return
	var db_path := base_dir.path_join("equipment.json")
	if not FileAccess.file_exists(db_path):
		push_error("装备库不存在: " + db_path)
		return
	var text: String = FileAccess.get_file_as_string(db_path)
	for ch in changes:
		var eid: String = str(ch.get("eid", ""))
		if eid.is_empty():
			continue
		var block_key := "\"%s\": {" % eid
		var block_start: int = text.find(block_key)
		if block_start == -1:
			push_error("未找到装备条目: " + eid)
			continue
		var order_key := "\"order\":"
		var oi: int = text.find(order_key, block_start)
		if oi == -1:
			continue
		var line_start: int = text.rfind("\n", oi) + 1
		var line_end: int = text.find("\n", oi)
		if line_end == -1:
			line_end = text.length()
		var old_line := text.substr(line_start, line_end - line_start)
		var comma := "," if old_line.contains(",") else ""
		var new_line := "   \"order\": %d%s" % [int(ch.get("order", 0)), comma]
		text = text.substr(0, line_start) + new_line + text.substr(line_end)
	# 事件写入：内容未变则不落盘；带 BOM 时写回保留
	if text == FileAccess.get_file_as_string(db_path):
		return
	var raw := FileAccess.open(db_path, FileAccess.READ)
	var has_bom := false
	if raw:
		has_bom = raw.get_8() == 0xEF and raw.get_8() == 0xBB and raw.get_8() == 0xBF
		raw.close()
	var f := FileAccess.open(db_path, FileAccess.WRITE)
	if f == null:
		push_error("背包排序写回失败（文件被占用?）: " + db_path)
		return
	if has_bom:
		f.store_string(char(0xFEFF))
	f.store_string(text)
	f.close()
	log.info("背包排序已写回 equipment.json: {} 项", changes.size())


## 背包格右键：装备该物品（时装类 = 装备库条目）→ 换装渲染 + 写回角色 json。
## 装备后 switch_equip_part → refresh() → _rebuild_bag() 自动移除该物品并重排分页。
func _on_bag_right_clicked(slot_index: int) -> void:
	var gidx := _bag_page * BAG_PAGE_SIZE + slot_index
	if gidx >= _bag_items.size():
		return
	var item: Dictionary = _bag_items[gidx]
	if _player == null or not _player.has_method("equip_item_from_bag"):
		return
	_player.equip_item_from_bag(str(item.get("part", "")), str(item.get("eid", "")))


func _on_prev_page() -> void:
	if _bag_page > 0:
		_bag_page -= 1
		_fill_bag_page()
		_update_page_label()


func _on_next_page() -> void:
	var max_page := maxi(0, (_bag_items.size() - 1) / BAG_PAGE_SIZE)
	if _bag_page < max_page:
		_bag_page += 1
		_fill_bag_page()
		_update_page_label()


## 从玩家 _equipment_config 读取当前穿戴，刷新每个槽位图标，并输出调试日志。
func refresh() -> void:
	if _player == null:
		return
	var equip_cfg: Variant = _player.get("_equipment_config")
	if not (equip_cfg is Dictionary):
		log.info("[装扮栏] refresh: _equipment_config 尚未注入或为空")
		return
	log.info("[装扮栏] 呼出/刷新 {} 个装扮槽位", _slots.size())
	for part_name: String in _slots:
		var slot: TextureRect = _slots[part_name]
		var item: Variant = (equip_cfg as Dictionary).get(part_name)
		if item is Dictionary:
			var icon_frame: Variant = item.get("icon_frame")
			var tex: Texture2D = _set_slot_icon(slot, part_name, item)
			log.info("[装扮栏]   {}: id={} name={} icon_atlas={} icon_frame={} -> {}",
				part_name, item.get("id", "?"), item.get("name", "?"),
				item.get("icon_atlas", "(无)"), icon_frame,
				"图标OK" if tex != null else "空槽")
		else:
			# 未穿戴 / 皮肤约束被清空 / 尚未解析的 String id → 空槽
			_set_slot_empty(slot, part_name)
			log.info("[装扮栏]   {}: 未穿戴/未解析", part_name)
	_rebuild_bag()  # 背包：重算未装备物品 + 填充当前页


## 槽位图标：NPK 直读 `icon_img`+`icon_index`（EquipIconLoader 单一入口）；拿不到 → 空槽占位。
## 返回纹理（null = 未显示图标，供日志/调用方判断）。
func _set_slot_icon(slot: TextureRect, part_name: String, item: Dictionary) -> Texture2D:
	if _player == null:
		return null
	var base_dir: Variant = _player.get("_packed_prefix")
	if not (base_dir is String) or (base_dir as String).is_empty():
		_set_slot_empty(slot, part_name)
		return null
	var tex: Texture2D = EquipIconLoader.make_icon_auto(base_dir as String, item)
	if tex == null:
		_set_slot_empty(slot, part_name)  # 缺 icon_frame 的装备 → 空槽占位
		return null
	slot.texture = tex
	_set_slot_placeholder_visible(slot, false)
	return tex


## 空槽：隐藏图标，显示部位名占位。
func _set_slot_empty(slot: TextureRect, part_name: String) -> void:
	slot.texture = null
	_set_slot_placeholder_visible(slot, true)


func _set_slot_placeholder_visible(slot: TextureRect, visible: bool) -> void:
	var label := slot.get_node_or_null("Placeholder") as Label
	if label:
		label.visible = visible


# ── 装备属性悬浮框（背包格鼠标移入）──

## 构建黑底悬浮面板：随背包格 tooltip_requested/tooltip_hide 信号显示/隐藏。
func _build_tooltip() -> void:
	if _tooltip != null:
		return
	_tooltip = Panel.new()
	_tooltip.name = "ItemTooltip"
	_tooltip.visible = false
	_tooltip.z_index = 200
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.07, 0.1, 0.95)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.35, 0.28, 0.16)
	sb.set_corner_radius_all(3)
	_tooltip.add_theme_stylebox_override("panel", sb)
	add_child(_tooltip)
	_tooltip_label = Label.new()
	_tooltip_label.name = "TipText"
	_tooltip_label.add_theme_font_size_override("font_size", 11)
	_tooltip_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.7))
	_tooltip_label.position = Vector2(6, 4)
	_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_tooltip_label.custom_minimum_size = Vector2(220, 0)  # 长值（layers JSON）自动换行，防超宽
	_tooltip.add_child(_tooltip_label)


## 背包格鼠标移入：按装备条目全部字段生成键值对文本并显示悬浮框。
func _on_slot_tooltip_requested(item: Dictionary, mouse_global_pos: Vector2) -> void:
	if item.is_empty() or _tooltip == null:
		return
	const CONTENT_W := 220.0
	_tooltip_label.text = _format_equip_fields(item)
	var lines := _estimate_tooltip_lines(_tooltip_label.text, CONTENT_W)
	var content_h := lines * 16.0 + 4.0
	_tooltip_label.size = Vector2(CONTENT_W, content_h)
	_tooltip_label.position = Vector2(6, 4)
	_tooltip.size = Vector2(CONTENT_W + 12, content_h + 8)
	# 鼠标右下方 14px，轻微防越界
	var local := get_local_mouse_position() + Vector2(14, 14)
	_tooltip.position = Vector2(maxf(4, local.x), maxf(4, local.y))
	_tooltip.visible = true


## 估算文本在 content_w 宽度下的 wrap 行数（fs=11：ASCII ≈5.5px、中文 ≈11px）。
func _estimate_tooltip_lines(text: String, content_w: float) -> int:
	var total := 0
	for line: String in text.split("\n"):
		var w := 0.0
		for ch: String in line:
			w += 5.5 if ch.unicode_at(0) < 128 else 11.0
		total += maxi(1, ceili(w / content_w))
	return total


func _on_slot_tooltip_hide() -> void:
	if _tooltip:
		_tooltip.visible = false


## 装备条目 → 多行 "字段: 值" 文本（嵌套 Dictionary/Array 用 JSON 缩进展开，超长值靠 Label wrap 换行）。
func _format_equip_fields(item: Dictionary) -> String:
	var entry: Variant = item.get("entry")
	if not (entry is Dictionary):
		return "(无数据)"
	var lines: Array[String] = []
	for key: String in (entry as Dictionary):
		var v: Variant = (entry as Dictionary)[key]
		var vs: String = JSON.stringify(v, "\t") if (v is Dictionary or v is Array) else str(v)
		lines.append("%s: %s" % [key, vs])
	return "\n".join(lines)


# ── 拖拽（原 DraggablePanel 逻辑）──
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_dragging = true
			_drag_offset = event.global_position - global_position
		else:
			_dragging = false
	elif _dragging and event is InputEventMouseMotion:
		global_position = event.global_position - _drag_offset
