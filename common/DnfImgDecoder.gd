class_name DnfImgDecoder
extends RefCounted

## DNF IMG 解码器（运行时直读，不落盘 PNG）。
##
## 头：`Neople Img File`(16B) + int64 indexLength + u32 version + u32 frameCount
## v2帧表：从 32 起，每帧 36B = type, compress, width, height, dataLen, x, y, canvasW, canvasH
##       （LINK 帧只占 8B：type + 目标帧号）；像素数据从 32+indexLength 起顺序排列。
## v4 装扮：32 起为调色板长度及 RGBA 表，帧表从调色板之后起算，indexLength 不含调色板。
## 压缩：0x05=裸 / 0x06=zlib（`78 9C`，走 PackedByteArray.decompress）/ 0x07=zlib(DDS)
## 像素：0x10=BGRA8888 / 0x0e=ARGB1555 / 0x0f=ARGB4444 / 0x08=调色板；0x11=LINK
##
## 返回的 frame.x / frame.y 即「该帧在画布内的摆放坐标」，与离线 dump_img_coords 口径一致。
## v5的共享DDS图集（DXT1/3/5）走Godot DDS解码并按源矩形裁切；不改v1/v2像素与alpha口径。
## 其它版本明确拒绝；v2裸DXT像素仍未支持，不能误称所有DXT格式均已接入。
##
## alpha 口径见 decode() 注释：v1/v2逐帧保留有效源alpha，源alpha恒定时才按亮度处理；
## v5由DDS保留真实alpha，不套用旧格式黑底推断。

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


## 神迹职业层里部分 v2 裸帧把长度写成 4 字节/像素，实际只存 16 位。
## 仅当重算后整份数据恰好对齐文件末尾才采用，保留带填充的正常文件。
static func _v2_packed_raw(data: PackedByteArray) -> bool:
	var pos := 32
	var end := 32 + data.decode_u32(16)
	var total := end
	if end > data.size():
		return false
	for i in data.decode_u32(28):
		if pos + 8 > end:
			return false
		var type := data.decode_u32(pos)
		if type == T_LINK:
			pos += 8
			continue
		if pos + 36 > end:
			return false
		if data.decode_u32(pos + 4) == C_NONE and type in [T_ARGB_1555, T_ARGB_4444]:
			total += data.decode_u32(pos + 8) * data.decode_u32(pos + 12) * 2
		else:
			total += data.decode_u32(pos + 16)
		pos += 36
	return pos == end and total == data.size()


static func _v2_length(data: PackedByteArray, pos: int, ftype: int, comp: int, layout: Dictionary) -> int:
	var length := data.decode_u32(pos + 16)
	if comp == C_NONE and ftype in [T_ARGB_1555, T_ARGB_4444]:
		var packed := data.decode_u32(pos + 8) * data.decode_u32(pos + 12) * 2
		if packed != length:
			if not layout.has("packed"):
				layout.packed = _v2_packed_raw(data)
			if layout.packed:
				return packed
	return length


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
static func decode_frame(data: PackedByteArray, frame_index: int, additive: bool = false, read_payload: Callable = Callable()) -> Dictionary:
	if data.size() >= 32 and data.slice(0,17).get_string_from_ascii() == LEGACY_MAGIC:
		data = _index_legacy(data)
	if data.size() < 32 or data.slice(0, 15).get_string_from_utf8() != MAGIC:
		return {}
	if frame_index < 0 or frame_index >= data.decode_u32(28):
		return {}
	var version: int = data.decode_u32(24)
	if version == 5:
		var decoded: Dictionary = _decode_v5(data, frame_index)
		var frames: Array = decoded.get("frames", [])
		return frames[frame_index] if frame_index < frames.size() else {}
	if version == 4:
		var result := _decode_v4(data, frame_index)
		return result.frames.front() if not result.frames.is_empty() else {}
	if version != 2:
		_decode_error(version, "未支持IMG版本%d，拒绝套用v2帧表" % version)
		return {}
	var index_length: int = data.decode_u32(16)
	var pos: int = 32
	var dpos: int = 32 + index_length
	var metas: Array[Dictionary] = []
	var layout := {}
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
		# 裸帧长度纠错需要整份 IMG，按区间读取只接受压缩帧。
		if read_payload.is_valid() and comp != C_ZLIB:
			return {}
		var length := _v2_length(data, pos, ftype, comp, layout)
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
	var payload: PackedByteArray
	if read_payload.is_valid():
		payload = read_payload.call(m.offset, m.length)
		if payload.size() != int(m.length):
			return {}
	elif int(m.offset) + int(m.length) > data.size():
		return {}
	else:
		payload = data.slice(m.offset, m.offset + m.length)
	m.px = _inflate(payload, m.type, m.compress, m.width, m.height)
	# 加色帧若源 alpha 全满，渲染器最终也要恢复 255。直接保留源 alpha 可省两遍逐像素处理。
	if m.type in [T_ARGB_8888, T_ARGB_1555] and (additive or _alpha_meaningful(m)):
		m.image = _bgra_image(m.px, m.width, m.height, m.type == T_ARGB_1555)
		if m.image != null:
			m.luminance_alpha = false
			m.erase("px")
			return m
	var meaningful: bool = _alpha_meaningful(m)
	m.image = _to_image(m.px, m.type, m.width, m.height, data, index_length, meaningful)
	m.luminance_alpha = not meaningful
	m.erase("px")
	return m


