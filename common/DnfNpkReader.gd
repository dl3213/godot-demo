class_name DnfNpkReader
extends RefCounted

## DNF NPK 容器读取器（运行时直读，不依赖离线解包）。
##
## 格式：`NeoplePack_Bill`(16B) + u32 count + count × { u32 offset; u32 size; char name[256] }
## 目录项固定 264B/条（`20 + i*264`）。name 为 XOR 加密（密钥算法来源 ExtractorSharp，MIT）；
## offset/size 明文，故只 seek 读需要的区间，不整包载入内存（sounds_amb.npk 有 100MB+）。
##
## 用法：
##   var npk := DnfNpkReader.open("C:/.../sprite_character_swordman_effect_gorecross.NPK")
##   var data := npk.read_bytes("sprite/character/swordman/effect/gorecross/gorecross_slash.img")

const MAGIC := "NeoplePack_Bill"
const KEY_HEADER := "puchikon@neople dungeon and fighter "
const ENTRY_STRIDE := 264
const NAME_SIZE := 256
const DIR_START := 20

var path: String = ""
var count: int = 0

var _f: FileAccess = null
var _entries: Dictionary = {}   # name(小写) -> Vector2i(offset, size)


## XOR 密钥：前 38B = KEY_HEADER，其后循环填充 "DNF"，末位 0。
static func build_key() -> PackedByteArray:
	var key := PackedByteArray()
	key.resize(NAME_SIZE)
	key.fill(0)
	var hdr := KEY_HEADER.to_utf8_buffer()
	for i in hdr.size():
		key[i] = hdr[i]
	var dnf := PackedByteArray([0x44, 0x4E, 0x46])  # "DNF"
	for i in range(hdr.size(), NAME_SIZE - 1):
		key[i] = dnf[i % 3]
	key[NAME_SIZE - 1] = 0
	return key


static func decrypt_name(raw: PackedByteArray, key: PackedByteArray) -> String:
	var out := PackedByteArray()
	for i in mini(raw.size(), key.size()):
		var c := raw[i] ^ key[i]
		if c == 0:
			break
		out.append(c)
	return out.get_string_from_utf8()


## 打开 NPK 并读目录（失败返回 null：文件缺失 / magic 不符 / 打不开）。
static func open(p: String) -> DnfNpkReader:
	if not FileAccess.file_exists(p):
		return null
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	var head := f.get_buffer(16)
	if head.size() < 16 or head.slice(0, 15).get_string_from_utf8() != MAGIC:
		f.close()
		return null
	var r := DnfNpkReader.new()
	r.path = p
	r._f = f
	r.count = f.get_32()
	var key := build_key()
	f.seek(DIR_START)
	for i in r.count:
		var entry := f.get_buffer(ENTRY_STRIDE)
		if entry.size() < ENTRY_STRIDE:
			break
		var off := entry.decode_u32(0)
		var size := entry.decode_u32(4)
		var nm := decrypt_name(entry.slice(8, 8 + NAME_SIZE), key)
		if not nm.is_empty():
			r._entries[nm.to_lower()] = Vector2i(off, size)
	return r


func has(name: String) -> bool:
	return _entries.has(name.to_lower())


## 读取包内某个文件的原始字节（名字大小写不敏感；缺失返回空数组）。
func read_bytes(name: String, offset: int = 0, length: int = -1) -> PackedByteArray:
	var e: Variant = _entries.get(name.to_lower())
	if e == null or _f == null or offset < 0 or offset > e.y:
		return PackedByteArray()
	var available := int(e.y) - offset
	if length > available:
		return PackedByteArray()
	_f.seek(e.x + offset)
	return _f.get_buffer(available if length < 0 else length)


## 按后缀找一个内部名（如 "/gorecross_atk3.ogg"）；未命中返回 ""。
func find_by_suffix(suffix: String) -> String:
	var s := suffix.to_lower()
	for k: String in _entries.keys():
		if k.ends_with(s):
			return k
	return ""


func names() -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in _entries.keys():
		out.append(k)
	return out


func close() -> void:
	if _f != null:
		_f.close()
		_f = null
