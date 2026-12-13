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

	buffs.call("apply", "persistent", 0.0, 1.0, 0.0, PREFIX + "frenzy.skl", true)
	buffs.call("tick", 12.0)
	bar.call("_refresh")
	check(entries().size() == 1 and entries().has("persistent"), "永久增益超过原倒计时后保留，限时增益正常到期")
	var permanent: Dictionary = entries().get("persistent", {})
	if not permanent.is_empty():
		check(permanent.label.text == "∞", "永久增益显示 ∞ 而不是倒计时")
	var snapshot: Array = buffs.call("active_entries")
	check(snapshot.size() == 1 and bool(snapshot[0].get("persistent", false)), "增益快照显式保留 persistent 合同")
	check(is_inf(float(buffs.call("remaining_ms", "persistent"))), "永久增益剩余时间查询返回无限")

	var original_hp_max: float = player.stats.hp_max
	player.stats.hp_max = 1000.0
	player.stats.hp = 1000.0
	buffs.call("apply", "periodic", 0.0, 1.0, 7.5, "", true, 10000.0)
	buffs.call("tick", 9.9)
	check(is_equal_approx(player.stats.hp, 1000.0), "周期维护未到10s不扣血")
	buffs.call("tick", 0.1)
	check(is_equal_approx(player.stats.hp, 925.0), "10s边界一次扣75HP")
	buffs.call("tick", 25.0)
	check(is_equal_approx(player.stats.hp, 775.0), "大delta跨两个周期准确结算两次")
	buffs.call("remove", "periodic")
	buffs.call("tick", 10.0)
	check(is_equal_approx(player.stats.hp, 775.0), "移除后不再周期扣血")

	# 在扣血信号中刷新同名条目并移除另一条目，旧一次 tick 不应误删新版或继续扣血。
	buffs.call("apply", "refreshing", 100.0, 1.0, 10.0)
	buffs.call("apply", "removed_by_listener", 0.0, 1.0, 500.0, "", true)
	var refresh_on_damage := func(_old: float, _new: float, _max: float) -> void:
		buffs.call("remove", "removed_by_listener")
		buffs.call("apply", "refreshing", 400.0)
	player.hp_changed.connect(refresh_on_damage, CONNECT_ONE_SHOT)
	buffs.call("tick", 0.1)
	check(is_equal_approx(player.stats.hp, 774.0) and is_equal_approx(float(buffs.call("remaining_ms", "refreshing")), 400.0),
		"同步信号清除或刷新增益时不会继续使用旧条目")
	player.stats.hp = 0.0
	buffs.call("apply", "periodic", 0.0, 1.0, 7.5, "", true, 10000.0)
	buffs.call("tick", 10.0)
	check(is_zero_approx(player.stats.hp), "扣血保底不会把已归零的HP抬回1")
	player.stats.hp_max = original_hp_max
	player.stats.hp = original_hp_max

	buffs.call("clear")
	await waiter(10)
	bar.call("_refresh")
	check(entries().is_empty(), "增益清空后条目全部移除")

	bar.call("setup", null)
	check(entries().is_empty(), "重绑为 null 清空条目")
	print("BUFF BAR DONE fail=", fails)
	quit(0 if fails == 0 else 1)
