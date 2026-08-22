@tool
class_name DnfInventoryWindow
extends Control
## DNF 装备栏窗口（按步骤搭建中）
## 已完成: 三页容器(装备栏/装扮栏/宠物栏) + 各页底板 + 下区物品网格(0049 格子)
## 素材: 场景附件目录 main/ui/dnf/

const CELL_TEXTURE := preload("res://main/ui/dnf/cell_0049.png")
const CELL_SIZE := 30.0

## (GridContainer 节点路径, 格子数)
const GRIDS := [
	["装备栏/BagGrid", 48],      # 8×6（游戏截图实测）
	["装扮栏/FashionGrid", 28],  # 7×4（PVF grid 2110）
	["宠物栏/PetGrid", 28],      # 7×4（PVF grid 3106）
]


func _ready() -> void:
	for entry in GRIDS:
		var grid_path: String = entry[0]
		var count: int = entry[1]
		var grid: GridContainer = get_node_or_null(grid_path)
		if grid == null:
			push_warning("缺网格节点: " + grid_path)
			continue
		_fill_grid(grid, count)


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
