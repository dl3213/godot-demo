#!/usr/bin/env python3
"""PVF 二进制配置扫描器：把 ScriptFile（.skl/.atk/.equ/.ptl/.als/.lst/.act/.nut/.chr）的
token 流用 stringtable.bin 还原字符串，在字符串层搜索关键词（ripgrep 对二进制无效）。

用法: python tools/search_pvf.py <目录> [关键词1 关键词2 ...]
"""
import os
import struct
import sys

STR_TABLE = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/stringtable.bin"
SCRIPT_EXTS = {".skl", ".atk", ".equ", ".ptl", ".als", ".lst", ".act", ".nut", ".chr", ".stk", ".lay"}

KEYWORDS = ["spread", "scatter", "accuracy", "bullet", "shot", "pierce", "penetr",
            "散步", "散射", "弹道", "命中", "spread_", "angle", "random_angle"]


def load_string_table(path: str) -> list:
    data = open(path, "rb").read()
    count = struct.unpack_from("<i", data, 0)[0]
    table = []
    for i in range(count):
        start = struct.unpack_from("<i", data, 4 + i * 4)[0]
        end = struct.unpack_from("<i", data, 4 + (i + 1) * 4)[0]
        length = end - start
        if length <= 0:
            table.append("")
            continue
        raw = data[start + 4:start + 4 + length]
        try:
            s = raw.decode("gbk").strip()
        except UnicodeDecodeError:
            s = raw.decode("gbk", errors="replace").strip()
        table.append(s)
    return table


def extract_strings(data: bytes, table: list) -> list:
    """解析 token 流，返回所有字符串 token（按出现顺序）"""
    if len(data) < 2 or data[:2] != b"\xb0\xd0":
        return []
    out = []
    pos = 2
    while pos + 5 <= len(data):
        t = data[pos]
        v = struct.unpack_from("<i", data, pos + 1)[0]
        if t in (5, 6, 7, 8, 10):
            s = table[v] if 0 <= v < len(table) else ""
            if s:
                out.append(s)
        pos += 5
    return out


def scan(root: str, table: list, keywords: list, limit: int = 40) -> int:
    hits = 0
    total = 0
    for dirpath, _dirs, files in os.walk(root):
        for fn in files:
            ext = os.path.splitext(fn)[1].lower()
            if ext not in SCRIPT_EXTS:
                continue
            path = os.path.join(dirpath, fn)
            try:
                data = open(path, "rb").read()
            except OSError:
                continue
            total += 1
            strings = extract_strings(data, table)
            if not strings:
                continue
            matched = []
            for s in strings:
                low = s.lower()
                for kw in keywords:
                    if kw in low:
                        matched.append(s)
                        break
            if matched:
                hits += 1
                if hits <= limit:
                    print(f"\n### {os.path.relpath(path, root)}")
                    for s in matched[:8]:
                        print(f"    {s[:120]}")
    print(f"\n扫描 {total} 个 ScriptFile，命中 {hits} 个文件")
    return hits


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if len(sys.argv) < 2:
        print("用法: python tools/search_pvf.py <目录> [关键词...]"); sys.exit(1)
    root = sys.argv[1]
    keywords = sys.argv[2:] if len(sys.argv) > 2 else KEYWORDS
    table = load_string_table(STR_TABLE)
    print(f"stringtable: {len(table)} 条，关键词: {keywords}")
    scan(root, table, [k.lower() for k in keywords])
