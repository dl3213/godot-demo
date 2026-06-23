@tool
extends Object
class_name log # todo 异步写入文件

static func debug(...items: Array) -> void:
	var templateStr = """{datetime} INFO --- [color=#197994][b][{className}-{methodName}-{line}[/b][/color]: {msg}""" 
	log.print(templateStr, items)
	pass

static func info(...items: Array) -> void:
	var templateStr = """{datetime} INFO --- [color=#197994][b][{className}-{methodName}-{line}[/b][/color]: {msg}""" 
	log.print(templateStr, items)
	pass

static func error(...items: Array) -> void:
	var templateStr = """{datetime} [color=#ff6b68]ERROR[/color] -- [color=#197994][b][{className}-{methodName}-{line}[/b][/color]: [color=#ff6b68]{msg}[/color]"""
	log.print(templateStr, items)
	pass

static func print(templateStr: String, items: Array) -> void:
	var caller = get_stack()[2] # todo 
	if(items == null || items.size() == 0):
		log.log(templateStr,caller, "")
		pass
	var msg = "" 
	if(items[0] is String):
		msg = items.pop_front() 
	else:
		for num in items:
			msg += "{}" 
	log.log(templateStr,caller, msg.format(items, "{}"))
	pass

static func log(templateStr, caller, str) -> void:
	print_rich(templateStr.format({
		"datetime": r.format_datetime(Time.get_datetime_dict_from_system()),
		"className": caller.source,
		"methodName": caller.function,
		"line": caller.line,
		"msg": str,
	}))
	pass
