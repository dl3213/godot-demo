#!/usr/bin/env python3
"""提取 DNF .chr 角色属性文件 → 明文缓存 + 结构化 JSON（3a + 3b）。

数据源:
- pvfUtility WebApi (localhost:27000) 的 GetFileContent
- .chr 反编译结果为 #PVF_File 明文文本（UTF-8，含中文）

产出（两个阶段，一次脚本全部完成）:
- 3a: tools/{name}_chr_full.txt 明文缓存（如 tools/atgunner_chr_full.txt）
  后续 rebuild_gunner_anims.py 等工具可直接复用此缓存
- 3b: assets/chr/{name}_chr.json 结构化 JSON（chr_parser.parse_pvf_tree +
  extract_chr_text 语义提取），顶层键:
  job / growtype_names / width / initial_value / growtypes /
  motions / skills / attack_info / weapon / body_image_path / tree
  其中 tree 为 parse_pvf_tree 完整原始树（全部数据可达，保真）。

用法: python tools/extract_chr.py
"""
import json
import os
import re
import sys

import requests

from chr_parser import parse_pvf_tree

BASE = "http://localhost:27000/Api/PvfUtiltiy"
TIMEOUT = 60

# 脚本自身目录（缓存输出到 tools/，与 rebuild_gunner_anims.py 的 CHR_DUMP 一致）
TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
# 项目根: tools/ 的上一级
PROJ = os.path.dirname(TOOLS_DIR)
# 3b 用: 结构化 JSON 输出目录
ASSET_OUT_DIR = os.path.join(PROJ, "assets", "chr")

# 三角色: PVF 内 .chr 路径 → 缓存文件名前缀
CHARS = [
    ("character/swordman/swordman.chr", "swordman"),      # 男鬼剑 GhostKnight_male
    ("character/swordman/atswordman.chr", "atswordman"),  # 女鬼剑 GhostKnight_female
    ("character/gunner/atgunner.chr", "atgunner"),        # 女神枪 Gunner_female
]


def fetch_chr(pvf_path: str) -> str:
    """GetFileContent: 反编译单个 .chr → #PVF_File 明文。

    r.encoding = "utf-8" 保证中文正确解码（不依赖服务端响应头）。
    resp.json()["Data"] 为真实字符串（真实换行 \n），非转义序列。
    失败时 raise 带清晰错误信息。
    """
    url = f"{BASE}/GetFileContent"
    params = {"filePath": pvf_path}
    try:
        r = requests.get(url, params=params, timeout=TIMEOUT)
    except requests.RequestException as e:
        raise RuntimeError(f"请求失败: {pvf_path} -> {e}") from e
    r.raise_for_status()
    try:
        data = r.json()["Data"]
    except (ValueError, KeyError, TypeError) as e:
        raise RuntimeError(f"响应解析失败: {pvf_path} (HTTP {r.status_code}) -> {e}") from e
    if not isinstance(data, str) or not data:
        raise RuntimeError(f"返回内容为空: {pvf_path} (Data={data!r})")
    return data


_GROWTYPE_RE = re.compile(r"^growtype (\d+)$")
_MOTION_RE = re.compile(r"^(.+?) motion$")
_INFO_RE = re.compile(r"^(.+?) info$")
_INT_RE = re.compile(r"-?\d+")
_WEAPON_SECTION_NAMES = {
    "weapon wav",
    "weapon hit info",
    "weapon skill info",
    "upgrade weapon attack power rate",
    "weapon durability decrease rate",
}

# 语义分组边界：遇到这些节名时，当前 growtype 块结束（开始新的顶层语义区）
_GROWTYPE_TERMINATORS = {"initial value", "job", "growtype name", "width"}


def _first_value(node: dict):
    """取节点 values 的第一个标量；values 为空时返回 None。"""
    return node["values"][0] if node["values"] else None


