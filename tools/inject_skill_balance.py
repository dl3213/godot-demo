#!/usr/bin/env python3
"""技能平衡数据 + 指令序列注入（基于 pvfUtility WebApi 批量反编译）。

给 main/player/{角色}/{角色}_skills.json 注入：
- mp_cost / cooldown / level_info：来自 .skl [dungeon] 段（consume MP / cool time / level info）
- command_seq：解析 command 文本 → {"dirs": ["R","L","R"], "key": "Z"}
  （→↑↓← 映射 R/U/D/L；特殊指令——按住/动作中/被攻击中/跳跃状态/按住稍停——command_seq 置空）

用法: python tools/inject_skill_balance.py
"""
import json
import os
import re
import sys
import time

import requests

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

BASE = "http://localhost:27000/Api/PvfUtiltiy"
PROJ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAYER_DIR = os.path.join(PROJ, "main", "player")

CHARS = [
    ("swordman", "GhostKnight_male", "GhostKnight_male"),
    ("atswordman", "GhostKnight_female", "GhostKnight_female"),
    ("atgunner", "Gunner_female", "Gunner_female"),
]
BATCH = 60
TIMEOUT = 60

DIR_MAP = {"→": "R", "←": "L", "↑": "U", "↓": "D"}


def get_file_list(char_dir: str) -> list:
    r = requests.get(f"{BASE}/GetFileList",
                     params={"dirName": f"skill/{char_dir}", "returnType": 1}, timeout=TIMEOUT)
    r.raise_for_status()
    return [ln.strip() for ln in str(r.json()["Data"]).splitlines() if ln.strip()]


def get_file_contents(paths: list) -> dict:
    r = requests.post(f"{BASE}/GetFileContents",
                      json={"FileList": paths, "UseCompatibleDecompiler": False}, timeout=TIMEOUT)
    r.raise_for_status()
    return r.json()["Data"]["FileContentData"]


def parse_balance(text: str) -> dict:
    """从 #PVF_File 明文提取 [dungeon] 段的消耗/冷却/等级数据。"""
    out = {}
    in_dungeon = False
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        s = lines[i].strip()
        if s == "[dungeon]":
            in_dungeon = True
            i += 1
            continue
        if in_dungeon and s.startswith("[") and s.endswith("]") and not s.startswith("[/"):
            name = s[1:-1].strip()
            vals = []
            i += 1
            while i < len(lines):
                inner = lines[i].strip()
                if inner.startswith("["):
                    break
                if inner:
                    # 数值行可能带反引号字符串（如 `100`）或纯数字
                    vals.append(inner.strip("`").split("\t")[0])
                i += 1
            if name in ("consume MP", "cool time", "level info"):
                out[name] = vals
            continue
        if in_dungeon and s.startswith("["):
            in_dungeon = False
        i += 1
    return out


def parse_command(cmd: str):
    """解析 DNF 指令 → (dirs, key) 或 None。"""
    if not cmd:
        return None
    cmd = cmd.replace("操作指令", "").replace(":", "").replace("：", "").replace(" ", "")
    if any(k in cmd for k in ["动作中", "被攻击", "被背击", "跳跃状态", "按住稍停", "流心", "按住状态"]):
        return None
    m = re.match(r"^(.*?)[+＋]([A-Za-z]+)$", cmd)
    if not m:
        if re.fullmatch(r"(Z|X|Space|C)", cmd):
            return ([], cmd)
        return None
    seq, key = m.group(1), m.group(2)
    if not re.fullmatch(r"(Z|X|Space|C)", key):
        return None
    dirs = [DIR_MAP.get(ch) for ch in seq]
    if any(d is None for d in dirs):
        return None
    return (dirs, key)


def to_int(v):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return None


def main():
    for char_dir, player_dir, player_name in CHARS:
        json_path = os.path.join(PLAYER_DIR, player_dir, player_name + "_skills.json")
        sk = json.load(open(json_path, encoding="utf-8"))
        paths = get_file_list(char_dir)
        print(f"=== {player_name}: {len(paths)} 个 .skl ===")
        balance = {}
        for i in range(0, len(paths), BATCH):
            batch = paths[i:i + BATCH]
            try:
                contents = get_file_contents(batch)
            except Exception as e:
                print(f"  批次失败: {e}")
                continue
            for p in batch:
                text = contents.get(p)
                if not text:
                    continue
                b = parse_balance(text)
                if b:
                    balance[p] = b
            time.sleep(0.2)
        print(f"  提取平衡数据 {len(balance)} 个技能")

        # 注入
        mp_n = cd_n = cmd_n = 0
        for key, v in sk.items():
            b = balance.get(key)
            if b:
                mp = to_int(b.get("consume MP", [None])[0]) if b.get("consume MP") else None
                cd = to_int(b.get("cool time", [None])[0]) if b.get("cool time") else None
                if mp is not None:
                    v["mp_cost"] = mp
                    mp_n += 1
                if cd is not None:
                    v["cooldown"] = cd / 1000.0
                    cd_n += 1
                if "level info" in b:
                    v["level_info"] = [to_int(x) for x in b["level info"]]
            parsed = parse_command(v.get("command") or "")
            if parsed:
                v["command_seq"] = {"dirs": parsed[0], "key": parsed[1]}
                cmd_n += 1
            else:
                v["command_seq"] = None
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(sk, f, ensure_ascii=False, indent=1)
        print(f"  mp_cost {mp_n} / cooldown {cd_n} / command_seq {cmd_n} 注入完成")


if __name__ == "__main__":
    main()
