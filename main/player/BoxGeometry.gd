extends RefCounted

## 碰撞盒几何的**唯一换算处**（组合件，纯静态函数，无状态、零依赖）。
##
## ⚠️ **两类盒、两种槽位语义、都按 pvf 原始六元组存，别混用**（2026-09-16 定稿）：
##
## ① **攻击盒** `[ATTACK BOX]`（type15）——`.ani` / `{角色}_weapon_attack_boxes.json` 的 `attack_box` / `weapon_dir`
##    6 槽 = **[相对X, 相对Y, 相对Z, 宽度, 高度, 深度]**（跳掉 s2=Z 与 s5=深度）
##    → 2D 矩形 = **`Rect2(s0, s1, |s3|, |s4|)`**，**(x, y) 是左上角**。
##    读法 = `ani_rect` / `ani_rects`。来源：`NeroBlackstone/dfo-pvf-skill` 的 `references/ani_format.md`；
##    验证：用"攻击盒不应垂到脚下/穿到身后"当判据，该读法 0/8 帧越界（旧 C1 对角点读法是 8/8）。
##
## ② **受击盒** `[DAMAGE BOX]`（type14）——角色 JSON `anim_clips[*].damage_box`
##    6 槽 = **[x1, y1, x2, y2, z1, z2]**（**两个对角点 + 深度范围**）
##    → 2D 矩形 = **`Rect2(min(x1,x2), min(y1,y2), |x2-x1|, |y2-y1|)`**
##      ⚠️ 位置取**两个 x/y 的较小者**，尺寸取**对角差**（不是 s3/s4！）
##    读法 = `damage_rect` / `damage_rects`。验证（pvfUtility 读 pvf 本体逐帧比对）：
##      男鬼 Stay f0 `.ani (-17,-5,0,30,10,97)` → x[-17,0] y[-5,30] → `Rect2(-17,-5,17,35)`；
##      有 `damage_box` 的 37 条动画与 pvf `[DAMAGE BOX]` **逐帧逐值全等**。
##    ⚠️ 历史坑：2026-09-14 曾把 ① 的读法套到受击盒上（`Rect2(s0,s1,|s3|,|s4|)`）→ 红/蓝框整体
##      右下偏半个盒，当天回退。**两类盒的槽位语义不同，永远别互相套用。**
##    ⚠️ 已知缺口：帧覆盖不全（pvf 侧有盒 310 帧、JSON 只存 203 帧 → 未存帧沿用上一帧形状）；
##      女鬼 `Attack3/Attack4` 与女枪 `Attack1/Attack2/attack1shootdown/attack2shootdown/JumpAttack`
##      是 `.chr` 重建/拼接数据，未记 `pvf_path`（详见 Obsidian `godot-dnf/design/攻击盒槽位语义.md`）。
##
## 谁在用它（都应只走这里，别再各自换算）：
##   · `BoxPainter` —— 盒数据的**唯一读取处**（运行期形状 + 调试绘制都从这里拿）
##   · `BasePlayerCharacter._body_box_rect()` / `_attack_box_rect()` —— 受击盒/BodyShape 与攻击盒形状
##   · `HitboxDebug` —— 旧调试器（同样口径）
##   · `tools/dnf/dnf_tools.py` 的 `CharAttackBoxesTool` / `BulletBoxesTool` —— Python 侧同一公式


## 攻击盒六元组 → 本地矩形（左上角 + 尺寸）；不是 6 元组则返回空 Rect2
static func ani_rect(box: Array) -> Rect2:
	if box.size() < 6:
		return Rect2()
	return Rect2(
		Vector2(float(box[0]), float(box[1])),
		Vector2(absf(float(box[3])), absf(float(box[4]))))


## 攻击盒六元组数组 → 矩形数组（跳过退化盒：宽或高 ≤ 0）
static func ani_rects(boxes: Array) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for b: Variant in boxes:
		if not (b is Array):
			continue
		var r := ani_rect(b as Array)
		if r.size.x > 0.0 and r.size.y > 0.0:
			out.append(r)
	return out


## 受击盒六元组 → 本地矩形：`[x1,y1,x2,y2,z1,z2]`（两对角点 + 深度范围）
## → `Rect2(min(x1,x2), min(y1,y2), |x2-x1|, |y2-y1|)`；不是 6 元组则返回空 Rect2
static func damage_rect(box: Array) -> Rect2:
	if box.size() < 6:
		return Rect2()
	var x1 := float(box[0])
	var y1 := float(box[1])
	var x2 := float(box[2])
	var y2 := float(box[3])
	return Rect2(
		Vector2(minf(x1, x2), minf(y1, y2)),
		Vector2(absf(x2 - x1), absf(y2 - y1)))


## 受击盒六元组数组 → 矩形数组（跳过退化盒：宽或高 ≤ 0）
static func damage_rects(boxes: Array) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for b: Variant in boxes:
		if not (b is Array):
			continue
		var r := damage_rect(b as Array)
		if r.size.x > 0.0 and r.size.y > 0.0:
			out.append(r)
	return out


## KOF 检视器读取导出清单中的本地矩形，朝向由父节点统一处理。
static func preview_rect(box: Dictionary) -> Rect2:
	var r: Array = box.get("rect", [])
	if r.size() != 4:
		return Rect2()
	return Rect2(r[0], r[1], r[2], r[3])


## 正式场景的工程适配：保留原始上沿与横向范围，下沿延伸至矮小敌人的受击高度。
## 训练场不传入该参数，起跳仍由父级整体抬高。
static func ground_reach(rect: Rect2, bottom: float) -> Rect2:
	if rect.has_area() and rect.end.y < bottom:
		rect.size.y = bottom - rect.position.y
	return rect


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
