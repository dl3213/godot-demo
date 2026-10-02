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
static func decode(data: PackedByteArray) -> Dictionary:
	if data.size() < 32 or data.slice(0, 15).get_string_from_utf8() != MAGIC:
		return {"version": 0, "frames": [], "error": "非 IMG 或数据过短"}
	var version := data.decode_u32(24)
	var frame_count := data.decode_u32(28)
	# indexLength 是 int64；IMG 索引不可能超过 4GB，取低 32 位即可。
	var index_length := data.decode_u32(16)
	var data_off := 32 + index_length
	var frames: Array = []
	var pos := 32
	var dpos := data_off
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
			frames.append({
				"type": ftype, "link": link,
				"width": 0, "height": 0, "x": 0, "y": 0,
				"canvas_w": 0, "canvas_h": 0, "image": null,
			})
			pos += 8
			continue
		if pos + 36 > data.size():
			break
		var w := data.decode_u32(pos + 8)
		var h := data.decode_u32(pos + 12)
		var length := data.decode_u32(pos + 16)
		var fx := data.decode_s32(pos + 20)
		var fy := data.decode_s32(pos + 24)
		var cw := data.decode_u32(pos + 28)
		var ch := data.decode_u32(pos + 32)
		var raw := data.slice(dpos, mini(dpos + length, data.size()))
		dpos += length
		pos += 36
		frames.append({
			"type": ftype, "link": -1,
			"width": w, "height": h, "x": fx, "y": fy,
			"canvas_w": cw, "canvas_h": ch,
			"image": _decode_pixels(raw, ftype, comp, w, h, data, index_length),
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


static func _decode_pixels(raw: PackedByteArray, ftype: int, comp: int, w: int, h: int,
		full: PackedByteArray, index_length: int) -> Image:
	if w <= 0 or h <= 0 or raw.is_empty():
		return null
	var bytes := raw
	if comp == C_ZLIB or comp == C_DDS_ZLIB:
		var bpp := _bytes_per_pixel(ftype)
		if bpp <= 0:
			return null
		var expect := w * h * bpp
		bytes = raw.decompress(expect, MODE_DEFLATE)
		if bytes.is_empty():
			return null
	elif comp != C_NONE:
		return null
	var out := PackedByteArray()
	out.resize(w * h * 4)
	match ftype:
		T_ARGB_8888:
			if bytes.size() < w * h * 4:
				return null
			for i in w * h:
				var s := i * 4
				out[s] = bytes[s + 2]
				out[s + 1] = bytes[s + 1]
				out[s + 2] = bytes[s]
				out[s + 3] = bytes[s + 3]
		T_ARGB_1555:
			# ⚠️ 本项目既有烘焙管线对该格式（0x0E）的既有口径是「R5G5B5 + alpha = 红通道」：
			#    这批素材 bit15 恒为 1，若按标准 1bit alpha 解 → 整帧全不透明 = 一个大黑框（实测）。
			#    为保持 runtime 与 baked 外观一致，此处照既有管线处理（A = R）。
			if bytes.size() < w * h * 2:
				return null
			for i in w * h:
				var v := bytes.decode_u16(i * 2)
				var r := ((v >> 10) & 0x1F) * 8
				out[i * 4] = r
				out[i * 4 + 1] = ((v >> 5) & 0x1F) * 8
				out[i * 4 + 2] = (v & 0x1F) * 8
				out[i * 4 + 3] = r
		T_ARGB_4444:
			if bytes.size() < w * h * 2:
				return null
			for i in w * h:
				var v := bytes.decode_u16(i * 2)
				out[i * 4] = ((v >> 8) & 0x0F) * 17
				out[i * 4 + 1] = ((v >> 4) & 0x0F) * 17
				out[i * 4 + 2] = (v & 0x0F) * 17
				out[i * 4 + 3] = ((v >> 12) & 0x0F) * 17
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
