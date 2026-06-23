extends Node2D

# 贝塞尔曲线控制点
var control_points = [
	Vector2(100, 200),
	Vector2(300, 150),
	Vector2(500, 250)
]

# 曲线分辨率（点数）
var resolution = 50

var control_line: Line2D
var curve_line: Line2D
var point_nodes = []

# 拖拽相关变量
var dragging_point_index = -1
var drag_offset = Vector2.ZERO

# UI控件
var point_count_spinbox: SpinBox
var point_count_label: Label
var ui_container: Control
var ui_dragging = false
var ui_drag_offset = Vector2.ZERO

func _ready():
	print("Node ready: ", name)
	print("Script loaded: ", get_script())
	print("Control points count: ", control_points.size())
	
	# 创建UI控件
	create_ui()
	
	# 创建控制多边形线
	control_line = Line2D.new()
	control_line.width = 2.0
	control_line.default_color = Color.BLUE
	add_child(control_line)
	
	# 创建贝塞尔曲线线
	curve_line = Line2D.new()
	curve_line.width = 3.0
	curve_line.default_color = Color.GREEN
	add_child(curve_line)
	
	# 创建控制点
	create_control_points()
	
	update_curve()

func create_ui():
	# 创建UI容器
	ui_container = Control.new()
	ui_container.size = Vector2(300, 200)
	ui_container.position = Vector2(50, 50)
	ui_container.mouse_filter = Control.MOUSE_FILTER_PASS
	ui_container.connect("gui_input", Callable(self, "_on_ui_container_gui_input"))
	add_child(ui_container)
	
	# 创建背景面板
	var panel = Panel.new()
	panel.size = Vector2(280, 100)
	panel.position = Vector2(10, 10)
	ui_container.add_child(panel)
	
	# 创建标题栏（用于拖拽）
	var title_bar = Panel.new()
	title_bar.size = Vector2(280, 20)
	title_bar.position = Vector2(10, 10)
	title_bar.modulate = Color(0.8, 0.8, 0.9, 1)  # 浅蓝色
	ui_container.add_child(title_bar)
	
	# 创建标题文本
	var title_label = Label.new()
	title_label.text = "贝塞尔曲线控制面板"
	title_label.position = Vector2(20, 12)
	title_label.size = Vector2(200, 16)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ui_container.add_child(title_label)
	
	# 创建标签
	point_count_label = Label.new()
	point_count_label.text = "控制点数量:"
	point_count_label.position = Vector2(20, 40)
	point_count_label.size = Vector2(100, 30)
	ui_container.add_child(point_count_label)
	
	# 创建SpinBox
	point_count_spinbox = SpinBox.new()
	point_count_spinbox.min_value = 2
	point_count_spinbox.max_value = 20
	point_count_spinbox.value = control_points.size()
	point_count_spinbox.step = 1
	point_count_spinbox.position = Vector2(130, 40)
	point_count_spinbox.size = Vector2(80, 30)
	point_count_spinbox.connect("value_changed", Callable(self, "_on_point_count_changed"))
	ui_container.add_child(point_count_spinbox)
	
	# 创建分辨率控制
	var resolution_label = Label.new()
	resolution_label.text = "曲线分辨率:"
	resolution_label.position = Vector2(20, 70)
	resolution_label.size = Vector2(100, 30)
	ui_container.add_child(resolution_label)
	
	var resolution_spinbox = SpinBox.new()
	resolution_spinbox.min_value = 10
	resolution_spinbox.max_value = 200
	resolution_spinbox.value = resolution
	resolution_spinbox.step = 10
	resolution_spinbox.position = Vector2(130, 70)
	resolution_spinbox.size = Vector2(80, 30)
	resolution_spinbox.connect("value_changed", Callable(self, "_on_resolution_changed"))
	ui_container.add_child(resolution_spinbox)

func create_control_points():
	# 清理旧的点节点
	for node in point_nodes:
		node.queue_free()
	point_nodes.clear()
	
	# 创建新的控制点
	for i in range(control_points.size()):
		var rect = ColorRect.new()
		rect.size = Vector2(10, 10)
		rect.color = Color.RED
		rect.position = control_points[i] - Vector2(5, 5)
		rect.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(rect)
		point_nodes.append(rect)

