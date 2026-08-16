#!/usr/bin/env python3
"""技能转职归属注入：.skl [growtype maximum level] → _skills.json 的 growtype 字段。

growtype maximum level = [g0..g5]（6 转职槽，0=基础职业）。
归属规则：值>0 的槽索引 = 该转职可学（基础职业 g0 与转职 g1-g4 都可能）。
注入: growtype_max_level（原始数组）+ growtype（归属槽索引列表，值>0 的索引）。

用法: python tools/inject_growtype.py
"""
import json
import os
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


def parse_growtype(text: str):
    """从 #PVF_File 明文提取 [growtype maximum level] 数组。"""
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        s = lines[i].strip()
        if s == "[growtype maximum level]":
            vals = []
            i += 1
            while i < len(lines):
                inner = lines[i].strip()
                if inner.startswith("["):
                    break
                if inner:
                    # 值行格式: \t0\t50\t0\t0\t0\t0（tab 分隔多值）
                    for x in inner.split("\t"):
                        x = x.strip().strip("`")
                        if x:
                            try:
                                vals.append(int(float(x)))
                            except ValueError:
                                pass
                i += 1
            return vals
        i += 1
    return None


def main():
    for char_dir, player_dir, player_name in CHARS:
        json_path = os.path.join(PLAYER_DIR, player_dir, player_name + "_skills.json")
        sk = json.load(open(json_path, encoding="utf-8"))
        paths = get_file_list(char_dir)
        print(f"=== {player_name}: {len(paths)} 个 .skl ===")
        growtype_map = {}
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
                gt = parse_growtype(text)
                if gt:
                    growtype_map[p] = gt
            time.sleep(0.2)
        print(f"  提取转职数据 {len(growtype_map)} 个技能")

        n = 0
        stats = {}
        for key, v in sk.items():
            gt = growtype_map.get(key)
            if gt is None:
                continue
            v["growtype_max_level"] = gt
            idx = [i for i, x in enumerate(gt) if x > 0]
            v["growtype"] = idx
            n += 1
            for i in idx:
                stats[i] = stats.get(i, 0) + 1
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(sk, f, ensure_ascii=False, indent=1)
        print(f"  注入 {n} 个 | 转职槽分布（0=基础）: {dict(sorted(stats.items()))}")


if __name__ == "__main__":
    main()
