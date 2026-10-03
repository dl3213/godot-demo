@tool
class_name r
## 轻量工具函数（全项目静态调用）。**2026-10-03 瘦身**：删掉 `divide`（null 检查无意义、零调用）、
## `playAudio`（自建 AudioStreamPlayer，绕过 AudioManager 三通道 → 违背音频单一入口）、
## `title` 与未使用的两个日期格式常量。
## ⚠️ 类名 `r` 语义不明，理想是改名（如 `Util`）——涉及 20+ 调用点，待专门一次改名提交。

## 时间戳格式（`now()` / `format_datetime()` 用）。
const yyyy_MM_dd_HH_mm_ss = "%04d-%02d-%02d %02d:%02d:%02d"


## 窗口尺寸（屏幕适配布局用）。
static func windowSize() -> Vector2:
	return DisplayServer.window_get_size()


## 当前本地时间字符串（"yyyy-MM-dd HH:mm:ss"）。
static func now() -> String:
	return r.format_datetime(Time.get_datetime_dict_from_system())


## Time.get_datetime_dict_from_system() 的字典 → 可读时间戳。
static func format_datetime(dt_dict: Dictionary) -> String:
	return r.yyyy_MM_dd_HH_mm_ss % [
		dt_dict.year,
		dt_dict.month,
		dt_dict.day,
		dt_dict.hour,
		dt_dict.minute,
		dt_dict.second,
	]
