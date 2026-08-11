#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
merge_equip_json.py — 将三角色 equip/ 下的散装 JSON 合并为各角色 equipment.json

背景：
  做背包系统前先将装备配置合并为单一数据源。原结构每角色 10~11 个 JSON
  （belt/cap/coat/face/hair/neck/pants/shoes/skin/weapon + 男鬼 growtype），
  运行时需 10+ 次文件 IO 且无缓存。合并后外层按部位分组，一次读入内存字典。

输出结构（每角色一份）：
  main/player/{角色}/equipment.json
  {
    "belt":   { "sm_belt0000": {...}, ... },
    "cap":    { ... },
    ...
    "weapon": { "kat_27748": {...}, ... },
    "growtype": { "jianshen": {...} }      # 仅男鬼剑存在
  }

用法：
  python tools/merge_equip_json.py
"""
import io
import json
import os

BASE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "main", "player")
ROLES = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]


def merge_role(role: str) -> tuple[int, int]:
    """合并单个角色 equip/*.json → equipment.json。返回 (原条目数, 合并后条目数)。"""
    equip_dir = os.path.join(BASE_DIR, role, "equip")
    merged: dict = {}
    src_count = 0

    for fn in sorted(os.listdir(equip_dir)):
        if not fn.endswith(".json"):
            continue
        part = fn[: -len(".json")]
        with io.open(os.path.join(equip_dir, fn), encoding="utf-8-sig") as fh:
            data = json.load(fh)
        if not isinstance(data, dict):
            raise ValueError(f"{role}/{fn} 顶层不是字典: {type(data).__name__}")
        merged[part] = data
        src_count += len(data)

    out_path = os.path.join(BASE_DIR, role, "equipment.json")
    with io.open(out_path, "w", encoding="utf-8") as fh:
        json.dump(merged, fh, ensure_ascii=False, indent=2, sort_keys=True)
        fh.write("\n")

    merged_count = sum(len(v) for v in merged.values())
    print(f"[{role}] {src_count} 条 -> {out_path} ({merged_count} 条, {len(merged)} 个部位)")
    return src_count, merged_count


def main() -> None:
    total_ok = True
    for role in ROLES:
        src, merged = merge_role(role)
        if src != merged:
            total_ok = False
            print(f"  !! 条目数不一致: 原 {src} vs 合并 {merged}")
    print("全部完成" if total_ok else "存在不一致，请检查!")


if __name__ == "__main__":
    main()
