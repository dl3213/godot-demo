extends Node


func _ready():
	log.info("--- Lua GDExtension 测试开始 ---")
	
	if not ClassDB.class_exists("LuaState"):
		log.error("LuaState 类不存在！请检查插件是否在 Project Settings 中启用")
		return
	
	log.info("LuaState 类存在 ✅")
	
	var lua = LuaState.new()
	lua.open_libraries()
	log.info("Lua 状态已创建")
	
	# 测试1: 执行基础 Lua 代码
	var result1 = lua.do_string("""
		local msg = "Hello from Lua!"
		return msg
	""")
	if result1 is LuaError:
		log.error("测试1 失败: " + str(result1))
	else:
		log.info("测试1 - 基础执行: " + str(result1))
	
	# 测试2: Lua 调用 Godot API
	var result2 = lua.do_string("""
		local v = Vector2(3, 4)
		return v:length()
	""")
	if result2 is LuaError:
		log.error("测试2 失败: " + str(result2))
	else:
		log.info("测试2 - Lua 调用 Godot Vector2: length = " + str(result2))
	
	# 测试3: GDScript 传值给 Lua
	lua.globals["godot_value"] = 42
	var result3 = lua.do_string("""
		return godot_value * 2
	""")
	if result3 is LuaError:
		log.error("测试3 失败: " + str(result3))
	else:
		log.info("测试3 - GDScript 传值给 Lua: 42 * 2 = " + str(result3))
	
	# 测试4: Lua 定义函数后从 GDScript 调用
	lua.do_string("""
		function add(a, b)
			return a + b
		end
	""")
	var result4 = lua.do_string("""
		return add(10, 20)
	""")
	if result4 is LuaError:
		log.error("测试4 失败: " + str(result4))
	else:
		log.info("测试4 - 调用 Lua 函数: 10 + 20 = " + str(result4))
	
	log.info("--- Lua GDExtension 测试完成 ---")
