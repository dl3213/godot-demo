class_name DnfImgDecoder
extends RefCounted

## DNF IMG 解码器（运行时直读，不落盘 PNG）。
##
## 头：`Neople Img File`(16B) + int64 indexLength + u32 version + u32 frameCount
## 帧表：从 32 起，每帧 36B = type, compress, width, height, dataLen, x, y, canvasW, canvasH
##       （LINK 帧只占 8B：type + 目标帧号）；像素数据从 32+indexLength 起顺序排列。
## 压缩：0x05=裸 / 0x06=zlib（`78 9C`，走 PackedByteArray.decompress）/ 0x07=zlib(DDS)
## 像素：0x10=BGRA8888 / 0x0e=ARGB1555 / 0x0f=ARGB4444 / 0x08=调色板；0x11=LINK
##
## 返回的 frame.x / frame.y 即「该帧在画布内的摆放坐标」，与离线 dump_img_coords 口径一致。
## 尚未支持：DXT1/3/5（0x12-0x14）——遇到返回 null 图并记录 error。
##
## ⚠️ alpha 口径见 decode() 注释：16 位格式一律亮度；32 位「源 alpha 全不透明」才用亮度。
##    2026-10-02 用男鬼 7 个已落地技能对拍旧烘焙 atlas 逐像素反推，6/7 完全一致（0 像素差）。

const MAGIC := "Neople Img File"

const T_PALETTED := 0x08
const T_ARGB_1555 := 0x0e
const T_ARGB_4444 := 0x0f
const T_ARGB_8888 := 0x10
const T_LINK := 0x11

const C_NONE := 0x05
const C_ZLIB := 0x06
const C_DDS_ZLIB := 0x07

## FileAccess.CompressionMode.DEFLATE 的取值（= zlib 格式，可直接吃 `78 9C` 头，实测 4.7 通过）。
## ⚠️ 该常量名跨版本不一致：Godot 4.7 = `FileAccess.COMPRESSION_DEFLATE`，
##    4.6 及以前 = `FileAccess.COMPRESSION_MODE_DEFLATE`。decompress() 第二参是 int，
##    故直接写字面量，避免任一版本出现 "Cannot find member" 解析错误。
const MODE_DEFLATE := 1


## 解码 IMG。返回 {"version": int, "frames": Array[Dictionary], "error": String}
## frame = {"type","link","width","height","x","y","canvas_w","canvas_h","image": Image|null}
##
## ⚠️ **alpha 口径（2026-10-02 对拍旧烘焙 atlas 逐像素反推，男鬼 7 技能验证）**：
##   · 16 位格式（0x0E/0x0F）的 alpha 位在特效图里是无效的 → **一律 alpha = max(R,G,B)**
##   · 32 位（0x10）→ 若该 IMG 所有帧的源 alpha **恒为 255**（等于没有 alpha，黑底特效）
##     也取 **max(R,G,B)**；否则用源 alpha（真实的软边）
##   混用是历史事实：同一技能的不同动画可能一个走源 alpha、一个走亮度。
static func decode(data: PackedByteArray) -> Dictionary:
	if data.size() < 32 or data.slice(0, 15).get_string_from_utf8() != MAGIC:
		return {"version": 0, "frames": [], "error": "非 IMG 或数据过短"}
	var version := data.decode_u32(24)
	var frame_count := data.decode_u32(28)
	# indexLength 是 int64；IMG 索引不可能超过 4GB，取低 32 位即可。
	var index_length := data.decode_u32(16)
	var metas: Array = []
	var pos := 32
	var dpos := 32 + index_length
	for i in frame_count:
		if pos + 8 > data.size():
			break
		var ftype := data.decode_u32(pos)
		var comp := data.decode_u32(pos + 4)
		if ftype == T_LINK:
			# LINK：compress 字段实为被引用帧号，不占数据区
			var link := comp
			if link > 0x7FFFFFFF:
				link = -1
			metas.append({"type": ftype, "link": link, "width": 0, "height": 0,
				"x": 0, "y": 0, "canvas_w": 0, "canvas_h": 0, "px": PackedByteArray()})
			pos += 8
			continue
		if pos + 36 > data.size():
			break
		var length := data.decode_u32(pos + 16)
		var raw := data.slice(dpos, mini(dpos + length, data.size()))
		dpos += length
		metas.append({
			"type": ftype, "link": -1,
			"width": data.decode_u32(pos + 8), "height": data.decode_u32(pos + 12),
			"x": data.decode_s32(pos + 20), "y": data.decode_s32(pos + 24),
			"canvas_w": data.decode_u32(pos + 28), "canvas_h": data.decode_u32(pos + 32),
			"px": _inflate(raw, ftype, comp, data.decode_u32(pos + 8), data.decode_u32(pos + 12)),
		})
		pos += 36
	# 源 alpha 是否恒为不透明（整张 IMG 一起判定；只由 0x10 帧决定）
	var uniform_opaque := true
	for m: Dictionary in metas:
		if int(m["type"]) == T_ARGB_8888:
			var p: PackedByteArray = m["px"]
			var k := 3
			while k < p.size():
				if p[k] != 255:
					uniform_opaque = false
					break
				k += 4
			if not uniform_opaque:
				break
	var frames: Array = []
	for m: Dictionary in metas:
		var img: Image = null
		if int(m["type"]) != T_LINK:
			img = _to_image(m["px"], int(m["type"]), int(m["width"]), int(m["height"]),
				data, index_length, uniform_opaque)
		frames.append({
			"type": m["type"], "link": m["link"],
			"width": m["width"], "height": m["height"], "x": m["x"], "y": m["y"],
			"canvas_w": m["canvas_w"], "canvas_h": m["canvas_h"], "image": img,
		})
	# LINK 解析：复制被引用帧的图与坐标
	for i in frames.size():
		var fr: Dictionary = frames[i]
		var link: int = int(fr.get("link", -1))
		if fr.get("type") == T_LINK and link >= 0 and link < i:
			var src: Dictionary = frames[link]
			if src.get("image") != null:
				fr["image"] = src["image"]
				fr["width"] = src["width"]
				fr["height"] = src["height"]
				fr["x"] = src["x"]
				fr["y"] = src["y"]
				fr["canvas_w"] = src["canvas_w"]
				fr["canvas_h"] = src["canvas_h"]
	return {"version": version, "frames": frames, "error": ""}


