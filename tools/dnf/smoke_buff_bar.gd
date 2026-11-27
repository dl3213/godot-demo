extends SceneTree
## 增益图标条门禁：条目生成、倒计时、到期移除、重绑清空。
## 判据：BUFF BAR DONE fail=0。

const BuffBarScene := preload("res://main/ui/GameHUD/BuffBar.gd")
const PREFIX: String = "skill/swordman/"

var fails: int = 0
var player: BasePlayerCharacter
var bar: Control

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func entries() -> Dictionary:
	return bar.get("_entries")

func waiter(frames: int) -> void:
	for i in frames:
		player.call("_process", 1.0 / 60.0)
		await process_frame

func run() -> void:
	var holder := Node2D.new()
	root.add_child(holder)
	player = load("res://main/player/GhostKnight_male/GhostKnight_male.tscn").instantiate()
	holder.add_child(player)
	for i in 120:
		await process_frame
	player.set_process(false)
	var buffs: RefCounted = player.get("_buffs")
	bar = BuffBarScene.new()
	root.add_child(bar)
	bar.call("setup", player)
	await waiter(3)
	check(entries().is_empty(), "无增益时无条目")

	buffs.call("apply", "sacrifice", 5000.0, 1.1, 0.0, PREFIX + "sacrifice.skl")
	buffs.call("apply", "frenzy", 8000.0, 1.0, 0.0, PREFIX + "frenzy.skl")
	await waiter(10)
	bar.call("_refresh")
	check(entries().size() == 2, "两个增益生成两条条目（实际 %d）" % entries().size())
	var first: Dictionary = entries().get("sacrifice", {})
	check(not first.is_empty(), "条目按 buff id 建键")
	if not first.is_empty():
		check(first.icon.texture != null, "条目图标来自技能 NPK 原图")
		check(first.label.text == "5", "倒计时显示整秒（实际 %s）" % first.label.text)

	buffs.call("apply", "short", 120.0, 1.0, 0.0, PREFIX + "frenzy.skl")
	await waiter(4)
	bar.call("_refresh")
	check(entries().has("short"), "短增益已生成")
	await waiter(20)
	bar.call("_refresh")
	check(not entries().has("short"), "短增益到期后条目移除")
	check(entries().size() == 2, "剩余条目数量正确")

	buffs.call("clear")
	await waiter(10)
	bar.call("_refresh")
	check(entries().is_empty(), "增益清空后条目全部移除")

	bar.call("setup", null)
	check(entries().is_empty(), "重绑为 null 清空条目")
	print("BUFF BAR DONE fail=", fails)
	quit(0 if fails == 0 else 1)
