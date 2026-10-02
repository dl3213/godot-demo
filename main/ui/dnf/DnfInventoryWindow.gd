@tool
class_name DnfInventoryWindow
extends Control
## DNF 装备栏窗口（按步骤搭建中）
## 已完成: 标题栏(可拖动+关闭钮) + 主标签行(3 个 tab 按钮) + 三页容器(装备栏/装扮栏/宠物栏)
##         + 各页底板。节点全部静态建于 tscn（UI 节点化开发），脚本只负责行为。
## 素材: 场景附件目录 main/ui/dnf/

const CELL_TEXTURE := preload("res://main/ui/dnf/cell_0049.png")
const CELL_SIZE := 30.0

## 标签页顺序（与 tscn 中 %Tab* 按钮一一对应）
const TAB_PAGES := ["装备栏", "装扮栏", "宠物栏"]

## 各页二级页签配置（对照 DNF 原版）。键 = 一级页名；值为 {btns, pages}：
##   btns = 二级页签按钮节点名（静态建于该页下），pages = 对应内容容器（同序）。
## 「装备」/「时装」/「宠物」为各自网格用户区，余为占位空页。
const SUB_PAGES_BY_TAB := {
	"装备栏": {
		"btns": ["SubTab装备", "SubTab消耗品", "SubTab材料", "SubTab副职业", "SubTab任务"],
		"pages": ["BagGrid", "SubPage消耗品", "SubPage材料", "SubPage副职业", "SubPage任务"],
	},
	"装扮栏": {
		"btns": ["SubTab时装", "SubTab徽章"],
		"pages": ["FashionGrid", "SubPage徽章"],
	},
	"宠物栏": {
		"btns": ["SubTab宠物", "SubTab宠物装备", "SubTab消耗品"],
		"pages": ["PetGrid", "SubPage宠物装备", "SubPage消耗品"],
	},
}

# 选中/未选中配色（初始外观在 tscn theme_override，切换时脚本覆盖高亮选中项）
const COLOR_TEXT_ACTIVE := Color(0.91, 0.8, 0.49)
const COLOR_TEXT_IDLE := Color(0.62, 0.55, 0.4)
const COLOR_BORDER_ACTIVE := Color(0.85, 0.72, 0.42)
const COLOR_BORDER_IDLE := Color(0.35, 0.3, 0.22)

# ── 装扮页玩家对接 ──
# 玩家当前穿戴的 9 个装扮部位（EQUIP_RENDER_ORDER 中除 growtype/weapon 外的 avatar 部位），
# 与装扮页 BaseBoard（panel_avatar_base.png 上部九宫格标签）逐一对应。
const FASHION_PARTS: Array[String] = ["hair", "cap", "face", "neck", "coat", "skin", "belt", "pants", "shoes"]
# 装扮槽位坐标（格子左上角，相对装扮栏页）。格子底图坐标 141/174/207 + BaseBoard offset_left(4)
# → 页坐标 145/178/211。数据来源：底图 panel_avatar_base.png 三行格子底部金边精确分段实测：
#   行1/2/3 底线 y=58/92/126 → 格顶 y=24/58/92；格左边界统一底图 x=141/174/207（每格宽28、步进33）。
#   行2 左额外"光环"格(115..136) 无对应部位；胸部/上衣/皮肤 同列在 141/174/207。
# 图标28x28 = 格宽(28) 即占满横向，仅 y 居中 (34-28)/2=3：(偏移(0,3))。
# 注意：勿因光环格把行2 x 偏移——三行 x 对齐。
#  行1: 头部 / 帽子 / 脸部    行2: 光环 / 胸部 / 上衣 / 皮肤    行3: 腰部 / 下装 / 鞋
const FASHION_SLOT_POS: Dictionary = {
	"hair": Vector2(145, 24),
	"cap": Vector2(178, 24),
	"face": Vector2(211, 24),
	"neck": Vector2(145, 58),
	"coat": Vector2(178, 58),
	"skin": Vector2(211, 58),
	"belt": Vector2(145, 92),
	"pants": Vector2(178, 92),
	"shoes": Vector2(211, 92),
}
const FASHION_SLOT_SIZE := Vector2(28, 34)

# 武器槽：装备栏页 AvatarSlots 底图右块行1格1（0021.png），页内坐标。
# 对齐 0021.png 右块武器(剑)格：底图内 x=174..208, y=0..33，+AvatarSlots offset(6,0) → 页内 180,0。
const WEAPON_SLOT_POS := Vector2(180, 0)
const WEAPON_SLOT_SIZE := Vector2(34, 33)

## (GridContainer 节点路径, 格子数)
const GRIDS := [
	["装备栏/BagGrid", 48],      # 8×6（游戏截图实测）
	["装扮栏/FashionGrid", 28],  # 7×4（PVF grid 2110）
	["宠物栏/PetGrid", 28],      # 7×4（PVF grid 3106）
]

