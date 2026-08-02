#!/usr/bin/env python3
"""批量反编译 PVF .skl 技能定义 → 三角色完整技能 JSON。

数据源:
- pvfUtility WebApi (localhost:27000) 的 GetFileList + GetFileContents
- .skl 反编译结果为 #PVF_File 明文文本，本脚本解析为结构化字段

产出:
- assets/skills/{swordman,atswordman,atgunner}_skills.json
  键: {目录}/{文件名}.skl（目录= skill/ 下的角色目录）
  值: {name, name2, type, skill_class, explain, basic_explain,
       purchase_cost, required_level, maximum_level,
       icon_img, icon_index, command, feature_skill_index}

用法: python tools/extract_skl_skills.py
"""
import json
import os
import sys
import time

import requests

BASE = "http://localhost:27000/Api/PvfUtiltiy"
PROJ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(PROJ, "assets", "skills")

# 三角色: PVF 目录 → 输出文件名
CHARS = [
    ("swordman", "swordman"),      # 男鬼剑 GhostKnight_male
    ("atswordman", "atswordman"),  # 女鬼剑 GhostKnight_female
    ("atgunner", "atgunner"),      # 女神枪 Gunner_female
]

BATCH = 60  # GetFileContents 每批文件数
TIMEOUT = 60


def get_file_list(char_dir: str) -> list:
    """GetFileList: 返回 skill/{dir}/ 下全部 .skl 路径（含子目录）。"""
    url = f"{BASE}/GetFileList"
    params = {"dirName": f"skill/{char_dir}", "returnType": 1}
    r = requests.get(url, params=params, timeout=TIMEOUT)
    r.raise_for_status()
    data = r.json()["Data"]
    lines = [ln.strip() for ln in str(data).splitlines() if ln.strip()]
    return lines


def get_file_contents(paths: list) -> dict:
    """GetFileContents: 批量反编译，返回 {path: #PVF_File 文本}。"""
    body = {"FileList": paths, "UseCompatibleDecompiler": False}
    r = requests.post(f"{BASE}/GetFileContents", json=body, timeout=TIMEOUT)
    r.raise_for_status()
    return r.json()["Data"]["FileContentData"]


def parse_pvf_text(text: str) -> dict:
    """解析 #PVF_File 文本 → 扁平字段 dict。

    格式:
        [section]
        \t`string`\t24        (字符串值，反引号包裹，可能带 tab 后缀)
        \t20                  (数字值)
        [/section]            (可选的结束标记)

    返回字段:
        name/name2/explain/basic explain/type/skill class/purchase cost/
        required level/maximum level/icon/command/feature skill index 等
    """
    result = {}
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i].rstrip("\r")
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]") and not stripped.startswith("[/"):
            section = stripped[1:-1].strip()
            values = []
            i += 1
            while i < len(lines):
                inner = lines[i].rstrip("\r")
                inner_s = inner.strip()
                if inner_s.startswith("[") and inner_s.endswith("]"):
                    break  # 下一个 section / 结束标记
                if inner_s:
                    values.append(inner_s)
                i += 1
            result[section] = values
        else:
            i += 1
    return result


def parse_icon(field) -> dict:
    """解析 [icon] 字段: 每行 `路径.img`\t索引 → 取首行。"""
    if not field:
        return {"icon_img": None, "icon_index": None}
    first = field[0]
    parts = first.split("\t")
    img = parts[0].strip().strip("`")
    idx = None
    if len(parts) > 1:
        try:
            idx = int(parts[1].strip())
        except ValueError:
            idx = None
    return {"icon_img": img, "icon_index": idx}


def skill_to_entry(path: str, parsed: dict) -> dict:
    """#PVF_File 解析结果 → 技能条目。"""
    def first(key):
        v = parsed.get(key)
        return v[0] if v else None

    def first_str(key):
        v = first(key)
        if v is None:
            return None
        return v.strip("`")

    icon = parse_icon(parsed.get("icon"))

    return {
        "name": first_str("name"),
        "name2": first_str("name2"),
        "type": first_str("type"),
        "skill_class": _to_int(first("skill class")),
        "explain": first_str("explain"),
        "basic_explain": first_str("basic explain"),
        "purchase_cost": _to_int(first("purchase cost")),
        "required_level": _to_int(first("required level")),
        "maximum_level": _to_int(first("maximum level")),
        "icon_img": icon["icon_img"],
        "icon_index": icon["icon_index"],
        "command": first_str("command key explain") or (first("command") if first("command") and not first("command").startswith("{") else None),
        "feature_skill_index": _to_int(first("feature skill index")),
    }


def _to_int(v):
    try:
        return int(v)
    except (TypeError, ValueError):
        return None


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    total_ok = 0
    total_fail = 0

    for char_dir, out_name in CHARS:
        print(f"=== {char_dir} ===")
        paths = get_file_list(char_dir)
        print(f"  清单: {len(paths)} 个文件")

        entries = {}
        failed = []
        for i in range(0, len(paths), BATCH):
            batch = paths[i:i + BATCH]
            contents = get_file_contents(batch)
            for p in batch:
                text = contents.get(p)
                if not text:
                    failed.append(p)
                    continue
                parsed = parse_pvf_text(text)
                entries[p] = skill_to_entry(p, parsed)
            print(f"  批次 {i // BATCH + 1}/{(len(paths) + BATCH - 1) // BATCH}: {len(contents)} 返回")
            time.sleep(0.3)

        out_path = os.path.join(OUT_DIR, f"{out_name}_skills.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(entries, f, ensure_ascii=False, indent=1)
        print(f"  写入 {out_path}: {len(entries)} 条")
        if failed:
            print(f"  ⚠️ 失败 {len(failed)}: {failed[:10]}")
        total_ok += len(entries)
        total_fail += len(failed)

    print(f"\n完成: 成功 {total_ok}, 失败 {total_fail}")


if __name__ == "__main__":
    main()