def _to_number(value):
    """字符串标量转数值：整数->int，小数->float，其他原样。"""
    if isinstance(value, (int, float)):
        return value
    if not isinstance(value, str):
        return value
    s = value.strip()
    try:
        if _INT_RE.fullmatch(s):
            return int(s)
        if re.fullmatch(r"-?\d+\.\d+", s):
            return float(s)
    except ValueError:
        pass
    return value


def _collect_to_list(items: list) -> dict:
    """同名节点合并为列表：{节名: [节点1, 节点2, ...]}。"""
    out = {}
    for node in items:
        out.setdefault(node["name"], []).append(node)
    return out


def _parse_attrs(nodes: list) -> dict:
    """属性节列表 -> {节名: 首标量数值}（如 {"HP MAX": 180.0, "move speed": 850.0}）。"""
    attrs = {}
    for node in nodes:
        v = _first_value(node)
        attrs[node["name"]] = _to_number(v) if v is not None else None
    return attrs


def extract_chr_text(text: str) -> dict:
    """语义提取 #PVF_File 明文 → 结构化字典。

    真实 .chr 明文是"hasEndTag 驱动的平铺节列表"（见 chr_parser），本函数按
    顶层顺序 + 节名状态机恢复语义分组。

    顶层键:
    - job: [job] 节第一个值（to_scalar 去反引号，如 "[swordman]"）
    - growtype_names: [growtype name] 节全部值（如 6 个转职名）
    - width: [width] 节值行列表（多列行原样保留字符串）
    - initial_value: [initial value] 之后的属性节 {节名: 数值}（到第一个 [skill] 止）
    - skills: 第一个顶层 [skill] 节的值（角色基础技能表，多列行原样保留）
    - growtypes: [{index, attributes, skill, module_damage_rate, awakening_name,
                   awakening: {"awakening 1": {attributes, skill, module_damage_rate}, ...}}]
    - motions: [xxx motion] 节 {节名: [节点 dict, ...]}（同名合并，values 已去反引号）
    - attack_info: 非 weapon 组的 info 节 {节名: [节点 dict, ...]}
    - weapon: weapon 组节 {节名: [节点 dict, ...]}（同名合并，如 6 个 weapon wav）
    - body_image_path: [body image path] 节第一个值
    - tree: parse_pvf_tree 完整原始树（保真，全部数据可达）
    """
    roots = parse_pvf_tree(text)

    result = {}
    names = [n["name"] for n in roots]

    def first_value_of(name):
        for n in roots:
            if n["name"] == name:
                return _first_value(n)
        return None

    def values_of(name):
        for n in roots:
            if n["name"] == name:
                return list(n["values"])
        return []

    result["job"] = first_value_of("job")
    result["growtype_names"] = values_of("growtype name")
    result["width"] = values_of("width")

    # ---- initial_value：从 [initial value] 之后顺序收集属性节，到第一个顶层 [skill] 止 ----
    result["initial_value"] = {}
    if "initial value" in names:
        iv_idx = names.index("initial value")
        collected = []
        for n in roots[iv_idx + 1:]:
            if n["name"] in ("skill",) or _GROWTYPE_RE.match(n["name"]):
                break
            collected.append(n)
        result["initial_value"] = _parse_attrs(collected)

    # ---- skills：第一个顶层 [skill]（基础技能表） ----
    base_skill = values_of("skill")
    result["skills"] = base_skill

    # ---- growtypes：顺序状态机 ----
    growtypes = []
    cur_gt = None
    cur_aw = None  # 当前 awakening 子块名（"awakening 1"/"awakening 2"）或 None

    def new_gt(index):
        return {
            "index": index,
            "attributes": {},
            "skill": [],
            "module_damage_rate": None,
            "awakening_name": [],
            "awakening": {},
        }

    def new_aw(name):
        return {
            "name": name,
            "attributes": {},
            "skill": [],
            "module_damage_rate": None,
        }

    for n in roots:
        m = _GROWTYPE_RE.match(n["name"])
        if m:
            cur_gt = new_gt(int(m.group(1)))
            cur_aw = None
            growtypes.append(cur_gt)
            continue
        if cur_gt is None:
            continue
        if _MOTION_RE.match(n["name"]) or _INFO_RE.match(n["name"]) \
                or n["name"] in _WEAPON_SECTION_NAMES or n["name"] == "body image path":
            break  # growtype 区结束，进入 motions/info/weapon 区

        if n["name"] == "awakening name":
            cur_aw = None
            cur_gt["awakening_name"] = list(n["values"])
        elif n["name"] in ("awakening 1", "awakening 2"):
            cur_aw = n["name"]
            cur_gt["awakening"].setdefault(cur_aw, new_aw(cur_aw))
        elif n["name"] == "awakening skill":
            target = cur_gt["awakening"].get(cur_aw) if cur_aw else None
            if target is not None:
                target["skill"].extend(n["values"])
        elif n["name"] == "skill":
            cur_gt["skill"].extend(n["values"])
        elif n["name"] == "module damage rate":
            if cur_aw and cur_aw in cur_gt["awakening"]:
                cur_gt["awakening"][cur_aw]["module_damage_rate"] = list(n["values"])
            else:
                cur_gt["module_damage_rate"] = list(n["values"])
        elif n["name"] == "awakening name":
            pass  # 已在上方处理
        else:
            # 属性节：归当前 awakening 子块（若在子块内）或 growtype 顶层
            if cur_aw and cur_aw in cur_gt["awakening"]:
                cur_gt["awakening"][cur_aw]["attributes"][n["name"]] = _to_number(_first_value(n))
            else:
                cur_gt["attributes"][n["name"]] = _to_number(_first_value(n))

    result["growtypes"] = growtypes

    # ---- motions / info / weapon：同名合并为列表 ----
    result["motions"] = _collect_to_list(
        [n for n in roots if _MOTION_RE.match(n["name"])]
    )
    result["attack_info"] = _collect_to_list(
        [n for n in roots if _INFO_RE.match(n["name"]) and not n["name"].startswith("weapon ")]
    )
    result["weapon"] = _collect_to_list(
        [n for n in roots if n["name"] in _WEAPON_SECTION_NAMES]
    )

    result["body_image_path"] = first_value_of("body image path")

    result["tree"] = roots
    return result