static func _bytes_per_pixel(ftype: int) -> int:
	match ftype:
		T_ARGB_8888:
			return 4
		T_ARGB_1555, T_ARGB_4444:
			return 2
		T_PALETTED:
			return 1
	return 0


## 只做压缩解码（裸/zlib），返回原始像素字节；失败返回空。
static func _inflate(raw: PackedByteArray, ftype: int, comp: int, w: int, h: int) -> PackedByteArray:
	if w <= 0 or h <= 0 or raw.is_empty():
		return PackedByteArray()
	if comp == C_NONE:
		return raw
	if comp == C_ZLIB or comp == C_DDS_ZLIB:
		var bpp := _bytes_per_pixel(ftype)
		if bpp <= 0:
			return PackedByteArray()
		return raw.decompress(w * h * bpp, MODE_DEFLATE)
	return PackedByteArray()


## 原始像素 → Image（BGRA8888 / 1555 / 4444 / 调色板），按上面的 alpha 口径处理。
static func _to_image(bytes: PackedByteArray, ftype: int, w: int, h: int,
		full: PackedByteArray, index_length: int, uniform_opaque: bool) -> Image:
	if bytes.is_empty() or w <= 0 or h <= 0:
		return null
	var out := PackedByteArray()
	out.resize(w * h * 4)
	match ftype:
		T_ARGB_8888:
			if bytes.size() < w * h * 4:
				return null
			for i in w * h:
				var s := i * 4
				var r := bytes[s + 2]
				var g := bytes[s + 1]
				var b := bytes[s]
				out[s] = r
				out[s + 1] = g
				out[s + 2] = b
				out[s + 3] = maxi(r, maxi(g, b)) if uniform_opaque else bytes[s + 3]
		T_ARGB_1555:
			if bytes.size() < w * h * 2:
				return null
			for i in w * h:
				var v := bytes.decode_u16(i * 2)
				var r := ((v >> 10) & 0x1F) * 8
				var g := ((v >> 5) & 0x1F) * 8
				var b := (v & 0x1F) * 8
				out[i * 4] = r
				out[i * 4 + 1] = g
				out[i * 4 + 2] = b
				out[i * 4 + 3] = maxi(r, maxi(g, b))
		T_ARGB_4444:
			if bytes.size() < w * h * 2:
				return null
			for i in w * h:
				var v := bytes.decode_u16(i * 2)
				var r := ((v >> 8) & 0x0F) * 17
				var g := ((v >> 4) & 0x0F) * 17
				var b := (v & 0x0F) * 17
				out[i * 4] = r
				out[i * 4 + 1] = g
				out[i * 4 + 2] = b
				out[i * 4 + 3] = maxi(r, maxi(g, b))
		T_PALETTED:
			var pal_count := index_length / 4
			if bytes.size() < w * h or pal_count <= 0:
				return null
			for i in w * h:
				var idx := bytes[i]
				if idx >= pal_count:
					continue
				var p := 32 + idx * 4
				out[i * 4] = full[p + 2]
				out[i * 4 + 1] = full[p + 1]
				out[i * 4 + 2] = full[p]
				out[i * 4 + 3] = full[p + 3]
		_:
			return null  # DXT1/3/5 未支持
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out)
