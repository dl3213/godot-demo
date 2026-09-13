class_name CombatLog
extends RefCounted
## 战斗碰撞日志（统一开关 + 统一格式）
##
## 用途：把「谁的什么碰撞箱 → 谁的什么碰撞箱」的命中信息集中打印，便于排查判定链。
## 开关：`CombatLog.enabled`（static，运行时可改；默认 debug 构建开启）
##
## 用法：
##   CombatLog.hit(self, area, "伤害 25")          # 攻击方/受击方均为节点
##   CombatLog.line("...")                         # 追加一行普通日志

## 日志开关（运行时可改：CombatLog.enabled = false）
static var enabled: bool = OS.is_debug_build()


## 碰撞箱描述：「宿主名 的「节点名」(类型)」——宿主 = 节点的父节点
static func describe(node: Node) -> String:
	if node == null:
		return "<null>"
	var host: Node = node.get_parent()
	var host_name := str(host.name) if host != null else "?"
	return "%s 的「%s」(%s)" % [host_name, str(node.name), node.get_class()]


## 命中日志：攻击方 → 受击方 [+ 附加说明]
static func hit(attacker: Node, victim: Node, extra: String = "") -> void:
	if not enabled:
		return
	var tail := ("  " + extra) if not extra.is_empty() else ""
	print("[碰撞] 攻击方 %s  →  受击方 %s%s" % [describe(attacker), describe(victim), tail])


## 普通补充行（缩进两级，跟在命中日志后面）
static func line(msg: String) -> void:
	if not enabled:
		return
	print("      └ " + msg)