@onready var _tab_buttons: Array[Button] = [%Tab装备栏, %Tab装扮栏, %Tab宠物栏]

var _active_tab: int = -1
var _active_sub_tab: Dictionary = {}   # {一级页名: 二级页索引}
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO

# 玩家引用（BasePlayerCharacter 其子类），由角色场景调用 setup() 注入
var _player: Node = null
var _fashion_slots: Dictionary = {}    # {part_name: TextureRect}
var _weapon_slot: TextureRect = null   # 装备栏武器槽


func _ready() -> void:
	for i in _tab_buttons.size():
		_tab_buttons[i].pressed.connect(_switch_tab.bind(i))
	_switch_tab(0)
	for page: String in SUB_PAGES_BY_TAB:
		_init_sub_tabs_for(page)
	for entry in GRIDS:
		var grid_path: String = entry[0]
		var count: int = entry[1]
		var grid: GridContainer = get_node_or_null(grid_path)
		if grid == null:
			push_warning("缺网格节点: " + grid_path)
			continue
		_fill_grid(grid, count)


## 切换显示第 i 页：仅当前页可见，选中标签金字+亮边框高亮。
func _switch_tab(i: int) -> void:
	if i == _active_tab or i < 0 or i >= TAB_PAGES.size():
		return
	_active_tab = i
	for k in TAB_PAGES.size():
		var page := get_node_or_null(TAB_PAGES[k]) as Control
		if page != null:
			page.visible = k == i
		var btn := _tab_buttons[k]
		var selected := k == i
		btn.add_theme_color_override("font_color",
			COLOR_TEXT_ACTIVE if selected else COLOR_TEXT_IDLE)
		btn.add_theme_stylebox_override("normal", _make_btn_style(selected))
		btn.add_theme_stylebox_override("hover", _make_btn_style(selected))
		btn.add_theme_stylebox_override("pressed", _make_btn_style(selected))


func _make_btn_style(selected: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.19, 0.25) if selected else Color(0.13, 0.12, 0.11)
	sb.border_color = COLOR_BORDER_ACTIVE if selected else COLOR_BORDER_IDLE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	return sb


# ── 各页二级页签（装备 / 消耗品 / 材料...；时装 / 徽章；宠物 / 宠物装备 / 消耗品）──

## 绑定指定一级页下的二级页签按钮，默认选中其第 0 页。
func _init_sub_tabs_for(page: String) -> void:
	var cfg: Dictionary = SUB_PAGES_BY_TAB[page]
	var btns: Array = cfg["btns"]
	if not _active_sub_tab.has(page):
		_active_sub_tab[page] = -1
	for i in btns.size():
		var btn := get_node_or_null(page + "/" + str(btns[i])) as Button
		if btn == null:
			continue
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_switch_sub_tab.bind(page, i))
	_switch_sub_tab(page, 0)


## 切换某页下的二级页：仅当前内容容器可见（网格或对应 SubPage*），选中标签高亮同式。
func _switch_sub_tab(page: String, i: int) -> void:
	var cfg: Dictionary = SUB_PAGES_BY_TAB[page]
	var btns: Array = cfg["btns"]
	var pages: Array = cfg["pages"]
	if i < 0 or i >= btns.size() or _active_sub_tab.get(page, -1) == i:
		return
	_active_sub_tab[page] = i
	for k in btns.size():
		var content := get_node_or_null(page + "/" + str(pages[k])) as Control
		if content != null:
			content.visible = k == i
		var btn := get_node_or_null(page + "/" + str(btns[k])) as Button
		if btn == null:
			continue
		var selected := k == i
		btn.add_theme_color_override("font_color",
			COLOR_TEXT_ACTIVE if selected else COLOR_TEXT_IDLE)
		btn.add_theme_stylebox_override("normal", _make_btn_style(selected))
		btn.add_theme_stylebox_override("hover", _make_btn_style(selected))
		btn.add_theme_stylebox_override("pressed", _make_btn_style(selected))


## 标题栏拖拽：左键按下开始，移动跟随（原 DraggablePanel/EquipmentPanel 同款逻辑）。
## 由 tscn [connection] 绑定 TitleBar.gui_input。
func _on_titlebar_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_drag_offset = event.global_position - global_position
	elif _dragging and event is InputEventMouseMotion:
		global_position = event.global_position - _drag_offset


## 关闭钮（tscn [connection] 绑定）：隐藏窗口（编辑器内不响应，避免藏起正在编辑的场景）。
func _on_close_pressed() -> void:
	if Engine.is_editor_hint():
		return
	visible = false