# v2 的 BGRA8、A1R5G5B5 与左上原点的未压缩 TGA 一致。只在内存中补 18 字节头，
# 交给引擎的原生解码器交换红蓝通道；不落盘，也不改变普通黑底帧的亮度透明度。
static func _bgra_image(pixels: PackedByteArray, w: int, h: int, packed: bool) -> Image:
	# 引擎还会检查头部之后的最小数据长度，透明占位小帧交给原转换器。
	if pixels.size() < 18 or w <= 0 or h <= 0 or w > 65535 or h > 65535 or pixels.size() != w * h * (2 if packed else 4):
		return null
	var data := PackedByteArray([0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 32, 40])
	if packed:
		data[16] = 16
		data[17] = 33
	data.encode_u16(12, w)
	data.encode_u16(14, h)
	data.append_array(pixels)
	var image := Image.new()
	return image if image.load_tga_from_buffer(data) == OK else null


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
	if version == 5:
		return _decode_v5(data)
	if version == 4:
		return _decode_v4(data)
	if version != 2:
		return _decode_error(version, "未支持IMG版本%d，拒绝套用v2帧表" % version)
	var frame_count := data.decode_u32(28)
	# indexLength 是 int64；IMG 索引不可能超过 4GB，取低 32 位即可。
	var index_length := data.decode_u32(16)
	var metas: Array = []
	var pos := 32
	var dpos := 32 + index_length
	var layout := {}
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
		var length := _v2_length(data, pos, ftype, comp, layout)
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


## 神迹新生上衣的 0x0e 每像素只有一个索引，不能按 v2 的 ARGB1555 展开。
## 单帧请求仅解压目标帧，向前 LINK 与整表路径共享同一份元数据。
static func _decode_v4(data: PackedByteArray, only: int = -1) -> Dictionary:
	if data.size() < 36:
		return _decode_error(4, "IMG v4 头不完整")
	var colors := data.decode_u32(32)
	var count := data.decode_u32(28)
	var pos := 36 + colors * 4
	var end := pos + data.decode_u32(16)
	if colors < 1 or colors > 256 or end > data.size() or data.decode_u32(20) != 0:
		return _decode_error(4, "IMG v4 调色板或索引越界")
	var offset := end
	var entries: Array[Dictionary] = []
	for i in count:
		if pos + 8 > end:
			return _decode_error(4, "IMG v4 帧表不完整")
		var kind := data.decode_u32(pos)
		var comp := data.decode_u32(pos + 4)
		if kind == T_LINK:
			if comp >= i:
				return _decode_error(4, "IMG v4 LINK 越界")
			entries.append({"type":kind, "link":comp})
			pos += 8
			continue
		if kind != T_ARGB_1555 or comp not in [C_NONE, C_ZLIB] or pos + 36 > end:
			return _decode_error(4, "未支持的 IMG v4 帧或压缩类型 #%d" % i)
		var length := data.decode_u32(pos + 16)
		if offset + length > data.size():
			return _decode_error(4, "IMG v4 像素越界 #%d" % i)
		entries.append({"type":kind, "link":-1, "compress":comp, "offset":offset, "length":length,
			"width":data.decode_u32(pos+8), "height":data.decode_u32(pos+12),
			"x":data.decode_s32(pos+20), "y":data.decode_s32(pos+24),
			"canvas_w":data.decode_u32(pos+28), "canvas_h":data.decode_u32(pos+32)})
		offset += length
		pos += 36
	if pos != end:
		return _decode_error(4, "IMG v4 帧表长度不匹配")
	var frames: Array = []
	for i in range(only if only >= 0 else 0, only + 1 if only >= 0 else count):
		var entry := entries[i]
		if entry.type == T_LINK and only < 0:
			var linked: Dictionary = frames[entry.link].duplicate()
			linked.type = T_LINK
			linked.link = entry.link
			frames.append(linked)
			continue
		while entry.type == T_LINK:
			entry = entries[entry.link]
		var w := int(entry.width)
		var h := int(entry.height)
		if w > 16384 or h > 16384 or w * h > 16777216:
			return _decode_error(4, "IMG v4 尺寸异常 #%d" % i)
		entry.image = null
		entry.luminance_alpha = false
		frames.append(entry)
		if w * h == 0:
			continue
		var raw := data.slice(entry.offset, entry.offset + entry.length)
		# 原包透明 1×1 占位实际存储两个零字节。
		var pixels := raw if entry.compress == C_NONE else raw.decompress(maxi(2, w * h), MODE_DEFLATE)
		if pixels.size() != w * h and not (w * h == 1 and pixels == PackedByteArray([0, 0])):
			return _decode_error(4, "IMG v4 索引像素数量不符 #%d" % i)
		var rgba := PackedByteArray()
		rgba.resize(w * h * 4)
		for j in w * h:
			if pixels[j] >= colors:
				return _decode_error(4, "IMG v4 颜色索引越界 #%d" % i)
			rgba.encode_u32(j * 4, data.decode_u32(36 + pixels[j] * 4))
		entry.image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)
	return {"version":4, "frames":frames, "error":""}