func update_curve():
	# 更新控制多边形
	control_line.points = control_points
	
	# 计算贝塞尔曲线点
	var curve_points = []
	for i in range(resolution + 1):
		var t = float(i) / resolution
		var point = bezier_point(t, control_points)
		curve_points.append(point)
	
	curve_line.points = curve_points

# 计算贝塞尔曲线上的点（递归实现）
func bezier_point(t: float, points: Array) -> Vector2:
	if points.size() == 1:
		return points[0]
	
	var new_points = []
	for i in range(points.size() - 1):
		new_points.append(points[i].lerp(points[i+1], t))
	
	return bezier_point(t, new_points)

# 添加控制点
func add_control_point(point: Vector2):
	control_points.append(point)
	var rect = ColorRect.new()
	rect.size = Vector2(10, 10)
	rect.color = Color.RED
	rect.position = point - Vector2(5, 5)
	add_child(rect)
	point_nodes.append(rect)
	update_curve()

# 移除控制点
func remove_control_point(index: int):
	if index >= 0 and index < control_points.size():
		control_points.remove_at(index)
		var node = point_nodes[index]
		point_nodes.remove_at(index)
		node.queue_free()
		update_curve()

func _input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# 首先检查是否点击了UI面板的标题栏
				if ui_container:
					var ui_rect = Rect2(ui_container.global_position, ui_container.size)
					var title_rect = Rect2(ui_container.global_position, Vector2(ui_container.size.x, 30))
					
					if title_rect.has_point(event.position):
						# 点击了UI标题栏，开始拖拽UI
						ui_dragging = true
						ui_drag_offset = event.position - ui_container.position
						print("Started dragging UI at position: ", event.position)
						return
				
				# 检查是否点击了控制点
				var clicked_on_point = false
				for i in range(point_nodes.size()):
					var rect = point_nodes[i]
					var rect_rect = Rect2(rect.global_position, rect.size)
					if rect_rect.has_point(event.position):
						dragging_point_index = i
						drag_offset = event.position - control_points[i]
						print("Started dragging point ", i)
						clicked_on_point = true
						break
				
				if not clicked_on_point:
					# 点击空白区域，重置拖拽状态
					dragging_point_index = -1
			else:
				# 鼠标释放
				if dragging_point_index != -1:
					dragging_point_index = -1
					print("Stopped dragging point")
				if ui_dragging:
					ui_dragging = false
					print("Stopped dragging UI")
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			# 右键重置UI位置
			if ui_container:
				ui_container.position = Vector2(50, 50)
				print("Reset UI position")

func _process(delta):
	if dragging_point_index != -1:
		# 更新拖拽中的点位置
		var mouse_pos = get_viewport().get_mouse_position()
		control_points[dragging_point_index] = mouse_pos - drag_offset
		
		# 更新UI
		var rect = point_nodes[dragging_point_index]
		rect.position = control_points[dragging_point_index] - Vector2(5, 5)
		
		# 更新曲线
		update_curve()
	
	# 处理UI拖拽 - 只在鼠标按下时进行
	if ui_dragging:
		var mouse_pos = get_viewport().get_mouse_position()
		# 直接使用全局坐标，因为UI容器是Node2D的直接子节点
		ui_container.position = mouse_pos - ui_drag_offset

func _on_point_count_changed(value: float):
	var new_count = int(value)
	var current_count = control_points.size()
	
	if new_count > current_count:
		# 增加控制点
		for i in range(new_count - current_count):
			var x = 100 + (current_count + i) * 50
			var y = 200 + randf() * 100 - 50
			control_points.append(Vector2(x, y))
	elif new_count < current_count:
		# 减少控制点
		control_points.resize(new_count)
		# 如果正在拖拽的点被删除了，重置拖拽状态
		if dragging_point_index >= new_count:
			dragging_point_index = -1
	
	create_control_points()
	update_curve()

func _on_resolution_changed(value: float):
	resolution = int(value)
	update_curve()