## 用 0049.png 填充物品格
func _fill_grid(grid: GridContainer, count: int) -> void:
	for i in count:
		var cell := TextureRect.new()
		cell.name = "Cell%02d" % i
		cell.texture = CELL_TEXTURE
		cell.custom_minimum_size = Vector2(CELL_SIZE, CELL_SIZE)
		cell.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		grid.add_child(cell)


# ── 玩家对接：当前穿戴装扮图标显示到装扮栏九宫格 ──

## 绑定玩家并构建装扮槽位。由角色场景在 _ready 后调用（如 EquipmentUI/DnfInventory.setup(self)）。
## 注意：构建槽位不立即刷新——此时玩家 _apply_config 可能尚未注入装备配置，需在穿戴变化时再 refresh。
func setup(player: Node) -> void:
	_player = player
	_build_fashion_slots()
	_build_weapon_slot()
	refresh_fashion()


## refresh 别名：调用方（BasePlayerCharacter 换装/I键显示时）统一走 refresh()。
func refresh() -> void:
	refresh_fashion()


## 在装扮栏页创建 9 个装扮图标槽位（TextureRect），对齐九宫格标签框。
## 直接挂装扮栏页容器（与武器槽同坐标体系），FASHION_SLOT_POS 已含 BaseBoard 的 offset_left(4) 补偿。
## 槽位为纯展示（mouse_filter=IGNORE），初始空。
func _build_fashion_slots() -> void:
	_fashion_slots.clear()
	var page := get_node_or_null("装扮栏") as Control
	if page == null:
		push_warning("装扮页缺失，无法建装扮槽")
		return
	# 清理旧槽位
	for child in page.get_children():
		if child is Control and child.name.begins_with("FashionSlot_"):
			child.queue_free()
	for part: String in FASHION_PARTS:
		var slot := TextureRect.new()
		slot.name = "FashionSlot_" + part
		var pos: Vector2 = FASHION_SLOT_POS[part]
		slot.position = pos + (FASHION_SLOT_SIZE - Vector2(28, 28)) * 0.5  # 图标28x28居中于格子(31x34)内
		slot.size = Vector2(28, 28)
		slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		slot.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		page.add_child(slot)
		_fashion_slots[part] = slot


## 在装备栏页创建武器槽（TextureRect），叠在 AvatarSlots 底图右块武器格上，显示玩家武器图标。
func _build_weapon_slot() -> void:
	var page := get_node_or_null("装备栏") as Control
	if page == null:
		return
	var old := page.get_node_or_null("WeaponSlot") as TextureRect
	if old:
		old.queue_free()
	var slot := TextureRect.new()
	slot.name = "WeaponSlot"
	slot.position = WEAPON_SLOT_POS + (Vector2(34, 33) - Vector2(28, 28)) * 0.5  # 28x28图标居中于格子(34x33)
	slot.size = Vector2(28, 28)
	slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	slot.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(slot)
	_weapon_slot = slot


## 读取玩家当前穿戴的 9 个装扮部位，生成图标填入槽位（空部位清空槽）。
## 玩家用鸭子类型：get("_packed_prefix") / get("_equipment_config") / call("_get_equip_db")。
func refresh_fashion() -> void:
	if _player == null:
		return
	var base_dir: Variant = _player.get("_packed_prefix")
	if not (base_dir is String) or (base_dir as String).is_empty():
		return
	var equip_cfg: Variant = _player.get("_equipment_config")
	for part: String in FASHION_PARTS:
		var slot: TextureRect = _fashion_slots.get(part)
		if slot == null:
			continue
		var item: Variant = (equip_cfg as Dictionary).get(part) if equip_cfg is Dictionary else null
		if item is Dictionary:
			var icon_frame: Variant = (item as Dictionary).get("icon_frame")
			var tex: Texture2D = EquipIconLoader.make_icon_auto(base_dir as String, item as Dictionary)
			slot.texture = tex
		else:
			slot.texture = null  # 未穿戴 → 空槽
	_refresh_weapon(equip_cfg, base_dir as String)


## 武器槽：读取玩家 weapon 部位，生成图标填入武器槽（空部位清空槽）。
func _refresh_weapon(equip_cfg: Variant, base_dir: String) -> void:
	if _weapon_slot == null:
		return
	var item: Variant = (equip_cfg as Dictionary).get("weapon") if equip_cfg is Dictionary else null
	if item is Dictionary:
		var icon_frame: Variant = (item as Dictionary).get("icon_frame")
		_weapon_slot.texture = EquipIconLoader.make_icon_auto(base_dir, item as Dictionary)
	else:
		_weapon_slot.texture = null  # 未装备武器 → 空槽


# ── 装备id → icon_frame ──
# icon_frame 直接存于装备库条目（equipment.json 每件装备有 icon_frame 字段，指 icon_atlas 帧下标），
# 无需遍历累加映射。refresh_fashion/_refresh_weapon 已改为 item.get("icon_frame") 直读。
# 此方法已不再需要。
