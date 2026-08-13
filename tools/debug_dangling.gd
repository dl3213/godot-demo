extends SceneTree

func _init() -> void:
	var n := Node.new()
	var dict := {"a": n}
	n.free()  # 立即释放
	var v: Variant = dict["a"]
	print("取到 freed Variant")
	# 测试1: is_instance_valid(v)
	var ok1 := false
	var r1 := ""
	r1 = str(is_instance_valid(v))
	print("is_instance_valid(v) = ", r1, " (无异常)")
	# 测试2: v is Node
	print("v is Node = ", v is Node)
	# 测试3: v as Node
	var nn := v as Node
	print("v as Node = ", nn, " valid=", is_instance_valid(nn))
	quit()
