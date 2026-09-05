extends Control
## 副本小地图 HUD（右上角，对照原版：名称横条 + 迷宫房间块全图 + BOSS 恶魔头 + 蓝色小人当前位置）
## 素材: assets/minimap/（name_banner=interface2/minimap f0002, boss_icon=f0024,
##       player_icon=f0003 蓝色小人, room_tile=map/minimap/act1 f0004 绿色房间块）
## 数据: dungeon_lorien.json maze.grid（cols/rows + doors + zone），全图常显（无迷雾）

const ASSET := "res://main/scene/Lorien/assets/minimap/"
## 房间块 18×18，格间距（含缝）
const CELL := 18
const PITCH := Vector2(26, 26)
const BANNER_SIZE := Vector2(202, 39)

var _player_icon: TextureRect
var _map_origin := Vector2.ZERO


## 由 Lorien._ready 调用：maze=grid 数据，boss_cell=真 boss 格，dungeon_name=名称条文字
func setup(maze: Dictionary, boss_cell: Vector2i, dungeon_name: String) -> void:
	custom_minimum_size = BANNER_SIZE
	size = BANNER_SIZE
	# 名称横条
	var banner := _tex_rect("name_banner.png", Vector2.ZERO, BANNER_SIZE)
	add_child(banner)
	var lb := Label.new()
	lb.text = dungeon_name
	lb.position = Vector2(0, 8)
	lb.size = Vector2(BANNER_SIZE.x, 22)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_color_override("font_color", Color(0.95, 0.93, 0.85))
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 3)
	lb.add_theme_font_size_override("font_size", 13)
	add_child(lb)
	# 地图区：名称条下方，右缘对齐名称条右端（贴屏幕右缘）
	var grid: Array = maze.get("grid", [])
	var cols: int = int(maze.get("cols", 1))
	var rows: int = int(maze.get("rows", 1))
	var grid_size := Vector2(cols, rows) * PITCH - (PITCH - Vector2(CELL, CELL))
	_map_origin = Vector2(BANNER_SIZE.x - grid_size.x, BANNER_SIZE.y + 8)
	var map_root := Control.new()
	map_root.position = _map_origin
	map_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(map_root)
	# 门连接缝（先画压底，格间深绿短条）
	for c: Dictionary in grid:
		var cell := Vector2i(int(c["x"]), int(c["y"]))
		var doors: Dictionary = c.get("doors", {})
		var base := Vector2(cell) * PITCH
		if bool(doors.get("right", false)):
			map_root.add_child(_link_rect(base + Vector2(CELL, (CELL - 2) * 0.5), Vector2(PITCH.x - CELL, 2)))
		if bool(doors.get("down", false)):
			map_root.add_child(_link_rect(base + Vector2((CELL - 2) * 0.5, CELL), Vector2(2, PITCH.y - CELL)))
	# 房间块（全图常显）
	for c: Dictionary in grid:
		var cell := Vector2i(int(c["x"]), int(c["y"]))
		map_root.add_child(_tex_rect("room_tile.png", Vector2(cell) * PITCH, Vector2(CELL, CELL)))
	# BOSS 红骷髅（压房间块上，居中）
	if boss_cell.x >= 0:
		var boss_tex := _tex_rect("boss_icon.png", Vector2(boss_cell) * PITCH + Vector2(-2, 1), Vector2(22, 16))
		map_root.add_child(boss_tex)
	# 蓝色小人（最上层，set_player_cell 移动）
	_player_icon = _tex_rect("player_icon.png", Vector2.ZERO, Vector2(6, 12))
	map_root.add_child(_player_icon)


## 玩家所在格更新（Lorien 出生/走门时调用）
func set_player_cell(cell: Vector2i) -> void:
	if _player_icon == null:
		return
	# 小人底部中心对齐房间块底部中心（脚踩格内）
	_player_icon.position = Vector2(cell) * PITCH + Vector2((CELL - 6) * 0.5, CELL - 12)


func _tex_rect(file: String, pos: Vector2, size: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(ASSET + file)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.position = pos
	tr.size = size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _link_rect(pos: Vector2, size: Vector2) -> ColorRect:
	var cr := ColorRect.new()
	cr.color = Color(0.12, 0.2, 0.1, 0.95)
	cr.position = pos
	cr.size = size
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return cr
