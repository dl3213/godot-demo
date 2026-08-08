#!/usr/bin/env python3
"""
MUGEN 人物包解包工具 - P0: .def 入口解析 + 版本探测 + 文件清单

用法:
    python tools/mugen_unpack.py <角色目录> [输出目录]

角色目录 = 含 .def 的 MUGEN 人物文件夹（或解压后的人物包）。
输出目录默认 = 项目根下 mugen_chars/{name}/。

产物:
    {输出目录}/unpack.json   # 主清单：info + files + 缺失/告警

纯标准库，无第三方依赖。
"""
import json
import os
import re
import sys

# ---------------------------------------------------------------------------
# .def 解析（INI 风格纯文本）
# ---------------------------------------------------------------------------

_SECTION_RE = re.compile(r"^\[([^\]]+)\]")
_KEYVAL_RE = re.compile(r"^([^=]+?)\s*=\s*(.*)$")


def strip_comment(line: str) -> str:
    """去掉 ; 注释（保留路径，Windows 路径无分号）。"""
    idx = line.find(";")
    if idx >= 0:
        line = line[:idx]
    return line.strip()


def _clean_value(raw: str) -> str:
    raw = raw.strip()
    if len(raw) >= 2 and raw[0] == raw[-1] == '"':
        raw = raw[1:-1]
    return raw.strip()


def parse_def(path: str) -> dict:
    """解析 .def → {节名: {键: 值}}。UTF-8 带 BOM 剥离，失败回退 latin-1。"""
    raw = None
    for enc in ("utf-8-sig", "latin-1"):
        try:
            with open(path, "r", encoding=enc) as f:
                raw = f.read()
            break
        except (UnicodeDecodeError, OSError):
            continue
    if raw is None:
        raise OSError(f"无法读取 .def: {path}")

    sections: dict = {}
    current: str = None
    for line in raw.splitlines():
        line = strip_comment(line)
        if not line:
            continue
        m = _SECTION_RE.match(line)
        if m:
            current = m.group(1).strip()
            sections.setdefault(current, {})
            continue
        if current is None:
            continue  # 节外的散行忽略
        kv = _KEYVAL_RE.match(line)
        if kv:
            key = kv.group(1).strip()
            val = _clean_value(kv.group(2))
            sections[current][key] = val
    return sections


def detect_engine(info: dict) -> dict:
    """从 [Info] mugenversion 探测引擎/格式版本。"""
    mv = info.get("mugenversion", "").strip()
    if not mv:
        return {"mugenversion": "", "engine": "unknown"}
    mv_clean = mv.replace(" ", "")
    if mv_clean in ("1.0", "1.1"):
        return {"mugenversion": mv, "engine": f"MUGEN {mv_clean}"}
    if "," in mv:
        return {"mugenversion": mv, "engine": "MUGEN 2001"}
    return {"mugenversion": mv, "engine": "unknown"}


def _parse_int_list(raw: str) -> list:
    return [int(x) for x in re.split(r"[,\s]+", raw.strip()) if x]


# ---------------------------------------------------------------------------
# [Files] 节 → 文件清单 + 存在性
# ---------------------------------------------------------------------------

# 兼容键：sprite=（2001）vs sff=（1.0+）；anim=（2001）vs air=（1.0+）
_FILES_KEYS = [
    "sprite", "sff", "anim", "air", "sound", "snd", "cmd", "cns",
    "st", "st0", "st1", "st2", "st3", "st4", "st5", "st6", "st7", "st8", "st9",
    "stcommon", "common1", "common2",
]
_PAL_KEYS = [f"pal{i}" for i in range(1, 13)]
_ENGINE_FILES = {"stcommon", "common1", "common2"}  # 引擎文件，缺失仅告警


