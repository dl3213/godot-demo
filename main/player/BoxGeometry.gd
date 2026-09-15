extends RefCounted

## 碰撞盒几何的**唯一换算处**（组合件，纯静态函数，无状态、零依赖）。
##
## ⚠️ **两套数据、两种口径，别混用**（2026-09-14 实测厘清）：
##
## ① `.ani` 原始六元组（`ani_rect` / `ani_rects`）——**权威读法**：
##    `type(u16) + 6×int32`，6 槽 = **[相对X, 相对Y, 相对Z, 宽度, 高度, 深度]**
##    → 2D 矩形 = **`Rect2(s0, s1, |s3|, |s4|)`**，**(x, y) 是左上角**（跳掉 s2=Z 与 s5=深度）。
##    来源：`NeroBlackstone/dfo-pvf-skill` 的 `references/ani_format.md`；
##    验证：用"攻击盒不应垂到脚下/穿到身后"当判据，该读法 0/8 帧越界（旧 C1 是 8/8）。
##    消费者：`{角色}_attack_boxes.json`（body/weapon_dir）→ 运行期攻击盒、BoxPainter 绘制、Python 工具。
##
## ② 角色 JSON 的 `anim_clips[*].hitboxes`（`dict_rect`）——**遗留数据，口径是「中心 + 宽高」**：
##    **它不是 .ani 的 DAMAGE_BOX**——实测同一帧数值完全对不上（男鬼 Stay f0：.ani type14 是
##    `(-17,-5,0,30,10,97)`，而 hitboxes 是 `{x:-8.5, y:12.5, w:17, h:35}`），且本仓历史里找不到
##    它的生成器（只有消费者）。故**不能把 .ani 的左上角读法套到它身上**：
##    用"受击盒不应越过身体"当判据实测，中心读法越界更少（男鬼 18% vs 左上 22%、
##    女鬼 36% vs 62%）→ 该字段按**中心**读（= 2026-09-14 之前的老行为，当天曾误改为左上角，已回退）。
##    ⚠️ 待办：真正的受击盒应当改用 .ani 的 **type14 DAMAGE_BOX**（工具补导出 `damage` 字段），
##    届时那部分走 ① 的左上角读法。
##
## 谁在用它（都应只走这里，别再各自换算）：
##   · `BoxPainter` —— 盒数据的**唯一读取处**（运行期形状 + 调试绘制都从这里拿；`rect_of` mode 0 委托本类）
##   · `BasePlayerCharacter._body_box_rect()` / `_attack_box_rect()` —— 受击盒/BodyShape 与攻击盒形状
##   · `HitboxDebug` —— 旧调试器（同样口径）
##   · `tools/dnf/dnf_tools.py` 的 `CharAttackBoxesTool` / `BulletBoxesTool` —— Python 侧同一公式


## 六元组 → 本地矩形（左上角 + 尺寸）；不是 6 元组则返回空 Rect2
static func ani_rect(box: Array) -> Rect2:
	if box.size() < 6:
		return Rect2()
	return Rect2(
		Vector2(float(box[0]), float(box[1])),
		Vector2(absf(float(box[3])), absf(float(box[4]))))


## 六元组数组 → 矩形数组（跳过退化盒：宽或高 ≤ 0）
static func ani_rects(boxes: Array) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for b: Variant in boxes:
		if not (b is Array):
			continue
		var r := ani_rect(b as Array)
		if r.size.x > 0.0 and r.size.y > 0.0:
			out.append(r)
	return out


## `(x, y, w, h)` 字典 → Rect2：**口径 = 中心 + 宽高**（角色 JSON `anim_clips[*].hitboxes` 的遗留口径，
## 2026-09-14 实测确认：它**不是** .ani 的 DAMAGE_BOX，左上角读法会整体右下偏半个盒）
## w/h ≤ 0 → 空 Rect2
static func dict_rect(d: Dictionary) -> Rect2:
	var w := float(d.get("w", 0.0))
	var h := float(d.get("h", 0.0))
	if w <= 0.0 or h <= 0.0:
		return Rect2()
	return Rect2(
		Vector2(float(d.get("x", 0.0)) - w * 0.5, float(d.get("y", 0.0)) - h * 0.5),
		Vector2(w, h))


## 一帧多盒 → 并集矩形（接受 Rect2 数组；空 → 空 Rect2）
static func union_rects(rects: Array) -> Rect2:
	var out := Rect2()
	var first := true
	for r: Variant in rects:
		if not (r is Rect2):
			continue
		var rr := r as Rect2
		if rr.size.x <= 0.0 or rr.size.y <= 0.0:
			continue
		out = rr if first else out.merge(rr)
		first = false
	return out


## 本地矩形 → 实际绘制矩形：减锚点差（`image_pos` 差），facing < 0 时 x 镜像
## 镜像公式按"左上角"口径：`x' = -(x + w)`
static func place(r: Rect2, facing: float, delta: Vector2) -> Rect2:
	var pos := Vector2(r.position.x - delta.x, r.position.y - delta.y)
	if facing < 0.0:
		pos.x = -(pos.x + r.size.x)
	return Rect2(pos, r.size)
