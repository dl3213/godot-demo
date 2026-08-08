#!/usr/bin/env python3
"""
MUGEN .cmd 命令解析 - P4

用法:
    python tools/mugen_cmd.py <unpack.json>

CMD 语法（实测 Mai-KOFM.cmd）:
    [Remap]             按键映射（x/y/z/a/b/c/s）
    [Defaults]          默认参数
      command.time = 15
      command.buffer.time = 1
    [Command]           命令定义
      name = "Illusion dream"
      command = ~D, DF, F, x
    [Statedef -1]       常驻状态（AI 触发逻辑，仅摘要）

命令序列保留 MUGEN 原始语法（方向 F/D/B/U + 修饰 ~松开 >按住 /未按 $未按
+同帧 ,顺序 |或 &与 ( )分组 + 按键 x/y/z/a/b/c/s p/k 拳/腿 S/F/P/K）。

产物:
    {输出目录}/commands.json   # {name: {sequence, time, buffer_time}}

纯标准库。
"""
import json
import os
import re
import sys

_CMD_RE = re.compile(r"^\s*\[Command\]\s*$", re.I)
_NAME_RE = re.compile(r"^\s*name\s*=\s*\"?([^\"]+?)\"?\s*$", re.I)
_CMDSEQ_RE = re.compile(r"^\s*command\s*=\s*(.+)$", re.I)
_DEFAULTS_RE = re.compile(r"^\s*\[Defaults\]\s*$", re.I)
_KEYVAL_RE = re.compile(r"^\s*([\w.]+)\s*=\s*(.+?)\s*$")
_SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]")
_REMAP_RE = re.compile(r"^\s*\[Remap\]\s*$", re.I)


def _strip_comment(line: str) -> str:
    idx = line.find(";")
    return line[:idx] if idx >= 0 else line


def parse_cmd(path: str) -> dict:
    """解析 .cmd → {"defaults": {...}, "commands": {name: {...}}, "remap": {...}}"""
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()

    result = {"defaults": {}, "remap": {}, "commands": {}}
    section = None
    cur_name = None
    cur_seq = None

    def flush():
        nonlocal cur_name, cur_seq
        if cur_name is not None and cur_seq is not None:
            result["commands"][cur_name] = {
                "sequence": cur_seq,
                "time": result["defaults"].get("command.time"),
                "buffer_time": result["defaults"].get("command.buffer.time"),
            }
        cur_name = None
        cur_seq = None

    for raw in lines:
        s = _strip_comment(raw).strip()
        if not s:
            continue

        m = _SECTION_RE.match(s)
        if m:
            newsec = m.group(1).lower()
            if newsec == "command" and cur_name is not None:
                flush()
            section = newsec
            continue

        if section == "command":
            m = _NAME_RE.match(s)
            if m:
                flush()
                cur_name = m.group(1)
                continue
            m = _CMDSEQ_RE.match(s)
            if m and cur_name is not None:
                cur_seq = m.group(1).strip()
                continue
            continue

        if section in ("defaults", "remap"):
            m = _KEYVAL_RE.match(s)
            if m:
                result[section][m.group(1).lower()] = m.group(2)
            continue

    # 收尾最后一个命令
    flush()

    return result


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN .cmd 命令解析")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    with open(os.path.abspath(args.input), "r", encoding="utf-8") as f:
        manifest = json.load(f)
    cmd_path = manifest["files"].get("cmd", {}).get("path")
    out_dir = manifest["output_dir"]
    if not cmd_path or not os.path.isfile(cmd_path):
        print(f"[cmd] 错误: 找不到 CMD: {cmd_path}")
        return 1

    parsed = parse_cmd(cmd_path)
    out_path = os.path.join(out_dir, "commands.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(parsed, f, ensure_ascii=False, indent=1)

    print(f"[cmd] 命令 {len(parsed['commands'])} 个"
          f" / 默认 time={parsed['defaults'].get('command.time')}"
          f" / remap {len(parsed['remap'])} 项")
    print(f"[cmd] -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
