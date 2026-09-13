class_name SceneEventManager
extends Node
## 场景事件管理器（每场景 / 每副本一个实例，随场景销毁自动清零）
##
## 定位：处理「本场景内」的事件——房间清空、机关触发、门开放、Boss 击杀等；
##       事件响应对象是本场景的节点（门 / 机关 / 刷怪点），状态随场景生命周期生灭。
## 分工：跨场景广播（音效 / UI / 存档）走 EventBus（autoload）；本类不持有跨场景状态。
##
## 用法：
##   _events.on("room_cleared", _on_room_cleared)        # 注册（同事件可多个回调，按注册序）
##   _events.fire("room_cleared", {"cell": Vector2i(0, 1)})
##   _events.off("room_cleared", _on_room_cleared)       # 注销
##   _events.clear()                                     # 清空全部监听（换格 / 重建时可选）
##
## 事件名约定：小写下划线，如 cell_entered / room_cleared / door_opened / boss_died
## ⚠️ 当前仅提供架构：具体事件与规则由各场景脚本自行注册补充。

signal event_fired(event: String, payload: Variant)

## 通配事件名：注册它即可监听所有事件
const WILDCARD := "*"

var _handlers: Dictionary = {}  # event(String) -> Array[Callable]


## 注册事件回调（同一事件可注册多个，按注册顺序调用）
func on(event: String, cb: Callable) -> void:
	if event.is_empty() or not cb.is_valid():
		push_warning("SceneEventManager.on: 事件名或回调无效")
		return
	if not _handlers.has(event):
		_handlers[event] = []
	(_handlers[event] as Array).append(cb)


## 注销事件回调
func off(event: String, cb: Callable) -> void:
	if not _handlers.has(event):
		return
	(_handlers[event] as Array).erase(cb)
	if (_handlers[event] as Array).is_empty():
		_handlers.erase(event)


## 触发事件（同时通知通配监听者）；payload 供回调读取上下文（所在格 / 目标节点等）
func fire(event: String, payload: Variant = null) -> void:
	if event.is_empty():
		return
	var cbs: Array = []
	cbs.append_array(_handlers.get(event, []))
	cbs.append_array(_handlers.get(WILDCARD, []))
	for cb: Callable in cbs:
		if cb.is_valid():
			cb.call(payload)
	event_fired.emit(event, payload)


## 清空全部监听（换格 / 场景重建时可选调用）
func clear() -> void:
	_handlers.clear()


## 是否已有该事件的监听者
func has_listener(event: String) -> bool:
	var arr: Variant = _handlers.get(event)
	return arr is Array and not (arr as Array).is_empty()


## 已注册的事件名列表（调试用）
func event_names() -> Array:
	return _handlers.keys()
