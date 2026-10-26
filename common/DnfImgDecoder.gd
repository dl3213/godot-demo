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
const LEGACY_MAGIC := "Neople Image File"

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
## ⚠️ **alpha 口径（2026-10-02 对拍旧烘焙 atlas 逐像素反推，男鬼 8 技能全验证 0 差异）**：
##   · **源 alpha 有意义（会变化）→ 用它**：0x10 = 出现非 255 的 alpha；0x0E = 出现 bit15=0；
##     0x0F = 出现非 0xF 的 alpha
##   · **源 alpha 恒定（无意义，如加法式黑底特效）→ alpha = max(R,G,B)**
##   判定是**整张 IMG** 级的：同一技能的不同动画可能一张有真 alpha、一张没有（必须按 IMG 判，不能按技能一刀切）。
##   ⚠️ 0x0E 若 bit15 恒为 1，按标准 1bit alpha 解会整帧不透明（一个大黑框）——这是第一版切过来时"看起来不一样"的原因。
## 只解指定帧及其向前LINK，供数百张立绘共用的大IMG使用；像素/alpha与decode一致。
static func decode_frame(data: PackedByteArray, frame_index: int) -> Dictionary:
	if data.size() >= 32 and data.slice(0,17).get_string_from_ascii() == LEGACY_MAGIC:
		data = _index_legacy(data)
	if data.size() < 32 or data.slice(0, 15).get_string_from_utf8() != MAGIC:
		return {}
	if frame_index < 0 or frame_index >= data.decode_u32(28):
		return {}
	var index_length: int = data.decode_u32(16)
	var pos: int = 32
	var dpos: int = 32 + index_length
	var metas: Array[Dictionary] = []
	for i in frame_index + 1:
		if pos + 8 > data.size():
			return {}
		var ftype: int = data.decode_u32(pos)
		var comp: int = data.decode_u32(pos + 4)
		if ftype == T_LINK:
			metas.append({"type":ftype, "link":comp})
			pos += 8
			continue
		if pos + 36 > data.size():
			return {}
		var length: int = data.decode_u32(pos + 16)
		metas.append({"type":ftype, "link":-1, "compress":comp,
			"width":data.decode_u32(pos+8), "height":data.decode_u32(pos+12),
			"x":data.decode_s32(pos+20), "y":data.decode_s32(pos+24),
			"canvas_w":data.decode_u32(pos+28), "canvas_h":data.decode_u32(pos+32),
			"offset":dpos, "length":length})
		dpos += length
		pos += 36
	var m: Dictionary = metas[frame_index]
	var source_index: int = frame_index
	while int(m.type) == T_LINK:
		var target: int = int(m.link)
		if target < 0 or target >= source_index:
			return {}
		source_index = target
		m = metas[target]
	if int(m.offset) + int(m.length) > data.size():
		return {}
	m.px = _inflate(data.slice(m.offset, m.offset+m.length), m.type, m.compress, m.width, m.height)
	var meaningful: bool = _alpha_meaningful(m)
	m.image = _to_image(m.px, m.type, m.width, m.height, data, index_length, meaningful)
	m.luminance_alpha = not meaningful
	m.erase("px")
	return m


static func decode(data: PackedByteArray) -> Dictionary:
	if data.size() >= 32 and data.slice(0,17).get_string_from_ascii() == LEGACY_MAGIC:
		var normalized := _index_legacy(data)
		if normalized.is_empty(): return {"version":1,"frames":[],"error":"无效IMG v1帧数据"}
		var decoded := decode(normalized)
		decoded.version = 1
		return decoded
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
	# 源 alpha 是否有意义：**逐帧判定**（2026-10-02 修正）。原先整张 IMG 级判定有个坑：
	# 一张 IMG 里只要**少数杂散**非满 alpha 像素，就会把其余「纯加法黑底帧」也判成"有真 alpha"，
	# runtime 于是保留源 alpha（黑底全不透明）→ 渲染成黑框。逐帧判定后与 baked（pack_atlas 每帧
	# 各判 black-bg）口径一致。见函数头 alpha 口径说明。
	var frames: Array = []
	for m: Dictionary in metas:
		var img: Image = null
		var alpha_meaningful: bool = _alpha_meaningful(m)
		if int(m["type"]) != T_LINK:
			img = _to_image(m["px"], int(m["type"]), int(m["width"]), int(m["height"]),
				data, index_length, alpha_meaningful)
		frames.append({
			"type": m["type"], "link": m["link"],
			"width": m["width"], "height": m["height"], "x": m["x"], "y": m["y"],
			"canvas_w": m["canvas_w"], "canvas_h": m["canvas_h"], "image": img,
			"luminance_alpha": not alpha_meaningful,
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
				fr["luminance_alpha"] = src.get("luminance_alpha", false)
	return {"version": version, "frames": frames, "error": ""}

## IMG v1每帧元数据后紧跟像素；转成等价的内存索引再复用既有解码，不写PNG。
static func _index_legacy(data: PackedByteArray) -> PackedByteArray:
	if data.size() < 32 or data.decode_u32(24) != 1: return PackedByteArray()
	var count := data.decode_u32(28)
	var index := PackedByteArray()
	var payload := PackedByteArray()
	var pos := 32
	for i in count:
		if pos+8 > data.size(): return PackedByteArray()
		var type := data.decode_u32(pos)
		if type == T_LINK:
			if data.decode_u32(pos+4) >= i: return PackedByteArray()
			index.append_array(data.slice(pos,pos+8))
			pos += 8
			continue
		if type not in [T_ARGB_1555,T_ARGB_4444,T_ARGB_8888] or pos+36 > data.size(): return PackedByteArray()
		var length := data.decode_u32(pos+16)
		if pos+36+length > data.size(): return PackedByteArray()
		index.append_array(data.slice(pos,pos+36))
		payload.append_array(data.slice(pos+36,pos+36+length))
		pos += 36+length
	if pos != data.size(): return PackedByteArray()
	var result := PackedByteArray()
	result.resize(32)
	var magic := MAGIC.to_ascii_buffer()
	for i in magic.size(): result[i] = magic[i]
	result.encode_u64(16,index.size())
	result.encode_u32(24,2)
	result.encode_u32(28,count)
	result.append_array(index)
	result.append_array(payload)
	return result


## 该帧源 alpha 是否有意义（存在非满 alpha 像素）。逐帧判定，见 decode() 注释。
static func _alpha_meaningful(m: Dictionary) -> bool:
	var p: PackedByteArray = m["px"]
	if p.is_empty():
		return false
	var t := int(m["type"])
	if t == T_ARGB_8888:
		var k := 3
		while k < p.size():
			if p[k] != 255:
				return true
			k += 4
	elif t == T_ARGB_1555 or t == T_ARGB_4444:
		for i in int(m["width"]) * int(m["height"]):
			var v := p.decode_u16(i * 2)
			if t == T_ARGB_1555:
				if (v & 0x8000) == 0:
					return true
			elif ((v >> 12) & 0x0F) != 0x0F:
				return true
	return false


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
		full: PackedByteArray, index_length: int, alpha_meaningful: bool) -> Image:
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
				out[s + 3] = bytes[s + 3] if alpha_meaningful else maxi(r, maxi(g, b))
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
				out[i * 4 + 3] = (255 if (v & 0x8000) != 0 else 0) if alpha_meaningful else maxi(r, maxi(g, b))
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
				out[i * 4 + 3] = ((v >> 12) & 0x0F) * 17 if alpha_meaningful else maxi(r, maxi(g, b))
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