def main():
    os.makedirs(ASSET_OUT_DIR, exist_ok=True)
    total_ok = 0
    total_fail = 0

    for pvf_path, name in CHARS:
        print(f"=== {pvf_path} ===")
        try:
            text = fetch_chr(pvf_path)
        except RuntimeError as e:
            print(f"  跳过 {name}: {e}")
            total_fail += 1
            continue
        # CRLF(\r\n) 归一化为 \n（resp.json()["Data"] 已是真实换行，此处兜底清洗）
        text = text.replace("\r\n", "\n")

        out_path = os.path.join(TOOLS_DIR, f"{name}_chr_full.txt")
        with open(out_path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"  写入 {out_path}")

        char_count = len(text)
        line_count = len(text.splitlines())
        print(f"  字符数: {char_count}, 行数: {line_count}")

        # 3b: 语义提取 → 结构化 JSON
        try:
            extracted = extract_chr_text(text)
        except Exception as e:
            print(f"  跳过 {name}: 语义提取失败 -> {e}")
            total_fail += 1
            continue

        entry = {"source": pvf_path, "character": name, **extracted}
        json_path = os.path.join(ASSET_OUT_DIR, f"{name}_chr.json")
        with open(json_path, "w", encoding="utf-8") as f:
            json.dump(entry, f, ensure_ascii=False, indent=1)
        print(f"  写入 {json_path}")
        print(
            f"  growtypes: {len(extracted['growtypes'])}, "
            f"motions: {len(extracted['motions'])}, "
            f"skills: {len(extracted['skills'])}, "
            f"attack_info: {len(extracted['attack_info'])}, "
            f"weapon: {len(extracted['weapon'])}"
        )
        total_ok += 1

    print(f"\n完成: 成功 {total_ok}/{len(CHARS)}, 失败 {total_fail}")
    if total_fail:
        sys.exit(1)


if __name__ == "__main__":
    main()
