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
## ② 角色 JSON 的 `anim_clips[*].damage_box`（`dict_rect`，字段原名 `hitboxes`，2026-09-16 改名）
##    —— **它就是 pvf `.ani` 的 `[DAMAGE BOX]`（type14）**，逐帧逐值一致：
##    六槽语义 = **`[x1, y1, x2, y2, z1, z2]`（两个对角点 + 深度范围）**
##    → 存储口径 `{x,y,w,h}` = **中心 + 宽高**：
##       `x=(x1+x2)/2, y=(y1+y2)/2, w=|x2-x1|, h=|y2-y1|`
##    （男鬼 Stay f0：.ani `(-17,-5,0,30,10,97)` → 对角点 x[-17,0] y[-5,30]
##      → 中心 (-8.5,12.5)、宽高 17×35 = JSON 里那组。已用 pvf 本体逐帧验证：
##      男鬼 299/299、女鬼 56/56、女枪 55/59 帧全等。）
##    ⚠️ **受击盒与攻击盒的槽位语义不同**：攻击盒（`[ATTACK BOX]`）= `[相对X,相对Y,相对Z,宽,高,深]`，
##      左上角；受击盒（`[DAMAGE BOX]`）= 两对角点。**别把 ① 的读法套到受击盒上**
##      （2026-09-14 曾误按左上角读 → 红/蓝框整体右下偏半个盒，当天已回退）。
##    ⚠️ 已知缺口：帧覆盖不全（pvf 侧有盒 310 帧、JSON 只存 203 帧 → 未存帧沿用上一帧形状）；
##      女鬼 `Attack3/Attack4` 与女枪 `Attack1/Attack2/attack1shootdown/attack2shootdown/JumpAttack`
##      是 `.chr` 重建/拼接数据，未记 `pvf_path`（详见 Obsidian `godot-dnf/design/攻击盒槽位语义.md`）。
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


## `(x, y, w, h)` 字典 → Rect2：**口径 = 中心 + 宽高**
## （角色 JSON `anim_clips[*].damage_box` = pvf `.ani` `[DAMAGE BOX]` 两对角点的中心 + 宽高；
##   左上角读法会让整盒右下偏半个盒——2026-09-14 实测已回退，勿再改）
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