static func _decode_error(version: int, message: String) -> Dictionary:
	push_warning(message)
	return {"version": version, "frames": [], "error": message}


## v5布局证据：本机dnf-like/src/tool/npk/{ImgFile.cpp,Npk.h,ImgFile.h}的
## MapImage(7×i32)、map引用(7×i32)，并以神迹zig_start_casting_dodge.img逐区间核对：
## 44B扩展头 + 5×28B map表 + 5×64B帧表 = 504B；5份zlib(DDS)恰好覆盖余下63373B。
## 只解释已明确的字段。旋转map裁片尚无本项目样本，非0时显式失败，不猜旋转方向。
static func _decode_v5(data: PackedByteArray, only_frame: int = -1) -> Dictionary:
	if data.size() < 44:
		return _decode_error(5, "IMG v5扩展头截断")
	var map_count: int = data.decode_u32(32)
	var declared_size: int = data.decode_u32(36)
	var palette_count: int = data.decode_u32(40)
	if declared_size != data.size():
		return _decode_error(5, "IMG v5文件长度与声明不符")
	var pos: int = 44 + palette_count * 4
	if pos > data.size() or map_count > (data.size() - pos) / 28:
		return _decode_error(5, "IMG v5调色板/map表越界")
	var maps: Array[Dictionary] = []
	for i in map_count:
		maps.append({"format": data.decode_u32(pos + 4), "index": data.decode_u32(pos + 8),
			"length": data.decode_u32(pos + 12), "raw_size": data.decode_u32(pos + 16),
			"width": data.decode_u32(pos + 20), "height": data.decode_u32(pos + 24)})
		pos += 28
	var frame_start: int = pos
	var count: int = data.decode_u32(28)
	var metas: Array[Dictionary] = []
	for i in count:
		if pos + 8 > data.size():
			return _decode_error(5, "IMG v5帧表截断 #%d" % i)
		var type: int = data.decode_u32(pos)
		var compression: int = data.decode_u32(pos + 4)
		if type == T_LINK:
			if compression >= i:
				return _decode_error(5, "IMG v5 LINK必须向前引用 #%d" % i)
			metas.append({"type": type, "link": compression})
			pos += 8
			continue
		if pos + 36 > data.size():
			return _decode_error(5, "IMG v5非LINK帧表截断 #%d" % i)
		var meta: Dictionary = {"type": type, "link": -1, "compress": compression,
			"width": data.decode_u32(pos + 8), "height": data.decode_u32(pos + 12),
			"length": data.decode_u32(pos + 16), "x": data.decode_s32(pos + 20),
			"y": data.decode_s32(pos + 24), "canvas_w": data.decode_u32(pos + 28),
			"canvas_h": data.decode_u32(pos + 32)}
		pos += 36
		if compression == C_DDS_ZLIB:
			if pos + 28 > data.size():
				return _decode_error(5, "IMG v5 map引用截断 #%d" % i)
			meta.map = data.decode_u32(pos + 4)
			meta.rect = Rect2i(data.decode_s32(pos + 8), data.decode_s32(pos + 12),
				data.decode_s32(pos + 16) - data.decode_s32(pos + 8),
				data.decode_s32(pos + 20) - data.decode_s32(pos + 12))
			meta.rotation = data.decode_s32(pos + 24)
			pos += 28
		metas.append(meta)
	if pos - frame_start != data.decode_u32(16) or data.decode_u32(20) != 0:
		return _decode_error(5, "IMG v5帧表长度与indexLength不符")
	for map: Dictionary in maps:
		map.offset = pos
		pos += int(map.length)
		if pos > data.size():
			return _decode_error(5, "IMG v5共享map数据越界")
	for meta: Dictionary in metas:
		if int(meta.type) != T_LINK and int(meta.compress) != C_DDS_ZLIB:
			meta.offset = pos
			pos += int(meta.length)
			if pos > data.size():
				return _decode_error(5, "IMG v5独立帧数据越界")
	var map_cache: Dictionary = {}
	var frame_cache: Dictionary = {}
	var frames: Array[Dictionary] = []
	for i in count:
		if only_frame >= 0 and only_frame != i:
			frames.append({})
			continue
		var source_index: int = i
		while int(metas[source_index].type) == T_LINK:
			source_index = int(metas[source_index].link)
		if not frame_cache.has(source_index):
			var meta: Dictionary = metas[source_index]
			var image: Image = null
			var luminance_alpha: bool = false
			if int(meta.width) > 0 and int(meta.height) > 0:
				if int(meta.compress) == C_DDS_ZLIB:
					var map_index: int = int(meta.map)
					if map_index < 0 or map_index >= maps.size():
						return _decode_error(5, "IMG v5 map索引越界 #%d" % i)
					if int(meta.rotation) != 0:
						return _decode_error(5, "IMG v5旋转裁片尚无证据支持，rotate=%d" % int(meta.rotation))
					if not map_cache.has(map_index):
						var decoded: Dictionary = _v5_dds_map(data, maps[map_index])
						if not str(decoded.get("error", "")).is_empty():
							return _decode_error(5, str(decoded.error))
						map_cache[map_index] = decoded.image
					var sheet: Image = map_cache[map_index]
					var rect: Rect2i = meta.rect
					if rect.size != Vector2i(int(meta.width), int(meta.height)) or not Rect2i(Vector2i.ZERO, sheet.get_size()).encloses(rect):
						return _decode_error(5, "IMG v5裁片矩形/源帧尺寸不符或越界 #%d" % i)
					image = sheet.get_region(rect)
				else:
					if int(meta.compress) not in [C_NONE, C_ZLIB] or int(meta.type) not in [T_ARGB_1555, T_ARGB_4444, T_ARGB_8888]:
						return _decode_error(5, "IMG v5未支持的独立帧像素/压缩类型 #%d" % i)
					var pixels: PackedByteArray = _inflate(data.slice(int(meta.offset), int(meta.offset) + int(meta.length)), int(meta.type), int(meta.compress), int(meta.width), int(meta.height))
					var alpha_meta: Dictionary = meta.duplicate()
					alpha_meta.px = pixels
					var meaningful: bool = _alpha_meaningful(alpha_meta)
					image = _to_image(pixels, int(meta.type), int(meta.width), int(meta.height), data, 0, meaningful)
					luminance_alpha = not meaningful
					if image == null:
						return _decode_error(5, "IMG v5独立帧解码失败 #%d" % i)
			frame_cache[source_index] = {"type": meta.type, "link": -1, "width": meta.width,
				"height": meta.height, "x": meta.x, "y": meta.y, "canvas_w": meta.canvas_w,
				"canvas_h": meta.canvas_h, "image": image, "luminance_alpha": luminance_alpha}
		var frame: Dictionary = frame_cache[source_index].duplicate()
		frame.type = metas[i].type
		frame.link = metas[i].link
		frames.append(frame)
	return {"version": 5, "frames": frames, "error": ""}


