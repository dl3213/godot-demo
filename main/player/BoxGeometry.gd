extends RefCounted

## `.ani` 盒几何的**唯一换算处**（组合件，纯静态函数，无状态、零依赖）。
##
## 定稿口径（2026-09-14）：
##   `.ani` 每个盒 = `type(u16) + 6×int32`，6 槽 = **[相对X, 相对Y, 相对Z, 宽度, 高度, 深度]**
##   → 2D 矩形 = **`Rect2(s0, s1, |s3|, |s4|)`**（跳掉 s2=Z 与 s5=深度）；
##   **(x, y) 是左上角，不是中心**（同一份口径也被 `Bullet.gd` 的子弹盒使用）。
##   来源：`NeroBlackstone/dfo-pvf-skill` 的 `references/ani_format.md`；
##   验证：用"攻击盒不应垂到脚下/穿到身后"当判据，该读法 0/8 帧越界（旧 C1 是 8/8）。
##   详见 Obsidian `godot-dnf/design/攻击盒槽位语义.md`。
##
## 谁在用它（都应只走这里，别再各自换算）：
##   · `BasePlayerCharacter._ensure_attack_boxes()` —— 运行期攻击盒
##   · `BasePlayerCharacter._boxes_span()` —— 受击盒/BodyShape 尺寸（同一左上角口径）
##   · `BoxPainter` —— 调试绘制（`rect_of` mode 0 直接委托本类）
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


## `(x, y, w, h)` 字典（左上角 + 尺寸）→ Rect2；w/h ≤ 0 → 空 Rect2
static func dict_rect(d: Dictionary) -> Rect2:
	var w := float(d.get("w", 0.0))
	var h := float(d.get("h", 0.0))
	if w <= 0.0 or h <= 0.0:
		return Rect2()
	return Rect2(Vector2(float(d.get("x", 0.0)), float(d.get("y", 0.0))), Vector2(w, h))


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
