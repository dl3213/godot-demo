class_name ConfigStore
extends RefCounted
## 全项目「文件读取/写回」单一入口（2026-10-03 收口）。
##
## 收口前的状况：`Global.read_json` / `CharacterConfig.parse_json_file` / 各处裸 `FileAccess.open`
## 各自实现——BOM 剥不剥、坏了报不报、报什么，四个口径；文件缺失时多半静默返回空。
##
## 本类提供四种能力：
##   · JSON：`read_json` / `read_dict` / `write_json`（统一剥 UTF-8 BOM、统一 `push_error(路径+行+原因)`）
##   · 文本：`read_text` / `read_text_optional` / `write_text`（文本级改写用；写回保 BOM、内容未变不落盘）
##   · 探测：`exists` / `has_bom`
##
## ⚠️ 只做"读/写/解析"，不做缓存——缓存的失效语义由调用方决定（技能表/装备库各自的懒加载布尔保留），
## 避免把同一个 Dictionary 引用分发给多个消费者后被就地改写。

## UTF-8 BOM（U+FEFF）。
const BOM_CODE := 0xFEFF


## 文件是否存在。
static func exists(path: String) -> bool:
	return FileAccess.file_exists(path)


## 文件是否带 UTF-8 BOM 头（写回时保留，避免整份 diff）。
static func has_bom(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var b0 := f.get_8()
	var b1 := f.get_8()
	var b2 := f.get_8()
	f.close()
	return b0 == 0xEF and b1 == 0xBB and b2 == 0xBF


## 读文本（原样，不剥 BOM）。文件缺失/打不开 → `push_error` 并返回 ""。
static func read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		push_error("ConfigStore: 文件不存在 %s" % path)
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("ConfigStore: 打开失败 %s（错误码 %d）" % [path, FileAccess.get_open_error()])
		return ""
	var t := f.get_as_text()
	f.close()
	return t


## 读文本，允许"文件不存在"（首次运行没有此文件是正常情况）→ 返回 ""，不打错误。
static func read_text_optional(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return read_text(path)


## 读 JSON（剥 BOM → 解析）。缺失/打不开/解析失败 → `push_error` 并返回 null。
## ⚠️ 需要"失败即回退默认值"的场景请用 `read_dict`，不要在这里吞错。
static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("ConfigStore: 文件不存在 %s" % path)
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("ConfigStore: 打开失败 %s（错误码 %d）" % [path, FileAccess.get_open_error()])
		return null
	var t := f.get_as_text()
	f.close()
	if not t.is_empty() and t.unicode_at(0) == BOM_CODE:
		t = t.substr(1)
	var json := JSON.new()
	if json.parse(t) != OK:
		push_error("ConfigStore: JSON 解析失败 %s（第 %d 行：%s）" % [
			path, json.get_error_line(), json.get_error_message()])
		return null
	return json.get_data()


## 读 JSON 且要求顶层为字典；缺失/坏文件/类型不符 → `{}`（调用点不必再各自判类型）。
static func read_dict(path: String) -> Dictionary:
	var d: Variant = read_json(path)
	return d if d is Dictionary else {}


## 读 JSON 且要求顶层为字典，**文件不存在时静默 `{}`**（不报错）。
## 用途：可选文件（如首次运行还没有的 cfg）与"对拍基准"（烘焙归档已移出项目，缺是预期的）。
## ⚠️ 文件存在但解析失败仍会 `push_error` —— 那是真问题，不该静默。
static func read_dict_optional(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	return read_dict(path)


## 读 JSON，**文件不存在时静默 null**；坏文件仍报错。
## 用途：需要区分"没有"与"有但坏"的探测场景（如 @tool 脚本按 path 导出属性探测）。
static func read_json_optional(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return read_json(path)


## 写文本。**内容与磁盘一致（含"仅差 BOM"）则不落盘**——避免无谓重写污染 git 工作区、丢格式。
## keep_bom=true 时：原文件带 BOM 就写回 BOM。
static func write_text(path: String, text: String, keep_bom: bool = true) -> bool:
	var old := ""
	if FileAccess.file_exists(path):
		var rf := FileAccess.open(path, FileAccess.READ)
		if rf != null:
			old = rf.get_as_text()
			rf.close()
	if old == text or (keep_bom and old == "\uFEFF" + text):
		return true   # 内容未变：不落盘
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("ConfigStore: 写入失败 %s（错误码 %d）" % [path, FileAccess.get_open_error()])
		return false
	if keep_bom and not old.is_empty() and old.unicode_at(0) == BOM_CODE:
		f.store_string("\uFEFF")
	f.store_string(text)
	f.close()
	return true


## 写 JSON（`JSON.stringify(..., indent)` 全量重写）。**文本级改写请用 `write_text`**，别用这个。
static func write_json(path: String, data: Variant, keep_bom: bool = true, indent: String = "\t") -> bool:
	return write_text(path, JSON.stringify(data, indent), keep_bom)