## map内为完整DDS（含128字节头），交给引擎的DXT解码，保留源alpha，不套黑底亮度规则。
static func _v5_dds_map(data: PackedByteArray, map: Dictionary) -> Dictionary:
	if int(map.length) <= 0 or int(map.raw_size) < 128 or int(map.format) not in [0x12, 0x13, 0x14]:
		return {"error": "IMG v5共享map长度/原始DDS格式未支持"}
	var raw: PackedByteArray = data.slice(int(map.offset), int(map.offset) + int(map.length)).decompress(int(map.raw_size), MODE_DEFLATE)
	if raw.size() != int(map.raw_size) or raw.size() < 128 or raw.slice(0, 4).get_string_from_ascii() != "DDS ":
		return {"error": "IMG v5 map不是完整zlib(DDS)或解压长度不符"}
	var fourcc: String = {0x12: "DXT1", 0x13: "DXT3", 0x14: "DXT5"}[int(map.format)]
	if raw.slice(84, 88).get_string_from_ascii() != fourcc:
		return {"error": "IMG v5 DDS像素格式与map表不符"}
	var image := Image.new()
	if image.load_dds_from_buffer(raw) != OK:
		return {"error": "IMG v5 DDS装载失败"}
	if image.is_compressed() and image.decompress() != OK:
		return {"error": "IMG v5 DDS像素解压失败"}
	if image.get_size() != Vector2i(int(map.width), int(map.height)):
		return {"error": "IMG v5 DDS尺寸与map表不符"}
	image.convert(Image.FORMAT_RGBA8)
	return {"image": image, "error": ""}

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
