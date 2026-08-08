#!/usr/bin/env python3
"""
MUGEN 技能链解析 - 命令 → 技能触发映射

用法:
    python tools/mugen_skills.py <unpack.json>

解析 .cmd/.cns 中 [Statedef -1] 节的 [State] 块，提取:
    type = ChangeState + value = 目标状态 + trigger* = command = "技能名" 及条件
关联 commands.json 的命令序列，建立"操作 → 技能"触发链。

产物:
    {输出目录}/skills.json
    # {"character_id", "by_command": {命令名: [技能...]}, "skills": [...], "statistics": {...}}

纯标准库。
"""
import json
import os
import re
import sys

_SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]")
_STATE_INNER_RE = re.compile(r"^State\s+(-?\d+)\s*(?:,\s*(.*))?$", re.I)
_KEYVAL_RE = re.compile(r"^\s*([\w.]+)\s*=\s*(.+?)\s*$")
_CMD_RE = re.compile(r'command\s*=\s*"([^"]+)"', re.I)


def _strip_comment(line: str) -> str:
    idx = line.find(";")
    return line[:idx] if idx >= 0 else line


def parse_statedef_minus1(path: str) -> list:
    """解析文件的 [Statedef -1] 节 → [State] 块列表（支持多个 -1 节）。"""
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()

    blocks = []
    in_sd = False
    cur = None
    for raw in lines:
        s = _strip_comment(raw).strip()
        if not s:
            continue
        m = _SECTION_RE.match(s)
        if m:
            sec = m.group(1).strip()
            if sec.lower() == "statedef -1":
                in_sd = True
                continue
            if in_sd:
                sm = _STATE_INNER_RE.match(sec)
                if sm:
                    if cur:
                        blocks.append(cur)
                    cur = {"name": (sm.group(2) or "").strip(), "fields": []}
                    continue
                # 其他节：退出 Statedef -1
                if cur:
                    blocks.append(cur)
                in_sd = False
                cur = None
                continue
            continue
        if not in_sd:
            continue
        if cur is not None:
            kv = _KEYVAL_RE.match(s)
            if kv:
                cur["fields"].append((kv.group(1).lower(), kv.group(2).strip()))
    if cur:
        blocks.append(cur)
    return blocks


def _extract_command(field_text: str):
    """从 trigger 文本提取 command = "name"（第一个匹配）。"""
    m = _CMD_RE.search(field_text)
    return m.group(1) if m else None


def _split_conditions(text: str) -> list:
    """按 && 分割 trigger 条件，返回不含 command 的纯条件列表。"""
    conds = []
    for part in re.split(r"\s*&&\s*", text):
        p = part.strip()
        if not p or _CMD_RE.search(p):
            continue
        if p.lower().startswith("power"):
            conds.append(p)
        elif p.lower() in ("numproj = 0", "numproj=0") or p.lower().startswith("numproj"):
            conds.append(p)
        elif "statetype" in p.lower() or "state" in p.lower():
            conds.append(p)
        elif p.lower().startswith("ctrl"):
            conds.append(p)
        else:
            conds.append(p)
    return conds


def build_skills(unpack_path: str) -> dict:
    with open(unpack_path, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    out_dir = manifest["output_dir"]
    char_id = manifest["character_id"]

    # 文件清单：cmd + 所有 cns/st
    files_sec = manifest["files"]
    paths = []
    for key in ["cmd", "cns", "st", "st0", "st1", "st2", "st3", "st4",
                "st5", "st6", "st7", "st8", "st9"]:
        entry = files_sec.get(key)
        if entry and entry.get("exists") and entry["path"] not in paths:
            paths.append(entry["path"])

    # 命令序列表
    commands = {}
    cmd_path = os.path.join(out_dir, "commands.json")
    if os.path.isfile(cmd_path):
        with open(cmd_path, encoding="utf-8") as f:
            commands = json.load(f).get("commands", {})

    skills = []
    by_command = {}
    n_blocks = 0
    n_changestate = 0
    n_bound = 0
    for p in paths:
        for blk in parse_statedef_minus1(p):
            n_blocks += 1
            fields = dict(blk["fields"])
            btype = fields.get("type", "")
            if btype.lower() != "changestate":
                continue
            n_changestate += 1
            value = fields.get("value", "")
            # 提取所有 trigger 里的 command
            cmds = []
            conds = []
            for k, v in blk["fields"]:
                if k.startswith("trigger"):
                    c = _extract_command(v)
                    if c:
                        cmds.append(c)
                    conds.extend(_split_conditions(v))
            if not cmds:
                continue
            n_bound += 1
            for c in cmds:
                entry = {
                    "command": c,
                    "sequence": commands.get(c, {}).get("sequence", ""),
                    "time": commands.get(c, {}).get("time"),
                    "target_state": value,
                    "state_name": blk["name"],
                    "conditions": list(dict.fromkeys(conds)),
                }
                skills.append(entry)
                by_command.setdefault(c, []).append(entry)

    result = {
        "character_id": char_id,
        "by_command": by_command,
        "skills": skills,
        "statistics": {
            "statedef_minus1_blocks": n_blocks,
            "changestate_blocks": n_changestate,
            "bound_skills": len(skills),
            "unique_commands": len(by_command),
        },
    }
    out_path = os.path.join(out_dir, "skills.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=1)
    return result, out_path


def main() -> int:
    import argparse

    ap = argparse.ArgumentParser(description="MUGEN 技能链解析")
    ap.add_argument("input", help="unpack.json")
    args = ap.parse_args()

    result, out_path = build_skills(os.path.abspath(args.input))
    st = result["statistics"]
    print(f"[skills] {result['character_id']}: 块 {st['statedef_minus1_blocks']}"
          f" / ChangeState {st['changestate_blocks']}"
          f" / 技能 {st['bound_skills']} / 命令 {st['unique_commands']}")
    for cmd, entries in list(result["by_command"].items())[:5]:
        targets = [e["target_state"] for e in entries]
        print(f"  {cmd}: -> {targets}")
    print(f"[skills] -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
