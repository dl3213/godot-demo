#!/usr/bin/env python3
"""解析 DNF 二进制 .ptl 粒子文件，输出完整参数（段名 + 值）。

格式参考 NeroBlackstone/dfo-npk-extractor-bun：
- ScriptFile: [B0 D0 魔数][每 5 字节一个 token: type(1B) + value(int32LE)]
- type 5/6/7/8/10 = stringtable.bin 字符串索引；2/3 = 整数；4 = float
- 段结构: [名称] 值... [/名称]

用法: python tools/parse_ptl.py <file.ptl>
"""
import struct
import sys

STR_TABLE = r"C:/Workspace/game/86幻境/86幻境客户端/Script_extracted/stringtable.bin"


def load_string_table(path: str) -> list:
    """stringtable.bin: count + offsets[count+1] + 字符串（GBK）"""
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
        # 若首尾有空格则转小写（与参考实现一致）
        table.append(s)
    return table


def parse_ptl(data: bytes, table: list) -> list:
    if len(data) < 2 or data[:2] != b"\xb0\xd0":
        print("!! 不是 ScriptFile（魔数 B0 D0）", file=sys.stderr)
        return []
    tokens = []
    pos = 2
    while pos + 5 <= len(data):
        t = data[pos]
        v = struct.unpack_from("<i", data, pos + 1)[0]
        if t in (5, 6, 7, 8, 10):
            s = table[v] if 0 <= v < len(table) else "?"
            tokens.append((t, v, s))
        elif t == 4:
            f = struct.unpack_from("<f", data, pos + 1)[0]
            tokens.append((t, f, None))
        else:
            tokens.append((t, v, None))
        pos += 5
    # 组装段结构：`[name]` 开段，`[/name]` 闭段；段内字符串 = 字段名，后续非字符串 token = 字段值
    root = []
    stack = []  # [(name, node_dict)]
    i = 0
    while i < len(tokens):
        t, v, s = tokens[i]
        if t in (5, 6, 7) and s:
            if s.startswith("[/"):
                name = s[2:-1]
                if stack and stack[-1][0] == name:
                    stack.pop()
                i += 1
                continue
            name = s.replace("[", "").replace("]", "").replace(" ", "_")
            node = {"name": name, "values": [], "children": []}
            if stack:
                stack[-1][1]["children"].append(node)
            else:
                root.append(node)
            if s.startswith("["):  # [段名] → 压栈；普通字段名不进栈
                stack.append((name, node))
            i += 1
            # 收集值直到下一个字符串 token
            while i < len(tokens) and tokens[i][0] not in (5, 6, 7):
                tv = tokens[i]
                if tv[0] in (2, 3):
                    node["values"].append(tv[1])
                elif tv[0] == 4:
                    node["values"].append(round(tv[1], 4))
                elif tv[0] == 10:
                    node["values"].append(tv[2])
                i += 1
            continue
        i += 1
    return root


if __name__ == "__main__":
    # 控制台可能为 GBK，强制 UTF-8 输出（stringtable 含替换字符）
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    if len(sys.argv) < 2:
        print("用法: python tools/parse_ptl.py <file.ptl>"); sys.exit(1)
    table = load_string_table(STR_TABLE)
    print(f"stringtable: {len(table)} 条")
    data = open(sys.argv[1], "rb").read()
    nodes = parse_ptl(data, table)
    import json
    print(json.dumps(nodes, ensure_ascii=False, indent=1))