def collect_files(files: dict, base_dir: str) -> dict:
    """解析 [Files] → 标准化文件清单（路径归一化 + 存在性检查）。"""
    result: dict = {}
    missing = []
    warnings = []

    def resolve(name: str) -> str:
        p = name.replace("\\", "/")
        return os.path.normpath(os.path.join(base_dir, p))

    for key in _FILES_KEYS:
        val = files.get(key)
        if not val:
            continue
        full = resolve(val)
        exists = os.path.isfile(full)
        result[key] = {"path": full, "exists": exists, "name": val}
        if not exists:
            if key in _ENGINE_FILES:
                warnings.append(f"{key} = {val} 未找到（引擎公共文件，角色包通常不含）")
            else:
                missing.append(f"{key} = {val}")

    for key in _PAL_KEYS:
        val = files.get(key)
        if not val:
            continue
        full = resolve(val)
        exists = os.path.isfile(full)
        result[key] = {"path": full, "exists": exists, "name": val}
        if not exists:
            missing.append(f"{key} = {val}")

    return {"files": result, "missing": missing, "warnings": warnings}


# ---------------------------------------------------------------------------
# 主流程
# ---------------------------------------------------------------------------

def find_def(char_dir: str) -> str:
    """定位入口 .def：优先与目录同名，否则取唯一 .def，再兜底第一个。"""
    if not os.path.isdir(char_dir):
        raise OSError(f"角色目录不存在: {char_dir}")
    base = os.path.basename(char_dir.rstrip("/\\"))
    candidates = [f for f in os.listdir(char_dir) if f.lower().endswith(".def")]
    if not candidates:
        raise OSError(f"{char_dir} 下无 .def 文件")
    for c in candidates:
        if os.path.splitext(c)[0].lower() == base.lower():
            return os.path.join(char_dir, c)
    if len(candidates) == 1:
        return os.path.join(char_dir, candidates[0])
    # 多 .def：取含 [Files] 且引用 sprite/sff 的角色 def（区别于 stage def）
    for c in candidates:
        try:
            sec = parse_def(os.path.join(char_dir, c))
            fs = sec.get("Files", {})
            if "sprite" in fs or "sff" in fs:
                return os.path.join(char_dir, c)
        except OSError:
            continue
    return os.path.join(char_dir, candidates[0])


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    char_dir = os.path.abspath(sys.argv[1])

    def_path = find_def(char_dir)
    print(f"[unpack] 入口 .def: {def_path}")
    sections = parse_def(def_path)

    info = sections.get("Info", {})
    files_sec = sections.get("Files", {})
    engine = detect_engine(info)
    pal_defaults = _parse_int_list(info.get("pal.defaults", ""))

    collected = collect_files(files_sec, os.path.dirname(def_path))

    name = info.get("name", os.path.splitext(os.path.basename(def_path))[0])
    displayname = info.get("displayname", name)

    # 默认调色板：pal.defaults[0] → palN 键 → .act 文件
    default_pal = None
    if pal_defaults:
        pal_key = f"pal{pal_defaults[0]}"
        pal_entry = collected["files"].get(pal_key)
        if pal_entry and pal_entry["exists"]:
            default_pal = pal_entry["path"]

    # 输出目录：mugen_chars/{name}/
    out_dir = None
    if len(sys.argv) >= 3:
        out_dir = os.path.abspath(sys.argv[2])
    else:
        proj_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
        out_dir = os.path.join(proj_root, "mugen_chars", name)
    os.makedirs(out_dir, exist_ok=True)

    manifest = {
        "character_id": name,
        "displayname": displayname,
        "def_path": def_path,
        "output_dir": out_dir,
        "info": {
            "name": info.get("name", ""),
            "displayname": displayname,
            "versiondate": info.get("versiondate", ""),
            "author": info.get("author", ""),
            "mugenversion": engine["mugenversion"],
            "engine": engine["engine"],
            "pal_defaults": pal_defaults,
            "localcoord": info.get("localcoord", "320,240"),
        },
        "default_palette": default_pal,
        **collected,
    }

    out_path = os.path.join(out_dir, "unpack.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    print(f"[unpack] 引擎: {engine['engine']} | 调色板默认: {default_pal or '(无)'}")
    print(f"[unpack] 缺失: {collected['missing'] if collected['missing'] else '无'}")
    for w in collected["warnings"]:
        print(f"[unpack] 告警: {w}")
    print(f"[unpack] 清单 -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
