#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""dnf_tools.py — DNF 素材工具链单一入口（tools/dnf/ 20 个 Python 脚本机械合并）。

运行方式:
    python tools/dnf/dnf_tools.py <子命令> [参数...]

子命令分组总览（平铺一级，完整列表见 --help）:
  【提取类】从 DNF 客户端 / PVF 提取数据为项目资产
    chr-parser            #PVF_File 明文解析器冒烟自检（原 chr_parser.py，共享解析器）
    extract-chr           三角色 .chr → 明文缓存 + chr_attributes JSON（原 extract_chr.py）
    import-chr-attributes  显式客户端PVF直读原生属性/转职觉醒，迁出工程运动参数
    import-male-basic-assets  男鬼基础身体原始帧/DELAY/IMAGE POS，默认不写武器盒
    import-male-basic-presentation  男鬼基础主动ANI/ALS/对象表现与声音；不接被动数值
    import-npc-interactions  86城镇NPC普通台词/头像与接近、招呼、告别音频映射
    skl-skills            PVF .skl 批量反编译 → {职业}_skills.json（原 extract_skl_skills.py）
    bullet-boxes          子弹 .ani ATTACK_BOX → bullet_boxes.json（原 extract_bullet_boxes.py）
    char-attack-boxes                      角色 .ani ATTACK_BOX → {角色}_weapon_attack_boxes.json
    item-icons-extract    NPK 装备图标 PNG + icon_map.json（原 extract_item_icons.py [icon_map.txt]）
  【构建类】装备库合并 / 图集打包 / UI 底图组装 / 动画·配置构建
    equip-merge           equip/ 散件 JSON → equipment.json 合并（原 merge_equip_json.py）
    item-icons-pack       图标图集打包 + equipment.json 注入（原 pack_item_icons.py）
    inventory-window      装备栏底图组装 itemwindow.png（原 build_inventory_window.py）
    dnf-windows           DNF 四窗口复刻组装 dnf_*.png（原 build_dnf_windows.py）
    parse-ani             二进制 .ani 解析 CLI（原 parse_ani.py <file.ani>，共享模块）
    gunner-anims          女枪 anim_clips 构建（原 build_gunner_anims.py）
    gunner-anims-rebuild  按 atgunner.chr 重建女枪 anim_clips（原 rebuild_gunner_anims.py）
    anim-delays           三角色 anim_clips 补 delay 数组（原 add_anim_delays.py）
    gunner-config         Gunner_female.json + 装备配置构建（原 build_gunner_config.py）
    resolve-links         IMG coords LINK 结构解析（原 resolve_links.py <coords.json> <输出.json>）
    parse-ptl             .ptl 粒子配置解析 CLI（原 parse_ptl.py <file.ptl>）
    map-skill-sounds      （DEPRECATED，产物已随 AudioManager 删除，脚本保留）（原 map_skill_sounds.py）
  【注入类】{职业}_skills.json 字段注入（原 inject_skills.py 三合一）
    inject-growtype       .skl growtype → 转职归属字段（growtype/growtype_max_level）
    inject-balance        .skl dungeon 段 → mp_cost/cooldown/level_info + command_seq 指令序列
    inject-sound-ids      audio.xml EFFECT ID → sound_id 权威音效字段
  【调查类】只读调查/校验，不修改任何文件（原 inspect.py 五合一）
    pvf-search            ScriptFile 字符串层关键词搜索（pvf-search <目录> [关键词...]）
    audio-xml             audio.xml EFFECT 表概览 + 内置关键词命中
    skills-survey         三角色技能系统可行性统计（指令+动画+特效）
    sounds-verify         _skills.json sound ↔ audio.xml EFFECT 权威 ID 交叉校验
    sounds-diag           男鬼未命中 sound 的 audio.xml 模糊匹配诊断
  【NPK 类】NPK/IMG 解包与 UI 部件导出（原 npk.py 三合一）
    npk-full              NPKS 清单整包解码 → 全部 IMG 逐帧导出 PNG（dnf-ui-frames/）
    npk-inventory         inventory 系 IMG 清单导出
    npk-parts             img_to_png 导出缓存帧号表 → assets/ui/dnf_parts/<语义名>.png + 九宫格合成

外部依赖:
  - pvfUtility HTTP 服务 http://localhost:27000（需先手动启动）:
    extract-chr / skl-skills / inject-growtype / inject-balance
  - cpp-learing Node 工具（npk_decoder.js / img_to_png.js）:
    item-icons-extract / npk-full / npk-inventory
  - Pillow: item-icons-pack / inventory-window / dnf-windows / npk-parts
  - requests: extract-chr / skl-skills / inject-growtype / inject-balance

结构约定（机械合并规格）:
  - 每个原脚本内容包进独立 Tool 类：模块级常量→类属性、函数→@staticmethod、
    原 main()/__main__ 块→run(argv)（argv 为子命令后参数列表），函数体逐行保留；
    原 import 关系消失，改为类间引用（如 ExtractChrTool 调 ChrParserTool.parse_pvf_tree、
    AnimDelaysTool/GunnerAnimsTool/GunnerAnimsRebuildTool/GunnerConfigTool 调
    ParseAniTool.parse_ani、GunnerConfigTool 调 GunnerAnimsTool.STATE_MAP/LOOP_ANIMS）
  - 多脚本重复定义的公共常量提升至下方 PUBLIC CONSTANTS 区（数值/形态不同者不强并）
  - 唯一逻辑改动点: extract-chr 的项目根推导适配（见 ExtractChrTool docstring）
  - sys.stdout.reconfigure(utf-8) 统一收敛到 main() 开头执行一次
"""

import argparse
import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import time
from pathlib import Path

import requests

from PIL import Image, ImageDraw, ImageFont

# ============================================================================
# PUBLIC CONSTANTS（多脚本重复定义的公共常量去重提升区）
# ============================================================================

# 项目根（原 inject_skills.py / inspect.py / npk.py 均以
# os.path.dirname ×3(abspath(__file__)) 自 tools/dnf/ 上推三级求得，合并后统一于此计算）
PROJ_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# 运行时玩家角色目录（原 inject_skills.py / inspect.py 同表达式定义；pack_item_icons.py
# 的 PLAYER_ROOT 字面量与之等价）
PLAYER_DIR = os.path.join(PROJ_ROOT, "main", "player")

# pvfUtility WebApi 基地址（原 extract_chr.py / extract_skl_skills.py / inject_skills.py
# 的 BASE，三处重复；需先手动启动 localhost:27000 服务）
PVF_BASE_URL = "http://localhost:27000/Api/PvfUtiltiy"

# DNF 客户端根目录（唯一数据源）。2026-11 起从 86幻境 切到 神迹新生；
# 旧 86 版权已作废，不再作为数据源。可用环境变量 DNF_CLIENT_ROOT 覆盖。
CLIENT_ROOT = Path(os.environ.get(
    'DNF_CLIENT_ROOT',
    'C:/Workspace/game/神迹新生/客户端20260316/DNF',
))

# DNF 客户端 audio.xml（原 inject_skills.py / inspect.py 的 AUDIO_XML）
AUDIO_XML_PATH = str(CLIENT_ROOT / 'audio.xml')

# Script_extracted/stringtable.bin（原 inspect.py / parse_ptl.py 的 STR_TABLE）
STRING_TABLE_BIN = str(CLIENT_ROOT / 'Script_extracted' / 'stringtable.bin')

# DNF 客户端 ImagePacks2 目录（原 extract_item_icons.py / npk.py 的 NPK_DIR，字面量一致）
IMAGE_PACKS2_DIR = str(CLIENT_ROOT / 'ImagePacks2')

# DNF 指令方向映射（原 inject_skills.py / inspect.py 的 DIR_MAP）
DIR_MAP = {"→": "R", "←": "L", "↑": "U", "↓": "D"}

# 三角色目录名清单（原 inspect.py / pack_item_icons.py 的 CHARS，列表完全一致）
THREE_CHARACTERS = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]


# ============================================================================
# chr_parser.py → ChrParserTool（共享解析器，被 extract-chr 引用）
# ============================================================================

class ChrParserTool:
    """chr_parser.py — DNF #PVF_File 明文解析器（纯标准库，无第三方依赖）。

    原用法:
        python tools/dnf/chr_parser.py           # 冒烟自检：解析内嵌样例并打印节点
        from chr_parser import parse_pvf_tree

        nodes = parse_pvf_tree(text)         # text 为 #PVF_File 格式明文，返回顶层节列表

    数据结构契约（parse_pvf_tree(text: str) -> list[dict]，每个节点为一个 dict）:
        {"name": str, "inline": str, "values": list, "children": list}
        - name:     节名（去掉方括号后的文本，如 "job" / "HP MAX" / "growtype 1"）
        - inline:   节行 `[name] 尾随文本` 中的尾随文本，无尾随文本时默认为 ""
        - values:   该节内值行列表（按出现顺序，经 to_scalar 转换）
        - children: 嵌套子节列表（按出现顺序，重复同名单节为独立兄弟节点）

    解析规则（对齐 C++ 参考实现 dnf-like/src/tool/pvf/PvfDocument.cpp）:
        - 层级由 "是否有结束标签" 决定：第一遍全文件扫描所有 `[/name]` 行，
          得到 end_tags 集合；某个节如果明文里存在对应的 `[/name]`，则该节
          "有结束标签"（hasEndTag=true），会保持打开直到遇到 `[/name]`；
          否则（hasEndTag=false）遇到下一个节行时自动关闭（弹出）。
          因此真实 .chr 中绝大多数节（job/HP MAX/growtype N 等）都是顶层平铺，
          只有 attack motion/weapon wav 等少数带 [/x] 的容器节保持嵌套。
        - 节行 `[name]` 打开新节并入栈；`[name] xxx` 时尾随文本 xxx（strip 后）
          存入 inline（节名只取第一个 ] 之前）
        - 关闭标签 `[/name]` 弹出栈中所有连续同名的节（栈空忽略；也弹掉其上
          方未闭合的子节）
        - 普通文本行 strip 后非空 -> 值行，加入当前栈顶节的 values；
          strip 后为空（空行/纯空白行）忽略
        - 顶层（栈空）的普通文本行（如 "#PVF_File"）被忽略，不产生节点
        - 文件末尾自动关闭所有未关闭的节

    值行 to_scalar 转换:
        - 纯整数字符串（"50"，可含负号）-> int
        - 反引号包裹（`[swordman]`，首尾为 `）-> 去首尾反引号保留字符串
        - 其他（含小数 "180.0"、含 tab 的多列行 "40\\t10"）-> 原样字符串（不拆分、不截断）

    输入先做 CRLF 归一化（\\r\\n 与 \\r 统一为 \\n），\\r\\n 与 \\n 输入解析结果一致。
    兼容 Python 3（3.9+，使用 list[dict] 注解）。
    """

    _INT_RE = re.compile(r"-?\d+")
    _SECTION_RE = re.compile(r"^\[([^\]]+)\](.*)$")
    _CLOSE_RE = re.compile(r"^\[/([^\]]+)\]$")

    @staticmethod
    def to_scalar(value):
        """值行文本（已 strip）转标量：纯整数->int；反引号包裹->去反引号；其他原样字符串。"""
        if len(value) >= 2 and value[0] == "`" and value[-1] == "`":
            return value[1:-1]
        if ChrParserTool._INT_RE.fullmatch(value):
            return int(value)
        return value

    @staticmethod
    def _collect_end_tags(text: str) -> set:
        """第一遍扫描：收集所有 [/name] 关闭标签对应的节名（hasEndTag 集合）。"""
        tags = set()
        for raw_line in text.split("\n"):
            line = raw_line.strip()
            m = ChrParserTool._CLOSE_RE.match(line)
            if m:
                tags.add(m.group(1))
        return tags

    @staticmethod
    def parse_pvf_tree(text: str) -> list[dict]:
        """解析 #PVF_File 格式文本，返回顶层节节点列表（契约见文件头 docstring）。"""
        # CRLF / 旧 Mac 换行统一归一化为 LF
        text = text.replace("\r\n", "\n").replace("\r", "\n")
        end_tags = ChrParserTool._collect_end_tags(text)

        roots = []  # 顶层节列表
        stack = []  # 当前打开节的栈，栈顶为最后一个元素

        for raw_line in text.split("\n"):
            line = raw_line.strip()
            if not line:
                continue

            if line.startswith("[/"):
                # 关闭标签：弹出栈顶；若新栈顶同名则继续弹出（对齐 C++ pop 语义，
                # 弹掉同名节及其上方未闭合的子节）；栈空忽略
                m = ChrParserTool._CLOSE_RE.match(line)
                if m:
                    close_name = m.group(1)
                    if stack:
                        stack.pop()
                        while stack and stack[-1]["name"] == close_name:
                            stack.pop()
                continue

            if line.startswith("["):
                m = ChrParserTool._SECTION_RE.match(line)
                if not m:
                    # 无闭合方括号：按普通值行处理
                    if stack:
                        stack[-1]["values"].append(ChrParserTool.to_scalar(line))
                    continue
                # 节行：若栈顶节无 end tag（不在 end_tags 集合），先自动关闭
                if stack and stack[-1]["name"] not in end_tags:
                    stack.pop()
                node = {
                    "name": m.group(1),
                    "inline": m.group(2).strip(),
                    "values": [],
                    "children": [],
                }
                if stack:
                    stack[-1]["children"].append(node)
                else:
                    roots.append(node)
                stack.append(node)
                continue

            # 普通值行：加入当前栈顶节 values；栈空（顶层）忽略
            if stack:
                stack[-1]["values"].append(ChrParserTool.to_scalar(line))

        return roots

    @staticmethod
    def run(argv):
        # 原 __main__ 冒烟自检：解析内嵌样例并打印结果
        _sample = """#PVF_File
[job]
\t`[swordman]`

[level]
\t50

[attack motion]
\t`Animation/Attack1.ani`
\t`Animation/Attack2.ani`
[/attack motion]

[node] etc motion
"""
        for _node in ChrParserTool.parse_pvf_tree(_sample):
            print(_node)


# ============================================================================
# extract_chr.py → ExtractChrTool
# ============================================================================

class ExtractChrTool:
    """提取 DNF .chr 角色属性文件 → 明文缓存 + 结构化 JSON（3a + 3b）。

    数据源:
    - pvfUtility WebApi (localhost:27000) 的 GetFileContent
    - .chr 反编译结果为 #PVF_File 明文文本（UTF-8，含中文）

    产出（两个阶段，一次脚本全部完成）:
    - 3a: tools/{name}_chr_full.txt 明文缓存（如 tools/dnf/atgunner_chr_full.txt）
      后续 rebuild_gunner_anims.py 等工具可直接复用此缓存
    - 3b: assets/chr/{name}_chr.json 结构化 JSON（chr_parser.parse_pvf_tree +
      extract_chr_text 语义提取），顶层键:
      job / growtype_names / width / initial_value / growtypes /
      motions / skills / attack_info / weapon / body_image_path / tree
      其中 tree 为 parse_pvf_tree 完整原始树（全部数据可达，保真）。

    用法: python tools/dnf/dnf_tools.py extract-chr

    ⚠️ 合并适配（dnf_tools.py 全文件唯一逻辑改动点）: 原脚本从自身位置
    （tools/dnf/extract_chr.py）以 TOOLS_DIR 中转变量上推两级求项目根；合并入
    dnf_tools.py 后按合并规格统一改为从 dnf_tools.py 位置直接上推三级到项目根
    （dnf_tools.py 同样位于 tools/dnf/，数值结果与原行为一致，仅表达式形式变化）。
    """
    TIMEOUT = 60

    # 脚本所在目录（tools/dnf/，缓存输出到此；与 rebuild_gunner_anims.py 的 CHR_DUMP 一致）
    TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
    # 项目根: 合并后从 dnf_tools.py 位置上推三级（⚠️ 唯一逻辑改动点，见类 docstring）
    PROJ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    # 3b 用: 结构化 JSON 输出目录
    ASSET_OUT_DIR = os.path.join(PROJ, "assets", "chr")

    # 三角色: PVF 内 .chr 路径 → 缓存文件名前缀
    CHARS = [
        ("character/swordman/swordman.chr", "swordman"),      # 男鬼剑 GhostKnight_male
        ("character/swordman/atswordman.chr", "atswordman"),  # 女鬼剑 GhostKnight_female
        ("character/gunner/atgunner.chr", "atgunner"),        # 女神枪 Gunner_female
    ]

    @staticmethod
    def fetch_chr(pvf_path: str) -> str:
        """GetFileContent: 反编译单个 .chr → #PVF_File 明文。

        r.encoding = "utf-8" 保证中文正确解码（不依赖服务端响应头）。
        resp.json()["Data"] 为真实字符串（真实换行 \\n），非转义序列。
        失败时 raise 带清晰错误信息。
        """
        url = f"{PVF_BASE_URL}/GetFileContent"
        params = {"filePath": pvf_path}
        try:
            r = requests.get(url, params=params, timeout=ExtractChrTool.TIMEOUT)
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

    @staticmethod
    def _first_value(node: dict):
        """取节点 values 的第一个标量；values 为空时返回 None。"""
        return node["values"][0] if node["values"] else None

    @staticmethod
    def _to_number(value):
        """字符串标量转数值：整数->int，小数->float，其他原样。"""
        if isinstance(value, (int, float)):
            return value
        if not isinstance(value, str):
            return value
        s = value.strip()
        try:
            if ExtractChrTool._INT_RE.fullmatch(s):
                return int(s)
            if re.fullmatch(r"-?\d+\.\d+", s):
                return float(s)
        except ValueError:
            pass
        return value

    @staticmethod
    def _collect_to_list(items: list) -> dict:
        """同名节点合并为列表：{节名: [节点1, 节点2, ...]}。"""
        out = {}
        for node in items:
            out.setdefault(node["name"], []).append(node)
        return out

    @staticmethod
    def _parse_attrs(nodes: list) -> dict:
        """属性节列表 -> {节名: 首标量数值}（如 {"HP MAX": 180.0, "move speed": 850.0}）。"""
        attrs = {}
        for node in nodes:
            v = ExtractChrTool._first_value(node)
            attrs[node["name"]] = ExtractChrTool._to_number(v) if v is not None else None
        return attrs

    @staticmethod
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
        roots = ChrParserTool.parse_pvf_tree(text)

        result = {}
        names = [n["name"] for n in roots]

        def first_value_of(name):
            for n in roots:
                if n["name"] == name:
                    return ExtractChrTool._first_value(n)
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
                if n["name"] in ("skill",) or ExtractChrTool._GROWTYPE_RE.match(n["name"]):
                    break
                collected.append(n)
            result["initial_value"] = ExtractChrTool._parse_attrs(collected)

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
            m = ExtractChrTool._GROWTYPE_RE.match(n["name"])
            if m:
                cur_gt = new_gt(int(m.group(1)))
                cur_aw = None
                growtypes.append(cur_gt)
                continue
            if cur_gt is None:
                continue
            if ExtractChrTool._MOTION_RE.match(n["name"]) or ExtractChrTool._INFO_RE.match(n["name"]) \
                    or n["name"] in ExtractChrTool._WEAPON_SECTION_NAMES or n["name"] == "body image path":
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
                    cur_gt["awakening"][cur_aw]["attributes"][n["name"]] = ExtractChrTool._to_number(ExtractChrTool._first_value(n))
                else:
                    cur_gt["attributes"][n["name"]] = ExtractChrTool._to_number(ExtractChrTool._first_value(n))

        result["growtypes"] = growtypes

        # ---- motions / info / weapon：同名合并为列表 ----
        result["motions"] = ExtractChrTool._collect_to_list(
            [n for n in roots if ExtractChrTool._MOTION_RE.match(n["name"])]
        )
        result["attack_info"] = ExtractChrTool._collect_to_list(
            [n for n in roots if ExtractChrTool._INFO_RE.match(n["name"]) and not n["name"].startswith("weapon ")]
        )
        result["weapon"] = ExtractChrTool._collect_to_list(
            [n for n in roots if n["name"] in ExtractChrTool._WEAPON_SECTION_NAMES]
        )

        result["body_image_path"] = first_value_of("body image path")

        result["tree"] = roots
        return result

    @staticmethod
    def run(argv):
        os.makedirs(ExtractChrTool.ASSET_OUT_DIR, exist_ok=True)
        total_ok = 0
        total_fail = 0

        for pvf_path, name in ExtractChrTool.CHARS:
            print(f"=== {pvf_path} ===")
            try:
                text = ExtractChrTool.fetch_chr(pvf_path)
            except RuntimeError as e:
                print(f"  跳过 {name}: {e}")
                total_fail += 1
                continue
            # CRLF(\r\n) 归一化为 \n（resp.json()["Data"] 已是真实换行，此处兜底清洗）
            text = text.replace("\r\n", "\n")

            out_path = os.path.join(ExtractChrTool.TOOLS_DIR, f"{name}_chr_full.txt")
            with open(out_path, "w", encoding="utf-8") as f:
                f.write(text)
            print(f"  写入 {out_path}")

            char_count = len(text)
            line_count = len(text.splitlines())
            print(f"  字符数: {char_count}, 行数: {line_count}")

            # 3b: 语义提取 → 结构化 JSON
            try:
                extracted = ExtractChrTool.extract_chr_text(text)
            except Exception as e:
                print(f"  跳过 {name}: 语义提取失败 -> {e}")
                total_fail += 1
                continue

            entry = {"source": pvf_path, "character": name, **extracted}
            json_path = os.path.join(ExtractChrTool.ASSET_OUT_DIR, f"{name}_chr.json")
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

        print(f"\n完成: 成功 {total_ok}/{len(ExtractChrTool.CHARS)}, 失败 {total_fail}")
        if total_fail:
            sys.exit(1)


# ============================================================================
# extract_skl_skills.py → SklSkillsTool
# ============================================================================

class SklSkillsTool:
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

    用法: python tools/dnf/dnf_tools.py skl-skills
    """
    # ⚠️ 原 PROJ 推导表达式原样保留（自 tools/dnf/ 上推两级 → tools/，历史行为）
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

    @staticmethod
    def get_file_list(char_dir: str) -> list:
        """GetFileList: 返回 skill/{dir}/ 下全部 .skl 路径（含子目录）。"""
        url = f"{PVF_BASE_URL}/GetFileList"
        params = {"dirName": f"skill/{char_dir}", "returnType": 1}
        r = requests.get(url, params=params, timeout=SklSkillsTool.TIMEOUT)
        r.raise_for_status()
        data = r.json()["Data"]
        lines = [ln.strip() for ln in str(data).splitlines() if ln.strip()]
        return lines

    @staticmethod
    def get_file_contents(paths: list) -> dict:
        """GetFileContents: 批量反编译，返回 {path: #PVF_File 文本}。"""
        body = {"FileList": paths, "UseCompatibleDecompiler": False}
        r = requests.post(f"{PVF_BASE_URL}/GetFileContents", json=body, timeout=SklSkillsTool.TIMEOUT)
        r.raise_for_status()
        return r.json()["Data"]["FileContentData"]

    @staticmethod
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

    @staticmethod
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

    @staticmethod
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

        icon = SklSkillsTool.parse_icon(parsed.get("icon"))

        return {
            "name": first_str("name"),
            "name2": first_str("name2"),
            "type": first_str("type"),
            "skill_class": SklSkillsTool._to_int(first("skill class")),
            "explain": first_str("explain"),
            "basic_explain": first_str("basic explain"),
            "purchase_cost": SklSkillsTool._to_int(first("purchase cost")),
            "required_level": SklSkillsTool._to_int(first("required level")),
            "maximum_level": SklSkillsTool._to_int(first("maximum level")),
            "icon_img": icon["icon_img"],
            "icon_index": icon["icon_index"],
            "command": first_str("command key explain") or (first("command") if first("command") and not first("command").startswith("{") else None),
            "feature_skill_index": SklSkillsTool._to_int(first("feature skill index")),
        }

    @staticmethod
    def _to_int(v):
        try:
            return int(v)
        except (TypeError, ValueError):
            return None

    @staticmethod
    def run(argv):
        os.makedirs(SklSkillsTool.OUT_DIR, exist_ok=True)
        total_ok = 0
        total_fail = 0

        for char_dir, out_name in SklSkillsTool.CHARS:
            print(f"=== {char_dir} ===")
            paths = SklSkillsTool.get_file_list(char_dir)
            print(f"  清单: {len(paths)} 个文件")

            entries = {}
            failed = []
            for i in range(0, len(paths), SklSkillsTool.BATCH):
                batch = paths[i:i + SklSkillsTool.BATCH]
                contents = SklSkillsTool.get_file_contents(batch)
                for p in batch:
                    text = contents.get(p)
                    if not text:
                        failed.append(p)
                        continue
                    parsed = SklSkillsTool.parse_pvf_text(text)
                    entries[p] = SklSkillsTool.skill_to_entry(p, parsed)
                print(f"  批次 {i // SklSkillsTool.BATCH + 1}/{(len(paths) + SklSkillsTool.BATCH - 1) // SklSkillsTool.BATCH}: {len(contents)} 返回")
                time.sleep(0.3)

            out_path = os.path.join(SklSkillsTool.OUT_DIR, f"{out_name}_skills.json")
            with open(out_path, "w", encoding="utf-8") as f:
                json.dump(entries, f, ensure_ascii=False, indent=1)
            print(f"  写入 {out_path}: {len(entries)} 条")
            if failed:
                print(f"  ⚠️ 失败 {len(failed)}: {failed[:10]}")
            total_ok += len(entries)
            total_fail += len(failed)

        print(f"\n完成: 成功 {total_ok}, 失败 {total_fail}")


# ============================================================================
# extract_bullet_boxes.py → BulletBoxesTool
# ============================================================================

class BulletBoxesTool:
    """提取子弹 .ani 的 ATTACK_BOX → bullet_boxes.json（pack_bullets.gd 打包时注入 manifest）。

    素材名 ↔ .ani 映射（子弹基础弹道动画；属性弹/技能弹无独立 .ani，无盒数据）：
      pistol        ← bulletpistol.ani
      bowgun        ← bulletbowgun.ani
      musket        ← bulletmusket.ani
      1_hand_dodge  ← downbullethandcannon.ani

    .ani box 六元组 = (x1, y1, x2, y2, 附加, 附加)，前 4 个为判定矩形对角点
    （DNF 子弹动画为"枪口朝左"画法，x1 > x2）。输出归一化为 {x, y, w, h}（x=min 最左）。

    用法: python tools/dnf/dnf_tools.py bullet-boxes
    输出: C:/Workspace/4dev/godot/dnf-asset/Gunner_female/effect/bullet/bullet_boxes.json
    """
    ANI_DIR = r'C:/Workspace/game/神迹新生/客户端20260316/DNF/Script_extracted/character/gunner/effect/animation'
    OUT = r'C:/Workspace/4dev/godot/dnf-asset/Gunner_female/effect/bullet/bullet_boxes.json'

    # 素材名 → .ani 文件名
    ANIM_MAP = {
        'pistol': 'bulletpistol.ani',
        'bowgun': 'bulletbowgun.ani',
        'musket': 'bulletmusket.ani',
        '1_hand_dodge': 'downbullethandcannon.ani',
    }

    NO_DATA_TYPES = {2, 4, 5, 6, 14, 15, 18, 19, 20, 21, 22, 17, 25}
    GLOBAL_PARAM_LEN = {0: 1, 1: 1, 3: 2, 28: 2, 18: 15}

    @staticmethod
    def parse_boxes(path, raw=False):
        """返回每帧的盒列表，只取 ATTACK_BOX(15)。

        raw=False（默认）→ [[{x,y,w,h}, ...], ...]：左上角+宽高（子弹/盒渲染用）
        raw=True          → [[(s0..s5), ...], ...]：**原始六元组**，不做任何语义换算
                            （角色攻击盒导出用：槽位语义待定，不能先丢信息）
        """
        data = open(path, 'rb').read()
        pos = 0
        total = len(data)

        def r16():
            nonlocal pos
            v = struct.unpack_from('<H', data, pos)[0]; pos += 2
            return v

        def r32():
            nonlocal pos
            v = struct.unpack_from('<i', data, pos)[0]; pos += 4
            return v

        def r16s():
            nonlocal pos
            v = struct.unpack_from('<h', data, pos)[0]; pos += 2
            return v

        def rstr():
            nonlocal pos
            n = r32()
            s = data[pos:pos + n].decode('ascii', errors='replace'); pos += n
            return s

        frames_count = r16()
        res_count = r16()
        for _ in range(res_count):
            rstr()
        params = r16()
        for _ in range(params):
            t = r16()
            pos += BulletBoxesTool.GLOBAL_PARAM_LEN.get(t, 0)

        frames = []
        for _ in range(frames_count):
            boxes = r16()
            frame_boxes = []
            for _ in range(boxes):
                bt = r16()
                vals = [r32() for _ in range(6)]
                if bt == 15:  # ATTACK_BOX
                    if raw:
                        frame_boxes.append(tuple(vals))
                    else:
                        # 权威读法（2026-09-14 定稿，同 BoxGeometry.gd）：
                        # 六槽 = [相对X, 相对Y, 相对Z, 宽度, 高度, 深度]，(x,y)=左上角
                        frame_boxes.append({
                            'x': vals[0], 'y': vals[1],
                            'w': abs(vals[3]), 'h': abs(vals[4]),
                        })
            img_id = r16s()
            if img_id >= 0:
                r16()
            r32(); r32()  # image pos x/y
            prop_count = r16()
            for _ in range(prop_count):
                pt = r16()
                if pt in BulletBoxesTool.NO_DATA_TYPES:
                    continue
                if pt in (0, 1, 10):
                    pos += 1
                elif pt == 3:
                    pos += 2
                elif pt == 7:
                    pos += 8
                elif pt in (8, 9):
                    pos += 4
                elif pt == 11:
                    item = r16()
                    pos += 3 if item == 5 else (4 if item == 6 else 0)
                elif pt == 12:
                    pos += 4
                elif pt in (13, 24):
                    pos += 2
                elif pt == 16:
                    n = r32(); pos += n
                elif pt == 23:
                    pos += 4
                elif pt == 26:
                    pos += 4
                elif pt == 27:
                    pos += 8
                else:
                    raise RuntimeError(f'未知属性 {pt}')
            frames.append(frame_boxes)
        return frames

    @staticmethod
    def run(argv):
        result = {}
        for anim, ani_name in BulletBoxesTool.ANIM_MAP.items():
            path = os.path.join(BulletBoxesTool.ANI_DIR, ani_name)
            if not os.path.exists(path):
                print(f'[跳过] {anim}: {ani_name} 不存在')
                continue
            frames = BulletBoxesTool.parse_boxes(path)
            result[anim] = frames
            print(f'{anim}: {len(frames)} 帧, 盒数 {[len(f) for f in frames]}')
            for i, fb in enumerate(frames):
                for b in fb:
                    print(f'   帧{i}: {b}')
        os.makedirs(os.path.dirname(BulletBoxesTool.OUT), exist_ok=True)
        with open(BulletBoxesTool.OUT, 'w', encoding='utf-8') as f:
            json.dump(result, f, ensure_ascii=False, indent=1)
        print(f'写入: {BulletBoxesTool.OUT}')


# ============================================================================
# char_attack_boxes.py → CharAttackBoxesTool（角色 .ani ATTACK_BOX 导出）
# ============================================================================

class CharAttackBoxesTool:
    """导出**身体 + 武器**动画的 ATTACK_BOX → main/player/{角色}/{角色}_weapon_attack_boxes.json（v5）。

    数据源：
      · 身体：Script_extracted/character/{job}/animation/*.ani
      · 武器：Script_extracted/equipment/character/{job}/weapon/{武器类别}/{模型子目录}/*.ani
    动画名映射：.ani 文件名小写 ↔ {角色}.json 的 anim_clips 键（Attack1 ↔ attack1.ani，帧数实测一致）。

    ⚠️ 为什么必须带武器：普攻判定框主要写在**武器动画**里（身体动画常常一个都没有，如男鬼
       Attack1/Attack2）；而"武器长短"也编码在武器盒里 —— 同一动作不同武器模型的盒，差异落在
       slot3（伸到多远）与 slot4/5（盒尺寸），实测：太刀 attack3 f3 的 slot3 = 137/141/150，
       巨剑 attack1 f4 的 slot4 = 29，光剑 26，钝器/太刀 23。故范围 = f(角色动作, 武器类别/模型)。

    输出（v5；**原始六元组原样保留、不做任何语义换算**，单一事实）：
      · **角色动画**的攻击盒 → 写进 `{角色}.json` 的 `anim_clips[*].attack_box`（与 `damage_box` 同处）：
          "Attack3": { ..., "attack_box": {"2": [[s0..s5], ...], "3": [...]} }
      · **武器动画**的攻击盒 → `{角色}_weapon_attack_boxes.json`（本文件只剩武器部分）：
          {"version": 5, "note": "...", "weapon_dir": {"katana": {"Attack1": {...}}}, "weapon_item": {...}}
      读法定稿（2026-09-14，同 main/player/BoxGeometry.gd）：
        · 攻击盒六槽 = [相对X, 相对Y, 相对Z, 宽度, 高度, 深度] → Rect2(s0, s1, |s3|, |s4|)（**左上角**）
        · 受击盒六槽 = [x1, y1, x2, y2, z1, z2]（两对角点 + 深度范围）→
          Rect2(min(x1,x2), min(y1,y2), |x2-x1|, |y2-y1|)（`damage_box`，由角色 JSON 侧维护）
        （对照表见 Obsidian godot-dnf/design/攻击盒槽位语义.md）
      v3 的 body_center（旧读法中心语义）已删——运行期改读原始六元组。

    用法: python tools/dnf/dnf_tools.py char-attack-boxes
    输出: main/player/GhostKnight_male/GhostKnight_male_weapon_attack_boxes.json
          main/player/GhostKnight_female/GhostKnight_female_weapon_attack_boxes.json
          main/player/Gunner_female/Gunner_female_weapon_attack_boxes.json

    ⚠️ 女鬼/女枪的动画在客户端里叫 `at*`（`atanimation`），**不是** `animation`——见 JOBS 注释
       （2026-09-14 修正：此前女鬼判定为"客户端无数据"、女枪则错用了男枪动画集）。
    """
    ## 角色 → (job 目录, 动画子目录)。
    ## ⚠️ **女鬼/女枪的动画目录是 `at*` 变体**：`swordman/atanimation`、`gunner/atanimation`
    ##    （`character/swordman/animation` 是**男鬼**的、名字只匹配女鬼 4%；`gunner/animation` 是男枪的、
    ##    只匹配女枪 57%）——2026-09-14 实测修正。与 `AnimDelaysTool.CHARACTERS` 的映射保持一致。
    JOBS = {
        'GhostKnight_male':   ('swordman', 'animation'),
        'GhostKnight_female': ('swordman', 'atanimation'),
        'Gunner_female':      ('gunner',   'atanimation'),
    }
    SCRIPT_ROOT = r'C:\Workspace\game\神迹新生\客户端20260316\DNF\Script_extracted'
    PLAYER_DIR = r'C:\Workspace\4dev\godot\godot-demo\main\player'

    @staticmethod
    def parse_attack_raw(path):
        """逐帧 ATTACK_BOX(15) 的**原始六元组** [[(s0..s5), ...], ...]（不做语义换算）。

        ⚠️ 直接复用 BulletBoxesTool.parse_boxes(raw=True) —— 曾经复制过一份解析器，
           `pt==11` 分支多算 4 字节、`pt==16` 又写成 `pos += r32()`（吞掉长度字段本身）
           导致 146 个动画解析错位、命中数从 131 掉到 64。解析器只有一份，别再复制。
        """
        return BulletBoxesTool.parse_boxes(path, raw=True)

    @staticmethod
    def parse_ani_full(path):
        """逐帧解析 .ani → [{'img': 图片索引, 'damage': [[六元组],…], 'attack': [[六元组],…]}, …]。

        ⚠️ 与 `parse_attack_raw` 的关键差别：
          · **同时返回 DAMAGE_BOX(14) 与 ATTACK_BOX(15)**（原解析器只取 15）
          · **同时返回每帧的 [IMAGE] 图片索引**——这是"盒与帧表对齐"的必需信息
          · **一帧可含多个同类盒块**（PVF 允许重复 `[DAMAGE BOX]`/`[ATTACK BOX]` 段，
            实测女枪 dash.ani 每帧 2 个 DAMAGE BOX、jump.ani f1-f6 每帧 2 个）——
            旧解析器只取第一个，会静默丢盒。
        与 BulletBoxesTool.parse_boxes 同源游标规则（长度字段处理完全一致），仅多收 14 与 IMAGE。
        """
        data = open(path, 'rb').read()
        pos = 0

        def r16():
            nonlocal pos
            v = struct.unpack_from('<H', data, pos)[0]; pos += 2; return v

        def r32():
            nonlocal pos
            v = struct.unpack_from('<i', data, pos)[0]; pos += 4; return v

        def r16s():
            nonlocal pos
            v = struct.unpack_from('<h', data, pos)[0]; pos += 2; return v

        def rstr():
            nonlocal pos
            n = r32(); pos += n

        frames_count = r16()
        res_count = r16()
        for _ in range(res_count):
            rstr()
        params = r16()
        for _ in range(params):
            t = r16(); pos += BulletBoxesTool.GLOBAL_PARAM_LEN.get(t, 0)

        out = []
        for _ in range(frames_count):
            boxes = r16()
            dmg, atk = [], []
            for _ in range(boxes):
                bt = r16()
                vals = [r32() for _ in range(6)]
                if bt == 14:
                    dmg.append(vals)
                elif bt == 15:
                    atk.append(vals)
            # ⚠️ 两个字段：`img_flag`（u16s，实测恒 0）+ `image_index`（u16，真正的 IMAGE 索引）。
            #    `img_flag >= 0` 时才存在 `image_index`（与 BulletBoxesTool.parse_boxes 游标一致）。
            #    对齐帧表必须用 `image_index`（旧解析器读完就丢，故无法对齐）。
            img_flag = r16s()
            image_index = -1
            if img_flag >= 0:
                image_index = r16()
            r32(); r32()  # image pos x/y
            prop_count = r16()
            for _ in range(prop_count):
                pt = r16()
                if pt in BulletBoxesTool.NO_DATA_TYPES:
                    continue
                if pt in (0, 1, 10):
                    pos += 1
                elif pt == 3:
                    pos += 2
                elif pt == 7:
                    pos += 8
                elif pt in (8, 9):
                    pos += 4
                elif pt == 11:
                    item = r16(); pos += 3 if item == 5 else (4 if item == 6 else 0)
                elif pt == 12:
                    pos += 4
                elif pt in (13, 24):
                    pos += 2
                elif pt == 16:
                    n = r32(); pos += n
                elif pt == 23:
                    pos += 4
                elif pt == 26:
                    pos += 4
                elif pt == 27:
                    pos += 8
                else:
                    raise RuntimeError(f'未知属性 {pt}')
            out.append({'img': image_index, 'damage': dmg, 'attack': atk})
        return out

    @staticmethod
    def align_boxes_to_frame_seq(ani_frames, frame_seq, field):
        """把 .ani 的逐帧盒**对齐到帧表实际显示的 IMAGE 序列**。

        ⚠️ 这是修复"盒与图像错位"的核心（2026-09-19）：
          · 帧表按 IMAGE 序列取图（`{角色}.json` 的 `frames` 字段，或 `[start, start+count)`）
          · 而旧提取器按"pvf **前 N 帧**"出盒 → 当 pvf 帧序有重复/非升序时必然错位
            （实测：女枪 Jump pvf IMAGE=93,94,95,94,… 而帧表=92,93,…,98；
             男鬼 Jump 帧表 16 项含重复、旧盒只存 8 项）
          · 本函数按 `frame_seq[i]` 取**该 IMAGE 首次出现**那帧的盒 → `{"i": [[六元组],…]}`
        `field` ∈ {"damage", "attack"}；返回稀疏字典（只保留有盒的帧号）。
        """
        first = {}
        for f in ani_frames:
            img = f['img']
            if img not in first:
                first[img] = f
        out = {}
        for i, img in enumerate(frame_seq):
            f = first.get(img)
            if f is None:
                continue
            boxes = f.get(field) or []
            if boxes:
                out[str(i)] = [list(b) for b in boxes]
        return out



    @staticmethod
    def _sparse(frames):
        """[[..], ..] → {"帧号": [[六元组], ...]}（只保留有盒的帧）"""
        out = {}
        for i, fr in enumerate(frames):
            if fr:
                out[str(i)] = [list(b) for b in fr]
        return out

    @staticmethod
    def _tokens(path):
        """ScriptFile → [(类型, 值)]；字符串已用 stringtable 还原。"""
        table = ParsePtlTool.load_string_table(ParsePtlTool.STR_TABLE)
        data = open(path, 'rb').read()
        out = []
        pos = 2
        while pos + 5 <= len(data):
            t = data[pos]
            v = struct.unpack_from('<i', data, pos + 1)[0]
            if t in (5, 6, 7, 8, 10):
                out.append(('s', table[v] if 0 <= v < len(table) else ''))
            elif t == 4:
                out.append(('f', struct.unpack_from('<f', data, pos + 1)[0]))
            else:
                out.append(('i', v))
            pos += 5
        return out

    @staticmethod
    def _equ_weapon_dirs(path, job):
        """从武器 .equ 取该职业那组 [layer variation] 的**模型目录名**（如 beamswdb1/beamswdc1）。

        .equ 结构：[equipment type] [weapon] … [animation job] [swordman] [variation] …
                  [layer variation] 2790 katanab / [equipment ani script] ….lay …
        """
        tk = CharAttackBoxesTool._tokens(path)
        out = []
        i = 0
        while i < len(tk):
            if tk[i][0] == 's' and tk[i][1].strip().lower() == '[animation job]':
                j = i + 1
                while j < len(tk) and tk[j][0] == 's' and not tk[j][1].strip().startswith('/'):
                    if tk[j][1].strip().lower() == f'[{job}]':
                        k = j + 1
                        while k < len(tk):
                            if tk[k][0] == 's':
                                s = tk[k][1].strip()
                                if s.lower() == '[animation job]':
                                    break
                                if s.lower() == '[layer variation]':
                                    for m in range(k + 1, min(k + 5, len(tk))):
                                        if tk[m][0] == 's':
                                            nm = tk[m][1].strip()
                                            if nm and not nm.startswith('[') and '/' not in nm:
                                                out.append(nm)
                                            break
                            k += 1
                    j += 1
                i = j
                continue
            i += 1
        return out

    @staticmethod
    def find_weapon_dir(weapon_root, dir_name):
        """在 weapon/{类别}/ 下找模型目录（同名目录只应出现一次）。"""
        hits = []
        if not os.path.isdir(weapon_root):
            return None
        for cls in sorted(os.listdir(weapon_root)):
            cand = os.path.join(weapon_root, cls, dir_name)
            if os.path.isdir(cand):
                hits.append(cand)
        return hits[0] if hits else None

    @staticmethod
    def resolve_item_dirs(char, job):
        """工程 equipment.json 的武器条目 → 模型目录列表（只保留 PVF 里真实存在的目录）。

        ⚠️ 攻击范围按**武器本体**定义：每个 .equ 自己声明用哪套武器动画模型目录
           （同类别的不同武器长度不同 → 目录不同 → 盒子不同；类别只是目录分组）。
        返回 ({item_id: [目录, ...]}, [缺 .equ 的条目...])
        """
        proj = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        eq_path = os.path.join(proj, 'main', 'player', char, 'equipment.json')
        weapon_root = os.path.join(CharAttackBoxesTool.SCRIPT_ROOT, 'equipment', 'character', job, 'weapon')
        if not os.path.exists(eq_path):
            return {}, []
        with open(eq_path, encoding='utf-8-sig') as f:
            weapons = json.load(f).get('weapon', {})
        root = CharAttackBoxesTool.SCRIPT_ROOT
        out, missing = {}, []
        for item_id, info in weapons.items():
            ep = (info or {}).get('equ_path', '')
            p = os.path.join(root, ep.replace('/', os.sep))
            if not ep or not os.path.isfile(p):
                missing.append(item_id)   # 有些条目 equ_path 只有目录（无文件名）
                continue
            try:
                dirs = [d for d in dict.fromkeys(CharAttackBoxesTool._equ_weapon_dirs(p, job))
                        if CharAttackBoxesTool.find_weapon_dir(weapon_root, d)]
            except Exception:  # noqa: BLE001
                missing.append(item_id)
                continue
            if dirs:
                out[item_id] = dirs
        return out, missing

    @staticmethod
    def run(argv):
        for char, (job, anim_sub) in CharAttackBoxesTool.JOBS.items():
            char_json = os.path.join(CharAttackBoxesTool.PLAYER_DIR, char, char + '.json')
            body_dir = os.path.join(CharAttackBoxesTool.SCRIPT_ROOT, 'character', job, anim_sub)
            weapon_root = os.path.join(CharAttackBoxesTool.SCRIPT_ROOT, 'equipment', 'character', job, 'weapon')
            if not os.path.exists(char_json) or not os.path.isdir(body_dir):
                print(f'[跳过] {char}: 角色 json 或动画目录缺失')
                continue
            with open(char_json, encoding='utf-8-sig') as f:
                char_data = json.load(f)
            clips = char_data.get('anim_clips', {})
            lower_map = {k.lower(): k for k in clips}
            result = {
                'version': 5,
                'note': ('只放**武器动画**的攻击盒（角色动画的攻击盒在 {角色}.json 的 '
                         'anim_clips[*].attack_box，单一事实）；'
                         'box = .ani [ATTACK BOX] 原始六元组 [s0..s5]，未做语义换算；'
                         '读法（2026-09-14 定稿）= [相对X, 相对Y, 相对Z, 宽度, 高度, 深度]，'
                         '(相对X,相对Y) 为左上角（唯一换算处 main/player/BoxGeometry.gd 的 ani_rect）；'
                         'weapon_dir=按**武器模型目录**的武器动画（条目间共享）；'
                         'weapon_item=工程武器条目 → 该条目 .equ 声明的模型目录（基础职业那组）'),
                'weapon_dir': {}, 'weapon_item': {},
            }

            # ① 身体动画 → 写进**角色 JSON** 的 anim_clips[*].damage_box / attack_box（单一事实）
            #    ⚠️ 对齐规则（2026-09-19 定稿）：盒必须对应**帧表第 i 帧实际显示的 IMAGE**，
            #       而不是"pvf 前 N 帧"。帧表序列 = clip["frames"]（有则用）否则 [start, start+count)。
            #       旧实现按 pvf 前 N 帧出盒 → pvf 帧序有重复/非升序时错位
            #       （女枪 Jump/Down、男鬼 Jump、女鬼 Jump/Attack1 都中招）。
            #       本实现同时产出 damage_box（原来无生成器，靠 .chr 重建/手工，长期与帧表脱节）
            #       与 attack_box，二者走同一对齐函数。
            #    ⚠️ 只处理**有 `pvf_path` 的动画**（= 单一 .ani 来源，已逐帧验证可对齐）。
            #       拼接型动画（女鬼 Attack3/Attack4、女枪 Attack1/2/shootdown/JumpAttack 等
            #       `pvf_path` 为空、帧序列跨多个 .ani）**保持 JSON 原样不动**——它们的盒由
            #       人工/`.chr` 重建维护，按单文件重算只会把跨文件的部分算错。
            body_dmg = {}
            body_atk = {}
            skipped_spliced = []
            for key, clip in clips.items():
                pvf_path = clip.get('pvf_path')
                if not pvf_path:
                    skipped_spliced.append(key)
                    continue
                src = os.path.join(CharAttackBoxesTool.SCRIPT_ROOT, pvf_path.replace('/', os.sep))
                if not os.path.isfile(src):
                    continue
                try:
                    ani_frames = CharAttackBoxesTool.parse_ani_full(src)
                except Exception:  # noqa: BLE001
                    continue
                # 帧表实际显示的 IMAGE 序列
                if clip.get('frames'):
                    seq = [int(x) for x in clip['frames']]
                else:
                    seq = [int(clip.get('start', 0)) + i for i in range(int(clip.get('count', 0)))]
                d = CharAttackBoxesTool.align_boxes_to_frame_seq(ani_frames, seq, 'damage')
                a = CharAttackBoxesTool.align_boxes_to_frame_seq(ani_frames, seq, 'attack')
                if d:
                    body_dmg[key] = d
                if a:
                    body_atk[key] = a
            # 只覆盖有 pvf_path 的动画；拼接型保留原值
            for key in list(body_atk.keys()) + list(body_dmg.keys()):
                clips[key].pop('attack_box', None)
                clips[key].pop('damage_box', None)
            for key, frames in body_atk.items():
                clips[key]['attack_box'] = frames
            for key, frames in body_dmg.items():
                clips[key]['damage_box'] = frames
            with open(char_json, 'w', encoding='utf-8', newline='\n') as f:
                json.dump(char_data, f, ensure_ascii=False, indent='\t')
                f.write('\n')

            # ② 武器动画：只扫"工程现有武器条目实际用到的模型目录"，按**目录**出盒（条目间共享）
            #    ⚠️ 攻击范围按**武器本体**定义：每个 .equ 用 [layer variation] <id> <目录> 声明
            #       自己用哪套武器动画（类别只是目录分组，同类别不同武器长度不同 → 目录不同 → 盒不同）
            item_dirs, missing = CharAttackBoxesTool.resolve_item_dirs(char, job)
            result['weapon_item'] = item_dirs
            used_dirs = sorted({d for ds in item_dirs.values() for d in ds})
            scanned = 0
            for dir_name in used_dirs:
                sub_dir = CharAttackBoxesTool.find_weapon_dir(weapon_root, dir_name)
                if sub_dir is None:
                    continue
                per = {}  # 动画 → 帧号 → {六元组}
                for fn in sorted(os.listdir(sub_dir)):
                    if not fn.lower().endswith('.ani'):
                        continue
                    key = lower_map.get(fn[:-4].lower())
                    if key is None:
                        continue
                    try:
                        frames = CharAttackBoxesTool.parse_attack_raw(os.path.join(sub_dir, fn))
                    except Exception:  # noqa: BLE001
                        continue
                    scanned += 1
                    for i, fr in enumerate(frames):
                        for b in fr:
                            per.setdefault(key, {}).setdefault(str(i), {}).setdefault(b, None)
                if per:
                    result['weapon_dir'][dir_name] = {
                        key: {'frames': {
                            fi: [list(b) for b in sorted(cands)]
                            for fi, cands in sorted(frames.items(), key=lambda kv: int(kv[0]))
                        }}
                        for key, frames in sorted(per.items())
                    }
            for d in used_dirs:
                if d not in result['weapon_dir']:
                    print(f'  ⚠ {char}: 目录 {d} 没解析到 ATTACK_BOX（或目录不存在）')

            out_path = os.path.join(CharAttackBoxesTool.PLAYER_DIR, char, char + '_weapon_attack_boxes.json')
            with open(out_path, 'w', encoding='utf-8') as f:
                json.dump(result, f, ensure_ascii=False, separators=(',', ':'))
            body_frames = sum(len(v) for v in body_atk.values())
            dmg_frames = sum(len(v) for v in body_dmg.values())
            w_motions = sum(len(v) for v in result['weapon_dir'].values())
            print(f'{char}: 身体受击盒 {len(body_dmg)} 动作/{dmg_frames} 帧 + 攻击盒 '
                  f'{len(body_atk)} 动作/{body_frames} 帧 → 写入 {char}.json 的 '
                  f'anim_clips[*].damage_box / attack_box（按帧表 IMAGE 序列对齐；'
                  f'跳过无 pvf_path 的拼接型 {len(skipped_spliced)} 个：{",".join(skipped_spliced) or "无"}）；武器 '
                  f'{len(result["weapon_item"])} 条目/{len(result["weapon_dir"])} 目录/{w_motions} 动作 '
                  f'→ {out_path}（扫描 {scanned} 个武器动画；缺 .equ {len(missing)} 条）')



# ============================================================================
# extract_item_icons.py → ItemIconsExtractTool
# ============================================================================

class ItemIconsExtractTool:
    """装备图标提取工具
    ================
    从 DNF 客户端 NPK 中提取装备图标（道具栏小图标），按装备 ID 输出 PNG。

    流程：
      1. 读 _icon_map.txt（装备 eid → IMG 路径 + 帧索引 的映射，由 dnf_icon_mapper 生成）
      2. 汇总所需 NPK 清单，缺失的解包（npk_decoder.js）
      3. 对每个 IMG 导出 PNG 帧（img_to_png.js），帧存 _frames/ 缓存
      4. 按帧索引复制图标 → dnf-asset/item_icons/{角色}/{部位}/{eid}.png
      5. 生成 icon_map.json（eid → 图标文件相对路径）

    依赖（Node 工具，来自 cpp-learing 项目）：
      npk_decoder.js / img_to_png.js  —— DNF NPK/IMG 解析器（MIT, ExtractorSharp）

    用法：
      python tools/dnf/dnf_tools.py item-icons-extract [icon_map.txt 路径]
    """

    # ---------- 硬编码路径（本机绑定，与 tools/ 其他脚本一致） ----------
    NPK_DIR = IMAGE_PACKS2_DIR
    TOOL_DIR = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools'
    OUT_ROOT = r'C:/Workspace/4dev/godot/dnf-asset/item_icons'
    FRAMES_DIR = os.path.join(OUT_ROOT, '_frames')   # IMG 帧缓存
    ICON_MAP_JSON = os.path.join(OUT_ROOT, 'icon_map.json')

    DEFAULT_MAP = r'C:/Workspace/4dev/godot/godot-demo/_icon_map.txt'

    # IMG 路径前缀 → NPK 名（不含 .NPK）
    NPK_PREFIX = [
        ('item/avatar/swordman/',     'sprite_item_avatar_swordman'),
        ('item/avatar/atswordman/',   'sprite_item_avatar_atswordman'),
        ('item/avatar/atgunner/',     'sprite_item_avatar_atgunner'),
        ('item/weapon/swordman/',     'sprite_item_weapon_swordman'),
        ('item/weapon/gunner/',       'sprite_item_weapon_gunner'),
        ('item/new_equipment/01_weapon/swordman/beamswd/', 'sprite_item_new_equipment_01_weapon_swordman_beamswd'),
        ('item/new_equipment/01_weapon/swordman/club/',    'sprite_item_new_equipment_01_weapon_swordman_club'),
        ('item/new_equipment/01_weapon/swordman/katana/',  'sprite_item_new_equipment_01_weapon_swordman_katana'),
        ('item/new_equipment/01_weapon/swordman/lswd/',    'sprite_item_new_equipment_01_weapon_swordman_lswd'),
        ('item/new_equipment/01_weapon/swordman/sswd/',    'sprite_item_new_equipment_01_weapon_swordman_sswd'),
        ('item/new_equipment/01_weapon/gunner/revolver/',  'sprite_item_new_equipment_01_weapon_gunner_revolver'),
        # 以下 NPK 客户端缺失（私服特有皮肤），映射存在但会跳过
        ('character/atswordman/atequipment/avatar/icon/', None),
        ('character/shizuku/skin/',    None),
        ('character/shizuku/skin2/',   None),
    ]

    @staticmethod
    def parse_icon_map(path):
        """解析 _icon_map.txt → [ {char, slot, eid, img, frame} ]"""
        entries = []
        cur_char = None
        for line in io.open(path, encoding='utf-8'):
            line = line.strip()
            if not line:
                continue
            m = re.match(r'^=== (\S+) \((\d+) 件成功\) ===$', line)
            if m:
                cur_char = m.group(1)
                continue
            if line.startswith('===') or '→' not in line:
                continue
            left, right = line.split('→', 1)
            slot, eid = left.strip().split('.', 1)
            m2 = re.match(r'^(.+\.img) #(\d+)$', right.strip())
            if not m2:
                continue
            entries.append({
                'char': cur_char, 'slot': slot, 'eid': eid,
                'img': m2.group(1), 'frame': int(m2.group(2)),
            })
        return entries

    @staticmethod
    def npk_for(img_path):
        """IMG 路径 → (NPK 名 or None, 是否跳过)"""
        lower = img_path.lower()
        for prefix, npk in ItemIconsExtractTool.NPK_PREFIX:
            if lower.startswith(prefix):
                return npk
        return None

    @staticmethod
    def ensure_npk_unpacked(npk):
        """解包 NPK → 返回 _output 目录；已解包则直接返回"""
        out_dir = os.path.join(ItemIconsExtractTool.NPK_DIR, npk + '_output')
        if os.path.isdir(out_dir):
            return out_dir
        print(f'[解包] {npk}.NPK')
        r = subprocess.run(
            ['node', os.path.join(ItemIconsExtractTool.TOOL_DIR, 'npk_decoder.js'),
             os.path.join(ItemIconsExtractTool.NPK_DIR, npk + '.NPK')],
            capture_output=True, text=True, encoding='utf-8', errors='replace')
        if r.returncode != 0:
            print('  ERR:', (r.stderr or r.stdout)[-500:])
            return None
        return out_dir if os.path.isdir(out_dir) else None

    @staticmethod
    def find_img_file(out_dir, img_basename, npk):
        """在 _output 目录里定位 IMG 文件。

        新 NPK 保留路径:  sprite/{原路径}/{basename}.img
        老 NPK 平铺命名:  {npk}_{basename}.img
        """
        target = img_basename.lower()
        flat = npk.lower() + '_' + target
        for root, _dirs, files in os.walk(out_dir):
            for f in files:
                if f.lower() == target or f.lower() == flat:
                    return os.path.join(root, f)
        return None

    @staticmethod
    def export_frames(img_file, npk):
        """IMG → PNG 帧，缓存到 _frames/{npk}/{img名}_png/；返回帧目录"""
        base = os.path.splitext(os.path.basename(img_file))[0]
        frame_dir = os.path.join(ItemIconsExtractTool.FRAMES_DIR, npk, base + '_png')
        if os.path.isdir(frame_dir) and os.listdir(frame_dir):
            return frame_dir
        os.makedirs(frame_dir, exist_ok=True)
        print(f'[导出帧] {os.path.basename(img_file)}')
        r = subprocess.run(
            ['node', os.path.join(ItemIconsExtractTool.TOOL_DIR, 'img_to_png.js'), img_file, frame_dir],
            capture_output=True, text=True, encoding='utf-8', errors='replace')
        if r.returncode != 0:
            print('  ERR:', (r.stderr or r.stdout)[-500:])
        return frame_dir

    @staticmethod
    def run(argv):
        map_path = argv[0] if argv else ItemIconsExtractTool.DEFAULT_MAP
        entries = ItemIconsExtractTool.parse_icon_map(map_path)
        print(f'映射总数: {len(entries)}')

        # 1. 按 NPK 分组
        by_npk = {}
        skipped = []
        for e in entries:
            npk = ItemIconsExtractTool.npk_for(e['img'])
            if npk is None:
                skipped.append(e)
                continue
            by_npk.setdefault(npk, []).append(e)
        print(f'涉及 NPK: {len(by_npk)} 个，跳过(无NPK): {len(skipped)} 条')
        for k in sorted(by_npk):
            print(f'  {k}: {len(by_npk[k])} 条')

        # 2. 解包 + 导出帧 + 复制图标
        icon_map = {}
        ok = fail = 0
        for npk in sorted(by_npk):
            out_dir = ItemIconsExtractTool.ensure_npk_unpacked(npk)
            if not out_dir:
                print(f'  !! {npk} 解包失败，跳过')
                continue
            # 每 NPK 内按 img 去重
            for e in by_npk[npk]:
                img_basename = os.path.basename(e['img'])
                img_file = ItemIconsExtractTool.find_img_file(out_dir, img_basename, npk)
                if not img_file:
                    print(f'  !! 未找到 {e["img"]} → 实际文件 {img_basename}（{npk}）')
                    fail += 1
                    continue
                frame_dir = ItemIconsExtractTool.export_frames(img_file, npk)
                src = os.path.join(frame_dir, f'{e["frame"]:04d}.png')
                if not os.path.isfile(src):
                    print(f'  !! 帧缺失 {e["eid"]} ({img_basename} #{e["frame"]})')
                    fail += 1
                    continue
                dst_dir = os.path.join(ItemIconsExtractTool.OUT_ROOT, e['char'], e['slot'])
                os.makedirs(dst_dir, exist_ok=True)
                dst = os.path.join(dst_dir, e['eid'] + '.png')
                if not os.path.isfile(dst):
                    shutil.copy2(src, dst)
                rel = os.path.relpath(dst, ItemIconsExtractTool.OUT_ROOT).replace('\\', '/')
                icon_map[f"{e['char']}/{e['slot']}/{e['eid']}"] = rel
                ok += 1

        # 3. 写 icon_map.json
        with io.open(ItemIconsExtractTool.ICON_MAP_JSON, 'w', encoding='utf-8') as f:
            json.dump(icon_map, f, ensure_ascii=False, indent=1)
        print(f'\n成功 {ok} / 失败 {fail} / 跳过 {len(skipped)}')
        print(f'图标目录: {ItemIconsExtractTool.OUT_ROOT}')
        print(f'映射文件: {ItemIconsExtractTool.ICON_MAP_JSON}')


# ============================================================================
# merge_equip_json.py → EquipMergeTool
# ============================================================================

class EquipMergeTool:
    """merge_equip_json.py — 将三角色 equip/ 下的散装 JSON 合并为各角色 equipment.json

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
      python tools/dnf/dnf_tools.py equip-merge
    """
    # ⚠️ 原 BASE_DIR 推导表达式原样保留（tools/dnf/../main/player → tools/main/player，历史行为）
    BASE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "main", "player")
    ROLES = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]

    @staticmethod
    def merge_role(role: str) -> tuple[int, int]:
        """合并单个角色 equip/*.json → equipment.json。返回 (原条目数, 合并后条目数)。"""
        equip_dir = os.path.join(EquipMergeTool.BASE_DIR, role, "equip")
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

        out_path = os.path.join(EquipMergeTool.BASE_DIR, role, "equipment.json")
        with io.open(out_path, "w", encoding="utf-8") as fh:
            json.dump(merged, fh, ensure_ascii=False, indent=2, sort_keys=True)
            fh.write("\n")

        merged_count = sum(len(v) for v in merged.values())
        print(f"[{role}] {src_count} 条 -> {out_path} ({merged_count} 条, {len(merged)} 个部位)")
        return src_count, merged_count

    @staticmethod
    def run(argv) -> None:
        total_ok = True
        for role in EquipMergeTool.ROLES:
            src, merged = EquipMergeTool.merge_role(role)
            if src != merged:
                total_ok = False
                print(f"  !! 条目数不一致: 原 {src} vs 合并 {merged}")
        print("全部完成" if total_ok else "存在不一致，请检查!")


# ============================================================================
# pack_item_icons.py → ItemIconsPackTool
# ============================================================================

class ItemIconsPackTool:
    """装备图标打包器
    ==============
    把三角色的装备图标（28×28 PNG）分别打包成一个角色专用图标图集，
    并给 equipment.json 每个装备条目补充图标路径 + 图集内下标属性。

    输入：
      dnf-asset/item_icons/icon_map.json    # 装备键 → 图标相对路径（如 GhostKnight_male/coat/sm_coat0000.png）
      dnf-asset/item_icons/                 # 图标文件根目录

    输出（每角色）：
      main/player/{char}/icon_atlas.png     # 图标图集（shelf 装箱，1px padding，透明底）
      main/player/{char}/icon_atlas.json    # manifest v3: {"atlas_files": [...], "frames": [{atlas,ax,ay,w,h}]}

    equipment.json 注入（每装备条目）：
      icon_atlas:  "icon_atlas.png"         # 图集文件名（相对角色目录）
      icon_frame:  17                       # 该装备图标在图集 frames 数组中的下标

    用法：
      python tools/dnf/dnf_tools.py item-icons-pack
    """

    # ---------- 硬编码路径（本机绑定，与 tools/ 其他脚本一致） ----------
    ICON_ROOT = r'C:/Workspace/4dev/godot/dnf-asset/item_icons'
    ICON_MAP_JSON = os.path.join(ICON_ROOT, 'icon_map.json')
    PLAYER_ROOT = r'C:/Workspace/4dev/godot/godot-demo/main/player'
    CHARS = THREE_CHARACTERS

    PAD = 1          # 图集内图标间距
    MAX_ATLAS = 4096

    @staticmethod
    def load_equipment(char):
        p = os.path.join(ItemIconsPackTool.PLAYER_ROOT, char, 'equipment.json')
        return json.load(io.open(p, encoding='utf-8-sig'))

    @staticmethod
    def save_equipment(char, data):
        p = os.path.join(ItemIconsPackTool.PLAYER_ROOT, char, 'equipment.json')
        with io.open(p, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=1)

    @staticmethod
    def pack_char(char, icon_map):
        """打包单个角色的图标 → 图集 + manifest，返回 {装备键: 图集下标}"""
        # 1. 收集该角色所有图标（按部位/名称排序保证确定性）
        entries = []
        for key, rel in icon_map.items():
            if not key.startswith(char + '/'):
                continue
            entries.append((key, rel))
        entries.sort(key=lambda x: x[0])

        # 2. 加载图标并装箱（shelf）
        items = []  # {key, img, w, h}
        for key, rel in entries:
            p = os.path.join(ItemIconsPackTool.ICON_ROOT, *rel.split('/'))
            if not os.path.isfile(p):
                print(f'  !! 图标缺失: {key} -> {rel}')
                continue
            img = Image.open(p).convert('RGBA')
            items.append({'key': key, 'img': img, 'w': img.width, 'h': img.height})

        # 3. shelf 装箱（单页，图标 28×28 很小，一页足够）
        cur = Image.new('RGBA', (ItemIconsPackTool.MAX_ATLAS, ItemIconsPackTool.MAX_ATLAS), (0, 0, 0, 0))
        x, y, row_h, max_x = 0, 0, 0, 0
        frames = []
        for it in items:
            w, h = it['w'], it['h']
            if x + w + ItemIconsPackTool.PAD * 2 > ItemIconsPackTool.MAX_ATLAS:
                x = 0
                y += row_h
                row_h = 0
            cur.paste(it['img'], (x + ItemIconsPackTool.PAD, y + ItemIconsPackTool.PAD), it['img'])
            frames.append({'atlas': 0, 'ax': x + ItemIconsPackTool.PAD, 'ay': y + ItemIconsPackTool.PAD, 'w': w, 'h': h})
            x += w + ItemIconsPackTool.PAD * 2
            max_x = max(max_x, x)
            row_h = max(row_h, h + ItemIconsPackTool.PAD * 2)
        used_h = y + row_h
        cur = cur.crop((0, 0, max(max_x, 1), max(used_h, 1)))

        # 4. 输出
        atlas_name = 'icon_atlas.png'
        manifest_name = 'icon_atlas.json'
        char_dir = os.path.join(ItemIconsPackTool.PLAYER_ROOT, char)
        cur.save(os.path.join(char_dir, atlas_name))
        manifest = {'atlas_files': [atlas_name], 'frames': frames}
        with io.open(os.path.join(char_dir, manifest_name), 'w', encoding='utf-8') as f:
            json.dump(manifest, f, ensure_ascii=False, indent=1)

        # 5. 建立 装备键 → 图集下标 映射
        key_to_frame = {items[i]['key']: i for i in range(len(items))}
        print(f'{char}: {len(items)} 图标 → {atlas_name} ({cur.width}x{cur.height})')
        return key_to_frame

    @staticmethod
    def inject_equipment(char, key_to_frame):
        """给 equipment.json 每个装备注入 icon_atlas + icon_frame"""
        data = ItemIconsPackTool.load_equipment(char)
        injected = 0
        for slot, items in data.items():
            if not isinstance(items, dict):
                continue
            for eid, item in items.items():
                if not isinstance(item, dict):
                    continue
                key = f'{char}/{slot}/{eid}'
                if key in key_to_frame:
                    item['icon_atlas'] = 'icon_atlas.png'
                    item['icon_frame'] = key_to_frame[key]
                    injected += 1
        ItemIconsPackTool.save_equipment(char, data)
        print(f'{char}: equipment.json 注入 {injected} 个图标属性')

    @staticmethod
    def run(argv):
        icon_map = json.load(io.open(ItemIconsPackTool.ICON_MAP_JSON, encoding='utf-8'))
        for char in ItemIconsPackTool.CHARS:
            key_to_frame = ItemIconsPackTool.pack_char(char, icon_map)
            ItemIconsPackTool.inject_equipment(char, key_to_frame)
        print('\n打包完成')


# ============================================================================
# build_inventory_window.py → InventoryWindowTool
# ============================================================================

class InventoryWindowTool:
    """装备栏底图组装脚本
    ==================
    源: DNF 客户端 iteminventorywindow.img 帧0（291×410 经典金属窗口）
    组装:
      1. 顶部韩文标签 '아이템드로어' → 覆盖为中文 '装扮栏'（金黄像素字+黑描边）
      2. 补画 L12(80,77) / R10(177,77) 两个原版预留扩展槽边框
         （复制相邻格整格 + 原生背景贴中心盖图标残留）
    输出: assets/ui/inventory/itemwindow.png

    用法: python tools/dnf/dnf_tools.py inventory-window
    """
    SRC = r'C:\Users\Developer\AppData\Local\Temp\opencode\inv_win\0000.png'
    OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                       'assets', 'ui', 'inventory', 'itemwindow.png')
    PREVIEW = r'C:\Users\Developer\AppData\Local\Temp\opencode\inv_win\_assembled.png'

    # 标签区（韩文 아이템드로어 所在）：窗口右上凸出部分
    LABEL_BOX = (150, 4, 272, 32)          # x0,y0,x1,y1（覆盖范围）
    LABEL_TEXT = '装扮栏'
    LABEL_COLOR = (232, 203, 125, 255)     # 原版金字色
    LABEL_OUTLINE = (20, 16, 10, 255)
    FONT_PATH = r'C:\Windows\Fonts\simhei.ttf'
    FONT_SIZE = 17

    # 预留扩展槽：dst=(格左上x, 格左上y) 32×32；src=采样源格左上
    # 右块仅 2 列带框（x=208/240/272 竖线），x=176 列的 R00/R10 为无框扩展位，一并补画
    EXTEND_SLOTS = [
        {'dst': (80, 77),  'src': (48, 77),   'bg_from': (80, 45)},   # L12 ← 复制L11边框, 中心用L02下方原生背景
        {'dst': (176, 45), 'src': (208, 45),  'bg_from': (176, 77)},  # R00 ← 复制R01边框
        {'dst': (176, 77), 'src': (208, 77),  'bg_from': (176, 45)},  # R10 ← 复制R11边框
    ]
    CELL = 32          # 格子含边框尺寸
    ICON_INSET = 5     # 图标区内缩（中心 22×22 用原生背景覆盖）

    @staticmethod
    def cover_label(im):
        """用标签区周边的窗口顶栏纹理平铺覆盖韩文，再绘制中文。"""
        px = im.load()
        x0, y0, x1, y1 = InventoryWindowTool.LABEL_BOX
        # 采样标签左侧同一行的顶栏纹理条（每行用 x=x0-6..x0-1 的 6px 平铺）
        for y in range(y0, y1):
            for x in range(x0, x1):
                sx = x0 - 6 + (x - x0) % 6
                px[x, y] = px[sx, y]
        draw = ImageDraw.Draw(im)
        font = ImageFont.truetype(InventoryWindowTool.FONT_PATH, InventoryWindowTool.FONT_SIZE)
        bbox = draw.textbbox((0, 0), InventoryWindowTool.LABEL_TEXT, font=font)
        tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
        tx = x0 + ((x1 - x0) - tw) // 2 - bbox[0]
        ty = y0 + ((y1 - y0) - th) // 2 - bbox[1]
        for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)]:
            draw.text((tx + dx, ty + dy), InventoryWindowTool.LABEL_TEXT, font=font, fill=InventoryWindowTool.LABEL_OUTLINE)
        draw.text((tx, ty), InventoryWindowTool.LABEL_TEXT, font=font, fill=InventoryWindowTool.LABEL_COLOR)

    @staticmethod
    def add_extend_slots(im):
        """补画预留扩展槽：整格复制邻格边框，中心贴原生背景去图标。"""
        for slot in InventoryWindowTool.EXTEND_SLOTS:
            dx, dy = slot['dst']
            sx, sy = slot['src']
            bx, by = slot['bg_from']
            tile = im.crop((sx, sy, sx + InventoryWindowTool.CELL, sy + InventoryWindowTool.CELL))            # 邻格整格（含边框+图标）
            bg = im.crop((bx + InventoryWindowTool.ICON_INSET, by + InventoryWindowTool.ICON_INSET,
                          bx + InventoryWindowTool.CELL - InventoryWindowTool.ICON_INSET, by + InventoryWindowTool.CELL - InventoryWindowTool.ICON_INSET))  # 原生背景块
            # 中心贴回原生背景（盖掉采样源的图标），边缘留 5px 保住边框
            tile.paste(bg, (InventoryWindowTool.ICON_INSET, InventoryWindowTool.ICON_INSET))
            im.paste(tile, (dx, dy))

    @staticmethod
    def run(argv):
        im = Image.open(InventoryWindowTool.SRC).convert('RGBA')
        InventoryWindowTool.add_extend_slots(im)
        InventoryWindowTool.cover_label(im)
        os.makedirs(os.path.dirname(InventoryWindowTool.OUT), exist_ok=True)
        im.save(InventoryWindowTool.OUT)
        im.save(InventoryWindowTool.PREVIEW)
        print('saved:', InventoryWindowTool.OUT)
        print('preview:', InventoryWindowTool.PREVIEW, im.size)


# ============================================================================
# build_dnf_windows.py → DnfWindowsTool
# ============================================================================

class DnfWindowsTool:
    """DNF 四窗口复刻组装脚本（PVF 权威数据驱动）
    ==========================================
    部件源（全部来自 86 幻境客户端 NPK 解包，帧号以 PVF ui 定义为准）:
      Inventory.img        → inv_frames/    (newstyle_windows_inventory)
      WindowCommon.img     → wc_frames/     (#213-221 九宫格, #12-15 整理钮, #26/27 标签条)
      Profile.img          → profile_frames/(个人信息窗口底图 #0)
      NewItemInventory.img → newinv_frames/ (宠物页右格 #15-17)
      newuserinfo.img      → nuinfo_frames/ (宠物魔法阵 #13)
      Inventory_tw.img     → tw_frames/     (货币框 #0/1)

    布局真值: PVF ui 定义坐标 + 游戏截图 (dnf_screen.png) 对照。

    输出: assets/ui/inventory/dnf_*.png
    用法: python tools/dnf/dnf_tools.py dnf-windows
    """
    T = r'C:\Users\Developer\AppData\Local\Temp'
    OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                       'assets', 'ui', 'inventory')
    FONT = r'C:\Windows\Fonts\simhei.ttf'
    GOLD = (232, 203, 125, 255)
    GOLD_DIM = (200, 170, 100, 255)
    OUTLINE = (15, 12, 8, 255)

    @staticmethod
    def F(src, n):
        """取部件帧，不存在则报错"""
        p = os.path.join(DnfWindowsTool.T, src, '%04d.png' % n)
        if not os.path.exists(p):
            raise FileNotFoundError(p)
        return Image.open(p).convert('RGBA')

    @staticmethod
    def board9(w, h):
        """WindowCommon 九宫格(#213-221)拉伸成 w×h 深色面板"""
        row1 = [DnfWindowsTool.F('wc_frames', n) for n in (213, 214, 215)]
        row2 = [DnfWindowsTool.F('wc_frames', n) for n in (216, 217, 218)]
        row3 = [DnfWindowsTool.F('wc_frames', n) for n in (219, 220, 221)]
        cw0, ch0 = row1[0].width, row1[0].height          # 12×13
        cm, chm = row2[0].width, row2[0].height           # 12×2
        canvas = Image.new('RGBA', (w, h))
        iw, ih = w - cw0 * 2, h - ch0 - ch0               # 内区
        # 三行: 上边/中(拉伸)/下边
        ys = [(0, ch0), (ch0, h - ch0), (h - ch0, h)]
        for (y0, y1), row in zip(ys, (row1, row2, row3)):
            hh = y1 - y0
            tile_l, tile_m, tile_r = row
            canvas.paste(tile_l.resize((cw0, hh)), (0, y0))
            if iw > 0:
                canvas.paste(tile_m.resize((iw, hh)), (cw0, y0))
            canvas.paste(tile_r.resize((cw0, hh)), (w - cw0, y0))
        return canvas

    @staticmethod
    def text(draw, xy, s, size=13, color=GOLD, anchor='la'):
        f = ImageFont.truetype(DnfWindowsTool.FONT, size)
        draw.text(xy, s, font=f, fill=color, anchor=anchor,
                  stroke_width=1, stroke_fill=DnfWindowsTool.OUTLINE)

    @staticmethod
    def label_btn(w, h, s, active=False, size=14):
        """标签按钮：windowcommon #26(黑)/#27(蓝框选中) 拉伸 + 金字"""
        base = DnfWindowsTool.F('wc_frames', 27 if active else 26).resize((w, h))
        d = ImageDraw.Draw(base)
        f = ImageFont.truetype(DnfWindowsTool.FONT, size)
        tw = d.textbbox((0, 0), s, font=f)[2]
        d.text(((w - tw) // 2, (h - size) // 2 - 2), s, font=f,
               fill=DnfWindowsTool.GOLD if active else DnfWindowsTool.GOLD_DIM, stroke_width=1, stroke_fill=DnfWindowsTool.OUTLINE)
        return base

    @staticmethod
    def cell28():
        """28×28 物品格：inv#19 (32×32) 缩小到 30 再内缩——原版格子框"""
        c = Image.new('RGBA', (28, 28))
        src = DnfWindowsTool.F('inv_frames', 19).resize((30, 30))
        c.paste(src.crop((1, 1, 29, 29)), (0, 0))
        return c

    @staticmethod
    def build_inventory_item_page():
        """装备栏·物品栏页整窗 V2
        avatar 板 = 九宫格底 + PVF control_group 12 格原坐标（干净无残留文字）
        背包 = 八宫格板 8×4 格；底部 重量/整理/三行货币"""
        W, H = 254, 516
        im = DnfWindowsTool.board9(W, H)
        d = ImageDraw.Draw(im)
        # ── 标题栏 ──
        d.rectangle([0, 0, W - 1, 30], fill=(28, 26, 24, 255))
        d.line([(0, 31), (W - 1, 31)], fill=(90, 78, 55, 255))
        DnfWindowsTool.text(d, (W // 2, 8), '装备栏(I)', 15, anchor='ma')
        d.text((W - 20, 6), '✕', font=ImageFont.truetype(DnfWindowsTool.FONT, 16), fill=(200, 190, 170, 255))
        # ── 主标签行 ──
        for i, (s, act) in enumerate([('物品栏', True), ('时装', False), ('宠物', False)]):
            im.alpha_composite(DnfWindowsTool.label_btn(76, 26, s, act), (10 + i * 80, 36))
        # ── avatar 板: 九宫格底 + PVF control_group 12 格原坐标 ──
        av = DnfWindowsTool.board9(246, 156)
        cells = [(3, 48), (35, 48), (3, 80), (35, 80), (3, 112),
                 (177, 48), (209, 48), (177, 80), (209, 80), (209, 112),
                 (42, 118), (170, 118)]
        c28 = DnfWindowsTool.cell28()
        for cx, cy in cells:
            av.alpha_composite(c28, (cx, cy))
        im.alpha_composite(av, (4, 68))
        d = ImageDraw.Draw(im)
        # ── 五分页标签 ──
        pages = ['装备', '消耗品', '材料', '副职业', '任务']
        pw = (W - 20) // len(pages)
        for i, s in enumerate(pages):
            im.alpha_composite(DnfWindowsTool.label_btn(pw, 22, s, i == 0, 11), (10 + i * pw, 232))
        # ── 背包板: 九宫格 8×4 格 30px ──
        bag = DnfWindowsTool.board9(246, 138)
        bd = ImageDraw.Draw(bag)
        for r in range(4):
            for c in range(8):
                x, y = 3 + c * 30.0, 4 + r * 32.0
                bd.rectangle([x, y, x + 27, y + 27], outline=(58, 50, 38, 220))
                bd.rectangle([x + 1, y + 1, x + 26, y + 26], fill=(18, 16, 14, 160))
        im.alpha_composite(bag, (4, 262))
        d = ImageDraw.Draw(im)
        # ── 重量条 + 整理钮 ──
        d.text((18, 410), '重量', font=ImageFont.truetype(DnfWindowsTool.FONT, 12), fill=DnfWindowsTool.GOLD_DIM)
        d.rounded_rectangle([52, 410, 182, 424], 3, fill=(10, 10, 10, 255), outline=(70, 60, 45, 255))
        btn = DnfWindowsTool.F('wc_frames', 12).resize((56, 20))
        im.alpha_composite(btn, (188, 407))
        DnfWindowsTool.text(d, (216, 409), '整理', 12, anchor='ma')
        # ── 三行货币 (tw#0 黑条 ×3) ──
        bar = DnfWindowsTool.F('tw_frames', 0)
        rows = [('时装硬币', '0'), ('点 券', '4,284,392'), ('金 币', '1,657,471')]
        for i, (k, v) in enumerate(rows):
            y = 434 + i * 26
            b = bar.resize((W - 24, 22))
            im.alpha_composite(b, (12, y))
            DnfWindowsTool.text(d, (20, y + 3), k, 11)
            DnfWindowsTool.text(d, (W - 20, y + 3), v, 11, anchor='ra')
        out = os.path.join(DnfWindowsTool.OUT, 'dnf_inventory.png')
        im.save(out)
        print('saved', out, im.size)
        return im

    @staticmethod
    def run(argv):
        # 原 __main__ 块
        os.makedirs(DnfWindowsTool.OUT, exist_ok=True)
        DnfWindowsTool.build_inventory_item_page()


# ============================================================================
# parse_ani.py → ParseAniTool（共享模块，被 gunner-anims/gunner-anims-rebuild/
#                 anim-delays/gunner-config 引用）
# ============================================================================

class ParseAniTool:
    """解析 DNF 二进制 .ani 文件，输出每帧的 IMG 路径 / imgParam / delay。

    格式参考:
    - dnf-like/src/tool/pvf/PvfAnimation.cpp（C++ 参考，SPECTRUM 未消费）
    - NeroBlackstone/dfo-npk-extractor-bun/src/pvf/decoders/ani-binary.ts（TS 参考，SPECTRUM=15B）
    原用法: python tools/dnf/parse_ani.py <file.ani>
    """

    # AnimationNodeType (PvfAnimation.h)
    LOOP = 0; SHADOW = 1; COORD = 3; IMAGE_RATE = 7; IMAGE_ROTATE = 8; RGBA = 9
    INTERPOLATION = 10; GRAPHIC_EFFECT = 11; DELAY = 12; DAMAGE_TYPE = 13
    DAMAGE_BOX = 14; ATTACK_BOX = 15; PLAY_SOUND = 16; PRELOAD = 17; SPECTRUM = 18
    SET_FLAG = 23; FLIP_TYPE = 24; LOOP_START = 25; LOOP_END = 26; CLIP = 27; OPERATION = 28

    # 全局参数区数据长度（TS 版 ani-binary.ts 确认）
    # LOOP/SHADOW=1B; COORD=2B; OPERATION=2B; SPECTRUM=15B(1+4+4+1+1+1+1+2); 其它=0B
    GLOBAL_PARAM_LEN = {LOOP: 1, SHADOW: 1, COORD: 2, OPERATION: 2, SPECTRUM: 15}

    NO_DATA_TYPES = {2, 4, 5, 6, DAMAGE_BOX, ATTACK_BOX, SPECTRUM, 19, 20, 21, 22, PRELOAD, LOOP_START}

    @staticmethod
    def parse_ani(data: bytes):
        pos = 0
        total = len(data)
        def r8():
            nonlocal pos;
            if pos >= total: raise EOFError("r8 oob")
            v = data[pos]; pos += 1; return v
        def r16():
            nonlocal pos
            if pos + 2 > total: raise EOFError("r16 oob")
            v = struct.unpack_from('<H', data, pos)[0]; pos += 2; return v
        def r32():
            nonlocal pos
            if pos + 4 > total: raise EOFError("r32 oob")
            v = struct.unpack_from('<i', data, pos)[0]; pos += 4; return v
        def r16s():
            nonlocal pos
            if pos + 2 > total: raise EOFError("r16s oob")
            v = struct.unpack_from('<h', data, pos)[0]; pos += 2; return v
        def rfloat():
            nonlocal pos
            if pos + 4 > total: raise EOFError("rfloat oob")
            v = struct.unpack_from('<f', data, pos)[0]; pos += 4; return v
        def rstr():
            nonlocal pos; n = r32(); s = data[pos:pos+n].decode('ascii', errors='replace'); pos += n; return s

        frames_count = r16()
        res_count = r16()
        sprites = []
        for _ in range(res_count):
            sprites.append(rstr().lower())
        params = r16()
        for _ in range(params):
            t = r16()
            pos += ParseAniTool.GLOBAL_PARAM_LEN.get(t, 0)

        frames = []
        for i in range(frames_count):
            try:
                boxes = r16()
                damage_boxes, attack_boxes = [], []
                for _ in range(boxes):
                    bt = r16()
                    box = [r32() for _ in range(6)]
                    (damage_boxes if bt == ParseAniTool.DAMAGE_BOX else attack_boxes).append(box)
                img_id = r16s()
                img_param = r16() if img_id >= 0 else 0
                x = r32()
                y = r32()
                delay = None
                sound = None
                flags = []
                # IMAGE RATE = 绘制缩放倍率（默认 1.0；如聚光 0.5 = 画成一半大），非锚点
                rx = 1.0
                ry = 1.0
                rotation = 0
                rgba = [255, 255, 255, 255]
                graphic_effect = 0
                flip_type = 0
                interpolation = False
                coord = 0  # COORD 坐标系选择子（默认 0）；可能改变 IMAGE POS 的参考原点
                prop_count = r16()
                for _ in range(prop_count):
                    pt = r16()
                    if pt in ParseAniTool.NO_DATA_TYPES:
                        continue
                    if pt == ParseAniTool.INTERPOLATION:
                        interpolation = bool(r8())
                    elif pt == ParseAniTool.LOOP or pt == ParseAniTool.SHADOW:
                        r8()
                    elif pt == ParseAniTool.COORD:
                        coord = r16()
                    elif pt == ParseAniTool.IMAGE_RATE:
                        rx = rfloat(); ry = rfloat()
                    elif pt == ParseAniTool.IMAGE_ROTATE:
                        # 实际ANI存IEEE754弧度（如-0.09），不能把位模式当int角度。
                        rotation = rfloat()
                    elif pt == ParseAniTool.RGBA:
                        rgba = [r8(), r8(), r8(), r8()]
                    elif pt == ParseAniTool.GRAPHIC_EFFECT:
                        item = r16()
                        graphic_effect = item
                        # EffectItem: MONOCHROME=5: 3×uint8; SPACEDISTORT=6: 2×uint16; 其余(0~4)不消费数据
                        if item == 5:
                            r8(); r8(); r8()
                        elif item == 6:
                            r16(); r16()
                    elif pt == ParseAniTool.DELAY:
                        delay = r32()
                    elif pt == ParseAniTool.FLIP_TYPE:
                        flip_type = r16()
                    elif pt == ParseAniTool.DAMAGE_TYPE:
                        r16()
                    elif pt == ParseAniTool.PLAY_SOUND:
                        n = r32()
                        if n > 0 and pos + n <= total:
                            sound = data[pos:pos + n].decode('ascii', errors='replace')
                        else:
                            sound = None
                        pos += n
                    elif pt == ParseAniTool.SET_FLAG:
                        flags.append(r32())
                    elif pt == ParseAniTool.LOOP_END:
                        r32()
                    elif pt == ParseAniTool.CLIP:
                        r16(); r16(); r16(); r16()
                    else:
                        print(f"  !! 未知属性类型 {pt} @ 帧 {i}", file=sys.stderr)
                        return sprites, frames
                frames.append({
                    'path': sprites[img_id] if 0 <= img_id < len(sprites) else '?',
                    'param': img_param, 'x': x, 'y': y, 'delay': delay, 'sound': sound,
                    'rx': rx, 'ry': ry, 'coord': coord,
                    'rotation': rotation, 'rgba': rgba, 'graphic_effect': graphic_effect,
                    'flip_type': flip_type,
                    'interpolation': interpolation,
                    'damage_box': damage_boxes, 'attack_box': attack_boxes,
                    'flags': flags,
                })
            except EOFError:
                break  # 文件比声明略短，返回已解析帧
        return sprites, frames

    @staticmethod
    def run(argv):
        if len(argv) < 1:
            print("用法: python tools/dnf/parse_ani.py <file.ani>"); sys.exit(1)
        data = open(argv[0], 'rb').read()
        sprites, frames = ParseAniTool.parse_ani(data)
        print(f"资源路径({len(sprites)}): {sprites}")
        print(f"帧数: {len(frames)}")
        for i, f in enumerate(frames[:40]):
            extra: str = f" sound={f['sound']!r}" if f.get('sound') else ""
            print(f"  [{i:3d}] {f['path']} param={f['param']} delay={f['delay']}ms ({1000/f['delay'] if f['delay'] else '?'}fps){extra}")


# ============================================================================
# build_gunner_anims.py → GunnerAnimsTool
# ============================================================================

class GunnerAnimsTool:
    """构建女枪手 anim_clips：解析基础状态对应的 .ani，输出 start/count/fps。

    用法: python tools/dnf/dnf_tools.py gunner-anims
    """
    ANI_DIR = r"C:/Workspace/game/神迹新生/客户端20260316/DNF/Script_extracted/character/gunner/atanimation"

    # 游戏状态 → 枪手 .ani 文件名（基础动作）
    STATE_MAP = {
        "Stay": "stay", "Move": "move", "Dash": "dash", "DashAttack": "dashattack",
        "Attack1": "attack1", "Attack2": "attack2", "Attack3": None,
        "Jump": "jump", "JumpAttack": "jumpattack", "Damage1": "damage1",
        "Damage2": "damage2", "Down": "down", "Overturn": "overturn",
        "Guard": "bulletguard", "Rest": "rest", "Sit": "sit",
    }

    # 循环类动画
    LOOP_ANIMS = {"Stay", "Move", "Dash", "Rest", "Sit"}

    # 多段组合动画：单个状态由多个 .ani 依次拼接（如跳攻 = ready+shoot+end）
    MULTI_PART = {
        "JumpAttack": ["jumpattackready", "jumpattackshoot", "jumpattackend"],
    }

    @staticmethod
    def build():
        clips = {}
        for state, ani_name in GunnerAnimsTool.STATE_MAP.items():
            if not ani_name:
                print(f"{state}: (未映射，枪手无 attack3)")
                continue
            # 多段组合：取多个 .ani 的全部帧合并计算区间
            ani_names = GunnerAnimsTool.MULTI_PART.get(state, [ani_name])
            frames_all = []
            for an in ani_names:
                p = os.path.join(GunnerAnimsTool.ANI_DIR, an + ".ani")
                if not os.path.exists(p):
                    print(f"{state} <- {an}.ani: (缺失)")
                    continue
                data = open(p, "rb").read()
                sprites, frames = ParseAniTool.parse_ani(data)
                frames_all.extend(frames)
            if not frames_all:
                print(f"{state}: 无帧")
                continue
            frames = frames_all
            params = [f["param"] for f in frames]
            delays = [f["delay"] for f in frames if f["delay"]]
            start = min(params)
            end = max(params)
            count = end - start + 1
            # fps：排除 DNF 的"停住"标记（delay>=1000ms，通常是末尾帧），取真实帧的均值
            real_delays = [d for d in delays if d < 1000]
            if real_delays and count > 1:
                fps = round(1000 / (sum(real_delays) / len(real_delays)), 2)
            else:
                fps = 8.0  # 1 帧动画或全 hold 时给默认
            # 帧是否连续（无缺口）
            contig = (count == len(set(params)))
            clip = {"dir": "basic/" + ani_name, "start": start, "count": count, "fps": fps,
                    "loop": state in GunnerAnimsTool.LOOP_ANIMS}
            clips[state] = clip
            print(f"{state} <- {ani_name}.ani: start={start} count={count} fps={fps} "
                  f"loop={clip['loop']} 连续={contig} (params {min(params)}..{max(params)})")
        return clips

    @staticmethod
    def run(argv):
        GunnerAnimsTool.build()


# ============================================================================
# rebuild_gunner_anims.py → GunnerAnimsRebuildTool
# ============================================================================

class GunnerAnimsRebuildTool:
    """按 atgunner.chr 的完整动画集重建女枪 anim_clips。
    逐帧序列模型：每个动画 = body 帧序列(含复用) + 每帧时长(含 hold)，严格按 .ani 原文件。
    用法: python tools/dnf/dnf_tools.py gunner-anims-rebuild
    """
    ANI_DIR = r"C:/Workspace/game/神迹新生/客户端20260316/DNF/Script_extracted/character/gunner/atanimation"
    CHR_DUMP = r"C:/Workspace/4dev/godot/godot-demo/tools/dnf/atgunner_chr_full.txt"
    GUNNER_JSON = r"C:/Workspace/4dev/godot/godot-demo/main/player/Gunner_female/Gunner_female.json"

    # 基础状态 -> 单 .ani 文件（严格按原文件）
    BASIC_SINGLE = {
        "Attack1": "attack1", "Attack2": "attack2",
        "Stay": "stay", "Move": "move", "Dash": "dash", "DashAttack": "dashattack",
        "Jump": "jump", "Damage1": "damage1", "Damage2": "damage2",
        "Down": "down", "Overturn": "overturn", "Guard": "bulletguard",
        "Rest": "rest", "Sit": "sit",
    }
    # 多段组合：JumpAttack = ready+shoot+end（.chr etc motion 归为一组）
    BASIC_MULTI = {
        "JumpAttack": ["jumpattackready", "jumpattackshoot", "jumpattackend"],
    }
    LOOP_ANIMS = {"Stay", "Move", "Dash", "Rest", "Sit"}

    @staticmethod
    def read_frames(ani_name):
        p = os.path.join(GunnerAnimsRebuildTool.ANI_DIR, ani_name + ".ani")
        if not os.path.exists(p):
            return None
        data = open(p, "rb").read()
        sprites, frames = ParseAniTool.parse_ani(data)
        return (sprites, frames) if frames else None

    @staticmethod
    def make_clip(ani_names, loop, image_pos):
        """拼出动画 clip —— 全部用简单模型 start/count/fps。"""
        seq, raw_durs = [], []
        for a in ani_names:
            r = GunnerAnimsRebuildTool.read_frames(a)
            if not r:
                return None
            for f in r[1]:
                seq.append(f["param"])
                raw_durs.append(f["delay"] if f["delay"] else 1000)
        # fps = 平均真实帧率（排除 hold 不计入，仅作 SpriteFrames 基准）
        real = [d for d in raw_durs if d < 1000]
        fps = round(1000 / (sum(real) / len(real)), 2) if real and len(seq) > 1 else 8.0
        return {
            "dir": "basic/" + ani_names[0],
            "start": min(seq),
            "count": max(seq) - min(seq) + 1,
            "fps": fps,
            "loop": loop,
            "image_pos": image_pos,
        }

    @staticmethod
    def run(argv):
        t = open(GunnerAnimsRebuildTool.CHR_DUMP, encoding="utf-8").read()
        etc_m = re.search(r'\[node\] etc motion\n(.*?)(?=\n\s*\[node\])', t, re.S)
        etc_anis = re.findall(r'str\[\d+\]=atanimation/(\w+)\.ani', etc_m.group(1)) if etc_m else []
        etc_anis = list(dict.fromkeys(etc_anis))

        clips = {}

        # 基础状态（严格按原 .ani 单文件）
        for state, a in GunnerAnimsRebuildTool.BASIC_SINGLE.items():
            c = GunnerAnimsRebuildTool.make_clip([a], state in GunnerAnimsRebuildTool.LOOP_ANIMS, [-238, -327])
            if c:
                clips[state] = c
                print(f"{state}: {('frames='+str(c['frames'])) if 'frames' in c else ('start='+str(c['start'])+' count='+str(c['count']))}")

        # JumpAttack 多段
        c = GunnerAnimsRebuildTool.make_clip(GunnerAnimsRebuildTool.BASIC_MULTI["JumpAttack"], False, [-238, -327])
        if c:
            clips["JumpAttack"] = c
            print(f"JumpAttack: {('frames='+str(c['frames'])) if 'frames' in c else ('start='+str(c['start'])+' count='+str(c['count']))}")

        # etc motion 里引用 gg_body 的动画（单文件逐帧）
        skip = set(GunnerAnimsRebuildTool.BASIC_SINGLE.values()) | {"jumpattackready", "jumpattackshoot", "jumpattackend"}
        for a in etc_anis:
            if a in skip or a in ("attack1", "attack2", "jumpattack"):
                continue
            r = GunnerAnimsRebuildTool.read_frames(a)
            if not r:
                continue
            if not r[0] or "gg_body" not in r[0][0]:
                continue
            c = GunnerAnimsRebuildTool.make_clip([a], False, [-238, -327])
            if c:
                clips[a] = c

        d = json.load(open(GunnerAnimsRebuildTool.GUNNER_JSON, encoding="utf-8-sig"))
        d["anim_clips"] = clips
        json.dump(d, open(GunnerAnimsRebuildTool.GUNNER_JSON, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        print(f"\n完成: anim_clips 共 {len(clips)} 个动画")


# ============================================================================
# add_anim_delays.py → AnimDelaysTool
# ============================================================================

class AnimDelaysTool:
    """给三个角色(GhostKnight_male/female、Gunner_female)的 anim_clips 补充每帧 delay 数组。

    delay[i] = body 帧 (start+i) 在对应 .ani 里所有条目的延迟之和（每条 hold 上限 1s）。
    用法: python tools/dnf/dnf_tools.py anim-delays
    """
    BASE = r"C:/Workspace/game/神迹新生/客户端20260316/DNF/Script_extracted/character"
    PROJ = r"C:/Workspace/4dev/godot/godot-demo/main/player"
    HOLD_CAP_MS = 1000

    # 角色 -> (json 路径, .ani 目录)
    CHARACTERS = {
        "GhostKnight_male":   (f"{PROJ}/GhostKnight_male/GhostKnight_male.json",   f"{BASE}/swordman/animation"),
        "GhostKnight_female": (f"{PROJ}/GhostKnight_female/GhostKnight_female.json", f"{BASE}/swordman/atanimation"),
        "Gunner_female":      (f"{PROJ}/Gunner_female/Gunner_female.json",          f"{BASE}/gunner/atanimation"),
    }

    @staticmethod
    def ani_name_from_dir(d: str) -> str:
        """dir 如 'basic/Stay' → 'stay'（.ani 文件名去扩展名、小写）。"""
        if not d:
            return ""
        return d.replace("\\", "/").split("/")[-1].lower()

    @staticmethod
    def compute_delays(ani_path, start, count):
        """返回 [start..start+count-1] 每个 body 帧的延迟(ms)数组。
        帧延迟 = .ani 里该 param 所有条目的 delay 之和，每条 hold 上限 HOLD_CAP_MS。
        """
        if not os.path.exists(ani_path):
            return None
        data = open(ani_path, "rb").read()
        try:
            sprites, frames = ParseAniTool.parse_ani(data)
        except Exception:
            return None
        per_frame = {}
        for f in frames:
            p = f["param"]
            d = f["delay"] if f["delay"] else 100
            d = min(d, AnimDelaysTool.HOLD_CAP_MS)  # hold 上限 1s
            per_frame[p] = per_frame.get(p, 0) + d
        result = []
        for i in range(count):
            idx = start + i
            result.append(per_frame.get(idx, 100))  # 缺失帧给默认 100ms
        return result

    @staticmethod
    def run(argv):
        for char, (json_path, ani_dir) in AnimDelaysTool.CHARACTERS.items():
            d = json.load(open(json_path, encoding="utf-8-sig"))
            clips = d.get("anim_clips", {})
            added = 0
            missing = []
            for key, clip in clips.items():
                ani_name = AnimDelaysTool.ani_name_from_dir(clip.get("dir", ""))
                start = clip.get("start", 0)
                count = clip.get("count", 0)
                if count <= 0 or not ani_name:
                    missing.append(f"{key}(无dir/start)")
                    continue
                delays = AnimDelaysTool.compute_delays(f"{ani_dir}/{ani_name}.ani", start, count)
                if delays is None:
                    missing.append(f"{key}({ani_name}.ani缺失)")
                    continue
                clip["delay"] = delays
                added += 1
            json.dump(d, open(json_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
            print(f"{char}: 加了 delay 的 {added}/{len(clips)} 个, 缺 {missing[:5]}")
            # 抽查
            for k in ["Attack1", "Stay", "Move"]:
                c = clips.get(k)
                if c and "delay" in c:
                    print(f"  {k}: start={c['start']} count={c['count']} delay={c['delay']}")


# ============================================================================
# build_gunner_config.py → GunnerConfigTool
# ============================================================================

class GunnerConfigTool:
    """构建女枪手游戏配置：Gunner_female.json + equip/*.json。

    - anim_clips 从 atanimation/*.ani 解析（gg_body 装备版）
    - body_coords 从提取的 body_coords.json
    - equipment 引用默认套装（0000）
    用法: python tools/dnf/dnf_tools.py gunner-config
    """
    CHAR = "Gunner_female"
    ANI_DIR = r"C:/Workspace/game/神迹新生/客户端20260316/DNF/Script_extracted/character/gunner/atanimation"
    PROJ = r"C:/Workspace/4dev/godot/godot-demo"
    ASSET_DIR = f"res://assets/dnf/{CHAR}/"

    # 套装 → 层 → layer_variation（z 序，低=底层）
    LAYER_VARIATION = {"a": 1800, "b": 900, "c": 2300, "d": 2500}

    @staticmethod
    def build_anim_clips():
        clips = {}
        for state, ani_name in GunnerAnimsTool.STATE_MAP.items():
            if not ani_name:
                continue
            p = os.path.join(GunnerConfigTool.ANI_DIR, ani_name + ".ani")
            if not os.path.exists(p):
                print(f"  [缺] {state} <- {ani_name}.ani")
                continue
            _, frames = ParseAniTool.parse_ani(open(p, 'rb').read())
            if not frames:
                continue
            params = [f['param'] for f in frames]
            delays = [f['delay'] for f in frames if f['delay']]
            start, end = min(params), max(params)
            count = end - start + 1
            real = [d for d in delays if d < 1000]
            fps = round(1000 / (sum(real) / len(real)), 2) if real and count > 1 else 8.0
            clips[state] = {
                "dir": "basic/" + ani_name,
                "start": start, "count": count, "fps": fps,
                "loop": state in GunnerAnimsTool.LOOP_ANIMS,
            }
        return clips

    @staticmethod
    def build_equip_json():
        """从提取的目录结构生成 equip/{part}.json（包含 base + 全部觉醒套装）"""
        for part in ["coat", "cap", "hair", "face", "neck", "pants", "belt", "shoes"]:
            part_root = os.path.join(GunnerConfigTool.PROJ, f"assets/dnf/{GunnerConfigTool.CHAR}/equipment/{part}")
            if not os.path.isdir(part_root):
                continue
            data = {}
            for set_id in sorted(os.listdir(part_root)):
                set_dir = os.path.join(part_root, set_id)
                if not os.path.isdir(set_dir):
                    continue
                layers = {}
                for layer in sorted(os.listdir(set_dir)):
                    coords = os.path.join(set_dir, f"{layer}_coords.json")
                    frames = os.path.join(set_dir, layer)
                    if not os.path.isdir(frames) or not os.path.isfile(coords):
                        continue
                    layers[layer] = {
                        "frames_dir": f"{GunnerConfigTool.ASSET_DIR}equipment/{part}/{set_id}/{layer}/",
                        "coords_path": f"{GunnerConfigTool.ASSET_DIR}equipment/{part}/{set_id}/{layer}_coords.json",
                        "layer_variation": GunnerConfigTool.LAYER_VARIATION.get(layer, 1000),
                    }
                if layers:
                    data[set_id] = {"id": set_id, "name": set_id, "equ_path": "", "layers": layers}
            if not data:
                continue
            out = os.path.join(GunnerConfigTool.PROJ, f"main/player/{GunnerConfigTool.CHAR}/equip/{part}.json")
            os.makedirs(os.path.dirname(out), exist_ok=True)
            with open(out, 'w', encoding='utf-8') as f:
                json.dump(data, f, ensure_ascii=False, indent=2)
            print(f"  equip/{part}.json: {list(data)}")

    @staticmethod
    def run(argv):
        print("=== 1. anim_clips ===")
        clips = GunnerConfigTool.build_anim_clips()
        for k, v in clips.items():
            print(f"  {k}: start={v['start']} count={v['count']} fps={v['fps']}")

        print("=== 2. body_coords ===")
        body_coords = json.load(open(os.path.join(
            GunnerConfigTool.PROJ, f"assets/dnf/{GunnerConfigTool.CHAR}/equipment/skin/body/body_coords.json"), encoding='utf-8'))['frames']
        print(f"  body_coords: {len(body_coords)} 帧")

        print("=== 3. equip JSON ===")
        GunnerConfigTool.build_equip_json()

        print("=== 4. Gunner_female.json ===")
        config = {
            "character_id": "f_gunner",
            "label": "女枪手",
            "config": {
                "character_id": "f_gunner",
                "stats_path": f"res://main/player/{GunnerConfigTool.CHAR}/{GunnerConfigTool.CHAR}_base.tres",
                "asset_dir": GunnerConfigTool.ASSET_DIR,
                "attack_frame_config_path": "res://config/gunner_attack_frames.json",
                "params": {
                    "speed": 320.0, "dash_speed": 560.0, "jump_height": 80.0,
                    "jump_duration": 0.55, "attack_combo_window": 0.3, "combo_count": 2,
                },
                "collision": {
                    "size": [28, 64], "hitbox_size": [55, 38], "hitbox_offset": [40, -30],
                },
                "visual": {
                    "body_dir": f"{GunnerConfigTool.ASSET_DIR}equipment/skin/body/",
                    "shadow_scale": [0.55, 0.25], "shadow_modulate": [0, 0, 0, 0.3],
                    "animated_sprite_offset": [0, -40], "shadow_position": [0, 16],
                },
                "state_animations": {
                    "IDLE": "Stay", "MOVE": "Move", "MOVE_RUNNING": "Dash", "DASH": "Dash",
                    "ATTACK_1": "Attack1", "ATTACK_2": "Attack2",
                    "JUMP": "Jump", "JUMP_ATTACK": "JumpAttack",
                    "DAMAGE": "Damage1", "DOWN": "Down", "DEAD": "Down",
                    "GUARD": "Guard", "REST": "Rest", "SIT": "Sit",
                },
                "state_audio": {},
                "use_equip": True,
                "equipment": {
                    "skin": "body",
                    "coat": "gg_coat0000", "cap": "gg_cap0000", "hair": "gg_hair0000",
                    "face": "", "neck": "", "pants": "gg_pants0000", "belt": "",
                    "shoes": "gg_shoes0000", "weapon": "", "growtype": "",
                },
                # 外观预置（default + 4 子职业觉醒套），像男女鬼剑士那样供切换
                "枪手": {
                    "coat": "gg_coat0000", "cap": "gg_cap0000", "hair": "gg_hair0000",
                    "face": "", "neck": "", "pants": "gg_pants0000", "belt": "",
                    "shoes": "gg_shoes0000", "weapon": "", "growtype": "",
                },
                "戰爭女神": {  # 漫游枪手
                    "coat": "gg_coat8800", "cap": "gg_cap9900", "hair": "gg_hair8400",
                    "face": "gg_face7700", "neck": "gg_neck8600", "pants": "gg_pants8600",
                    "belt": "gg_belt7200", "shoes": "gg_shoes8000", "weapon": "", "growtype": "",
                },
                "機械之心": {  # 机械师
                    "coat": "gg_coat8500", "cap": "gg_cap9600", "hair": "gg_hair8100",
                    "face": "gg_face7400", "neck": "gg_neck8300", "pants": "gg_pants8300",
                    "belt": "gg_belt6900", "shoes": "gg_shoes7700", "weapon": "", "growtype": "",
                },
                "沾血薔薇": {  # 弹药专家
                    "coat": "gg_coat8900", "cap": "gg_cap10000", "hair": "gg_hair8500",
                    "face": "gg_face7800", "neck": "gg_neck8700", "pants": "gg_pants8700",
                    "belt": "gg_belt7300", "shoes": "gg_shoes8100", "weapon": "", "growtype": "",
                },
                "重炮掌控者": {  # 枪炮师
                    "coat": "gg_coat8600", "cap": "gg_cap9700", "hair": "gg_hair8200",
                    "face": "gg_face7500", "neck": "gg_neck8400", "pants": "gg_pants8400",
                    "belt": "gg_belt7000", "shoes": "gg_shoes7800", "weapon": "", "growtype": "",
                },
            },
            "anim_clips": clips,
            "body_coords": body_coords,
            "attack_frames": {},
        }
        out = os.path.join(GunnerConfigTool.PROJ, f"main/player/{GunnerConfigTool.CHAR}/{GunnerConfigTool.CHAR}.json")
        with open(out, 'w', encoding='utf-8') as f:
            json.dump(config, f, ensure_ascii=False, indent=1)
        print(f"  已写 {out}")


# ============================================================================
# resolve_links.py → ResolveLinksTool
# ============================================================================

class ResolveLinksTool:
    """解析 DNF IMG coords 的 LINK 结构：link 帧复用被引用帧的坐标。

    img_to_png 已导出逐帧 PNG，这里只处理 coords：把 {"link":N} 的帧坐标
    替换为被引用帧（N）的坐标，输出解析后的 coords JSON。

    用法: python tools/dnf/dnf_tools.py resolve-links <coords.json> <输出.json>
    """

    @staticmethod
    def resolve(coords_path: str, out_path: str):
        coords = json.load(open(coords_path, encoding='utf-8'))
        frames = coords.get('frames', [])
        resolved = []
        link_count = 0
        for i, fr in enumerate(frames):
            if isinstance(fr, dict) and 'link' in fr:
                src = int(fr['link'])
                if 0 <= src < len(resolved):
                    resolved.append(dict(resolved[src]))
                else:
                    resolved.append({'x': 0, 'y': 0, 'w': 0, 'h': 0})
                link_count += 1
            else:
                resolved.append(dict(fr) if isinstance(fr, dict) else {'x': 0, 'y': 0, 'w': 0, 'h': 0})
        with open(out_path, 'w', encoding='utf-8') as f:
            json.dump({"count": len(resolved), "frames": resolved}, f)
        print(f"解析 {len(resolved)} 帧 coords, link {link_count} 处 -> {out_path}")
        return link_count

    @staticmethod
    def run(argv):
        if len(argv) < 2:
            print("用法: resolve_links.py <coords.json> <输出.json>")
            sys.exit(1)
        ResolveLinksTool.resolve(argv[0], argv[1])


# ============================================================================
# parse_ptl.py → ParsePtlTool
# ============================================================================

class ParsePtlTool:
    """解析 DNF 二进制 .ptl 粒子文件，输出完整参数（段名 + 值）。

    格式参考 NeroBlackstone/dfo-npk-extractor-bun：
    - ScriptFile: [B0 D0 魔数][每 5 字节一个 token: type(1B) + value(int32LE)]
    - type 5/6/7/8/10 = stringtable.bin 字符串索引；2/3 = 整数；4 = float
    - 段结构: [名称] 值... [/名称]

    用法: python tools/dnf/dnf_tools.py parse-ptl <file.ptl>
    """
    STR_TABLE = STRING_TABLE_BIN

    @staticmethod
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

    @staticmethod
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

    @staticmethod
    def run(argv):
        # 原 __main__ 块（sys.stdout reconfigure 已收敛到总 main()）
        if len(argv) < 1:
            print("用法: python tools/dnf/parse_ptl.py <file.ptl>"); sys.exit(1)
        table = ParsePtlTool.load_string_table(ParsePtlTool.STR_TABLE)
        print(f"stringtable: {len(table)} 条")
        data = open(argv[0], "rb").read()
        nodes = ParsePtlTool.parse_ptl(data, table)
        import json
        print(json.dumps(nodes, ensure_ascii=False, indent=1))


# ============================================================================
# map_skill_sounds.py → MapSkillSoundsTool（⚠️ DEPRECATED 废弃脚本，保留备查：
#   产物 config/audio_map.json 已随 AudioManager 重构删除（05129b0），勿再运行）
# ============================================================================

class MapSkillSoundsTool:
    """?????? v2?.skl ??? -> ?? effect ?? ogg ?????

    ⚠️ DEPRECATED: 本脚本已废弃（产物已删），仅保留备查。（合并时标注）

    v2 ??:
    1. ?? [active] ???????????/??/cancel ???????
    2. ????: ? swordman_/atswordman_/gunner_ ???? ex/exp/at/vs ??
    3. ??? ogg ?????
    4. ?????

    ??: ?? assets/skills/{??}_skills.json ? sound ??
    """
    # ⚠️ 原 PROJ 推导表达式原样保留（自 tools/dnf/ 上推两级 → tools/，历史行为；
    #   与公共 PLAYER_DIR（项目根/main/player）不同值，不得强并）
    PROJ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    PLAYER_DIR = os.path.join(PROJ, "main", "player")
    # 角色: 目录名 → 文件名前缀（直接读写运行时 _skills.json）
    CHARS_DIR = {
        "swordman": ("GhostKnight_male", "GhostKnight_male"),
        "atswordman": ("GhostKnight_female", "GhostKnight_female"),
        "atgunner": ("Gunner_female", "Gunner_female"),
    }

    SOUND_SRC = {
        "swordman": "C:/Workspace/4dev/godot/godot-demo/main/player/GhostKnight_male/sound/effect",   # 86幻境 sounds_char_swordman_effect.npk（375 个）
        "atswordman": "C:/Workspace/4dev/godot/godot-demo/main/player/GhostKnight_female/sound/effect",  # sounds_char_swordman_f_effect.npk
        "atgunner": "C:/Workspace/4dev/godot/godot-demo/main/player/Gunner_female/sound/effect",          # sounds_char_gunner_f_effect.npk
    }

    NO_SOUND_KEYWORDS = [
        "cancel", "mastery", "powerup", "tolerance", "criticalhit", "backattack",
        "defence", "attackup", "defense", "maxup", "regenerate", "regenrate",
        "fastequip", "mysticequip", "equip", "throwmastery", "jump", "durability",
        "statusup", "experienceup", "conversion", "dollmaking", "disjoint",
        "alchemy", "compound", "latent", "backstep", "quickstanding",
        "opendisjointshop", "latentability", "superarmor", "weaponcombo",
        "enchant", "throwitem", "physical", "magical", "element", "stuckup",
        "flowmindpowerup", "bleedingmastery", "overpace", "fullbody", "status",
        "evolve", "professional", "trace", "greed", "vintage", "oldfashioned",
        "scaffold", "rapidstep", "budclimb", "nearblow", "drawsword", "backstepcutter",
    ]

    ALIASES = {
        "guard": "guard", "tripleslash": "tripleslash", "ghoststep": "ghostgate",
        "ghostrelease": "ghostgate", "normalwave": "wave", "releasewave": "wave",
        "icewave": "icewave", "firewave": "firewave", "sacrifice": "sacri",
        "khazan": "khazan", "saya": "saya", "bremen": "bremen",
        "upperslash": "upper", "bloodblast": "bloodblast", "hardattack": "hardattack",
        "darkfriendship": "dark", "tombstonerain": "tombstone",
        "whiteghostslash": "whiteghost", "illusionslash": "illusionslash",
        "momentaryslash": "momentary", "bloodsword": "bloodsword",
        "gorecross": "gorecross", "hitback": "hitback", "outragebreak": "outrage",
        "frenzy": "frenzy", "rapidmoveslash": "rapidmove", "bloodyrave": "bloodyrave",
        "bloodyvigorous": "bloody", "kalla": "kalla", "mindflash": "mindflash",
        "chargecrash": "chargecrash", "hopsmash": "hopsmash", "vaneslash": "vaneslash",
        "grabblastblood": "grabblast", "hundredsword": "hundredsword",
        "hellbenter": "hellbenter", "keiga": "keiga", "burster": "burster",
        "blache": "blache", "defaneblood": "defaneblood", "ashenfork": "ashenfork",
        "epidemicrasa": "epidemic", "bloodboom": "bloodboom",
        "slashofboom": "slashofboom", "handlingsword": "handling",
        "grandwave": "grandwave", "wavespinarea": "wavespin",
        "standalonewave": "standalone", "tombstoneswamp": "tombstone",
        "gigablade": "gigablade", "shadowbinding": "shadow", "shadowharvest": "shadow",
        "shadowhiding": "shadow", "shadowpuppet": "shadow", "snakeshadow": "snake",
        "souldrain": "souldrain", "innerblade": "innerblade",
        "illusionblade": "illusion", "bladesoul": "bladesoul",
        "blendingpain": "blending", "buckshot": "buckshot", "darkstrike": "dark",
        "devilslash": "devil", "excalibur": "excalibur", "halfmoon": "halfmoon",
        "moonlightslash": "moonlight", "mountaincrash": "mountaincrash",
        "shatteredglass": "shattered", "spinslash": "spin", "starfall": "starfall",
        "thunderslash": "thunder", "wildflower": "wildflower",
        "liftslash": "liftslash", "changesword": "change", "clawblade": "claw",
        "deadlycape": "deadlycape", "destroyer": "destroyer", "doomsday": "doomsday",
        "earthpressure": "earthpressure", "fivecircle": "fivecircle",
        "flowerbladedance": "flower", "gigaslash": "giga", "groupdance": "groupdance",
        "hermittriplestep": "hermit", "immolation": "immolation", "jihad": "jihad",
        "laevateinn": "laevateinn", "magicswordshoot": "magicsword",
        "overblowslash": "overblow", "punishment": "punishment", "ragnarok": "ragnarok",
        "shadowlancer": "shadowlance", "showdown": "showdown", "soarcut": "soarcut",
        "splitdemonsword": "splitdemon", "ultimateblade": "ultimate",
        "vespers": "vespers", "weaponcombo": "weaponcombo", "whipswordbal": "whip",
        "wildwhip": "wildwhip", "drawsword": "drawsword",
    }

    @staticmethod
    def norm(name: str) -> str:
        n = name.lower()
        for pfx in ["swordman_", "atswordman_", "atgunner_", "gunner_"]:
            if n.startswith(pfx):
                n = n[len(pfx):]
                break
        n = re.sub(r"(ex|exp|vs)\d*$", "", n)
        n = re.sub(r"[\s_\-.]", "", n)
        return n

    @staticmethod
    def match_sound(skl_name: str, ogg_names: list, aliases: dict):
        base = os.path.basename(skl_name).replace(".skl", "")
        n = MapSkillSoundsTool.norm(base)
        if not n:
            return None
        for ogg in ogg_names:
            on = MapSkillSoundsTool.norm(ogg.split("/")[-1])
            if on.startswith(n) and len(on) > len(n):
                return ogg.split("/")[-1]
        if n in aliases:
            alias = aliases[n]
            for ogg in ogg_names:
                on = MapSkillSoundsTool.norm(ogg.split("/")[-1])
                if on.startswith(alias) and len(on) > len(alias):
                    return ogg.split("/")[-1]
        for ogg in ogg_names:
            on = MapSkillSoundsTool.norm(ogg.split("/")[-1])
            if n and n in on and len(on) > len(n):
                return ogg.split("/")[-1]
        return None

    @staticmethod
    def run(argv):
        for char, (char_dir, char_name) in MapSkillSoundsTool.CHARS_DIR.items():
            json_path = os.path.join(MapSkillSoundsTool.PLAYER_DIR, char_dir, char_name + "_skills.json")
            d = json.load(open(json_path, encoding="utf-8"))
            src = MapSkillSoundsTool.SOUND_SRC[char]
            if not os.path.isdir(src):
                print("?? %s ???????: %s" % (char, src))
                continue
            ogg_names = sorted(f for f in os.listdir(src) if f.endswith(".ogg"))
            print("=== %s: %d ? effect ogg ===" % (char, len(ogg_names)))

            active_total = 0
            matched = 0
            nomatch = []
            for k, v in d.items():
                v["sound"] = None
                if v.get("type") != "[active]":
                    continue
                active_total += 1
                base = os.path.basename(k).lower()
                if any(kw in base for kw in MapSkillSoundsTool.NO_SOUND_KEYWORDS):
                    continue
                sound = MapSkillSoundsTool.match_sound(k, ogg_names, MapSkillSoundsTool.ALIASES)
                v["sound"] = sound
                if sound:
                    matched += 1
                else:
                    nomatch.append(k)

            with open(json_path, "w", encoding="utf-8") as f:
                json.dump(d, f, ensure_ascii=False, indent=1)
            print("  active %d ?, ?? %d, ??? %d" % (active_total, matched, len(nomatch)))
            if nomatch:
                print("  ?????: %s" % nomatch[:15])


# ============================================================================
# inject_skills.py → InjectGrowtypeTool / InjectBalanceTool / InjectSoundIdsTool
# （三合一入口平铺拆分；pvfUtility 公共拉取函数归 InjectGrowtypeTool，
#   InjectBalanceTool 跨类引用）
# ============================================================================

class InjectGrowtypeTool:
    """inject_skills.py growtype 子命令 — 技能转职归属注入：
    .skl [growtype maximum level] → growtype/growtype_max_level 字段
    （值>0 的槽索引 = 该转职可学，0=基础职业）

    依赖: 需先启动 pvfUtility（HTTP localhost:27000）。
    用法: python tools/dnf/dnf_tools.py inject-growtype
    """
    CHARS = [
        ("swordman", "GhostKnight_male", "GhostKnight_male"),
        ("atswordman", "GhostKnight_female", "GhostKnight_female"),
        ("atgunner", "Gunner_female", "Gunner_female"),
    ]
    BATCH = 60
    TIMEOUT = 60

    # ---------- pvfUtility 公共拉取（原 inject_skills.py 公共段，balance 子命令跨类复用） ----------

    @staticmethod
    def get_file_list(char_dir: str) -> list:
        r = requests.get(f"{PVF_BASE_URL}/GetFileList",
                         params={"dirName": f"skill/{char_dir}", "returnType": 1}, timeout=InjectGrowtypeTool.TIMEOUT)
        r.raise_for_status()
        return [ln.strip() for ln in str(r.json()["Data"]).splitlines() if ln.strip()]

    @staticmethod
    def get_file_contents(paths: list) -> dict:
        r = requests.post(f"{PVF_BASE_URL}/GetFileContents",
                          json={"FileList": paths, "UseCompatibleDecompiler": False}, timeout=InjectGrowtypeTool.TIMEOUT)
        r.raise_for_status()
        return r.json()["Data"]["FileContentData"]

    @staticmethod
    def fetch_skill_texts(char_dir: str, label: str) -> dict:
        """分批拉取 skill/{char_dir} 全部 .skl 明文 → {path: text}。"""
        paths = InjectGrowtypeTool.get_file_list(char_dir)
        print(f"=== {label}: {len(paths)} 个 .skl ===")
        out = {}
        for i in range(0, len(paths), InjectGrowtypeTool.BATCH):
            batch = paths[i:i + InjectGrowtypeTool.BATCH]
            try:
                contents = InjectGrowtypeTool.get_file_contents(batch)
            except Exception as e:
                print(f"  批次失败: {e}")
                continue
            for p in batch:
                text = contents.get(p)
                if text:
                    out[p] = text
            time.sleep(0.2)
        return out

    # ---------- growtype ----------

    @staticmethod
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

    @staticmethod
    def run(argv):
        for char_dir, player_dir, player_name in InjectGrowtypeTool.CHARS:
            json_path = os.path.join(PLAYER_DIR, player_dir, player_name + "_skills.json")
            sk = json.load(open(json_path, encoding="utf-8"))
            texts = InjectGrowtypeTool.fetch_skill_texts(char_dir, player_name)
            growtype_map = {p: gt for p, t in texts.items() if (gt := InjectGrowtypeTool.parse_growtype(t))}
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


class InjectBalanceTool:
    """inject_skills.py balance 子命令 — 平衡数据 + 指令序列注入：
    .skl [dungeon] 段 → mp_cost/cooldown/level_info；
    command 文本 → command_seq {"dirs": ["R","L","R"], "key": "Z"}
    （→↑↓← 映射 R/U/D/L；按住/动作中/被攻击中等特殊指令置空）

    依赖: 需先启动 pvfUtility（HTTP localhost:27000）。
    用法: python tools/dnf/dnf_tools.py inject-balance
    """

    # ---------- balance ----------

    @staticmethod
    def parse_balance(text: str) -> dict:
        """副本段覆盖公共值，隔离 PvP；保留等级表全部列，不让内层结束标签退出副本。"""
        groups = {"common": {}, "dungeon": {}}
        modes = {"dungeon", "pvp", "death tower", "warroom"}
        wanted = {"consume MP", "cool time", "cooltime level info", "level info"}
        mode = "common"
        field = ""
        for line in text.splitlines():
            value = line.split("//", 1)[0].strip()
            if not value:
                continue
            if value.startswith("[") and value.endswith("]"):
                tag = value[1:-1].strip()
                field = ""
                if tag in modes:
                    mode = tag
                elif tag.startswith("/") and tag[1:] in modes:
                    mode = "common"
                elif tag in wanted and mode in groups:
                    field = tag
                    groups[mode][field] = []
                continue
            if field:
                groups[mode][field].extend(value.replace("`", "").split())
        return {**groups["common"], **groups["dungeon"]}

    @staticmethod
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

    @staticmethod
    def to_int(v):
        try:
            return int(float(v))
        except (TypeError, ValueError):
            return None

    @staticmethod
    def first_level_cooldown_ms(balance):
        """工程取值统一为首级；流心等技能的冷却在等级表指定列，不在 [cool time]。"""
        direct = balance.get("cool time", [])
        if direct:
            return InjectBalanceTool.to_int(direct[0])
        columns = balance.get("cooltime level info", [])
        rows = balance.get("level info", [])
        if not columns or not rows:
            return None
        index = InjectBalanceTool.to_int(columns[0])
        width = InjectBalanceTool.to_int(rows[0])
        if index is None or width is None or not 0 <= index < width or len(rows) <= index + 1:
            return None
        return InjectBalanceTool.to_int(rows[index + 1])

    @staticmethod
    def run(argv):
        for char_dir, player_dir, player_name in InjectGrowtypeTool.CHARS:
            json_path = os.path.join(PLAYER_DIR, player_dir, player_name + "_skills.json")
            sk = json.load(open(json_path, encoding="utf-8"))
            texts = InjectGrowtypeTool.fetch_skill_texts(char_dir, player_name)
            balance = {p: b for p, t in texts.items() if (b := InjectBalanceTool.parse_balance(t))}
            print(f"  提取平衡数据 {len(balance)} 个技能")

            # 注入
            mp_n = cd_n = cmd_n = 0
            for key, v in sk.items():
                b = balance.get(key)
                if b:
                    mp = InjectBalanceTool.to_int(b.get("consume MP", [None])[0]) if b.get("consume MP") else None
                    cd = InjectBalanceTool.first_level_cooldown_ms(b)
                    if mp is not None:
                        v["mp_cost"] = mp
                        mp_n += 1
                    if cd is not None:
                        v["cooldown"] = cd / 1000.0
                        cd_n += 1
                    if "level info" in b:
                        v["level_info"] = [InjectBalanceTool.to_int(x) for x in b["level info"]]
                parsed = InjectBalanceTool.parse_command(v.get("command") or "")
                if parsed:
                    v["command_seq"] = {"dirs": parsed[0], "key": parsed[1]}
                    cmd_n += 1
                else:
                    v["command_seq"] = None
            with open(json_path, "w", encoding="utf-8") as f:
                json.dump(sk, f, ensure_ascii=False, indent=1)
            print(f"  mp_cost {mp_n} / cooldown {cd_n} / command_seq {cmd_n} 注入完成")


class InjectSoundIdsTool:
    """inject_skills.py sound-ids 子命令 — audio.xml 权威音效 ID 注入：
    <EFFECT FILE ID> 按 sound 文件名匹配 → sound_id 字段

    用法: python tools/dnf/dnf_tools.py inject-sound-ids
    """

    @staticmethod
    def run(argv):
        raw = open(AUDIO_XML_PATH, encoding="utf-8").read()
        # 文件名（小写）→ ID
        file_to_id = {}
        for f, i in re.findall(r'<EFFECT[^>]*FILE="([^"]+)"[^>]*ID="([^"]+)"[^>]*/>', raw):
            file_to_id[f.replace("\\", "/").split("/")[-1].lower()] = i

        for c in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
            path = os.path.join(PLAYER_DIR, c, c + "_skills.json")
            sk = json.load(open(path, encoding="utf-8"))
            total = hit = 0
            for v in sk.values():
                s = v.get("sound")
                if not s:
                    continue
                total += 1
                sid = file_to_id.get(s.lower())
                if sid:
                    v["sound_id"] = sid
                    hit += 1
            with open(path, "w", encoding="utf-8") as f:
                json.dump(sk, f, ensure_ascii=False, indent=1)
            print(f"{c}: sound {total} 个 -> 注入权威 sound_id {hit} 个")


# ============================================================================
# inspect.py → PvfSearchTool / AudioXmlTool / SkillsSurveyTool /
#              SoundsVerifyTool / SoundsDiagTool（五合一入口平铺拆分；
#              load_audio_entries 归 AudioXmlTool，其余跨类引用）
# ============================================================================

class PvfSearchTool:
    """inspect.py pvf 子命令 — PVF ScriptFile 二进制 token 流 → stringtable.bin
    还原字符串后搜索（支持 .skl/.atk/.equ/.ptl/.als/.lst/.act/.nut/.chr/.stk/.lay）

    用法: python tools/dnf/dnf_tools.py pvf-search <目录> [关键词...]
    """

    SCRIPT_EXTS = {".skl", ".atk", ".equ", ".ptl", ".als", ".lst", ".act", ".nut", ".chr", ".stk", ".lay"}

    PVF_KEYWORDS = ["spread", "scatter", "accuracy", "bullet", "shot", "pierce", "penetr",
                    "散步", "散射", "弹道", "命中", "spread_", "angle", "random_angle"]

    @staticmethod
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

    @staticmethod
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

    @staticmethod
    def scan_pvf(root: str, keywords: list, limit: int = 40) -> int:
        table = PvfSearchTool.load_string_table(STRING_TABLE_BIN)
        print(f"stringtable: {len(table)} 条，关键词: {keywords}")
        hits = 0
        total = 0
        for dirpath, _dirs, files in os.walk(root):
            for fn in files:
                ext = os.path.splitext(fn)[1].lower()
                if ext not in PvfSearchTool.SCRIPT_EXTS:
                    continue
                path = os.path.join(dirpath, fn)
                try:
                    data = open(path, "rb").read()
                except OSError:
                    continue
                total += 1
                strings = PvfSearchTool.extract_strings(data, table)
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

    @staticmethod
    def run(argv):
        if not argv:
            print("用法: python tools/dnf/inspect.py pvf <目录> [关键词...]（合并后: dnf_tools.py pvf-search <目录> [关键词...]）")
            sys.exit(2)
        directory = argv[0]
        keywords = argv[1:] if len(argv) > 1 else PvfSearchTool.PVF_KEYWORDS
        PvfSearchTool.scan_pvf(directory, [k.lower() for k in keywords])


class AudioXmlTool:
    """inspect.py audio-xml 子命令 — audio.xml EFFECT 表概览 + 内置技能音效关键词命中（ID→FILE）

    用法: python tools/dnf/dnf_tools.py audio-xml
    """

    AUDIO_KEYWORDS = ["kill_point", "siryun", "headshot", "upper_slash", "aerialknee",
                      "liftslash", "multihead", "backstep", "grenade"]

    @staticmethod
    def load_audio_entries():
        """audio.xml → [(完整FILE路径, ID)] 与 FILE 名(去路径小写)→ID 映射。"""
        raw = open(AUDIO_XML_PATH, encoding="utf-8").read()
        entries = [(f.replace("\\", "/"), i)
                   for f, i in re.findall(r'<EFFECT[^>]*FILE="([^"]+)"[^>]*ID="([^"]+)"[^>]*/>', raw)]
        file_to_id = {f.split("/")[-1].lower(): i for f, i in entries}
        return entries, file_to_id

    @staticmethod
    def run(argv):
        entries, _ = AudioXmlTool.load_audio_entries()
        print("EFFECT 总数:", len(entries))
        print("解析条目:", len(entries))
        for kw in AudioXmlTool.AUDIO_KEYWORDS:
            hits = [(i, f) for f, i in entries if kw.lower() in i.lower()]
            print(f"=== {kw} : {len(hits)} 条")
            for i, f in hits[:8]:
                print(f"    ID={i} FILE={f}")


class SkillsSurveyTool:
    """inspect.py skills 子命令 — 三角色技能系统可行性统计（指令可解析+动画在 anim_clips+特效已打包）

    用法: python tools/dnf/dnf_tools.py skills-survey
    """

    @staticmethod
    def parse_cmd(cmd: str):
        """解析 DNF 指令文本 → (方向序列, 终结键) 或 None。支持 →→+Z、↓↑+Z、Z、↑(按住)+Z。"""
        if not cmd:
            return None
        cmd = cmd.replace("操作指令", "").replace(":", "").replace("：", "").replace(" ", "")
        # 特殊前置（动作中/被攻击中/跳跃状态/流心动作）暂不支持 → None
        if any(k in cmd for k in ["动作中", "被攻击", "被背击", "跳跃状态", "按住稍停", "流心"]):
            return None
        m = re.match(r"^(.*?)[+＋]([A-Za-z]+)$", cmd)
        if not m:
            # 无方向序列：纯键（Z / Space / X）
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

    @staticmethod
    def run(argv):
        for c in THREE_CHARACTERS:
            cfg = json.load(open(os.path.join(PLAYER_DIR, c, c + ".json"), encoding="utf-8"))
            clips = {k.lower() for k in cfg.get("anim_clips", {})}
            sk = json.load(open(os.path.join(PLAYER_DIR, c, c + "_skills.json"), encoding="utf-8"))
            eff_dir = os.path.join(PLAYER_DIR, c, "effect")
            packed = set(os.listdir(eff_dir)) if os.path.isdir(eff_dir) else set()
            ok = []
            for key, v in sk.items():
                if v.get("type") != "[active]":
                    continue
                parsed = SkillsSurveyTool.parse_cmd(v.get("command") or "")
                if not parsed:
                    continue
                anims = v.get("animation") or []
                if not anims or anims[0].lower() not in clips:
                    continue
                fx = v.get("effect") or {}
                fx_dir = (fx.get("dir") or "").rstrip("/").split("/")[-1]
                if fx_dir and fx_dir not in packed:
                    continue
                ok.append((key.split("/")[-1], v.get("name"), parsed, len(anims), v.get("sound") or ""))
            print(f"=== {c}: 可用技能 {len(ok)} 个")
            for name, cn, parsed, na, snd in ok[:25]:
                dirs, key = parsed
                print(f"    {name} <- {''.join(dirs)}+{key} | anim={na}段 sound={snd.split('/')[-1] if snd else '-'}")


class SoundsVerifyTool:
    """inspect.py sounds 子命令 — _skills.json sound 字段 ↔ audio.xml EFFECT 权威 ID 交叉校验

    用法: python tools/dnf/dnf_tools.py sounds-verify
    """

    @staticmethod
    def run(argv):
        _, file_to_id = AudioXmlTool.load_audio_entries()
        for c in THREE_CHARACTERS:
            sk = json.load(open(os.path.join(PLAYER_DIR, c, c + "_skills.json"), encoding="utf-8"))
            total = matched = 0
            missing = []
            for k, v in sk.items():
                s = v.get("sound")
                if not s:
                    continue
                total += 1
                sid = file_to_id.get(s.lower())
                if sid:
                    matched += 1
                else:
                    missing.append((k.split("/")[-1], s))
            print(f"=== {c}: sound {total} 个 | audio.xml 权威命中 {matched} | 未命中 {len(missing)}")
            for m in missing[:10]:
                print("   MISS:", m)


class SoundsDiagTool:
    """inspect.py sounds-diag 子命令 — 男鬼未命中 sound 的 audio.xml 模糊匹配诊断

    用法: python tools/dnf/dnf_tools.py sounds-diag
    """

    @staticmethod
    def run(argv):
        entries, _ = AudioXmlTool.load_audio_entries()
        # 文件名（小写，去扩展名、去下划线）→ ID
        norm_map = {}
        for f, i in entries:
            base = f.split("/")[-1].lower().replace(".ogg", "").replace("_", "")
            norm_map.setdefault(base, []).append((i, f))

        sk = json.load(open(os.path.join(PLAYER_DIR, "GhostKnight_male", "GhostKnight_male_skills.json"),
                            encoding="utf-8"))
        miss_list = []
        for k, v in sk.items():
            s = v.get("sound")
            if not s:
                continue
            if not any(s.lower() == f.split("/")[-1].lower() for f, _ in entries):
                miss_list.append((k.split("/")[-1], s))

        print(f"未命中 {len(miss_list)} 个，模糊匹配：")
        for skill, snd in miss_list[:20]:
            n = snd.lower().replace(".ogg", "").replace("_", "")
            hits = norm_map.get(n, [])
            if hits:
                print(f"  {skill}: {snd} -> 相似 {hits[:3]}")
            else:
                print(f"  {skill}: {snd} -> audio.xml 无相似（可能音效不在 audio.xml）")


# ============================================================================
# npk.py → NpkFullTool / NpkInventoryTool / NpkPartsTool（三合一入口平铺拆分；
#          subprocess 包装 run()/png_count() 归 NpkFullTool——原 helper 名 run 与
#          Tool 入口名冲突，更名 node_run，其余逐行保留）
# ============================================================================

class NpkFullTool:
    """npk.py full 子命令 — NPK 完整解包流水线：npk_decoder 解包内置 NPKS 清单
    → 全部 IMG 逐帧导出 PNG（持久归档 OUT_ROOT，UI 窗口素材来源 c62cf124）

    用法: python tools/dnf/dnf_tools.py npk-full
    """

    DECODER = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools/npk_decoder.js'
    IMG2PNG = r'C:/Workspace/4dev/workspace/cpp-learing/dnf-like/src/tool/tools/img_to_png.js'
    NPK_DIR = IMAGE_PACKS2_DIR
    OUT_ROOT = r'C:/Workspace/4dev/godot/dnf-ui-frames'

    NPKS = [
        'sprite_interface2_auction.NPK',
        'sprite_interface2_common.NPK',
        'sprite_interface2_ui_personalinformation.NPK',
    ]

    @staticmethod
    def node_run(cmd):
        r = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8', errors='replace')
        return r.returncode, (r.stdout or '') + (r.stderr or '')

    @staticmethod
    def png_count(out):
        return len([f for f in os.listdir(out) if f.endswith('.png')]) if os.path.isdir(out) else 0

    # ---------- full ----------

    @staticmethod
    def find_imgs(out_dir):
        imgs = []
        for dp, _dn, fn in os.walk(out_dir):
            for f in fn:
                if f.lower().endswith('.img'):
                    imgs.append(os.path.join(dp, f))
        return sorted(set(imgs))

    @staticmethod
    def run(argv):
        for npk in NpkFullTool.NPKS:
            name = os.path.splitext(npk)[0]
            npk_path = os.path.join(NpkFullTool.NPK_DIR, npk)
            out_dir = os.path.join(NpkFullTool.NPK_DIR, name + '_output')
            print(f'===== {npk} =====')
            if not os.path.isdir(out_dir):
                code, log = NpkFullTool.node_run(['node', NpkFullTool.DECODER, npk_path])
                print(f'  decode: exit={code}, output={out_dir} exists={os.path.isdir(out_dir)}')
                if code != 0:
                    print('  LOG:', log[-400:])
                    continue
            else:
                print('  decode: 已解包，跳过')
            imgs = NpkFullTool.find_imgs(out_dir)
            print(f'  IMG 文件 {len(imgs)} 个')
            for img in imgs:
                base = os.path.splitext(os.path.basename(img))[0]
                # 去掉 NPK 名前缀（老式平铺命名 sprite_interface2_common_xxx.img → xxx）
                short = base
                if base.lower().startswith(name.lower() + '_'):
                    short = base[len(name) + 1:]
                out = os.path.join(NpkFullTool.OUT_ROOT, short)
                code, log = NpkFullTool.node_run(['node', NpkFullTool.IMG2PNG, img, out])
                n = NpkFullTool.png_count(out)
                mark = 'OK' if code == 0 and n else 'FAIL'
                print(f'    [{mark}] {short:<28} {n:>4} 帧')
                if mark == 'FAIL':
                    print('        LOG:', (log or '').strip().splitlines()[-1][:160] if log.strip() else '')


class NpkInventoryTool:
    """npk.py inventory 子命令 — inventory 系 IMG 指定清单导出
    （JOBS 表：解包目录+IMG 名 → OUT_ROOT 子目录）

    用法: python tools/dnf/dnf_tools.py npk-inventory
    """

    # (IMG 所在解包目录, IMG 文件名, 输出子目录)
    INVENTORY_JOBS = [
        ('sprite_interface_newstyle_windows_inventory_output',
         'sprite_interface_newstyle_windows_inventory_inventory.img', 'inventory'),
        ('sprite_interface_newstyle_windows_inventory_output',
         'sprite_interface_newstyle_windows_inventory_inventory_cn.img', 'inventory_cn'),
        ('sprite_interface_newstyle_windows_inventory_output',
         'sprite_interface_newstyle_windows_inventory_inventory_tw.img', 'inventory_tw'),
        ('sprite_interface_newstyle_windows_inventory_output',
         'sprite_interface_newstyle_windows_inventory_epiceffect.img', 'epiceffect'),
        ('sprite_interface_newstyle_windows_inventory_output',
         'sprite_interface_newstyle_windows_inventory_slot_add_effect.img', 'slot_add_effect'),
        ('sprite_interface_newstyle_windows_inventory(ex)_output',
         'sprite_interface_newstyle_windows_inventory_inventory.img', 'ex_inventory'),
        ('sprite_interface_newstyle_windows_inventory(ex)_output',
         'sprite_interface_newstyle_windows_inventory_inventory_tw.img', 'ex_inventory_tw'),
        ('sprite_interface_newstyle_windows_inventory(ex)_output',
         'sprite_interface_newstyle_windows_inventory_slot_add_effect.img', 'ex_slot_add_effect'),
    ]

    @staticmethod
    def run(argv):
        total = 0
        for subdir, img_name, out_name in NpkInventoryTool.INVENTORY_JOBS:
            img = os.path.join(IMAGE_PACKS2_DIR, subdir, img_name)
            out = os.path.join(NpkFullTool.OUT_ROOT, out_name)
            if not os.path.exists(img):
                print(f'!! IMG 缺失: {img}')
                continue
            r = subprocess.run(['node', NpkFullTool.IMG2PNG, img, out],
                               capture_output=True, text=True, encoding='utf-8', errors='replace')
            last = (r.stdout or '').strip().splitlines()[-1] if (r.stdout or '').strip() else 'ERR'
            n = NpkFullTool.png_count(out)
            total += n
            print(f'{out_name:<20} {n:>4} 帧   [{last[-40:]}]')
        print(f'\n合计 {total} 帧 → {NpkFullTool.OUT_ROOT}')


class NpkPartsTool:
    """npk.py parts 子命令 — UI 部件导出器：%TEMP%/img_to_png 导出缓存按 PARTS 帧号表
    拷贝为 Godot 独立纹理资产 → assets/ui/dnf_parts/<语义名>.png，并反向合成九宫格源图。
    不做拼接——组合交给 Godot 场景（NinePatchRect/TextureRect/Button）。
    需先跑过 img_to_png 导出（wc_frames/inv_frames/tw_frames/profile_frames/newinv_frames/nuinfo_frames）。

    用法: python tools/dnf/dnf_tools.py npk-parts
    """

    # %TEMP% img_to_png 导出缓存目录名
    T_FRAMES = r'C:\Users\Developer\AppData\Local\Temp'

    # (源目录, 帧号, 输出名)  —— 帧号依据 PVF ui 定义与视觉比对
    PARTS = [
        # ── WindowCommon：窗口九宫格（board image #213-221，四角/边/心）──
        ('wc_frames', 213, 'board_tl'),
        ('wc_frames', 214, 'board_tm'),
        ('wc_frames', 215, 'board_tr'),
        ('wc_frames', 216, 'board_ml'),
        ('wc_frames', 217, 'board_mm'),
        ('wc_frames', 218, 'board_mr'),
        ('wc_frames', 219, 'board_bl'),
        ('wc_frames', 220, 'board_bm'),
        ('wc_frames', 221, 'board_br'),
        # ── WindowCommon：按钮 ──
        ('wc_frames', 12, 'btn_sort_normal'),      # 整理钮 蓝底
        ('wc_frames', 13, 'btn_sort_hover'),       # 整理钮 亮蓝
        ('wc_frames', 26, 'tab_dark'),             # 深色条(216x40 标签/按钮底)
        ('wc_frames', 27, 'tab_active'),           # 蓝框条(216x40 选中态)
        # ── Inventory：装备栏 ──
        ('inv_frames', 11, 'panel_avatar'),        # avatar 穿戴区底板(246x156 含立绘背景)
        ('inv_frames', 12, 'panel_creature'),      # 宠物页底板(246x141)
        ('inv_frames', 19, 'cell_gold'),           # 32×32 金框格(金币框/特殊格)
        ('inv_frames', 20, 'cell_blue'),           # 32×32 蓝框格
        ('inv_frames', 21, 'panel_bag'),           # 物品页背包板(238x96)
        ('inv_frames', 1,  'weight_fill'),         # 重量条红色进度(122x7)
        ('inv_frames', 2,  'weight_slot'),         # 重量条黑色槽
        ('inv_frames', 18, 'deco_magic_circle'),   # 魔阵装饰(110x46 LINEARDODGE)
        # ── Inventory_tw：底部货币行 ──
        ('tw_frames', 0, 'bar_currency'),          # 行背景框(左栏)
        ('tw_frames', 1, 'bar_currency_b'),        # 行背景框(右栏变体)
        ('tw_frames', 2, 'bar_currency_s'),        # 短条变体
        ('tw_frames', 4, 'icon_token'),            # 代币券 C 图标
        ('tw_frames', 5, 'icon_point'),            # 点券 C 图标(黄)
        ('tw_frames', 6, 'icon_rabbit'),           # 活动/兔子图标
        ('tw_frames', 7, 'icon_gold'),             # 金币堆图标
        # ── Profile：个人信息窗（后续窗口用，先备齐）──
        ('profile_frames', 0,  'panel_userinfo'),  # 个人信息窗口底图
        ('profile_frames', 14, 'stat_icons'),      # 属性小图标集
        ('profile_frames', 27, 'frame_badge_a'),   # 徽章框A
        ('profile_frames', 28, 'frame_badge_b'),   # 徽章框B
        # ── 宠物页（后续）──
        ('newinv_frames', 15, 'pet_side_a'),
        ('newinv_frames', 16, 'pet_side_b'),
        ('newinv_frames', 17, 'pet_side_c'),
        ('nuinfo_frames', 13, 'pet_circle'),       # 宠物魔法阵底座
    ]

    PARTS_OUT = os.path.join(PROJ_ROOT, 'assets', 'ui', 'dnf_parts')

    @staticmethod
    def synthesize_board(out_dir):
        """九宫格 9 片 → 反向合成单张源图 board_source.png (26×27)，
        供 Godot NinePatchRect 使用（patch_margin: l/r=12, t/b=13）"""
        from PIL import Image as I
        def g(name):
            p = os.path.join(out_dir, name + '.png')
            return I.open(p).convert('RGBA')
        tl, tm, tr = g('board_tl'), g('board_tm'), g('board_tr')
        ml, mm, mr = g('board_ml'), g('board_mm'), g('board_mr')
        bl, bm, br = g('board_bl'), g('board_bm'), g('board_br')
        cw, ch = tl.size                      # 12×13
        mw, mh = tm.size[0], ml.size[1]       # 中段原尺寸
        W, H = cw * 2 + mw, ch * 2 + mh
        canvas = I.new('RGBA', (W, H))
        for img, x, y in [(tl,0,0),(tm,cw,0),(tr,W-cw,0),
                          (ml,0,ch),(mm,cw,ch),(mr,W-cw,ch),
                          (bl,0,H-ch),(bm,cw,H-ch),(br,W-cw,H-ch)]:
            canvas.paste(img, (x, y))
        canvas.save(os.path.join(out_dir, 'board_source.png'))
        print('synthesize board_source.png', canvas.size)

    @staticmethod
    def run(argv):
        os.makedirs(NpkPartsTool.PARTS_OUT, exist_ok=True)
        ok = fail = 0
        for src, n, name in NpkPartsTool.PARTS:
            p = os.path.join(NpkPartsTool.T_FRAMES, src, '%04d.png' % n)
            if not os.path.exists(p):
                print('!! MISSING', src, n, '->', name)
                fail += 1
                continue
            shutil.copy2(p, os.path.join(NpkPartsTool.PARTS_OUT, name + '.png'))
            ok += 1
        import PIL  # noqa 确保 PIL 可用
        NpkPartsTool.synthesize_board(NpkPartsTool.PARTS_OUT)
        print(f'导出 {ok} / 缺失 {fail} → {NpkPartsTool.PARTS_OUT}')


# ============================================================================
# 总入口：子命令平铺注册（argparse choices 分发，argv 透传各 Tool.run）
# ============================================================================

class EffectAnimsTool:
    """按效果时间轴 `.ani` 重导 {职业}_skills.json 的 effect.anims/delays/offsets（2026-09-26）。

    背景：effect.anims 原先 = 效果素材目录的**完整列表**（把 (18)/(tn) 重复变体、obj_*/dodge 等
    全装了进去），运行期又并行播放全部 → "多版本叠加"。本工具改为解析该技能的**效果时间轴**
    `character/{job}/effect/animation/{dir}/*.ani`，只保留真正被引用的 IMG（= 提取目录名），并记录：
      · delays[i]  = 该 anim 起始前"空白帧"延迟之和（ms）——还原 .ani 的前置延迟
      · offsets[i] = 该 anim 的显示偏移 (x,y)（.ani 逐帧恒定，取首个有效帧）

    用法: python tools/dnf/dnf_tools.py effect-anims [角色名...]（默认三职业全跑）
    输出: 覆盖 main/player/{职业}/{职业}_skills.json 的 effect 字段（保持 indent=" " 不变）
    未匹配到效果时间轴的技能**保持原样**（不破坏）。
    """
    JOBS = {
        "GhostKnight_male":   ("swordman", ["{n}", "at{n}", "{n}ex", "at{n}ex", "{n}new"]),
        "GhostKnight_female": ("swordman", ["at{n}", "at{n}new", "at{n}ex", "{n}", "{n}ex"]),
        "Gunner_female":      ("gunner",   ["{n}", "at{n}", "{n}ex", "at{n}ex", "{n}new"]),
    }
    SCRIPT_ROOT = r"C:\Workspace\game\神迹新生\客户端20260316\DNF\Script_extracted"
    PLAYER_DIR = r"C:\Workspace\4dev\godot\godot-demo\main\player"

    @staticmethod
    def _resolve_anim_dir(job, name, cands):
        base = os.path.join(EffectAnimsTool.SCRIPT_ROOT, "character", job, "effect", "animation")
        for c in cands:
            d = os.path.join(base, c.format(n=name))
            if os.path.isdir(d):
                return d
        return None

    @staticmethod
    def _parse_ani_track(path):
        """→ (anim_name, start_delay_ms, (x,y), img, frame_delays, (rx,ry)) | None。
        anim 名 = 首个有效帧 IMG 的 basename；(rx,ry) = IMAGE RATE 绘制缩放（默认 1.0）。"""
        try:
            data = open(path, "rb").read()
            _sprites, frames = ParseAniTool.parse_ani(data)
        except Exception as e:
            print("    [解析失败]", os.path.basename(path), e)
            return None
        anim = None
        img = ""
        offset = (0, 0)
        rate = (1.0, 1.0)
        delay = 0
        fd = []
        seen = False
        for f in frames:
            p = f.get("path")
            if p and p != "?":
                if anim is None:
                    img = p
                    anim = os.path.basename(p)
                    if anim.lower().endswith(".img"):
                        anim = anim[:-4]
                    offset = (int(f.get("x") or 0), int(f.get("y") or 0))
                    rate = (float(f.get("rx", 1.0)), float(f.get("ry", 1.0)))
                fd.append(int(f.get("delay") or 0))
                seen = True
            elif not seen:
                delay += int(f.get("delay") or 0)
        if anim is None:
            return None
        return (anim, delay, offset, img, fd, rate)

    @staticmethod
    def run(argv):
        targets = [a for a in argv if a in EffectAnimsTool.JOBS] or list(EffectAnimsTool.JOBS.keys())
        for ch in targets:
            job, cands = EffectAnimsTool.JOBS[ch]
            jpath = os.path.join(EffectAnimsTool.PLAYER_DIR, ch, ch + "_skills.json")
            if not os.path.isfile(jpath):
                print("跳过", ch, "：缺少", jpath)
                continue
            raw = open(jpath, encoding="utf-8").read()
            data = json.loads(raw.lstrip("\ufeff"))
            n_all = n_ok = n_anims = 0
            for key, entry in data.items():
                if not isinstance(entry, dict):
                    continue
                fx = entry.get("effect")
                if not isinstance(fx, dict) or not fx.get("dir"):
                    continue
                n_all += 1
                name = str(fx["dir"]).rstrip("/").split("/")[-1]
                adir = EffectAnimsTool._resolve_anim_dir(job, name, cands)
                if not adir:
                    continue
                anis = sorted(f for f in os.listdir(adir) if f.lower().endswith(".ani"))
                anims, delays, offsets, rates, frame_delays = [], [], [], [], []
                for a in anis:
                    r = EffectAnimsTool._parse_ani_track(os.path.join(adir, a))
                    if not r:
                        continue
                    # 只接受"引用了本技能效果目录 IMG"的时间轴——过滤共享目录里的无关 .ani
                    if ("/effect/%s/" % name) not in str(r[3]).replace("\\", "/"):
                        continue
                    anims.append(r[0])
                    delays.append(r[1])
                    offsets.append([r[2][0], r[2][1]])
                    rates.append([r[5][0], r[5][1]])
                    frame_delays.append(r[4])
                if not anims:
                    continue
                fx["anims"] = anims
                fx["delays"] = delays
                fx["offsets"] = offsets
                fx["rates"] = rates
                fx["frame_delays"] = frame_delays
                n_ok += 1
                n_anims += len(anims)
            open(jpath, "w", encoding="utf-8", newline="").write(
                json.dumps(data, ensure_ascii=False, indent=" "))
            print("%s: effect 技能 %d → 重导 %d（共 %d anims）；%d 个未匹配效果时间轴，保持原样"
                  % (ch, n_all, n_ok, n_anims, n_all - n_ok))


class EquipImgPathsTool:
    """把每个装备条目的各层 **IMG 逻辑路径**写进 equipment.json 的 `layers[<层>]["img"]`（**元数据，不产素材**）。

    背景：runtime 直读需要 IMG 名，规则统一为 `{前缀}%02d%02d{层}.img`，两个数来自 .equ 的 `[variation] a b`：
      · avatar（8 部位）：前缀 `sm_{部位}`，`%02d%02d` 恰好等于工程 item id → 运行期可直接推（已在用，不写）
      · weapon：前缀 = `.equ` `[layer variation] <v> <名>` 的「名去掉尾字母」（如 sswdb→sswd），**目录也用它**
                 → 必须从 .equ 取 `[variation]`，故由本工具补 `img`
      · growtype：`.equ` `[layer variation] <v> <名>` 的「名」即 IMG basename（如 asura，无数字/无字母后缀）

    用法: python tools/dnf/dnf_tools.py equip-img-paths [角色名...]
    ⚠️ 需客户端 Script_extracted 下有对应 .equ（本机已有）。
    """
    SCRIPT_ROOT = r"C:\Workspace\game\神迹新生\客户端20260316\DNF\Script_extracted"
    PROJ = r"C:\Workspace\4dev\godot\godot-demo"
    JOBS = ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]
    JOB_CODE = {"GhostKnight_male": "swordman", "GhostKnight_female": "atswordman", "Gunner_female": "atgunner"}
    # `.equ` 的 [animation job] 块名（≠ PVF 码）：女鬼=[creator mage]、女枪=[at gunner]（2026-10-03 实测）
    JOB_BLOCK = {"GhostKnight_male": "swordman", "GhostKnight_female": "creator mage", "Gunner_female": "at gunner"}
    # 精灵目录前缀：女鬼/女枪的装备 .equ 在 `at_avatar` 树 → 精灵目录 `atequipment/`；基础职业码用 job
    BASE_JOB = {"GhostKnight_male": "swordman", "GhostKnight_female": "swordman", "Gunner_female": "gunner"}
    SPRITE_PREFIX = {"GhostKnight_male": "equipment", "GhostKnight_female": "atequipment", "Gunner_female": "atequipment"}
    # 武器精灵的文件名前缀（女鬼 `sg_` / 女枪 `gg_`；男鬼无前缀。2026-10-03 实测 gg_rev5300c.img）
    WEAPON_IMG_PREFIX = {"GhostKnight_male": "", "GhostKnight_female": "sg_", "Gunner_female": "gg_"}

    @staticmethod
    def _equ_icon(path):
        """`.equ` 的 `[icon] <img 路径> <帧号>` → (路径, 帧号)；无则 ("", None)。
        例：`item/new_equipment/01_weapon/swordman/sswd/sswd.img` 98（装备图标 runtime 的权威来源）。"""
        tk = CharAttackBoxesTool._tokens(path)
        for i, t in enumerate(tk):
            if t[0] != "s" or t[1].strip().lower() != "[icon]":
                continue
            img = ""
            idx = None
            for m in range(i + 1, min(i + 6, len(tk))):
                if tk[m][0] == "s":
                    cand = tk[m][1].strip()
                    if cand and not cand.startswith("[") and cand.lower().endswith(".img"):
                        img = cand
                elif tk[m][0] == "i" and idx is None:
                    idx = tk[m][1]
                if img and idx is not None:
                    break
            return img, idx
        return "", None

    @staticmethod
    def _equ_job_block(path, job):
        """→ ((a,b)|None, {层名: variation})，取该职业那组 [animation job]。"""
        tk = CharAttackBoxesTool._tokens(path)
        for i, t in enumerate(tk):
            if t[0] != "s" or t[1].strip().lower() != "[animation job]":
                continue
            if i + 1 >= len(tk) or tk[i + 1][0] != "s" or tk[i + 1][1].strip().lower() != "[%s]" % job:
                continue
            var = None
            layers = {}
            k = i + 2
            while k < len(tk):
                if tk[k][0] == "s":
                    s = tk[k][1].strip().lower()
                    if s == "[animation job]":
                        break
                    if s == "[variation]":
                        nums = [tk[m][1] for m in range(k + 1, min(k + 4, len(tk))) if tk[m][0] == "i"]
                        if len(nums) >= 2:
                            var = (nums[0], nums[1])
                    elif s == "[layer variation]":
                        v = None
                        nm = None
                        for m in range(k + 1, min(k + 6, len(tk))):
                            if tk[m][0] == "i" and v is None:
                                v = tk[m][1]
                            elif tk[m][0] == "s":
                                cand = tk[m][1].strip()
                                if cand and not cand.startswith("[") and "/" not in cand:
                                    nm = cand
                                    break
                        if nm:
                            layers[nm] = v
                k += 1
            return var, layers
        return None, {}

    @staticmethod
    def run(argv):
        targets = [a for a in argv if a in EquipImgPathsTool.JOBS] or list(EquipImgPathsTool.JOBS)
        for ch in targets:
            job = EquipImgPathsTool.JOB_CODE[ch]
            eq_path = os.path.join(EquipImgPathsTool.PROJ, "main", "player", ch, "equipment.json")
            cfg = json.load(open(eq_path, encoding="utf-8"))
            written = 0
            missing = 0
            icons = 0
            for part, items in cfg.items():
                if not isinstance(items, dict):
                    continue
                for _key, item in items.items():
                    if not isinstance(item, dict):
                        continue
                    if part == "growtype":
                        # growtype：IMG basename = 层 key（**不需要 .equ**；如 berserker_eye→berserker_eye.img）
                        for lk, lv in (item.get("layers") or {}).items():
                            if isinstance(lv, dict):
                                lv["img"] = "sprite/character/%s/%s/growtype/%s.img" % (
                                    EquipImgPathsTool.BASE_JOB[ch], EquipImgPathsTool.SPRITE_PREFIX[ch], lk)
                                written += 1
                    equ_rel = str(item.get("equ_path", ""))
                    if not equ_rel:
                        continue
                    local = os.path.join(EquipImgPathsTool.SCRIPT_ROOT, equ_rel.replace("/", os.sep))
                    if not os.path.isfile(local):
                        missing += 1
                        continue
                    # 装备图标（**所有部位**，含 avatar）：`.equ [icon]` → icon_img + icon_index
                    icon_img, icon_idx = EquipImgPathsTool._equ_icon(local)
                    if icon_img and icon_idx is not None:
                        item["icon_img"] = icon_img
                        item["icon_index"] = icon_idx
                        icons += 1
                    if part != "weapon":
                        continue
                    var, layers = EquipImgPathsTool._equ_job_block(local, EquipImgPathsTool.JOB_BLOCK[ch])
                    if not layers:
                        missing += 1
                        continue
                    names = list(layers.keys())
                    for lk, lv in (item.get("layers") or {}).items():
                        nm = None
                        for name in names:
                            if len(name) > len(str(lk)) and name.lower().endswith(str(lk).lower()):
                                nm = name
                                break
                        if nm is None or var is None:
                            continue
                        pref = nm
                        if pref.lower().endswith(str(lk).lower()):
                            pref = pref[:-len(str(lk))]
                        if pref.startswith("at_"):
                            pref = pref[3:]   # 女鬼/女枪的武器层名是 at_sswd*，精灵目录去掉 at_
                        lv["img"] = "sprite/character/%s/%s/weapon/%s/%s%s%02d%02d%s.img" % (
                            EquipImgPathsTool.BASE_JOB[ch], EquipImgPathsTool.SPRITE_PREFIX[ch], pref,
                            EquipImgPathsTool.WEAPON_IMG_PREFIX[ch], pref, var[0], var[1], lk)
                        written += 1
            # ⚠️ equipment.json 是**混合缩进**（外层空格/内层 tab），json.dump 重写会把整文件重排
            # （1000+ 行噪声）→ 改为**只插入 `img` 行**、保留原文本格式。
            imgs = {}
            icons_map = {}
            for part, items in cfg.items():
                if not isinstance(items, dict):
                    continue
                for _key, item in items.items():
                    if not isinstance(item, dict):
                        continue
                    iid = str(item.get("id", ""))
                    for lk, lv in (item.get("layers") or {}).items():
                        if isinstance(lv, dict) and lv.get("img"):
                            imgs[(iid, str(lk))] = lv["img"]
                    if item.get("icon_img"):
                        icons_map[iid] = (item["icon_img"], item.get("icon_index"))
            json_done = EquipImgPathsTool._insert_img_lines(eq_path, imgs, icons_map)
            print(ch, ": 写入 img", written, "条 / 图标", icons, "条（文本插入", json_done, "；.equ 缺/无层", missing, "）->", eq_path)

    @staticmethod
    def _insert_img_lines(eq_path, imgs, icons=None):
        """在 `"layer_variation": N` 行后插入 `"img": "…"`（沿用该行缩进），只动需要的行。"""
        icons = icons or {}
        with open(eq_path, encoding="utf-8") as f:
            text = f.read()
        lines = text.split("\n")
        out = []
        cur_id = ""
        cur_layer = ""
        depth = 0            # layers 对象内深度：1=刚进 layers / 2=在某层对象里
        pending = ""         # 当前层若有 img 待写，记层名（在层块收尾前插入，兼容无 layer_variation 的层）
        inserted = 0
        import re as _re
        for idx, ln in enumerate(lines):
            s = ln.strip()
            m_id = _re.match(r'^"id":\s*"([^"]+)"', s)
            if m_id:
                cur_id = m_id.group(1)
            if _re.match(r'^"layers":\s*\{$', s):
                depth = 1
                out.append(ln)
                continue
            if depth >= 1:
                m_lay = _re.match(r'^"([A-Za-z0-9_]+)":\s*\{$', s)
                if m_lay and depth == 1:
                    cur_layer = m_lay.group(1)
                    depth = 2
                    pending = cur_layer if (cur_id, cur_layer) in imgs else ""
                    out.append(ln)
                    continue
                if s in ("},", "}") and depth == 2:
                    if pending:
                        ind = out[-1][:len(out[-1]) - len(out[-1].lstrip())] if out else "\t "
                        if out and not out[-1].rstrip().endswith((",", "{")):
                            out[-1] = out[-1] + ","
                        out.append(ind + '"img": "%s"' % imgs[(cur_id, pending)])
                        inserted += 1
                    depth = 1
                    cur_layer = ""
                    pending = ""
                    out.append(ln)
                    continue
                if s in ("},", "}") and depth == 1:
                    depth = 0
                    out.append(ln)
                    continue
            if depth == 0 and _re.match(r'^"icon_frame":\s*\d+,?$', s):
                got = icons.get(cur_id)
                if got:
                    out.append(ln.rstrip().rstrip(",") + ",")
                    ind = ln[:len(ln) - len(ln.lstrip())]
                    nxt = ""
                    j = idx + 1
                    while j < len(lines):
                        if lines[j].strip():
                            nxt = lines[j].strip()
                            break
                        j += 1
                    out.append(ind + '"icon_img": "%s",' % got[0])
                    out.append(ind + '"icon_index": %d%s' % (int(got[1]), "" if nxt.startswith("}") else ","))
                    inserted += 1
                    continue
            out.append(ln)
        if inserted:
            with open(eq_path, "w", encoding="utf-8", newline="\n") as f:
                f.write("\n".join(out))
        return inserted


class InjectAnimSoundsTool:
    """原生 .ani 帧级音效 → 主 JSON anim_clips.sounds；只接帧数完全一致的技能动画。"""

    @staticmethod
    def replace_clip(text, name, change):
        start = text.index('"anim_clips"')
        match = re.search(r'"' + re.escape(name) + r'"\s*:\s*\{', text[start:])
        if not match:
            raise ValueError(f"找不到动画 {name}")
        begin = start + match.end() - 1
        clip, length = json.JSONDecoder().raw_decode(text[begin:])
        change(clip)
        block = json.dumps(clip, ensure_ascii=False, indent='\t')
        block = block.replace('\n', '\n\t\t')
        return text[:begin] + block + text[begin + length:]

    @staticmethod
    def run(argv):
        import xml.etree.ElementTree as ET
        parser = argparse.ArgumentParser()
        parser.add_argument('--client-root', default='C:/Workspace/game/70宽屏燃梦/70宽屏燃梦')
        parser.add_argument('chars', nargs='*')
        args = parser.parse_args(argv)
        chars = args.chars or ['GhostKnight_male', 'GhostKnight_female', 'Gunner_female']
        # 与城镇同一份 70 客户端；不使用历史工具的另一客户端默认值。
        xml = ET.parse(os.path.join(args.client_root, 'audio.xml')).getroot()
        entries = {e.get('ID'): e for e in xml.iter() if e.get('ID')}
        def resolve(ident, seen=()):
            if ident in seen or ident not in entries:
                raise ValueError(f'音效 ID 缺失或递归 {ident}')
            element = entries[ident]
            if element.tag == 'EFFECT':
                path = element.get('FILE', '').replace('\\', '/').lower()
                if not path:
                    raise ValueError(f'音效文件缺失 {ident}')
                channel = 'voice' if re.search(r'/char/[^/]+/[^/]+$', path) else 'sfx'
                return [{'file': path.rsplit('/', 1)[-1], 'channel': channel, 'weight': 1.0}]
            if element.tag != 'RANDOM':
                raise ValueError(f'不支持的音效组 {ident}: {element.tag}')
            items = list(element)
            total = sum(float(e.get('PROB', '1')) for e in items)
            result = []
            for item in items:
                for candidate in resolve(item.get('TAG'), seen + (ident,)):
                    candidate['weight'] *= float(item.get('PROB', '1')) / total
                    result.append(candidate)
            return result
        events = {}
        pending = []
        for char in chars:
            path = os.path.join(PLAYER_DIR, char, char + '.json')
            raw = open(path, encoding='utf-8-sig', newline='').read()
            data = json.loads(raw)
            skills = json.load(open(os.path.join(PLAYER_DIR, char, char + '_skills.json'), encoding='utf-8-sig'))
            names = {a for skill in skills.values() for a in skill.get('animation', [])}
            for name, clip in data['anim_clips'].items():
                if name not in names or not clip.get('pvf_path'):
                    continue
                response = requests.get('http://localhost:27000/file', params={'name': clip['pvf_path'].lower()}, timeout=10)
                if response.status_code == 404:
                    print(f'WARN {char}/{name}: 源 ANI 不存在，未注入')
                    continue
                response.raise_for_status()
                frames = list(re.finditer(r'\[FRAME(\d+)\](.*?)(?=\[FRAME\d+\]|\Z)', response.text, re.S))
                if len(frames) != clip['count']:
                    print(f'WARN {char}/{name}: 原生帧 {len(frames)} != 本地帧 {clip["count"]}，未注入')
                    continue
                sounds = {}
                for frame in frames:
                    ids = re.findall(r'\[PLAY SOUND\]\s*`([^`]+)`', frame[2])
                    if ids:
                        sounds[str(int(frame[1]))] = ids
                        for ident in ids:
                            events[ident] = resolve(ident)
                if sounds or 'sounds' in clip:
                    raw = InjectAnimSoundsTool.replace_clip(raw, name, lambda entry: entry.update(sounds=sounds))
                    print(f'{char}/{name}: {sounds}')
            pending.append((path, raw))
        # 读取/解析均成功后才落盘。现有 .atk 命中音映射保留。
        map_path = os.path.join(PROJ_ROOT, 'config', 'dnf_audio_map.json')
        mapping = json.load(open(map_path, encoding='utf-8-sig'))
        mapping.setdefault('events', {}).update(events)
        for path, raw in pending:
            with open(path, 'w', encoding='utf-8', newline='') as output:
                output.write(raw)
        with open(map_path, 'w', encoding='utf-8', newline='\n') as output:
            output.write(json.dumps(mapping, ensure_ascii=False, indent=2) + '\n')
        print(f'ANIM SOUNDS DONE ids={len(events)}')


class ImportChrAttributesTool:
    """从显式客户端PVF直读属性；只改CHR和控制器字段，保留穿戴/动画/中文显示名。"""
    CHARS = dict(zip(THREE_CHARACTERS, [
        'character/swordman/swordman.chr',
        'character/swordman/atswordman.chr',
        'character/gunner/atgunner.chr',
    ]))

    @staticmethod
    def retained_motion_data(manifest_path, clips, aliases, weapons, models):
        """保留已核定的 90us 身体和武器帧。换源重导时禁止只覆盖其中一层。"""
        retained = {a for a in aliases if clips.get(a, {}).get('source_client') == 'dnf90us'}
        if not retained:
            return {}, {}
        manifest = json.loads(manifest_path.read_text(encoding='utf-8-sig'))
        source = manifest['animation_overrides']['dnf90us']
        if not retained.issubset(source['aliases']):
            raise ValueError(f'{manifest_path} 缺少 90us 动作来源')
        hashes = {}
        for alias in retained:
            clip = clips[alias]
            for model in models:
                entry = weapons['weapon_dir'].get(model, {}).get(alias)
                if not entry or entry['source_delays'] != clip['delay']:
                    raise ValueError(f'{alias} 缺少同步的 90us 武器帧 {model}')
                hashes[entry['pvf_path']] = entry['source_sha256']
            hashes[clip['pvf_path']] = clip['source_sha256']
        for path, digest in hashes.items():
            if manifest['files_sha256'].get(path) != digest:
                raise ValueError(f'{path} 与 90us 动作来源记录不符')
        return {'animation_overrides': {'dnf90us': source}}, hashes

    class Archive:
        def __init__(self, path):
            import numpy as np
            self.np = np
            self.file = open(path, 'rb')
            self.file.read(struct.unpack('<I', self.file.read(4))[0])
            _, size, crc, count = struct.unpack('<IIII', self.file.read(16))
            start = self.file.tell() + size
            directory = self.decrypt(self.file.read(size), crc)
            self.index = {}
            offset = 0
            for _ in range(count):
                _, length = struct.unpack_from('<II', directory, offset)
                name = directory[offset + 8:offset + 8 + length].decode('cp936', errors='surrogateescape').lower()
                size, crc, relative = struct.unpack_from('<III', directory, offset + 8 + length)
                self.index[name] = size, crc, start + relative
                offset += 20 + length
            self.strings = self.read('stringtable.bin')

        def decrypt(self, data, crc):
            words = self.np.frombuffer(data, dtype='<u4').copy()
            words ^= self.np.uint32(0x81A79011 ^ crc)
            return ((words >> 6) | (words << 26)).tobytes()

        def read(self, name):
            size, crc, offset = self.index[name.lower()]
            self.file.seek(offset)
            return self.decrypt(self.file.read((size + 3) & ~3), crc)[:size]

        def sections(self, raw, encoding):
            result = []
            for offset in range(2, len(raw) - 4, 5):
                kind = raw[offset]
                value = struct.unpack_from('<f' if kind == 4 else '<i', raw, offset + 1)[0]
                if kind in (5, 6, 7, 8):
                    start, end = struct.unpack_from('<II', self.strings, 4 + 4 * value)
                    value = self.strings[4 + start:4 + end].decode(encoding)
                if kind == 5:
                    result.append((value.strip('[]'), []))
                elif result:
                    result[-1][1].append(value)
            return result

    @staticmethod
    def attributes(sections):
        result = {'initial_value': {}, 'growtypes': []}
        target = None
        grow = None
        block = None
        for key, values in sections:
            if key == 'initial value':
                target = result['initial_value']
            elif re.fullmatch(r'growtype \d+', key):
                grow = {'index': int(key.split()[-1]), 'attributes': {}, 'awakening': {}}
                result['growtypes'].append(grow)
                block = grow
                target = grow['attributes']
            elif key in ('awakening 1', 'awakening 2') and grow is not None:
                block = grow['awakening'].setdefault(key, {'attributes': {}})
                target = block['attributes']
            elif key == 'awakening name' and grow is not None:
                grow['awakening_names'] = values
                block = grow
                target = grow['attributes']
            elif key in ('skill', 'awakening skill', 'module damage rate'):
                # 原始技能对/伤害系数保留在所属分组，不据此自动启用技能或成长。
                if block is not None:
                    block[key.replace(' ', '_')] = values
            elif key.endswith('motion') or key.endswith('info') or key == 'weapon wav':
                break
            elif target is not None and values and not key.startswith('/'):
                target[key] = values[0] if len(values) == 1 else values
        return result

    @staticmethod
    def replace_field(text, parents, key, value):
        """JSON文本级替换，避免重排动画和用户穿戴；新增键也保持原文件BOM/其他内容。"""
        decoder = json.JSONDecoder()

        def members(start):
            pos = text.index('{', start) + 1
            entries = {}
            while True:
                while text[pos].isspace() or text[pos] == ',':
                    pos += 1
                if text[pos] == '}':
                    return entries, pos
                name, pos = decoder.raw_decode(text, pos)
                while text[pos].isspace() or text[pos] == ':':
                    pos += 1
                begin = pos
                _, pos = decoder.raw_decode(text, pos)
                entries[name] = (begin, pos)

        start = 0
        for parent in parents:
            start = members(start)[0][parent][0]
        entries, _ = members(start)
        indent = '\t' if re.search(r'\n\t+"', text) else ' '
        depth = len(parents) + 1
        serialized = json.dumps(value, ensure_ascii=False, indent=indent).replace('\n', '\n' + indent * depth)
        if key in entries:
            begin, end = entries[key]
            return text[:begin] + serialized + text[end:]
        last = max((end for _, end in entries.values()), default=start + 1)
        return text[:last] + (',' if entries else '') + '\n' + indent * depth + json.dumps(key) + ': ' + serialized + text[last:]

    @staticmethod
    def run(argv):
        import hashlib
        from pathlib import Path
        parser = argparse.ArgumentParser(description=ImportChrAttributesTool.__doc__)
        parser.add_argument('--client-root', required=True)
        parser.add_argument('--encoding', default='cp950', help='当前86幻境字符串编码为Big5')
        parser.add_argument('--write', action='store_true', help='默认只预览；加此参数写角色JSON')
        args = parser.parse_args(argv)
        source = Path(args.client_root).resolve() / 'Script.pvf'
        archive = ImportChrAttributesTool.Archive(source)
        with source.open('rb') as stream:
            source_hash = hashlib.file_digest(stream, 'sha256').hexdigest()
        pending = []
        try:
            for char, pvf_path in ImportChrAttributesTool.CHARS.items():
                path = Path(PLAYER_DIR) / char / (char + '.json')
                before = path.read_bytes()
                text = before.decode('utf-8-sig')
                data = json.loads(text)
                previous = data['chr_attributes']
                raw = archive.read(pvf_path)
                sections = archive.sections(raw, args.encoding)
                imported = ImportChrAttributesTool.attributes(sections)
                attrs = dict(previous)
                attrs.update(imported)
                attrs['job'] = next(v[0] for k, v in sections if k == 'job')
                attrs['width'] = next(v for k, v in sections if k == 'width')
                attrs['source'] = {'client_root': str(source.parent).replace('\\', '/'),
                    'pvf_sha256': source_hash, 'path': pvf_path, 'sha256': hashlib.sha256(raw).hexdigest(),
                    'encoding': args.encoding,
                    'growtype_names': next(v for k, v in sections if k == 'growtype name')}
                # 先迁出工程参数，再恢复纯原生initial_value；原生jump不误当像素高度/秒。
                controller = dict(data['config'].get('controller', {}))
                old = previous['initial_value']
                native = attrs['initial_value']
                for key, value in old.items():
                    if key not in native and key not in ('dark resistance', 'light resistance'):
                        controller.setdefault(key, value)
                for obsolete in ('walk_pixels_at_1000', 'dash_pixels_at_1000', 'jump_height',
                                 'jump_duration', 'dash_speed', 'run_speed_multiplier'):
                    controller.pop(obsolete, None)
                controller['conversion_note'] = 'Move/Dash方向分量及普通跳跃按86核心公式；输入窗口和后跳距离仍为工程参数。'
                text = ImportChrAttributesTool.replace_field(text, [], 'chr_attributes', attrs)
                text = ImportChrAttributesTool.replace_field(text, ['config'], 'controller', controller)
                final = json.loads(text)
                assert final['config']['equipment'] == data['config']['equipment']
                assert final['anim_clips'] == data['anim_clips']
                print(char, 'native attrs=', len(native), 'growtypes=', len(attrs['growtypes']), 'source=', pvf_path)
                pending.append((path, before, (b'\xef\xbb\xbf' if before.startswith(b'\xef\xbb\xbf') else b'') + text.encode('utf-8')))
        finally:
            archive.file.close()
        if args.write:
            for path, before, after in pending:
                if before != after:
                    path.write_bytes(after)
        print('CHR ATTRIBUTES DONE write=', args.write)


class ImportJumpMotionTool:
    """86原始Jump帧序列；只替换Jump，保留穿戴/属性/技能及其他动画。"""

    @staticmethod
    def run(argv):
        import hashlib
        import pathlib
        ap = argparse.ArgumentParser(description=ImportJumpMotionTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        root = pathlib.Path(args.client_root).resolve()
        expected = CLIENT_ROOT.resolve()
        if root != expected:
            raise ValueError('本阶段只允许86幻境源，禁止自动回退已结束的70客户端')
        archive = ImportChrAttributesTool.Archive(root / 'Script.pvf')
        pending = []
        try:
            for role in ImportChrAttributesTool.CHARS:
                path = pathlib.Path(PROJ_ROOT) / 'main/player' / role / (role + '.json')
                before = path.read_bytes()
                text = before.decode('utf-8-sig')
                original = json.loads(text)
                clip = dict(original['anim_clips']['Jump'])
                if clip.get('source_client') == 'dnf90us':
                    print(role, '保留 90us Jump', clip['count'])
                    continue
                source = clip['pvf_path'].lower()
                raw = archive.read(source)
                _, frames = ParseAniTool.parse_ani(raw)
                if len(frames) != 16 or any(f['path'] == '?' or f['delay'] is None for f in frames):
                    raise ValueError('Jump源数据不完整: ' + source)
                holds = [i for i, f in enumerate(frames) if f['delay'] >= 3000]
                if len(holds) != 2 or holds[1] + 1 >= len(frames):
                    raise ValueError('Jump阶段结构未核定: ' + source)
                clip.update(count=len(frames), start=frames[0]['param'], loop=False,
                            frames=[f['param'] for f in frames], delay=[f['delay'] for f in frames],
                            image_pos=[frames[0]['x'], frames[0]['y']],
                            image_pos_frames=[[f['x'], f['y']] for f in frames],
                            damage_box={str(i): f['damage_box'] for i, f in enumerate(frames)},
                            jump_phases={'takeoff': 1, 'rise_hold': holds[0], 'fall': holds[0]+1,
                                         'fall_hold': holds[1], 'landing': holds[1]+1},
                            source_sha256=hashlib.sha256(raw).hexdigest())
                # 不沿用合并帧的旧音标；仅保留同源ANI真正声明的声音。
                sounds = {str(i): [f['sound']] for i, f in enumerate(frames) if f['sound']}
                clip.pop('sounds', None)
                if sounds:
                    clip['sounds'] = sounds
                text = ImportChrAttributesTool.replace_field(text, ['anim_clips'], 'Jump', clip)
                final = json.loads(text)
                for key in original:
                    if key != 'anim_clips':
                        assert final[key] == original[key], key
                assert {k: v for k, v in final['anim_clips'].items() if k != 'Jump'} == {k: v for k, v in original['anim_clips'].items() if k != 'Jump'}
                after = (b'\xef\xbb\xbf' if before.startswith(b'\xef\xbb\xbf') else b'') + text.encode('utf-8')
                pending.append((path, before, after))
                print(role, source, 'frames=', len(frames), 'holds=', holds, 'sha256=', clip['source_sha256'])
        finally:
            archive.file.close()
        if args.write:
            for path, before, after in pending:
                if before != after:
                    path.write_bytes(after)
        print('JUMP MOTION DONE write=', args.write)


class ImportBackstepTool:
    """86后跳SKL静态力及Jump身体帧，清除旧控制器固定高度/距离/时长。"""

    @staticmethod
    def run(argv):
        import hashlib
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportBackstepTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        root = Path(args.client_root).resolve()
        if root != CLIENT_ROOT.resolve():
            raise ValueError('后跳取证仅使用86幻境，禁止自动回查70阶段')
        pvf_sha = hashlib.sha256((root / 'Script.pvf').read_bytes()).hexdigest()
        archive = ImportChrAttributesTool.Archive(root / 'Script.pvf')
        pending = []
        try:
            for role, chr_path in ImportChrAttributesTool.CHARS.items():
                base = Path(PROJ_ROOT) / 'main/player' / role
                path = base / (role + '.json')
                before = path.read_bytes()
                text = before.decode('utf-8-sig')
                original = json.loads(text)
                key = 'skill/' + Path(chr_path).stem + '/backstep.skl'
                backstep = original['anim_clips'].get('Backstep', {})
                if backstep.get('source_client') == 'dnf90us':
                    # 后跳共用已校准的跳跃帧，起跳力及技能参数保持项目现值。
                    print(role, '保留 90us Backstep', backstep['count'])
                    continue
                raw = archive.read(key)
                sections = archive.sections(raw, 'cp950')
                static = next(v for k, v in sections if k == 'static data')
                level = next(v for k, v in sections if k == 'level info')
                if not static or static[0] != 200 or level != [3, 1, -600, 0]:
                    raise ValueError('后跳参数结构有变化，必须重新核定: ' + key)
                ani_path = original['anim_clips']['Jump']['pvf_path'].lower()
                ani = archive.read(ani_path)
                _, frames = ParseAniTool.parse_ani(ani)
                holds = [i for i, f in enumerate(frames) if f['delay'] >= 3000]
                if len(frames) != 16 or len(holds) != 2:
                    raise ValueError('后跳复用Jump的阶段结构有变化: ' + ani_path)
                clip = dict(original['anim_clips']['Jump'])
                clip.pop('jump_phases', None)
                clip.pop('sounds', None)  # 后跳从下降段起播，不误播第0帧普通跳喊声
                clip.update(count=len(frames), start=frames[0]['param'], loop=False,
                            frames=[f['param'] for f in frames], delay=[f['delay'] for f in frames],
                            image_pos=[frames[0]['x'], frames[0]['y']],
                            image_pos_frames=[[f['x'], f['y']] for f in frames],
                            damage_box={str(i): f['damage_box'] for i, f in enumerate(frames)},
                            backstep_phases={'air_start': holds[0]+1, 'air_hold': holds[1], 'landing': holds[1]+1},
                            source_sha256=hashlib.sha256(ani).hexdigest())
                text = ImportChrAttributesTool.replace_field(text, ['anim_clips'], 'Backstep', clip)
                controller = dict(original['config']['controller'])
                for obsolete in ['backstep_distance', 'backstep_height', 'backstep_duration']:
                    controller.pop(obsolete, None)
                controller['conversion_note'] = 'Move/Dash/普通跳跃/后跳按86核心公式；后跳起跳力来自技能169静态表；输入窗口为工程参数。'
                text = ImportChrAttributesTool.replace_field(text, ['config'], 'controller', controller)
                final = json.loads(text)
                assert final['chr_attributes'] == original['chr_attributes']
                assert final['config']['equipment'] == original['config']['equipment']
                assert {k: v for k, v in final['anim_clips'].items() if k != 'Backstep'} == {k: v for k, v in original['anim_clips'].items() if k != 'Backstep'}
                pending.append((path, before, (b'\xef\xbb\xbf' if before.startswith(b'\xef\xbb\xbf') else b'') + text.encode('utf-8')))
                skill_path = base / (role + '_skills.json')
                skill_before = skill_path.read_bytes()
                skill_text = skill_before.decode('utf-8-sig')
                native = {'skill_index': 169, 'static_data': static,
                          'level_info_dungeon': level[1:], 'source': {'pvf_path': key, 'sha256': hashlib.sha256(raw).hexdigest(), 'pvf_sha256': pvf_sha}}
                skill_text = ImportChrAttributesTool.replace_field(skill_text, [key], 'native_backstep', native)
                pending.append((skill_path, skill_before, (b'\xef\xbb\xbf' if skill_before.startswith(b'\xef\xbb\xbf') else b'') + skill_text.encode('utf-8')))
                print(role, key, 'power=', static[0], 'backstep_phases=', clip['backstep_phases'])
        finally:
            archive.file.close()
        if args.write:
            for path, before, after in pending:
                if before != after:
                    path.write_bytes(after)
        print('BACKSTEP IMPORT DONE write=', args.write)


class ImportSkillCatalogTool:
    """86技能目录：原生转职适用范围及亮/灰图标；不改技能动作和战斗配置。"""

    @staticmethod
    def tree_layout(archive, stem, page='sp'):
        import hashlib
        path = 'clientonly/skilltree/' + stem + '_' + page + '.co'
        raw = archive.read(path)
        layouts = {}
        group = -1
        item = None
        for key, values in archive.sections(raw, 'cp950'):
            if key == 'character job':
                group += 1
            elif key == 'skill info':
                item = {'next': []}
            elif key == 'index' and item is not None:
                item['index'] = int(values[0])
            elif key == 'icon pos' and item is not None:
                item['position'] = values
            elif key == 'next skill' and item is not None:
                item['next'].append(int(values[0]))
            elif key == '/skill info' and item is not None:
                layouts.setdefault(item['index'], {})[str(group)] = item
                item = None
        # 职业列表是原生5字节token的索引→相对SKL路径，不能用feature_skill_index代替。
        data = archive.read('skill/' + stem + 'skill.lst')
        names = {}
        number = None
        for offset in range(2, len(data) - 4, 5):
            kind = data[offset]
            value = struct.unpack_from('<i', data, offset + 1)[0]
            if kind == 2:
                number = value
            elif kind == 7 and number is not None:
                start, end = struct.unpack_from('<II', archive.strings, 4 + 4 * value)
                name = archive.strings[4+start:4+end].decode('cp950').replace('\\', '/').lower()
                names['skill/' + name if name.startswith(stem + '/') else 'skill/' + stem + '/' + name] = number
                number = None
        return path, hashlib.sha256(raw).hexdigest(), layouts, names

    @staticmethod
    def run(argv):
        import hashlib
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportSkillCatalogTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        root = Path(args.client_root).resolve()
        if root != CLIENT_ROOT.resolve():
            raise ValueError('技能目录仅核对86幻境，不回查已结束阶段')
        pvf_hash = hashlib.sha256((root / 'Script.pvf').read_bytes()).hexdigest()
        archive = ImportChrAttributesTool.Archive(root / 'Script.pvf')
        pending = []
        try:
            for role in THREE_CHARACTERS:
                stem = Path(ImportChrAttributesTool.CHARS[role]).stem
                tree_path, tree_hash, layouts, numbers = ImportSkillCatalogTool.tree_layout(archive, stem)
                path = Path(PROJ_ROOT) / 'main/player' / role / (role + '_skills.json')
                before = path.read_bytes()
                text = before.decode('utf-8-sig')
                original = json.loads(text)
                for key, entry in original.items():
                    raw = archive.read(key)
                    sections = dict(archive.sections(raw, 'cp950'))
                    primary = sections.get('skill fitness growtype', [])
                    second = sections.get('skill fitness second growtype', [])
                    maximum = sections.get('growtype maximum level', [])
                    second_max = sections.get('second growtype maximum level', [])
                    # fitness可能宽泛列出0..5，不能把它单独当职业归属（女鬼暗帝条目会漏进基础职业）。
                    # 上限表的正值仅识别所属职业，不执行其技能等级/人物等级上限；二觉每职业两个槽。
                    eligible = set([i for i, n in enumerate(maximum) if n > 0]
                                   + [i // 2 for i, n in enumerate(second_max) if n > 0])
                    fitness = set(int(x) for x in primary + second)
                    owners = sorted(eligible.intersection(fitness) if fitness else eligible)
                    icon = sections.get('icon', [])
                    if len(icon) != 4 or not isinstance(icon[0], str):
                        raise ValueError('图标结构未核定: ' + key)
                    fields = {'growtype': owners, 'growtype_max_level': maximum,
                              'icon_img': icon[0], 'icon_index': int(icon[1]),
                              'icon_disabled_img': icon[2], 'icon_disabled_index': int(icon[3]),
                              'skill_tree': layouts.get(numbers.get(key), {}),
                              'catalog_source': {'pvf_path': key, 'sha256': hashlib.sha256(raw).hexdigest(),
                                  'pvf_sha256': pvf_hash, 'fitness_growtype': primary,
                                  'fitness_second_growtype': second, 'second_max_level': second_max,
                                  'tree_path': tree_path, 'tree_sha256': tree_hash}}
                    for field, value in fields.items():
                        text = ImportChrAttributesTool.replace_field(text, [key], field, value)
                final = json.loads(text)
                changed_fields = set(fields)
                assert {k: {n: v for n, v in e.items() if n not in changed_fields} for k, e in final.items()} == {
                    k: {n: v for n, v in e.items() if n not in changed_fields} for k, e in original.items()}
                after = (b'\xef\xbb\xbf' if before.startswith(b'\xef\xbb\xbf') else b'') + text.encode('utf-8')
                pending.append((path, before, after))
                print(role, 'catalog entries=', len(original))
        finally:
            archive.file.close()
        if args.write:
            for path, before, after in pending:
                if before != after:
                    path.write_bytes(after)
        print('SKILL CATALOG IMPORT DONE write=', args.write)


class ImportMaleBasicAssetsTool:
    """86男鬼基础动作与逐帧身体/武器盒。仅导入原件，不将缺控制器的技能自动开放。"""
    BODIES = [
        'hardattack', 'dashattackmultihit', 'tripleslash1', 'tripleslash2', 'tripleslash3',
        'moonlightslash1', 'moonlightslash2', 'vaneslashtry', 'vaneslash',
        'hopsmashready', 'hopsmash', 'wave', 'summon1', 'summon2', 'throw1', 'throw2', 'sit',
        'jumpattackmultislash1', 'jumpattackmultislash2', 'guard', 'jumpattack', 'dashattack',
    ]

    @staticmethod
    def run(argv):
        import hashlib
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportMaleBasicAssetsTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        ap.add_argument('--include-weapon-boxes', action='store_true', help='显式附带原始武器盒；本轮表现接入默认不写')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('基础技能仅允许本轮86源')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_male'
        role_path = folder / 'GhostKnight_male.json'
        boxes_path = folder / 'GhostKnight_male_weapon_attack_boxes.json'
        role_text = role_path.read_text(encoding='utf-8-sig')
        weapons = json.loads(boxes_path.read_text(encoding='utf-8-sig'))
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        source_hashes = {}
        clips = {}
        missing_weapons = []
        weapon_total = 0
        try:
            def read(path):
                data = archive.read(path)
                source_hashes[path] = hashlib.sha256(data).hexdigest()
                return data

            def parse(path):
                data = read(path)
                _, frames = ParseAniTool.parse_ani(data)
                if len(frames) != struct.unpack_from('<H', data)[0]:
                    raise ValueError('ANI解析帧数不完整: ' + path)
                return frames

            for name in ImportMaleBasicAssetsTool.BODIES:
                path = 'character/swordman/animation/' + name + '.ani'
                frames = parse(path)
                if any(f['rotation'] or f['rx'] != 1 or f['ry'] != 1 for f in frames):
                    raise ValueError('身体存在未接入的旋转/缩放，不能隐去: ' + path)
                alias = 'basic_' + name
                clip = {
                    'dir': 'skill/' + name, 'pvf_path': path, 'source_sha256': source_hashes[path],
                    'start': min(f['param'] for f in frames), 'count': len(frames), 'fps': 1.0,
                    'loop': False, 'frames': [f['param'] for f in frames],
                    'delay': [f['delay'] if f['delay'] is not None else 100 for f in frames],
                    'image_pos': [frames[0]['x'], frames[0]['y']],
                    'image_pos_frames': [[f['x'], f['y']] for f in frames],
                    # 显式保留空盒帧；同IMG重复出现时也按原生帧序，不按首次IMG去重。
                    'damage_box': {str(i): f['damage_box'] for i, f in enumerate(frames)},
                    'attack_box': {str(i): f['attack_box'] for i, f in enumerate(frames)},
                    'sounds': {str(i): [f['sound']] for i, f in enumerate(frames) if f['sound']},
                }
                clips[alias] = clip
                previous = json.loads(role_text)['anim_clips'].get(alias, {})
                if 'native_basic_collision' in previous:
                    if previous['native_basic_collision']['source_sha256'] != source_hashes[path]:
                        raise ValueError('碰撞源变更，须重新审计: ' + path)
                    clip['native_basic_collision'] = previous['native_basic_collision']
                # 武器模型与条目共享，仍写原v5单一盒源；不用身体盒或可视刀光代替武器盒。
                for model in weapons['weapon_dir'] if args.include_weapon_boxes else []:
                    suffix = '/' + model.lower() + '/' + name + '.ani'
                    candidates = [n for n in archive.index if n.startswith('equipment/character/swordman/weapon/') and n.endswith(suffix)]
                    if len(candidates) != 1:
                        missing_weapons.append({'model': model, 'animation': alias, 'candidates': candidates})
                        continue
                    source = candidates[0]
                    weapon_frames = parse(source)
                    # 装备层跟随身体帧索引；武器ANI中的独立DELAY并非身体计时器。
                    # 原生三段斩收势身体300ms/武器70ms，不能因此丢掉真实刀刃盒。
                    # 仍逐项验证IMAGE索引，防止不同动作误按同帧数接上。
                    if len(weapon_frames) != len(frames) or any(a['param'] != b['param'] for a,b in zip(frames,weapon_frames)):
                        missing_weapons.append({'model': model, 'animation': alias, 'source': source, 'reason': 'frame_or_image_mismatch'})
                        continue
                    weapons['weapon_dir'][model][alias] = {
                        'frames': {str(i): f['attack_box'] for i, f in enumerate(weapon_frames)},
                        'source_delays': [f['delay'] for f in weapon_frames],
                        'pvf_path': source, 'source_sha256': source_hashes[source],
                    }
                    weapon_total += 1
            # 旧上挑被统一成9×100ms，86原件为8×50+150ms；只恢复时长，不改既有盒与坐标。
            upper_path = 'character/swordman/animation/up_attack.ani'
            upper_frames = parse(upper_path)
            upper_clip = dict(json.loads(role_text)['anim_clips']['Up_Attack'])
            assert [f['param'] for f in upper_frames] == list(range(upper_clip['start'], upper_clip['start']+upper_clip['count']))
            upper_clip['delay'] = [f['delay'] for f in upper_frames]
            upper_clip['source_sha256'] = source_hashes[upper_path]
            clips['Up_Attack'] = upper_clip
            report = {
                'client_root': str(client),
                'source_pvf_sha256': hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest(),
                'scope': '基础身体/武器逐帧导入；不声明技能控制器和硬编码挂接已完成',
                'body_aliases': list(clips), 'files_sha256': source_hashes,
                'weapon_boxes_imported': args.include_weapon_boxes,
                'missing_weapon_animations': missing_weapons,
            }
        finally:
            archive.file.close()
        if args.write:
            for name, clip in clips.items():
                role_text = ImportChrAttributesTool.replace_field(role_text, ['anim_clips'], name, clip)
            raw = role_text.encode('utf-8')
            if role_path.read_bytes().startswith(b'\xef\xbb\xbf'):
                raw = b'\xef\xbb\xbf' + raw
            pending = {
                role_path: raw,
                folder / 'native_basic_assets.manifest.json': (json.dumps(report, ensure_ascii=False, indent=2) + '\n').encode('utf-8'),
            }
            if args.include_weapon_boxes:
                pending[boxes_path] = (json.dumps(weapons, ensure_ascii=False, separators=(',', ':')) + '\n').encode('utf-8')
            for path, data in pending.items():
                if not path.exists() or path.read_bytes() != data:
                    path.write_bytes(data)
        print('MALE BASIC ASSETS bodies=', len(clips), 'weapon_anims=', weapon_total,
              'missing_weapon_anims=', len(missing_weapons), 'write=', args.write)


class ImportMaleSwordsoulAssetsTool:
    """86剑魂转职技能：身体逐帧原始受击/攻击盒、IMAGE POS 与帧音。
    只为可施放/可命中提供原生身体数据；特效轨道（ANI/ALS 挂接时机）另行取证，不在本批完成声明内。"""

    SKILLS = [
        # 剑魂
        'chargecrash', 'chargecrashex', 'swordman_flashcut', 'swordman_swordofmind',
        'hundredsword', 'hitback', 'flowmindone', 'flowmindtwo',
        'flowmind', 'flowmindthree', 'swordman_meteorsword',
        # 鬼泣
        'swordman_tombstoneswamp', 'ghostsidewind', 'swordman_slashofboom',
        'swordman_bladephantom', 'ghoststep', 'ghoststepslash', 'swordman_bladephantomex',
        'tombstonerainex', 'kalla', 'swordman_zigadvent', 'tombstonerain',
        'swordman_slashofhell', 'blache', 'triplestab',
        # 狂战士
        'swordman_bloodboom', 'sacrifice', 'bloodsword', 'outragebreak',
        'swordman_bloodsnatch', 'bloodyrave', 'hellbenter', 'swordman_rage',
        'swordman_fatalblood', 'grabblastbloodex', 'swordman_sacrifice', 'frenzy',
        'swordman_bloodmarble', 'swordman_bloodriven', 'grabblastblood',
        # 阿修罗
        'wavespinarea', 'grandwave', 'standalonewave', 'releasewave', 'firewaveex',
        'swordman_lightninggod', 'waveeye', 'shockwavearea', 'icewaveex', 'firewave',
        'swordman_indaramang', 'wavemark', 'swordman_vajra', 'reflectguard', 'icewave',
    ]
    # 逐帧旋转/缩放不丢弃也不拒绝：原样写入 image_rotation_frames / image_rate_frames，
    # 由 BasePlayerCharacter 按本帧身体图中心变换装备层（与女鬼/女枪回旋技能同一既有做法）。

    # 段序以 CHR 的 [etc motion] 为权威（状态 7+索引）。这里只保留确实需要
    # 收窄的项；顺序一律照 CHR，不再自行改成"看起来更顺"的排列。
    SEQUENCE = {
        # 普通版只用前 3 段；ex 三连是巨剑/钝器精通后的追加，普通技能不串播。
        'chargecrash': ['chargecrashdash', 'chargecrashupper', 'chargecrashfinish'],
        # 流心本体是架势入口，后续由刺/跃/升各自成招；14 段全放会把互斥分支都演一遍。
        'flowmind': ['flowmindstart', 'flowmindstay'],
    }

    # 施放音修正：破军升龙击起手是冲撞（ccrash_moving），skills.json 里旧的 ccrash_crash 是撞击声。
    SOUND_FIX = {'chargecrash': 'ccrash_moving.ogg'}

    @staticmethod
    def run(argv):
        import hashlib
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportMaleSwordsoulAssetsTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        ap.add_argument('--skills', default='', help='逗号分隔技能 slug；留空=内置清单')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('剑魂技能仅允许当前配置的客户端源')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_male'
        role_path = folder / 'GhostKnight_male.json'
        skill_path = folder / 'GhostKnight_male_skills.json'
        effect_path = folder / 'native_skill_effects.json'
        role_text = role_path.read_text(encoding='utf-8-sig')
        skill_text = skill_path.read_text(encoding='utf-8-sig')
        skills = json.loads(skill_text)
        effects = json.loads(effect_path.read_text(encoding='utf-8-sig'))
        existing = json.loads(role_text)['anim_clips']
        # 两处经 ANI / audio.xml / 道场录音交叉核实的缺源事件保留原帧，不能改用近似 ID。
        import xml.etree.ElementTree as ET
        verified_gaps = {('meteorswordexplosion', '0'): 'M_CONTROLBLADE_02',
                         ('momentaryslashex', '2'): 'R_DRAWING_SWORD'}
        audio_ids = {el.get('ID') for el in ET.parse(client / 'audio.xml').iter() if el.get('ID')}
        slugs = [s.strip() for s in (args.skills.split(',') if args.skills else ImportMaleSwordsoulAssetsTool.SKILLS) if s.strip()]
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        # CHR 的 [etc motion] 是身体段的权威顺序（状态号 = 7 + 索引）
        motion_index = {}
        try:
            for tag, values in archive.sections(archive.read('character/swordman/swordman.chr'), 'cp950'):
                if tag == 'etc motion':
                    for i, v in enumerate(values):
                        name = str(v).split('/')[-1].lower()
                        if name.endswith('.ani'):
                            name = name[:-4]
                        if name:
                            motion_index.setdefault(name, i)
                    break
        except Exception:
            motion_index = {}
        hashes, rejected, clips, nodes, legacy = {}, [], {}, {}, {}
        source_changed = []
        try:
            def read(path):
                data = archive.read(path)
                hashes[path] = hashlib.sha256(data).hexdigest()
                return data

            for slug in slugs:
                key = 'skill/swordman/' + slug + '.skl'
                entry = skills.get(key)
                if not isinstance(entry, dict):
                    rejected.append({'skill': slug, 'reason': 'missing_skill_entry'})
                    continue
                anims = [str(a) for a in entry.get('animation', [])]
                if not anims:
                    rejected.append({'skill': slug, 'reason': 'no_body_animation_list'})
                    continue
                made, bad = {}, ''
                for name in anims:
                    # 只用通用身体。dsanimation/ 属于 demonicswordsman（魔剑士）路线：
                    # 帧音是 DARK_CRASHER、特效指向 character/demonicswordsman，不能套给剑魂。
                    path = 'character/swordman/animation/' + name + '.ani'
                    if path not in archive.index:
                        bad = 'missing_ani:' + path
                        break
                    data = read(path)
                    _, frames = ParseAniTool.parse_ani(data)
                    if len(frames) != struct.unpack_from('<H', data)[0]:
                        bad = 'incomplete_ani:' + path
                        break
                    if any(f['rotation'] or f['rx'] != 1 or f['ry'] != 1 for f in frames):
                        pass  # 旋转/缩放原样入 clip，见下方 image_*_frames
                    clip = {
                        'dir': 'skill/' + name, 'pvf_path': path, 'source_sha256': hashes[path],
                        'start': min(f['param'] for f in frames), 'count': len(frames),
                        'fps': 1.0, 'loop': False,
                        'frames': [f['param'] for f in frames],
                        'delay': [int(f['delay']) if f['delay'] is not None else 100 for f in frames],
                        'image_pos': [int(frames[0]['x']), int(frames[0]['y'])],
                        'image_pos_frames': [[int(f['x']), int(f['y'])] for f in frames],
                        # 显式保留空盒帧；同 IMG 重复出现也按原生帧序，不去重。
                        'damage_box': {str(i): f['damage_box'] for i, f in enumerate(frames)},
                        'attack_box': {str(i): f['attack_box'] for i, f in enumerate(frames)},
                    }
                    if name in ('bloodrivencharge', 'bloodrivenjump'):
                        clip['actor_box_origin'] = True
                    # 只为完整逐帧导入且已核对空帧的动作声明；旧版稀疏数据仍继承。
                    if name.startswith(('meteorsword', 'flashcut', 'swordofmind', 'hundredsword', 'chargecrash')) \
                            and any(not f['damage_box'] for f in frames):
                        clip['explicit_empty_damage'] = True
                    # 没有 [PLAY SOUND] 的动画不能留空的 "sounds" 键：
                    # BasePlayerCharacter._skill_uses_frame_audio() 用 has("sounds") 判断，
                    # 空字典会被当成"有帧音"而抑制 skills.json 的施放音。
                    frame_sounds = {str(i): [f['sound']] for i, f in enumerate(frames) if f['sound']}
                    for index in list(frame_sounds):
                        ident = verified_gaps.get((name, index))
                        if frame_sounds[index] == [ident] and ident not in audio_ids:
                            clip.setdefault('missing_sounds', {})[index] = frame_sounds.pop(index)
                    if frame_sounds:
                        clip['sounds'] = frame_sounds
                    if any(float(f['rotation']) != 0.0 for f in frames):
                        clip['image_rotation_frames'] = [float(f['rotation']) for f in frames]
                    if any(float(f['rx']) != 1.0 or float(f['ry']) != 1.0 for f in frames):
                        clip['image_rate_frames'] = [[float(f['rx']), float(f['ry'])] for f in frames]
                    made[name] = clip
                if bad:
                    rejected.append({'skill': slug, 'reason': bad})
                    continue
                for name, clip in made.items():
                    previous = existing.get(name, {})
                    if previous and previous.get('source_sha256') != clip['source_sha256'] \
                            and previous.get('pvf_path') == clip['pvf_path']:
                        # 源客户端已从 86幻境 切到 神迹新生：同名文件哈希变化是版本差异，
                        # 记录下来并覆盖，不静默沿用旧数据，也不阻断整批导入。
                        source_changed.append({
                            'clip': name,
                            'old_sha256': previous.get('source_sha256'),
                            'new_sha256': clip['source_sha256'],
                        })
                    clips[name] = clip
                nodes[key] = {
                    # 保留特效导入器已写入的轨道：身体批次重跑不能清掉 animations。
                    'animations': (effects['skills'].get(key, {}).get('animations')
                                   or {name: [] for name in made}),
                    'source': {'pvf': key, 'sha256': hashlib.sha256(archive.read(key)).hexdigest()},
                    'batch': 'body_and_hitbox_only',
                    'evidence': '原身体ANI逐帧/DELAY/IMAGE POS/受击盒/攻击盒/PLAY SOUND；'
                                '特效轨道与对象生命周期未取证，本批不写，禁止当作完整技能还原。',
                }
                # 攻击定义：character/swordman/attackinfo/<身体段>.atk（伤害/击退/命中音）
                attack_info = {}
                for body_name in made:
                    atk_path = 'character/swordman/attackinfo/' + body_name + '.atk'
                    if atk_path not in archive.index:
                        continue
                    sections = archive.sections(read(atk_path), 'cp950')
                    entry_atk = {}
                    for tag, values in sections:
                        if tag.startswith('/') or not tag:
                            continue
                        entry_atk[tag] = values[0] if len(values) == 1 else values
                    if entry_atk:
                        attack_info[body_name] = entry_atk
                if attack_info:
                    nodes[key]['attack_info'] = attack_info
                legacy[key] = entry.get('effect')
        finally:
            archive.file.close()
        report = {
            'client_root': str(client),
            'source_pvf_sha256': hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest(),
            'scope': '剑魂转职技能身体帧/盒/帧音批次；特效与对象挂接未完成',
            'skills': sorted({k.split('/')[-1][:-4] for k in nodes}),
            'animations': sorted(clips),
            'rejected': rejected,
            'source_changed': source_changed,
            'legacy_effect_kept_for_reference': legacy,
            'files_sha256': hashes,
        }
        if args.write:
            for name, clip in clips.items():
                role_text = ImportChrAttributesTool.replace_field(role_text, ['anim_clips'], name, clip)
            timeline = 'res://main/player/GhostKnight_male/native_skill_effects.json'
            for key, node in nodes.items():
                effects['skills'][key] = node
                skill_text = ImportChrAttributesTool.replace_field(skill_text, [key], 'effect', {'native_timeline': timeline})
            for slug in slugs:
                key = 'skill/swordman/' + slug + '.skl'
                sequence = ImportMaleSwordsoulAssetsTool.SEQUENCE.get(slug)
                if not sequence:
                    current = [str(a) for a in skills.get(key, {}).get('animation', [])]
                    sequence = sorted(current, key=lambda a: motion_index.get(str(a).lower(), 9999))
                if sequence:
                    skill_text = ImportChrAttributesTool.replace_field(skill_text, [key], 'animation', sequence)
            for key, node in nodes.items():
                if node.get('attack_info'):
                    skill_text = ImportChrAttributesTool.replace_field(skill_text, [key], 'atk', node['attack_info'])
            for slug, sound_name in ImportMaleSwordsoulAssetsTool.SOUND_FIX.items():
                skill_text = ImportChrAttributesTool.replace_field(
                    skill_text, ['skill/swordman/' + slug + '.skl'], 'sound', sound_name)
            pending = {
                role_path: role_text.encode('utf-8'),
                skill_path: skill_text.encode('utf-8'),
                effect_path: (json.dumps(effects, ensure_ascii=False, indent=1) + '\n').encode('utf-8'),
                folder / 'native_swordsoul_assets.manifest.json': (json.dumps(report, ensure_ascii=False, indent=2) + '\n').encode('utf-8'),
            }
            if role_path.read_bytes().startswith(b'\xef\xbb\xbf'):
                pending[role_path] = b'\xef\xbb\xbf' + pending[role_path]
            if skill_path.read_bytes().startswith(b'\xef\xbb\xbf'):
                pending[skill_path] = b'\xef\xbb\xbf' + pending[skill_path]
            for path, data in pending.items():
                if not path.exists() or path.read_bytes() != data:
                    path.write_bytes(data)
        print('SWORDSOUL ASSETS skills=', len(nodes), 'clips=', len(clips),
              'rejected=', len(rejected), 'write=', args.write)
        for item in rejected:
            print('   SKIP', item['skill'], item['reason'])


def _resolve_skill_frame_path(ani, template, frame_index):
    """ANI 的帧号只索引 IMG 内部，不是暴风式的分层后缀。"""
    if '/hundredsword/weapon' in template and template.endswith('%02d.img'):
        # 神迹新生原包：前四组 01 仅 0/1 帧有像素，00 仅 2 帧有像素。
        # 第五组的蓝色发光层是 03，普通斩击层 02 为空占位。
        name = ani.lower().split('/')[-1]
        if name in ('weaponready5dodge.ani', 'weaponslash5dodge.ani'):
            return template % 3
        if name == 'weaponslash5normal.ani':
            return template % 2
        if name.startswith('weaponready'):
            return template % 1
        if name.startswith('weaponslash'):
            return template % 0
        raise ValueError('未映射的暴风式武器层 ' + name)
    return template % int(frame_index)


class ImportMaleSwordsoulEffectsTool:
    """86剑魂转职技能特效：沿用已接入技能的同一接入规则——轨道取自
    character/swordman/effect/animation/<技能目录>/，按命名对应到身体阶段并叠加（含 ALS 递归）。
    本表是"命名对应"的工程映射，未逐帧反汇编取证；缺失源显式记录，不猜替代。"""

    ROOT = 'character/swordman/effect/animation/'
    ## 独立世界对象的轨道标注（2026-11-21）：按 ANI 文件名前缀认定为"放下就不跟人走"的层。
    ## 这是**工程标注**，不是源程序级证据；运行时 SkillObject 只认这个字段，不再按文件名猜。
    WORLD_TRACK_PREFIXES = {
        'swordman_tombstoneswamp': ['tombstone'],
        'swordman_bloodboom': ['finish_bloodboom_finish_'],
        # 邪光斩：grandwave.ani 是飞出去的剑气本体（6 帧 350ms）；
        # 精确到扩展名，避免把 grandwavefullcharge*/grandwaveoncharge* 一起摘走。
        'grandwave': ['grandwave.ani'],
        # 无双波：blast2.ani 是强蓄力释放的爆炸波本体（9 帧 810ms，mu-asura-explode.img）。
        'standalonewave': ['blast2.ani'],
        # 不动明王阵：circle/create/hold 三组轨道都是阵体/焰珠/锁定层，整组摘成世界对象。
        'wavespinarea': ['circle', 'create', 'hold'],
    }
    # 五类武器挥击声（86 swordman.chr weapon 组）：A=普通挥击，B=收招。
    WEAPON_SWING = {
        'ssword': ('R_MINERALSWDA', 'MINERALSWDB'),
        'katana': ('R_KATANAA', 'KATANAB'),
        'club': ('R_STICKA', 'STICKB_01'),
        'hsword': ('R_SQUARESWDA', 'SQUARESWDB'),
        'beamsword': ('R_BEAMSWDA', 'BEAMSWDB'),
    }
    # SQR 里 sq_PlaySound 的程序音效（ANI 帧音之外），按状态的语义挂到对应身体段。
    NUT_AUDIO = {
        'swordman_swordofmind': {
            # onAfterSetState 进入施放状态时播放（nut:69）
            'swordofmindcharge': [{'id': 'GUE_FLEETNESS_CAST', 'frame': 0}],
            # 状态分支末尾的喊声（nut:148），挂在攻击段起手
            'swordofmindchargeattack': [{'id': 'SM_GUE_FLEETNESS', 'frame': 0}],
        },
    }

    # 训练场同武器轻按、长按录音。第 0 帧保持蓄力，松开或到顶后才进入第 1 帧。
    STAGE_AUDIO = {
        'chargecrash': {
            'chargecrashdash': [{'id': 'CCRASH_MOVING', 'frame': 0}, {'id': 'SM_CHARGE_CRASH', 'frame': 0}],
            'chargecrashupper': [{'id': 'SM_CHARGE_CRASH_UP', 'frame': 0}],
            'chargecrashfinish': [{'id': 'CCRASH_GET', 'frame': 0}, {'id': 'SM_CHARGE_CRASH_DOWN', 'frame': 1},
                                  {'id': 'CCRASH_CRASH', 'frame': 1}],
        },
    }
    # 按 SoundPacks 文件名语义确定的音效 ID（audio.xml 反查）：
    # 这些 ID 在对应技能的 .ani 里**没有**，属于原版单独准备的技能音。
    # 与 anim_clips 已有的帧音自动去重，避免同一 ID 双播。
    AUDIO_PLAN = {
        'chargecrashex': {
            'chargecrashdash': [],
            'chargecrashexshoulder': ['CCRASH_MOVING', 'SM_CHARGE_CRASH'],
            'chargecrashexpick': ['CCRASH_MOVING', 'SM_CHARGE_CRASH_DOWN'],
            'chargecrashexupper': [],
        },
        'swordman_flashcut': {
            'flashcutready_body': [],
            # 神迹新生实机只匹配到身体 ANI 的 SM_BOONGSAN，不按同名文件叠加第二声。
            'flashcutatk_body': [],
            'flashcutend_body': [],
        },
        'swordman_swordofmind': {
            'swordofmindcharge': ['GUE_FLEETNESS_CAST'],
            'swordofmindchargeattract': [],
            'swordofmindchargeattack': ['GUE_FLEETNESS', 'GUE_FLEETNESS_EXP'],
        },
        'hitback': {'hitback': ['SM_HITBACK']},
        'flowmindone': {'flowmindone': ['RYUSIM_3']},
        'flowmindtwo': {
            'flowmindtwojump': [],
            'flowmindtwoattack1': ['RYUSIM_3'],
            'flowmindtwoattack2': ['RYUSIM_3'],
            'flowmindtwolanding': ['RYUSIM_DOWN'],
        },
        'flowmind': {
            'flowmindstart': ['RYUSIM_READY'],
            'flowmindstay': [],
        },
        'flowmindthree': {
            'flowmindthreeready': ['RYUSIM_READY'],
            # 当前源 ANI/SQR 无 RUYSIM_KANG 调用依据；喊声沿用身体 ANI 的 SM_GUE_ATK_01。
            'flowmindthreeattack': [],
        },
    }

    # 这些技能是冲撞/反击/蓄势，不是挥剑连击：挂五武器挥击声会明显不像原版。
    NO_WEAPON_SWING = {'chargecrashex', 'hitback', 'hundredsword', 'swordman_meteorsword'}
    # 冲撞类技能里仍有真正的挥剑段：只给指定身体段挂挥击声（突进是肩撞不是挥刀）。
    # 破军升龙击仅上斩挂 A 组挥击声，长按追加下捶独立使用 CCRASH_CRASH。
    WEAPON_SWING_BODIES = {'chargecrash': {'chargecrashupper'}}

    # 没有手写映射表、走 auto_plan 自动对应的转职技能
    EXTRA = [
        'swordman_tombstoneswamp', 'ghostsidewind', 'swordman_slashofboom',
        'swordman_bladephantom', 'ghoststep', 'ghoststepslash', 'swordman_bladephantomex',
        'tombstonerainex', 'kalla', 'swordman_zigadvent', 'tombstonerain',
        'swordman_slashofhell', 'blache', 'triplestab',
        'swordman_bloodboom', 'sacrifice', 'bloodsword', 'outragebreak',
        'swordman_bloodsnatch', 'bloodyrave', 'hellbenter', 'swordman_rage',
        'swordman_fatalblood', 'grabblastbloodex', 'swordman_sacrifice', 'frenzy',
        'swordman_bloodmarble', 'swordman_bloodriven', 'grabblastblood',
        'wavespinarea', 'grandwave', 'standalonewave', 'releasewave', 'firewaveex',
        'swordman_lightninggod', 'waveeye', 'shockwavearea', 'icewaveex', 'firewave',
        'swordman_indaramang', 'wavemark', 'swordman_vajra', 'reflectguard', 'icewave',
    ]

    PLAN = {
        'swordman_fatalblood': {
            'fatalblood1hit_body': ['fatalblood/1hitback_00.ani', 'fatalblood/1hitback_01.ani',
                                    'fatalblood/1hitfront_00.ani', 'fatalblood/1hitfront_01.ani',
                                    'fatalblood/1hitfront_02.ani', 'fatalblood/1hitfront_03.ani',
                                    'fatalblood/1hitfront_04.ani', 'fatalblood/directionforeground.ani'],
            'fatalblood2hit_body': ['fatalblood/2hitback_00.ani', 'fatalblood/2hitback_01.ani',
                                    'fatalblood/2hitback_02.ani', 'fatalblood/2hitfront_00.ani',
                                    'fatalblood/2hitfront_01.ani', 'fatalblood/2hitfront_02.ani',
                                    'fatalblood/2hitfrontb_00.ani'],
            'fatalblood3hit_body': ['fatalblood/3hitback_00.ani', 'fatalblood/3hitback_01.ani',
                                    'fatalblood/3hitback_02.ani', 'fatalblood/3hitback_03.ani']
                                   + ['fatalblood/3hitfront_%02d.ani' % i for i in range(8)]
                                   + ['fatalblood/3hitfrontb_00.ani', 'fatalblood/3hitground_00.ani'],
            'fatalblood3hitfail_body': ['fatalblood/3hitfailback_%02d.ani' % i for i in range(4)]
                                       + ['fatalblood/3hitfailfront_%02d.ani' % i for i in range(5)]
                                       + ['fatalblood/3hitfailfrontb_00.ani'],
        },
        'swordman_rage': {
            'ragestartbody_body': ['rage/start/ragestartcast_00.ani', 'rage/start/ragestartfront_00.ani',
                                   'rage/start/ragestartfront_01.ani', 'rage/start/ragestartfront_02.ani',
                                   'rage/start/ragestartfront_03.ani'],
            'rageloop01body_body': ['rage/loop/01/rageloop01tracestart_00.ani', 'rage/loop/01/rageloop01tracestart_01.ani',
                                    'rage/loop/01/rageloop01traceloop_00.ani', 'rage/loop/01/rageloop01traceloop_01.ani',
                                    'rage/loop/01/rageloop01traceend_00.ani', 'rage/loop/01/rageloop01traceend_01.ani',
                                    'rage/loop/01/rageloop01shadow_00.ani'],
            'rageloop02body_body': ['rage/loop/02/rageloop02tracestart_00.ani', 'rage/loop/02/rageloop02tracestart_01.ani',
                                    'rage/loop/02/rageloop02traceloop_00.ani', 'rage/loop/02/rageloop02traceloop_01.ani',
                                    'rage/loop/02/rageloop02traceend_00.ani', 'rage/loop/02/rageloop02traceend_01.ani',
                                    'rage/loop/02/rageloop02shadow_00.ani'],
            'rageloop03body_body': ['rage/loop/03/rageloop03tracestart_00.ani', 'rage/loop/03/rageloop03tracestart_01.ani',
                                    'rage/loop/03/rageloop03traceloop_00.ani', 'rage/loop/03/rageloop03traceloop_01.ani',
                                    'rage/loop/03/rageloop03traceend_00.ani', 'rage/loop/03/rageloop03traceend_01.ani',
                                    'rage/loop/03/rageloop03shadow_00.ani'],
            'rageloop04body_body': ['rage/loop/04/rageloop04tracestart_00.ani', 'rage/loop/04/rageloop04tracestart_01.ani',
                                    'rage/loop/04/rageloop04traceloop_00.ani', 'rage/loop/04/rageloop04traceloop_01.ani',
                                    'rage/loop/04/rageloop04traceend_00.ani', 'rage/loop/04/rageloop04traceend_01.ani',
                                    'rage/loop/04/rageloop04shadow_00.ani'],
            'rageendbody_body': ['rage/end/rageendback_00.ani', 'rage/end/rageendfront_00.ani',
                                 'rage/end/rageendfront_01.ani', 'rage/end/rageendfront_02.ani',
                                 'rage/end/rageendslash_00.ani', 'rage/end/rageendslash_01.ani',
                                 'rage/end/rageendslash_02.ani', 'rage/end/rageendslash_03.ani'],
        },
        'frenzy': {
            'frenzy1': ['frenzy/cast.ani', 'frenzy/buff.ani', 'frenzy/createball.ani', 'frenzy/ball.ani',
                        'frenzy/balllayer.ani', 'frenzy/balltail.ani']
                       + ['frenzy/balltail%d.ani' % i for i in range(1, 5)]
                       + ['frenzy/blast.ani'] + ['frenzy/xuesetulu_start_%s.ani' % s for s in ['l', 'n', 'sub']]
                       + ['frenzy/xuesetulu_atk1_%s.ani' % s for s in ['l', 'n', '1_l', '1_n']]
                       + ['frenzy/sword1-%d.ani' % i for i in range(1, 5)],
            'frenzy2': ['frenzy/sword2-%d.ani' % i for i in range(1, 5)]
                       + ['frenzy/xuesetulu_atk2_%s.ani' % s for s in ['l', 'n', '2_l', '2_n']],
            'frenzy3': ['frenzy/sword3-%d.ani' % i for i in range(1, 5)]
                       + ['frenzy/xuesetulu_atk3_%s.ani' % s for s in ['l', 'n', '3_l', '3_n']],
            'frenzy4': ['frenzy/sword4-%d.ani' % i for i in range(1, 5)]
                       + ['frenzy/xuesetulu_atk4_%s.ani' % s for s in ['l', 'n', '4_l', '4_n']]
                       + ['frenzy/xuesetulu_end_boom_sub.ani', 'frenzy/xuesetulu_end_boom_sub_xuewu.ani'],
        },
        'bloodsword': {
            'bloodswordmake': ['bloodsword/make.ani', 'bloodsword/make_dodge.ani'],
            'bloodswordcharge': ['bloodsword/charge.ani', 'bloodsword/charge_body.ani',
                                 'bloodsword/charge_dodge.ani', 'bloodsword/dust.ani'],
        },
        'bloodyrave': {
            'bloodyraveinhale': ['bloodyrave/bloodyravecharge_0%d.ani' % i for i in range(1, 4)]
                                + ['bloodyrave/start1.ani', 'bloodyrave/start2.ani', 'bloodyrave/line1.ani',
                                   'bloodyrave/line2.ani', 'bloodyrave/loop1.ani', 'bloodyrave/loop2.ani'],
            'bloodyraveslash': ['bloodyrave/bloodyraveslash_01.ani', 'bloodyrave/sword1.ani', 'bloodyrave/sword2.ani',
                                'bloodyrave/sword3.ani', 'bloodyrave/sword4.ani', 'bloodyrave/typhoon.ani',
                                'bloodyrave/hit.ani', 'bloodyrave/end.ani']
                               + ['bloodyrave/bloodyravetyphoonloop_%02d.ani' % i for i in range(1, 6)]
                               + ['bloodyrave/bloodyravecastingend_%02d.ani' % i for i in range(1, 6)],
        },
        'swordman_bloodriven': {
            'bloodrivencast': ['bloodriven/cast_cast_normal.ani', 'bloodriven/cast_cast_dodge.ani',
                               'bloodriven/cast_circle_dodge.ani', 'bloodriven/cast_change_glow1.ani',
                               'bloodriven/cast_change_glow2.ani', 'bloodriven/cast_change_glow3.ani'],
            'bloodrivencharge': ['bloodriven/loop_circle_glow.ani']
                                + ['bloodriven/loop_circle_glow%d.ani' % i for i in range(1, 6)],
            'bloodrivenchange': ['bloodriven/change_circle.ani', 'bloodriven/change_change2_castglow.ani',
                                 'bloodriven/change_change2_castglow2.ani', 'bloodriven/change_riven_boomline.ani',
                                 'bloodriven/change_riven_bottomblood.ani', 'bloodriven/change_riven_changeglow.ani',
                                 'bloodriven/change_riven_glowall.ani', 'bloodriven/change_riven_plusglow.ani'],
        },
        'swordman_bloodsnatch': {
            'bloodsnatchdash_body': ['bloodsnatch/bloodsnatchdash_dust.ani'],
            'bloodsnatchfinish_body': ['bloodsnatch/bloodsnatchboomb_%02d.ani' % i for i in range(3)]
                                      + ['bloodsnatch/bloodsnatchboomf_%02d.ani' % i for i in range(13)],
            'bloodsnatchcatch_body': ['bloodsnatch/bloodsnatchshot1.ani'],
            'bloodsnatchdashcatch_body': ['bloodsnatch/bloodsnatchshot2.ani'],
        },
        'swordman_bladephantom': {'grab': []},  # 239 的独立阵体由 import_ghost_step 导入。
        'swordman_vajra': {
            'vajracast': ['vajra/vajra_start_eff_a.ani', 'vajra/vajra_start_eff_b.ani',
                          'vajra/vajra_start_eff_c.ani', 'vajra/vajra_start_eff_d.ani',
                          'vajra/vajra_start_eff_e.ani', 'vajra/vajra_start_eff_f.ani',
                          'vajra/vajra_start_06_hand_lightning_b.ani',
                          'vajra/vajra_start_07_hand_cloud.ani'],
            'vajrafinish': [],
        },
        'standalonewave': {
            'standalonewaveready': ['standalonewave/charge1.ani', 'standalonewave/charge2.ani'],
            'standalonewavebasic': ['standalonewave/slash1.ani', 'standalonewave/slash2.ani',
                                    'standalonewave/floor.ani'],
            'standalonewavestrong': ['standalonewave/blast1.ani', 'standalonewave/blast2.ani',
                                     'standalonewave/slash1.ani', 'standalonewave/slash2.ani'],
        },
        'grandwave': {
            # 阿修罗波动剑：特效是 effect/animation 根目录的单文件，不在子目录里。
            'wave': ['grandwave.ani', 'grandwavefullcharge1.ani', 'grandwavefullcharge2.ani',
                     'grandwaveoncharge1.ani', 'grandwaveoncharge2.ani'],
        },
        'releasewave': {'wave': ['releasewave1.ani', 'releasewave2.ani']},
        'firewave': {'wave': ['firewave.ani']},
        'icewave': {'wave': ['icewave.ani']},
        # 极炎/极冰没有独立素材，复用同族基础版（属性色差异未还原），标注在 evidence。
        'firewaveex': {'wave': ['firewave.ani']},
        'icewaveex': {'wave': ['icewave.ani']},
        'chargecrash': {
            'chargecrashdash': ['chargecrash/dash.ani', 'chargecrash/dustdash.ani'],
            'chargecrashupper': ['chargecrash/up-slash.ani'],
            'chargecrashfinish': ['chargecrash/down-slash.ani', 'chargecrash/dustdashlast.ani'],
            'chargecrashexshoulder': [], 'chargecrashexpick': [], 'chargecrashexupper': [],
        },
        'chargecrashex': {
            'chargecrashdash': [], 'chargecrashupper': ['chargecrashex/upper.ani'], 'chargecrashfinish': [],
            'chargecrashexshoulder': ['chargecrashex/shoulder.ani', 'chargecrashex/shoulderlineup.ani',
                                      'chargecrashex/shoulderlinebottom.ani', 'chargecrashex/shoulderbottom.ani'],
            'chargecrashexpick': ['chargecrashex/pick.ani', 'chargecrashex/picklineup.ani',
                                  'chargecrashex/picklinebottom.ani'],
            'chargecrashexupper': ['chargecrashex/upperbody.ani', 'chargecrashex/upperchargeup.ani',
                                   'chargecrashex/upperdustback.ani', 'chargecrashex/upperdustfoward.ani',
                                   'chargecrashex/enemybottom.ani'],
        },
        'swordman_flashcut': {
            'flashcutready_body': ['flashcut/flashcutready_eff_%02d.ani' % i for i in range(8)],
            'flashcutatk_body': ['flashcut/flashcutatk_eff_%02d.ani' % i for i in range(4)],
            'flashcutend_body': (['flashcut/flashcutend_eff_%02d.ani' % i for i in range(1, 8)]
                                 + ['flashcut/flashcutend_smoke_00.ani', 'flashcut/flashcutend_smoke_01.ani']
                                 + ['flashcut/fcfinish01_eff_00.ani', 'flashcut/fcfinish01_eff_01.ani']
                                 + ['flashcut/fcfinish02_eff_%02d.ani' % i for i in range(3)]
                                 + ['flashcut/fcfinish03_eff_%02d.ani' % i for i in range(4)]
                                 + ['flashcut/fcfinish04_eff_%02d.ani' % i for i in range(5)]
                                 + ['flashcut/fcfinish05_eff_%02d.ani' % i for i in range(7)]
                                 + ['flashcut/flashcutsmoke_eff_%02d.ani' % i for i in range(3)]
                                 + ['flashcut/flashcutbg_01.ani', 'flashcut/flashcutbg_02.ani']),
        },
        'swordman_swordofmind': {
            'swordofmindcharge': ['swordofmind/charge.ani', 'swordofmind/charge_ani.ani',
                                  'swordofmind/charge_repeat.ani', 'swordofmind/charging.ani',
                                  'swordofmind/charge_pull.ani', 'swordofmind/charge_spin_eff.ani'],
            'swordofmindchargeattract': ['swordofmind/marking_1.ani', 'swordofmind/marking_2.ani',
                                         'swordofmind/marking_3.ani'],
            'swordofmindchargeattack': ['swordofmind/attack_casting.ani', 'swordofmind/attack_dash.ani',
                                        'swordofmind/attack_sword.ani', 'swordofmind/attack_dust_back.ani',
                                        'swordofmind/attack_dust_front.ani', 'swordofmind/cross_eff.ani',
                                        'swordofmind/last_hit.ani', 'swordofmind/newhit.ani'],
        },
        'hundredsword': {
            'hundredswordready': ['hundredsword/ready.ani'],
            **{'hundredswordmoveready%d' % i: ['hundredsword/weaponready%dnormal.ani' % i] for i in range(1, 5)},
            'hundredswordmoveready5': ['hundredsword/weaponready5normal.ani', 'hundredsword/weaponready5dodge.ani'],
            'hundredswordmoveslash1': ['hundredsword/weaponslash1normal.ani', 'hundredsword/light1.ani', 'hundredsword/lighttail1.ani'],
            'hundredswordmoveslash2': ['hundredsword/weaponslash2normal.ani', 'hundredsword/light2.ani', 'hundredsword/lighttail2.ani'],
            'hundredswordmoveslash3': ['hundredsword/weaponslash3normal.ani', 'hundredsword/light3.ani', 'hundredsword/lighttail3.ani'],
            'hundredswordmoveslash4': ['hundredsword/weaponslash4normal.ani'],
            'hundredswordmoveslash5': ['hundredsword/weaponslash5normal.ani', 'hundredsword/weaponslash5dodge.ani'],
            'hundredswordfinish': (['hundredsword/finishslash.ani', 'hundredsword/finishflash.ani',
                                    'hundredsword/finishfloor.ani', 'hundredsword/finishparticle1.ani',
                                    'hundredsword/finishparticle2.ani']
                                   + ['hundredsword/finishcircle%d.ani' % i for i in range(1, 5)]
                                   + ['hundredsword/finishtail%d.ani' % i for i in range(1, 5)]),
        },
        'hitback': {'hitback': []},
        'flowmindone': {
            'flowmindone': ['flowmindone/move_shadow_normal.ani', 'flowmindone/dash_dodge.ani',
                            'flowmindone/short_heavy_add_dodge.ani', 'flowmindone/move_shadow_dodge1.ani',
                            'flowmindone/move_shadow_dodge2.ani'],
        },
        'flowmindtwo': {
            'flowmindtwojump': ['flowmindtwo/fallstate_two_air.ani', 'flowmindtwo/fallstate_two_leap.ani'],
            'flowmindtwolanding': ['flowmindtwo/fallstate_two_air.ani'],
            'flowmindtwoattack1': ['flowmindtwo/attack1_normal.ani', 'flowmindtwo/attack1_dodge.ani'],
            'flowmindtwoattack2': ['flowmindtwo/attack2_dodge1.ani', 'flowmindtwo/attack2_dodge2.ani'],
        },
        'flowmindthree': {
            'flowmindthreeready': [],
            'flowmindthreeattack': ['flowmindthree/effect_dodge.ani', 'flowmindthree/line_dodge.ani'],
        },
        'flowmind': {
            'flowmindstart': [],
            'flowmindstay': [],
            'flowmindone': ['flowmindone/move_shadow_normal.ani', 'flowmindone/dash_dodge.ani'],
            'flowmindoneadd': ['flowmindone/short_heavy_add_dodge.ani'],
            'flowmindtwojump': ['flowmindtwo/fallstate_two_air.ani', 'flowmindtwo/fallstate_two_leap.ani'],
            'flowmindtwolanding': ['flowmindtwo/fallstate_two_air.ani'],
            'flowmindtwoattack1': ['flowmindtwo/attack1_normal.ani', 'flowmindtwo/attack1_dodge.ani'],
            'flowmindtwoattack2': ['flowmindtwo/attack2_dodge1.ani', 'flowmindtwo/attack2_dodge2.ani'],
            'flowmindthreeready': [],
            'flowmindthreeattack': ['flowmindthree/effect_dodge.ani', 'flowmindthree/line_dodge.ani'],
            'flowmindonefallstate': ['flowmindone/fallstate_one_start.ani'],
            'flowmindonefallone': ['flowmindone/fallstate_one_leap.ani'],
            'flowmindonefalltwo': ['flowmindone/fallstate_one_leap.ani'],
            'flowmindonefallstateend': ['flowmindone/fallstate_one_end.ani'],
        },
        'swordman_meteorsword': {
            'meteorswordstart': ['meteorsword/up_meteorsword_start_dust.ani'],
            'meteorswordcharge': ['meteorsword/charge_meteorsword_charge.ani',
                                  'meteorsword/fullcharge_meteorsword_fullcharge.ani'],
            'meteorswordchargefinish': ['meteorsword/chargefinish_meteorsword_charge.ani'],
            'meteorswordup': ['meteorsword/up_meteorsword_dash.ani', 'meteorsword/up_meteorsword_upeffect.ani',
                              'meteorsword/meteorsword_target.ani'],
            'meteorsworddrop': ['meteorsword/drop_meteorsword_dash.ani'],
            'meteorswordexplosion': (['meteorsword/exp_meteorsword_exp_main.ani', 'meteorsword/exp_meteorsword_exp_line.ani',
                                      'meteorsword/exp_meteorsword_exp_floor.ani', 'meteorsword/exp_meteorsword_exp_dust1.ani',
                                      'meteorsword/exp_meteorsword_exp_dust2.ani', 'meteorsword/exp_meteorsword_exp_stone.ani',
                                      'meteorsword/exp_meteorsword_shock.ani', 'meteorsword/exp_meteorsword_crack.ani',
                                      'meteorsword/exp_meteorsword_circle.ani', 'meteorsword/exp_meteorsword_circle2.ani']
                                     + ['meteorsword/exp_meteorsword_exp_particle%d.ani' % i for i in range(1, 9)]
                                     + ['meteorsword/exp_meteorsword_exp_patricle1.ani']),
        },
    }

    @staticmethod
    def auto_plan(archive_index, slug, bodies, prefix='character/swordman/effect/animation/'):
        """没有手写映射表的技能：按特效目录 + 命名/阶段词/数字对应身体段。
        返回 (mapping, unassigned)。宁可留空也不硬塞错段。"""
        short = slug[len('swordman_'):] if slug.startswith('swordman_') else slug
        dirs = {}
        for path in archive_index:
            if not path.startswith(prefix):
                continue
            rest = path[len(prefix):]
            if '/' not in rest:
                continue
            d, f = rest.split('/', 1)
            dirs.setdefault(d, []).append(f)
        candidates = [d for d in dirs if d == short or d == slug]
        if not candidates:
            return None, []
        anis = sorted(f for f in dirs[candidates[0]] if f.lower().endswith('.ani'))
        mapping = {b: [] for b in bodies}
        rest_files = []
        stages = ['ready', 'attack', 'slash', 'cast', 'finish', 'charge', 'start', 'loop', 'end',
                  'move', 'jump', 'hit', 'smash', 'boom', 'expl', 'circle', 'dust', 'sword',
                  'ball', 'wave', 'spin', 'dash', 'catch', 'add', 'mark', 'wing', 'spear']
        if len(bodies) == 1:
            return {bodies[0]: [candidates[0] + '/' + f for f in anis]}, []

        def score(body, base):
            """给"特效文件 -> 身体段"打分：数字段命中权重最高，阶段词次之。"""
            s = 0
            low_body = body.lower()
            if low_body in base:
                s += 100
            bd = set(re.findall(r'\d', low_body))
            fd = set(re.findall(r'\d', base))
            if bd and fd:
                s += 10 if (bd & fd) else -6
            bs = {t for t in stages if t in low_body}
            fs = {t for t in stages if t in base}
            if bs and fs:
                s += len(bs & fs) * 3
                if not (bs & fs):
                    s -= 4
            return s

        for f in anis:
            base = f[:-4].lower()
            best, best_score = None, 0
            for b in bodies:
                sc = score(b, base)
                if sc > best_score:
                    best, best_score = b, sc
            if best:
                mapping[best].append(candidates[0] + '/' + f)
            else:
                rest_files.append(f)
        return mapping, rest_files

    @staticmethod
    def run(argv):
        import hashlib
        import os
        import posixpath
        import re
        import shutil
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportMaleSwordsoulEffectsTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        ap.add_argument('--skills', default='', help='逗号分隔技能 slug；留空=全部')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('剑魂特效仅允许本轮86源')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_male'
        effect_path = folder / 'native_skill_effects.json'
        effects = json.loads(effect_path.read_text(encoding='utf-8-sig'))
        manifest_path = folder / 'native_swordsoul_effects.manifest.json'
        previous_report = (json.loads(manifest_path.read_text(encoding='utf-8-sig'))
                           if manifest_path.exists() else {})
        skill_json = json.loads((folder / 'GhostKnight_male_skills.json').read_text(encoding='utf-8-sig'))
        role_json = json.loads((folder / 'GhostKnight_male.json').read_text(encoding='utf-8-sig'))
        slugs = [s.strip() for s in (args.skills.split(',') if args.skills
                 else list(ImportMaleSwordsoulEffectsTool.PLAN) + ImportMaleSwordsoulEffectsTool.EXTRA) if s.strip()]
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        hashes, absent, sound_ids = set(), set(), set()
        written = {}
        report_unassigned = {}

        def raw(name):
            data = archive.read(name)
            hashes.add((name, hashlib.sha256(data).hexdigest()))
            return data

        def track(name, start=0, layer=10000, stack=()):
            if name in stack:
                raise ValueError('循环ALS: ' + name)
            if name not in archive.index:
                absent.add(name)
                return []
            data = raw(name)
            _, frames = ParseAniTool.parse_ani(data)
            if len(frames) != struct.unpack_from('<H', data)[0]:
                raise ValueError('不完整ANI: ' + name)
            rows = []
            for f in frames:
                img = 'sprite/' + f['path'].lower() if f['path'] not in ('?', '') else ''
                if '%' in img:
                    try:
                        img = _resolve_skill_frame_path(name, img, f['param'])
                    except (TypeError, ValueError):
                        absent.add(name + ' [img_template]')
                        return []
                rows.append({'img': img, 'index': f['param'], 'delay': max(1, f['delay'] or 1),
                             'pos': [f['x'], f['y']], 'rate': [f['rx'], f['ry']],
                             'rgba': f['rgba'], 'rotation': f['rotation'],
                             'blend': f['graphic_effect'], 'flip': f['flip_type'],
                             'sounds': [f['sound']] if f['sound'] else []})
                if f['sound']:
                    sound_ids.add(f['sound'])
            result = [{'ani': name, 'start_ms': start, 'layer': layer, 'frames': rows}]
            als = name + '.als'
            if als in archive.index:
                sections = archive.sections(raw(als), 'cp950')
                refs = {v[1].lower(): posixpath.normpath(posixpath.join(posixpath.dirname(name), v[0].lower()))
                        for k, v in sections if k == 'use animation'}
                for tag, v in sections:
                    if tag not in ['add', 'none effect add', 'create draw only object',
                                   'create draw only object follow parent']:
                        continue
                    dx = dy = dz = 0
                    if tag.startswith('create draw only object'):
                        frame, ref, dx, dy, dz = v[:5]
                        z = 10000
                    else:
                        frame, z, ref = v[:3]
                    if not 0 <= frame < len(frames):
                        # 部分技能的 ALS 引用了超出主 ANI 的帧号：跳过该层并记录，不中断整次导入。
                        absent.add(als + '#frame_out_of_range')
                        continue
                    delay = sum(max(1, f['delay'] or 1) for f in frames[:frame])
                    for child in track(refs[ref.lower()], start + delay, z, stack + (name,)):
                        previous = child.get('offset', [0, 0])
                        child['offset'] = [previous[0] + dx, previous[1] + dy - dz]
                        child['binding'] = {'file': als, 'tag': tag, 'frame': frame}
                        result.append(child)
            return result

        def ani_duration(rel):
            path = ImportMaleSwordsoulEffectsTool.ROOT + rel
            if path not in archive.index:
                return 100
            _, frames = ParseAniTool.parse_ani(archive.read(path))
            # 与运行时 _clip_frame_dur 一致：≥3000ms 视为 hold 标记，按 500ms 计。
            total = 0
            for f in frames:
                d = max(1, f['delay'] or 1)
                total += 500 if d >= 3000 else d
            return total or 100

        def schedule(names):
            # 无程序时序证据的层仅按并行工程映射导入；文件名字典序不代表技能阶段。
            # 落盘后由修复器优先读取身体 ALS，并为已取证对象构建明确状态轨道。
            return [(name, 0) for name in names]

        try:
            for slug in slugs:
                key = 'skill/swordman/' + slug + '.skl'
                if key not in effects['skills']:
                    continue
                plan = ImportMaleSwordsoulEffectsTool.PLAN.get(slug)
                animations = {}
                auto_rest = []
                if plan is not None:
                    for body, names in plan.items():
                        tracks = []
                        for rel, start in schedule(names):
                            tracks.extend(track(ImportMaleSwordsoulEffectsTool.ROOT + rel, start=start))
                        animations[body] = tracks
                else:
                    bodies = [str(a) for a in skill_json.get(key, {}).get('animation', [])]
                    if not bodies:
                        continue
                    mapping, auto_rest = ImportMaleSwordsoulEffectsTool.auto_plan(archive.index, slug, bodies)
                    if mapping is None:
                        continue
                    for body, names in mapping.items():
                        tracks = []
                        for rel, start in schedule(names):
                            tracks.extend(track(ImportMaleSwordsoulEffectsTool.ROOT + rel, start=start))
                        animations[body] = tracks
                node = effects['skills'][key]
                node['animations'] = animations
                # 五武器挥击声：每段起手 A 组、末段收招 B 组（与里·鬼剑术同一套 CHR weapon wav）。
                segment_bodies = [str(a) for a in skill_json.get(key, {}).get('animation', [])]
                if segment_bodies and slug not in ImportMaleSwordsoulEffectsTool.NO_WEAPON_SWING:
                    weapon_audio = {}
                    only_bodies = ImportMaleSwordsoulEffectsTool.WEAPON_SWING_BODIES.get(slug)
                    for weapon, (a_id, b_id) in ImportMaleSwordsoulEffectsTool.WEAPON_SWING.items():
                        per_body = {}
                        for index, body in enumerate(segment_bodies):
                            # 冲撞类技能只给指定挥剑段挂挥击声（如破军升龙击仅上斩段）。
                            if only_bodies is not None and body not in only_bodies:
                                continue
                            # 只给**该段身体有攻击盒**的段落挂挥击声：冲撞/蓄势/收招段没有挥刀，
                            # 一律挂 A/B 会把整套动作铺满挥击声（原版不是这样）。
                            boxes = (role_json['anim_clips'].get(body, {}) or {}).get('attack_box') or {}
                            if not any(boxes.values()):
                                continue
                            per_body[body] = [{'time_ms': 60 if body == 'chargecrashupper' else 0,
                                               'id': b_id if index == len(segment_bodies) - 1 else a_id}]
                        if per_body:
                            weapon_audio[weapon] = per_body
                    if weapon_audio:
                        node['weapon_audio'] = weapon_audio
                stage_audio = (ImportMaleSwordsoulEffectsTool.NUT_AUDIO.get(slug)
                               or ImportMaleSwordsoulEffectsTool.STAGE_AUDIO.get(slug))
                if stage_audio:
                    node['frame_audio'] = {body: list(events) for body, events in stage_audio.items()}
                    for events in stage_audio.values():
                        for event in events:
                            sound_ids.add(str(event['id']))
                plan_audio = ImportMaleSwordsoulEffectsTool.AUDIO_PLAN.get(slug)
                if plan_audio is not None:
                    frame_audio = node.get('frame_audio', {})
                    for body, ids in plan_audio.items():
                        # 显式空列表清除旧补充帧音；身体 ANI 的 sounds 不受影响。
                        if not ids:
                            frame_audio[body] = []
                            continue
                        merged = list(frame_audio.get(body, []))
                        have = {str(event['id']) for event in merged}
                        for ident in ids:
                            if ident not in have:
                                merged.append({'id': ident, 'frame': 0})
                                sound_ids.add(str(ident))
                        if merged:
                            frame_audio[body] = merged
                    if frame_audio:
                        node['frame_audio'] = frame_audio
                node['effect_mapping'] = 'naming_correspondence'
                node['evidence'] = ('特效 ANI/ALS 取自 character/swordman/effect/animation 对应技能目录，'
                                    '按命名对应身体阶段；沿用已接入技能的接入规则，未逐帧反汇编取证。'
                                    '源缺失项已记录，不猜替代。')
                written[slug] = sum(len(v) for v in animations.values())
                if auto_rest:
                    report_unassigned[slug] = sorted(auto_rest)[:40]
        finally:
            archive.file.close()
        report = {
            'client_root': str(client),
            'skills': written,
            'unassigned': report_unassigned,
            'missing_sources': sorted(absent),
            'sound_ids': sorted(sound_ids),
            'files_sha256': dict(hashes),
        }
        # 人工核实的排除项与源空轨道记录须跨重导保留；缺键时不补空字段。
        for name in ('audio_exclusions', 'confirmed_empty', 'source_gap_audit'):
            if name in previous_report:
                report[name] = previous_report[name]

        # 帧音 ID → config/dnf_audio_map.json 的 events（RANDOM 权重/静音候选原样保留）
        import xml.etree.ElementTree as ET
        frame_ids = set(sound_ids)
        if 'skill/swordman/weaponcombo.skl' in effects['skills']:
            frame_ids.update(('R_SM_ATK', 'R_BEAMSWDA'))
        for slug in written:
            node = effects['skills']['skill/swordman/' + slug + '.skl']
            for body in node.get('animations', {}):
                clip_sounds = role_json['anim_clips'].get(body, {}).get('sounds', {}) or {}
                for ids in clip_sounds.values():
                    frame_ids.update(ids)
        xml_root = ET.parse(client / 'audio.xml').getroot()
        by_id = {e.get('ID'): e for e in xml_root.iter() if e.get('ID')}
        sound_packages = set()

        def audio_event(ident, weight=1.0, seen=()):
            if ident in seen:
                raise ValueError('循环音效ID: ' + ident)
            e = by_id[ident]
            if e.tag == 'RANDOM':
                out = []
                for item in e:
                    w = weight * float(item.get('PROB', 1))
                    tag = item.get('TAG')
                    out.extend(audio_event(tag, w, seen + (ident,)) if tag
                               else [{'silent': True, 'file': '', 'channel': 'voice', 'weight': w}])
                return out
            file = e.get('FILE').replace('\\', '/').lower()
            event = {'file': posixpath.basename(file),
                     'channel': 'sfx' if '/effect/' in file or '/weapon/' in file else 'voice',
                     'weight': weight}
            # 本导入器只生成男鬼剑技能。跨职业引用（如三击剑的 SILVER_ATK12）
            # 必须按 audio.xml 指向的子包读取，运行时不会遍历其他职业。
            if not file.startswith('sounds/char/swordman/'):
                pack_name = posixpath.dirname(file).replace('/', '_') + '.npk'
                pack = client / 'SoundPacks' / pack_name
                if not pack.is_file():
                    raise ValueError('audio.xml 通用音效子包缺失: ' + str(pack))
                event['npk'] = pack_name
                sound_packages.add(pack)
            return [event]

        audio_path = Path(PROJ_ROOT) / 'config/dnf_audio_map.json'
        audio_text = audio_path.read_text(encoding='utf-8-sig')
        resolved, unresolved = [], []
        for ident in sorted(frame_ids):
            if ident not in by_id:
                unresolved.append(ident)
                continue
            audio_text = ImportChrAttributesTool.replace_field(audio_text, ['events'], ident, audio_event(ident))
            resolved.append(ident)

        # 命中音：skills.json 的 atk[*]["hit wav"] → dnf_audio_map.sounds（ID → 文件名列表）
        hit_ids = set()
        for slug in written:
            entry = skill_json.get('skill/swordman/' + slug + '.skl', {})
            for seg in (entry.get('atk') or {}).values():
                if isinstance(seg, dict) and seg.get('hit wav'):
                    hit_ids.add(str(seg['hit wav']))
        hit_resolved, hit_unresolved = [], []
        for ident in sorted(hit_ids):
            if ident not in by_id:
                hit_unresolved.append(ident)
                continue
            names = []
            for event in audio_event(ident):
                if event.get('silent') or not event.get('file'):
                    continue
                if event['file'] not in names:
                    names.append(event['file'])
            if names:
                audio_text = ImportChrAttributesTool.replace_field(audio_text, ['sounds'], ident, names)
                hit_resolved.append(ident)
        report['hit_audio_resolved'] = hit_resolved
        report['hit_audio_unresolved'] = hit_unresolved
        report['audio_resolved'] = resolved
        report['audio_unresolved'] = unresolved

        # 运行时走 npk_source=project，只读角色目录内的包副本：
        # 按轨道帧的 IMG 逻辑路径反查所在 NPK，复制同源规范包（不猜补丁包覆盖顺序）。
        KEY_HEADER = 'puchikon@neople dungeon and fighter '
        key_bytes = bytearray(256)
        head = KEY_HEADER.encode('utf-8')
        key_bytes[:len(head)] = head
        for i in range(len(head), 255):
            key_bytes[i] = b'DNF'[i % 3]
        key_bytes[255] = 0
        key_bytes = bytes(key_bytes)

        def read_path(buf):
            data = bytes(b ^ key_bytes[i] for i, b in enumerate(buf))
            end = data.find(b'\x00')
            return data[:end].decode('utf-8', 'replace')

        def pack_index(pack_dir):
            mapping = {}
            for name in os.listdir(pack_dir):
                if not name.lower().endswith('.npk'):
                    continue
                path = pack_dir / name
                try:
                    with open(path, 'rb') as fh:
                        header = fh.read(20)
                        if len(header) < 20 or header[:16] != b'NeoplePack_Bill\x00':
                            continue
                        count = int.from_bytes(header[16:20], 'little')
                        if count <= 0 or count > 5000:
                            continue
                        for i in range(count):
                            fh.seek(20 + i * 264)
                            entry = fh.read(264)
                            if len(entry) < 264:
                                break
                            mapping.setdefault(read_path(entry[8:264]).lower(), []).append(name)
                except OSError:
                    continue
            return mapping

        needed = set()
        for slug in written:
            node = effects['skills']['skill/swordman/' + slug + '.skl']
            # 独立对象不在身体动画里，重建来源清单时也核实专项导入标记的缺图。
            for part in node.get('attack_objects', {}).values():
                if isinstance(part, dict):
                    needed.update(part.get('missing_images', []))
            for tracks in node.get('animations', {}).values():
                for track_def in tracks:
                    for frame in track_def.get('frames', []):
                        if frame.get('img'):
                            needed.add(str(frame['img']).lower())
        pack_dir = client / 'ImagePacks2'
        index = pack_index(pack_dir)
        target_dir = folder / 'npk'
        target_dir.mkdir(parents=True, exist_ok=True)
        copied, conflicts, unresolved = [], [], []
        for img in sorted(needed):
            candidates = index.get(img, [])
            # 前导叹号是客户端补丁包，覆盖顺序未经取证，不用它替代规范包。
            normal = [c for c in candidates if not c.startswith('!')]
            if not normal:
                unresolved.append({'img': img, 'candidates': candidates[:4]})
                continue
            pack_name = normal[0]
            if not args.write:
                # 预览只统计，不落盘（复制包属于写操作）
                dst = target_dir / pack_name
                if not dst.exists():
                    copied.append(pack_name)
                continue
            src = pack_dir / pack_name
            dst = target_dir / pack_name
            if dst.exists():
                if hashlib.sha256(dst.read_bytes()).hexdigest() != hashlib.sha256(src.read_bytes()).hexdigest():
                    conflicts.append({'pack': pack_name, 'reason': 'hash_mismatch'})
                continue
            shutil.copy2(src, dst)
            copied.append(pack_name)
        report['npk_copied'] = sorted(set(copied))
        report['npk_conflicts'] = conflicts
        report['npk_unresolved'] = unresolved

        # 世界对象标注：给"放下就不跟人走"的轨道写 world/lifetime_ms，运行时不再按文件名猜。
        for key, node in effects.get('skills', {}).items():
            slug = key.rsplit('/', 1)[-1]
            if slug.endswith('.skl'):
                slug = slug[:-4]
            prefixes = ImportMaleSwordsoulEffectsTool.WORLD_TRACK_PREFIXES.get(slug, [])
            if not prefixes:
                continue
            for tracks in node.get('animations', {}).values():
                for track_def in tracks:
                    name = posixpath.basename(str(track_def.get('ani', '')))
                    if not any(name.startswith(p) for p in prefixes):
                        continue
                    duration = 0
                    for frame in track_def.get('frames', []):
                        duration += max(1, int(frame.get('delay', 1)))
                    track_def['world'] = True
                    track_def['lifetime_ms'] = duration

        if args.write:
            pending = {
                effect_path: (json.dumps(effects, ensure_ascii=False, indent=1) + '\n').encode('utf-8'),
                manifest_path: (json.dumps(report, ensure_ascii=False, indent=2) + '\n').encode('utf-8'),
                audio_path: audio_text.encode('utf-8'),
            }
            if audio_path.read_bytes().startswith(b'\xef\xbb\xbf'):
                pending[audio_path] = b'\xef\xbb\xbf' + pending[audio_path]
            for path, data in pending.items():
                if not path.exists() or path.read_bytes() != data:
                    path.write_bytes(data)
            # 通用音效包（sounds_effect_* / sounds_weapon_*）同样要进项目副本
            for pack in sorted(sound_packages):
                dst = target_dir / pack.name
                if not dst.exists():
                    shutil.copy2(pack, dst)
        print('SWORDSOUL EFFECTS skills=', len(written), 'tracks=', sum(written.values()),
              'missing=', len(absent), 'npk_copied=', len(set(copied)),
              'audio_resolved=', len(resolved), 'audio_unresolved=', len(unresolved),
              'write=', args.write)
        for skill, count in written.items():
            print('   ', skill, count)
        if absent:
            print('   MISSING SOURCES:', ', '.join(sorted(absent)[:20]))
        if args.write:
            RepairMaleJobEffectsTool.run(['--client-root', str(client), '--write'])


class RepairMaleJobEffectsTool:
    """按身体 ALS / 明文对象状态修复男鬼转职轨道；预览默认不写入。"""

    @staticmethod
    def weapon_combo(archive, effects, role):
        """67：短剑按 attack.nut 换身体动作，24370 的剑气与巨剑风压独立计时。"""
        import hashlib
        from itertools import accumulate
        from bisect import bisect_right
        node = effects['skills']['skill/swordman/weaponcombo.skl']
        hashes = {}
        def read(path):
            raw = archive.read(path)
            hashes[path] = hashlib.sha256(raw).hexdigest()
            return raw
        script = read('sqr/character/swordman/attack/attack.nut').decode('utf8', 'replace')
        flag_script = script.split('function onKeyFrameFlag_swordman_attack(')[1].split('\nfunction ')[0]
        if not re.search(r'data1 == 67.*?case 100:\s*case 101:\s*obj.resetHitObjectList\(\)', flag_script, re.S):
            raise ValueError('里鬼重置命中标记变化')
        dust, = re.findall(r'case 1:\s*if \(substate == 3\)\s*sq_CreateDrawOnlyObject\(obj, "([^"]+)"', flag_script)
        node.setdefault('object_tracks', {})['blunt_dust'] = RepairMaleJobEffectsTool.read_tracks(archive, dust, hashes=hashes)
        script = script.split('function weaponcombo_swordman_attack(')[1].split('\nfunction ')[0]
        setup = read('sqr/common_object/share_obj/swordman/setcustomdata.nut').decode('utf8', 'replace')
        setup = setup.split('case 67:')[1].split('case 248:')[0]
        root = 'passiveobject/script_sqr_nut_qq506807329/swordman/'
        sources = re.findall(r'case (\d+):\s*obj.setCurrentAnimation\([^\n]+?"(passiveobject/[^"]+\.ani)"[^\n]*\s*local attackInfo = sq_GetCustomAttackInfo\(obj, (\d+)\)', setup)
        if [(kind, atk) for kind, _, atk in sources] != [('1', '46'), ('2', '47'), ('3', '47')]:
            raise ValueError('里鬼独立对象映射变化')
        node['attack_objects'] = {}
        for kind, path, atk in sources:
            path = path.lower()
            name = 'weaponcomboheavywind' if atk == '46' else 'weaponshortswordsub'
            tracks = RepairMaleJobEffectsTool.read_tracks(archive, path, hashes=hashes)
            frames = ParseAniTool.parse_ani(read(path))[1]
            attack = root + 'attackinfo/' + name + '.atk'
            read(attack)
            node['attack_objects'][kind] = dict(source_ani=path, source_atk=attack, tracks=tracks,
                frames=[dict(delay=f['delay'], attack_box=f['attack_box'], flags=f['flags'],
                             sounds=[f['sound']] if f['sound'] else []) for f in frames])
        events = re.findall(r'sq_BinaryWriteDword\(67\);\s*sq_BinaryWriteDword\((\d+)\);'
                            r'\s*sq_BinaryWriteDword\(bonusRate\);\s*sq_SendCreatePassiveObjectPacket'
                            r'\(obj, 24370, 0, (-?\d+), 0, 0, obj.getDirection\(\)\)', script)
        if events != [('1','100'), ('3','0'), ('3','0'), ('2','0')]:
            raise ValueError('里鬼对象顺序或偏移变化')
        names = ['weaponcomboheavy1'] + ['weaponcomboshort' + str(i) for i in range(1, 4)]
        node['object_events'] = {key: dict(kind=kind, x=int(x)) for key, (kind,x) in zip(names,events)}
        node['animations']['weaponcomboheavy1'] = []  # 由类型 1 播放完整 ALS，不能叠放
        # 道场 S：五种武器末段仍为 A 组。同一动作在不同轮次的声纹不同。
        node.pop('swing_groups', None)
        for weapon, suffix, count in [('beamsword', 'light', 3), ('katana', 'blade', 4), ('ssword', 'short', 3),
                                      ('hsword', 'heavy', 2), ('club', 'blunt', 4)]:
            swings = node.setdefault('weapon_frame_audio', {}).setdefault(weapon, {})
            for stage in range(1, count + 1):
                key = f'weaponcombo{suffix}{stage}'
                # 巨剑第二段两次人声相隔 85~107ms，按 ANI 第2帧映射；不额外重置命中。
                frames = (0, 2) if key == 'weaponcomboheavy2' else (0,)
                node.setdefault('frame_audio', {})[key] = [dict(id='R_SM_ATK', frame=f) for f in frames]
                sound = ImportMaleSwordsoulEffectsTool.WEAPON_SWING[weapon][0]
                swings[key] = [dict(id=sound, frame=f) for f in frames]
        for stage in (1, 2, 3):
            key = 'weaponcombolight' + str(stage)
            layers = []
            for part, layer in enumerate((-3, -2, -1, 10000, 10001, 10002), 1):
                path = f'character/swordman/effect/animation/weaponcombo/light{stage}-{part}.ani'
                track, = RepairMaleJobEffectsTool.read_tracks(archive, path, layer=layer, hashes=hashes)
                if any(f['img'] for f in track['frames']):
                    layers.append(track)
            node['animations'][key] = layers
        # [level property] 为感电/出血分列；只保留运行期使用的原始副本值和单位。
        rules = {}
        for slug, width in [('lightswordmastery',16), ('blademastery',14)]:
            path = 'skill/swordman/' + slug + '.skl'
            parts = archive.sections(read(path), 'cp950')
            start = next(i for i,(tag,_) in enumerate(parts) if tag == 'dungeon')
            end = next(i for i,(tag,_) in enumerate(parts) if tag == '/dungeon')
            dungeon = dict(parts[start:end])
            values, static = dungeon['level info'], dungeon['static data']
            if values[0] != width or (len(values)-1) % width:
                raise ValueError('精通列数变化 ' + slug)
            rows = [values[i:i+width] for i in range(1,len(values),width)]
            if slug == 'lightswordmastery':
                rules['beamsword'] = {
                    'weaponcombo': dict(min_level=static[0], levels=[[static[5],r[14],static[6],r[15]] for r in rows]),
                    'momentaryslash': dict(min_level=static[3], levels=[r[9:13] for r in rows]),
                    'rapidmoveslash': dict(min_level=static[2], levels=[r[4:8] for r in rows])}
            else:
                rules['katana'] = {'momentaryslash': dict(min_level=static[2], levels=[r[5:9] for r in rows])}
        effects['swordsoul_passives']['mastery_status'] = rules
        motions = re.findall(r'sq_GetAttackAni\((\d+)\)', script)
        if motions != ['1','0','1']:
            raise ValueError('短剑里鬼身体动作变化')
        slots = dict(archive.sections(read('character/swordman/swordman.chr'), 'cp950'))['attack motion']
        clips = {}
        for i, slot in enumerate(motions, 1):
            key = names[i]
            alias = slots[int(slot)].split('/')[-1].split('.')[0]
            base = role['anim_clips'][alias]
            body = ParseAniTool.parse_ani(read(base['pvf_path']))[1]
            if hashes[base['pvf_path']] != base['source_sha256'] or any(f['attack_box'] for f in body):
                raise ValueError('普攻源动作变更，请先核对 ' + alias)
            layer = node['animations'][key][0]
            extra = node['variant_animations']['shortswordmastery'][key][0]
            # 各层帧长不同。只在攻击盒变化处拆分身体帧，武器盒仍取原动作的同一帧。
            body_times = list(accumulate(base['delay'], initial=0))
            cuts = set(body_times)
            windows = {}
            for field, track in [('attack_box', layer), ('mastery_attack_box', extra)]:
                frames = ParseAniTool.parse_ani(read(track['ani']))[1]
                tick = track['start_ms']
                windows[field] = []
                for f in frames:
                    end = tick + f['delay']
                    if f['attack_box']:
                        if end > body_times[-1] or track.get('offset', [0,0]) != [0,0]:
                            raise ValueError('短剑附加层时长或偏移变化 ' + key)
                        cuts.update((tick, end))
                        windows[field].append((tick, end, f['attack_box']))
                    tick = end
            times = sorted(cuts)
            indices = [bisect_right(body_times, t)-1 for t in times[:-1]]
            clip = {k:base[k] for k in ('dir','pvf_path','source_sha256','start','fps','loop','image_pos')}
            clip.update(count=len(indices), delay=[b-a for a,b in zip(times,times[1:])],
                        frames=[base['frames'][j] for j in indices],
                        image_pos_frames=[base['image_pos_frames'][j] for j in indices],
                        damage_box={str(j):base['damage_box'][str(src)] for j,src in enumerate(indices)},
                        weapon_box_motion=alias, weapon_box_frames=indices, sounds={})
            for field, spans in windows.items():
                clip[field] = {str(j):boxes for j,t in enumerate(times[:-1]) for a,b,boxes in spans if a <= t < b}
            clip['attack_box_source'] = 'attack.nut 67 ' + alias + ' + ' + layer['ani'] + ' + Lv3 ' + extra['ani']
            clips[key] = clip
        for key, tracks in node['animations'].items():
            if key in clips:
                continue
            clip = role['anim_clips'][key].copy()
            path = clip['pvf_path']
            body = ParseAniTool.parse_ani(read(path))[1]
            if [f['param'] for f in body] != clip['frames']:
                raise ValueError('里鬼身体帧序列变化 ' + key)
            # 钝器第二段第 4 帧没有 DELAY，仅用最小正时长推进，不重写有值的收招时间。
            clip['delay'] = [max(1, f['delay'] or 1) for f in body]
            positions = [[f['x'], f['y']] for f in body]
            if any(pos != clip['image_pos'] for pos in positions) or 'image_pos_frames' in clip:
                clip['image_pos_frames'] = positions
            clip['source_sha256'] = hashes[path]
            resets = {str(j):flag for j,f in enumerate(body) for flag in f['flags'] if flag in (100,101)}
            # 道场光剑实测 2+2+2；装备 ANI 的第 2、3 帧各采一次，不扩大攻击范围。
            if key.startswith('weaponcombolight'):
                resets['3'] = 'dojo_double_hit'
            if resets:
                clip['hit_resets'] = resets
            else:
                clip.pop('hit_resets', None)
            if key == 'weaponcomboblunt4':
                node['dust_frame'], = [j for j,f in enumerate(body) if 1 in f['flags']]
            if key.startswith(('weaponcomboheavy', 'weaponcombolight')):
                clip['attack_box_source'] = '身体 ANI 无攻击盒，使用当前装备层的 ' + key + '.ani'
            if key.startswith('weaponcomboblunt'):
                node['animations'][key] = RepairMaleJobEffectsTool.read_tracks(archive, path, hashes=hashes)[1:]
            clips[key] = clip
        node['combo_sources'] = hashes
        return clips

    @staticmethod
    def swordsoul_layer_clips(archive, role, models, hashes):
        """只在装备 ANI 明确留空或另选 IMG 时覆盖身体帧，攻击盒仍按动作帧取样。"""
        import hashlib
        names = ['chargecrashfinish', 'flowmindoneadd']
        names += ['hundredswordmove' + phase + str(i) for phase in ('ready', 'slash') for i in range(1, 6)]
        root = 'equipment/character/swordman/weapon/'
        sources = {}
        for path in archive.index:
            if not path.startswith(root):
                continue
            model, filename = path.rsplit('/', 2)[-2:]
            if model not in models or filename.removesuffix('.ani') not in names or not filename.endswith('.ani'):
                continue
            key = (model, filename[:-4])
            if key in sources:
                raise ValueError('武器动作存在多份来源 ' + path)
            sources[key] = path

        def read(path):
            raw = archive.read(path)
            hashes[path] = hashlib.sha256(raw).hexdigest()
            return ParseAniTool.parse_ani(raw)[1]

        result = {}
        for name in names:
            clip = role['anim_clips'][name].copy()
            body = read(clip['pvf_path'])
            if [f['param'] for f in body] != clip['frames'] or [f['delay'] for f in body] != clip['delay']:
                raise ValueError('身体动作变化 ' + name)
            clip['source_sha256'] = hashes[clip['pvf_path']]
            clip.pop('hide_weapon', None)
            clip.pop('weapon_image_frames', None)
            overrides = {}
            empty = []
            for model in models:
                path = sources[model, name]
                frames = read(path)
                if len(frames) != len(body):
                    raise ValueError('装备帧数不同，需重新审计 ' + path)
                if all(f['path'] == '?' for f in frames):
                    empty.append(model)
                    continue
                if any(f['path'] == '?' for f in frames):
                    raise ValueError('有独立的武器空帧 ' + path)
                indices = [f['param'] for f in frames]
                if indices != clip['frames']:
                    overrides[model] = indices
            if empty:
                if len(empty) != len(models):
                    raise ValueError('仅部分武器隐藏 ' + name)
                clip['hide_weapon'] = True
            if overrides:
                clip['weapon_image_frames'] = overrides
            result[name] = clip
        return result

    @staticmethod
    def bleed_interval_ms(archive):
        labels = archive.read('etc/etc.kor.str').decode('cp950', errors='replace')
        tick = re.search(r'(?m)^option_text_9>[^\r\n]*?每([0-9.]+)秒', labels)
        if not tick:
            raise ValueError('出血间隔说明变化')
        return round(float(tick[1]) * 1000)

    @staticmethod
    def meteor_sword(archive, effects):
        """235 和 248 读取副本列。保留极神剑术全部等级，不能从角色技能预览的决斗场数据取值。"""
        import hashlib
        def rows(slug, width):
            raw = archive.read('skill/swordman/' + slug + '.skl')
            parts = archive.sections(raw, 'cp950')
            start = next(i for i, (name, _) in enumerate(parts) if name == 'dungeon')
            end = next(i for i, (name, _) in enumerate(parts) if name == '/dungeon')
            values = dict(parts[start:end])['level info']
            if values[0] != width or len(values) <= width or (len(values) - 1) % width:
                raise ValueError('副本等级表列数变化 ' + slug)
            return hashlib.sha256(raw).hexdigest(), [values[i:i+width] for i in range(1, len(values), width)]

        signature, levels = rows('swordman_meteorsword', 15)
        passive = effects['swordsoul_passives']
        passive['limit_sha256'], passive['limit_levels'] = rows('swordman_stateoflimit', 25)
        passive.pop('flow_armor_ms', None)
        node = effects['skills']['skill/swordman/swordman_meteorsword.skl']
        # 状态 5 是落地爆炸。身体第 1 帧已有 DARKPOWER_EXP，实测未检出额外的 B 组挥击。
        node.pop('weapon_audio', None)
        params = node['dungeon']
        first = levels[0]
        params.update(source_sha256=signature, levels=levels, charge_ms=first[0], charge_bonus_pct=first[1],
                      aim_step=first[3], aim_ms=first[4], drop_count=first[6], interval_ms=first[7],
                      radius_x=first[8], radius_y=first[9])
        params.pop('sky_count', None)
        # 三次道场黑场到白闪约 2.45~2.51s。保留 50ms 表值，按 37 次间隔拟合调度差。
        params['rain_tick_extra_ms'] = 5
        hashes = {}
        for status in ('hold', 'bleeding', 'lightning'):
            path = 'common/activestatus/animation/' + status + '.ani'
            node['object_tracks'][status] = RepairMaleJobEffectsTool.read_tracks(archive, path, hashes=hashes)
        params['bleed_interval_ms'] = RepairMaleJobEffectsTool.bleed_interval_ms(archive)
        table = 'etc/activestatustable_ex.etc'
        params['lightning_time_per_number_ms'], = dict(archive.sections(archive.read(table), 'cp950'))['lightning time per number']
        script = 'sqr/common_object/share_obj/swordman/else.nut'
        if not re.search(rb'case 235:.{0,500}?case 2:.{0,150}?== 1 && obj.isMyControlObject\(\)\) sq_SetMyShake\(obj, 3, 50\)', archive.read(script), re.S):
            raise ValueError('流星剑震屏脚本变化')
        for path in ('etc/etc.kor.str', table, script):
            hashes[path] = hashlib.sha256(archive.read(path)).hexdigest()
        node['meteor_sources'] = hashes
        for idx in range(20, 27):
            # procappend 235/2 从 Z=1000 匀速落至地面，时长为首帧，攻击窗仍由 ANI 定义。
            source = node['attack_objects'][str(idx)]
            fall = source['frames'][0]['delay']
            if fall <= 0 or source['frames'][0]['attack_box']:
                raise ValueError('流星剑飞行帧变化 ' + source['source_ani'])
            source.update(motion_ms=fall, motion_velocity=[0.0, 1000000.0/fall])
            frames = ParseAniTool.parse_ani(archive.read(source['source_ani']))[1]
            flag, = [i for i, frame in enumerate(frames) if 1 in frame['flags']]
            for frame in source['frames']:
                frame.pop('camera_event', None)
            source['frames'][flag]['camera_event'] = 'meteorsword_drop'

    @staticmethod
    def backstep_cutter(archive, effects, hashes):
        """后跳状态 49 的附加对象与钝器精通分开导入，只取地下城表。"""
        import hashlib

        def read(path):
            raw = archive.read(path)
            hashes[path] = hashlib.sha256(raw).hexdigest()
            return raw

        def field(path, key):
            return next(v for k, v in archive.sections(read(path), 'cp950') if k == key)

        def attack(ani, atk):
            read(atk)
            frames = ParseAniTool.parse_ani(read(ani))[1]
            return dict(source_ani=ani, source_atk=atk, ground_anchored=True, attack_origin_y=-47,
                        frames=[dict(delay=f['delay'], attack_box=f['attack_box'],
                                     sounds=[f['sound']] if f['sound'] else []) for f in frames],
                        tracks=RepairMaleJobEffectsTool.read_tracks(archive, ani, hashes=hashes))

        key = 'skill/swordman/backstepcutter.skl'
        blunt = 'skill/swordman/bluntmastery.skl'
        root = 'passiveobject/character/swordman/'
        shared = 'passiveobject/script_sqr_nut_qq506807329/swordman/'
        script = 'sqr/common_object/share_obj/swordman/'
        hook = read('sqr/character/swordman/backstep/backstep.nut')
        setup = read(script + 'setcustomdata.nut')
        read(script + 'onendcurrentani.nut')
        ani = shared + 'animation/stateoflimit/state_of_limit_backstep_01.ani'
        if b'== 49' not in hook or b'ap_stateoflimit' not in hook or ani.encode() not in setup:
            raise ValueError('后跳斩状态或西岚剑气挂接已变化')
        wave = attack(ani, shared + 'attackinfo/stateoflimitswordwave.atk')
        life = field(shared + 'particle/stateoflimit.ptl', 'life time')[0]
        if b'sq_SetSpeedToMoveParticle(obj, 0, 700)' not in setup or not all(
                f['attack_box'] == wave['frames'][0]['attack_box'] and not f['sounds'] for f in wave['frames']):
            raise ValueError('西岚剑气速度、盒或逐帧声音已变化')
        # 贴图每 150ms 循环，整条轨迹共用一次命中记录。
        wave['frames'] = [dict(delay=life, attack_box=wave['frames'][0]['attack_box'])]
        wave['motion_velocity'] = [700, 0]
        for track in wave['tracks']:
            track.update(loop=True, lifetime_ms=life)

        obj = root + 'bluntmasterysub.obj'
        shock = attack(root + field(obj, 'basic motion')[0].lower(), root + field(obj, 'attack info')[0].lower())
        shock['source_obj'] = obj
        width, *data = field(blunt, 'level info')
        if width != 12 or len(data) % width:
            raise ValueError('钝器精通地下城列已变化')
        # 工程映射：原生状态未单列身体 ANI，沿用跳跃斩的动作、武器、挥动声以及第一个有盒帧。
        body = ParseAniTool.parse_ani(read('character/swordman/animation/jumpattack.ani'))[1]
        frame, box = next((i, f['attack_box'][0]) for i, f in enumerate(body) if f['attack_box'])
        read('character/swordman/attackinfo/jumpattack.atk')
        effects['skills'][key] = dict(
            source=key, animations={},
            frame_audio=dict(basic_jumpattack=[dict(id='R_SM_JUMP_ATK', frame=0)]),
            weapon_frame_audio={w: dict(basic_jumpattack=[dict(id=ids[0], frame=0)])
                                for w, ids in ImportMaleSwordsoulEffectsTool.WEAPON_SWING.items()},
            attack_objects=dict(wave=wave, club=shock),
            dungeon=dict(power_pct=field(key, 'static data')[0], blunt_level=field(blunt, 'static data')[0],
                         blunt_rows=[data[i+2:i+4] for i in range(0, len(data), width)],
                         blunt_frame=frame, blunt_offset=box[0] + box[3] / 2))

    @staticmethod
    def swordsoul_tp(archive, effects):
        """只取副本及其后的共用强化列。PVP 部分同名字段会把猛龙、拔刀的增幅覆盖成零。"""
        import hashlib
        rules = {}
        for slug, feature, columns in (
                ('flowmindone', 'flowmindoneex', (0,)), ('flowmindtwo', 'flowmindtwoex', (0, 3)),
                ('flowmindthree', 'flowmindthreeex', (0,)), ('rapidmoveslash', 'rapidmoveslashex', (0, 1)),
                ('chargecrash', 'chargecrashexp', (0, 1)), ('illusionslash', 'illusionslashexp', (0, 1, 2)),
                ('momentaryslash', 'momentaryslashexp', (0,)), ('hitback', 'hitbackex', (1,))):
            raw = archive.read('skill/swordman/' + feature + '.skl')
            parts = archive.sections(raw, 'cp950')
            table = dict(parts[:next(i for i, (name, _) in enumerate(parts) if name == 'pvp')])
            values = table['special level up']
            changes = {tuple(values[i:i+3]): values[i+3] for i in range(0, len(values), 4)}
            rates = {changes[-1, col, '%'] for col in columns}
            if len(rates) != 1 or min(rates) <= 0:
                raise ValueError('强化攻击列需要分开结算 ' + feature)
            entry = dict(feature=feature, max_level=table['maximum level'][0], attack_pct=rates.pop(),
                         source_sha256=hashlib.sha256(raw).hexdigest())
            if slug == 'flowmindone':
                entry['abnormal_pct'] = changes[12, 12, '+'] / 10
            elif slug == 'momentaryslash':
                entry['delay_ms'] = changes[0, 0, '+']
            elif slug == 'hitback':
                # 说明和副本静态第 2 列一致，保护间隔与主动反击的冷却分开。
                entry['protection_ms'] = table['static data'][2]
            elif slug in ('rapidmoveslash', 'chargecrash'):
                entry['power'] = table['level info'][1:3]
            elif slug == 'illusionslash':
                # 速度沿用 explain ex 的 9.5%，不把强化静态列 29 当作攻击力。
                entry['power'] = table['level info'][1:4]
                st = table['static data']
                entry['mastery_penalty_pct'] = {'katana': st[21] / 10, 'beamsword': st[24] / 10}
            rules['skill/swordman/' + slug + '.skl'] = entry
        passive = effects['swordsoul_passives']
        passive['tp'] = rules
        passive.pop('draw_tp_delay_ms', None)

    @staticmethod
    def flow_mind(archive, skills, hashes):
        """保留流心副本原列；动作字段按技能说明、level property 与道场实测解释。"""
        import hashlib
        stance = skills['skill/swordman/flowmind.skl']
        for anim in ('flowmindstart', 'flowmindstay'):
            # 单按流心录像未见刺的移动残影。仅使用身体 ANI 直接挂接的特效。
            path = 'character/swordman/animation/' + anim + '.ani'
            stance['animations'][anim] = (RepairMaleJobEffectsTool.read_tracks(archive, path, hashes=hashes)[1:]
                                          if path + '.als' in archive.index else [])
        for suffix, width, columns in [('one', 13, 4), ('two', 14, 4), ('three', 10, 2)]:
            key = 'skill/swordman/flowmind' + suffix + '.skl'
            node = skills[key]
            raw = archive.read(key)
            sections = archive.sections(raw, 'cp950')
            start = next(i for i, (name, _) in enumerate(sections) if name == 'dungeon')
            end = next(i for i, (name, _) in enumerate(sections) if name == '/dungeon')
            table = dict(sections[start:end])
            st, values = table['static data'], table['level info']
            if len(st) != width or values[0] != columns or (len(values)-1) % columns:
                raise ValueError('流心副本列数变化 ' + key)
            params = dict(source_sha256=hashlib.sha256(raw).hexdigest(), static=st,
                          levels=[values[i:i+columns] for i in range(1, len(values), columns)])
            node['dungeon'] = params
            if suffix == 'one':
                params.update(interval_ms=st[1], hits=st[2], fast_hits=st[5]*2, fast_pct=st[6],
                              stun_ms=st[7], abnormal_pct=st[12]*0.1, additional_pct=st[8])
                name = 'character/swordman/animation/flowmindoneadd.ani'
                node['animations']['flowmindoneadd'] = RepairMaleJobEffectsTool.read_tracks(archive, name, hashes=hashes)[1:]
                node['frame_audio']['flowmindone'] = [dict(id='RYUSIM_3', frame=3)]
            elif suffix == 'two':
                params.update(interval_ms=st[6], wide_hits=st[7], wide_pct=st[13])
                # 地面起跳、落地没有 ALS。fallstate_two 属于空中下落分支，不在这里叠加。
                for anim in ['flowmindtwojump', 'flowmindtwolanding']:
                    if 'character/swordman/animation/'+anim+'.ani.als' in archive.index:
                        raise ValueError('流心跃出现新的身体绑定 ' + anim)
                    node['animations'][anim] = []
                node['frame_audio'] = {}
            else:
                params.update(interval_ms=st[2], fast_hits=st[5], airborne_pct=st[7])
                node['frame_audio'] = {'flowmindthreeattack': [dict(id='RYUSIM_3', frame=0)]}
            # 实机光剑没有可独立匹配的额外挥动，不影响其他武器表。
            node.setdefault('weapon_audio', {})['beamsword'] = {}

    @staticmethod
    def delayed_slashes(archive, effects, hashes):
        """234、236 的独立追击只用副本表。标记帧与背景轨道直接取身体 ANI 和原始 SQR。"""
        import hashlib
        def read(path):
            blob = archive.read(path)
            hashes[path] = hashlib.sha256(blob).hexdigest()
            return blob

        for slug, width in [('swordofmind', 20), ('flashcut', 5)]:
            key = f'skill/swordman/swordman_{slug}.skl'
            node = effects['skills'][key]
            script = read(f'sqr/character/swordman/{slug}/{slug}.nut').lower()
            sections = archive.sections(read(key), 'cp950')
            start = next(i for i, (tag, _) in enumerate(sections) if tag == 'dungeon')
            end = next(i for i, (tag, _) in enumerate(sections) if tag == '/dungeon')
            dungeon = dict(sections[start+1:end])
            levels = dungeon['level info']
            if levels[0] != width or (len(levels)-1) % width or len(levels) <= 1:
                raise ValueError(f'{slug} 副本表列数变化')
            params = node.setdefault('dungeon', {})
            params['source_sha256'] = hashes[key]
            # 未接加点存档，和项目的其他独立对象一致，按副本首级取值。
            row = levels[1:1+width]
            if slug == 'swordofmind':
                params.update(charge_ms=dungeon['static data'][0], pulse_count=row[0],
                              power=row[1:3], bonus={'beamsword':row[10], 'katana':row[15]},
                              pull_range=row[16], pull_rate=row[17],
                              heavy_charge_ms=row[18], heavy_bonus_pct=row[19],
                              status={'club':row[3:6], 'beamsword':row[6:10], 'katana':row[11:15]})
                # 状态 0 的起手音只在进入蓄力时播放，身体 ANI 循环不重播。
                params['cast_audio'] = ImportMaleSwordsoulEffectsTool.NUT_AUDIO['swordman_swordofmind']['swordofmindcharge'][0]
                for body in ('swordofmindcharge', 'swordofmindchargeattract'):
                    node['frame_audio'].pop(body, None)
                continue
            params.update(distance=row[0], power=[row[1],row[2],row[4]], pulse_count=row[3], flags={})
            for part in ('ready','atk','end'):
                anim = f'flashcut{part}_body'
                frames = ParseAniTool.parse_ani(read('character/swordman/animation/'+anim+'.ani'))[1]
                flag, = [i for i, fr in enumerate(frames) if 1 in fr['flags']]
                params['flags'][anim] = flag
                if part == 'ready':
                    params['darken_ms'] = sum(fr['delay'] for fr in frames[:6])
                elif part == 'atk':
                    params['dash_ms'] = [fr['delay'] for fr in frames[:flag]]
            background = []
            for index, layer in [(1,10000),(2,-1)]:
                path = f'character/swordman/effect/animation/flashcut/flashcutbg_{index:02d}.ani'
                if path.encode() not in script:
                    raise ValueError('瞬斩背景脚本已变化')
                background.extend(RepairMaleJobEffectsTool.read_tracks(archive, path, layer=layer, hashes=hashes))
            node['object_tracks']['background'] = background

    @staticmethod
    def charge_ex(archive, node):
        """斩龙击的去程/回程用各自 ANI 标志，上挑初速度和加速度用副本静态列。"""
        import hashlib
        path = 'skill/swordman/chargecrashex.skl'
        raw = archive.read(path)
        sections = archive.sections(raw, 'cp950')
        dungeon = next(i for i, (key, _) in enumerate(sections) if key == 'dungeon')
        static = next(v for k, v in sections[dungeon:] if k == 'static data')
        levels = next(v for k, v in sections[dungeon:] if k == 'level info')
        if len(static) != 4 or levels[0] != 8 or (len(levels) - 1) % 8:
            raise ValueError('破军斩龙击副本表列数变化')
        node['dungeon'] = {'source_sha256': hashlib.sha256(raw).hexdigest(), 'static': static,
                           'levels': [levels[i:i+8] for i in range(1, len(levels), 8)],
                           'columns': ['shoulder', 'pick', 'upper', 'lift', 'reserved', 'stun_permille', 'stun_level', 'stun_ms'],
                           'motion': {}}
        for suffix in ('shoulder', 'pick', 'upper'):
            name = 'chargecrashex' + suffix
            ani = archive.read('character/swordman/animation/' + name + '.ani')
            frames = ParseAniTool.parse_ani(ani)[1]
            flag, = [i for i, frame in enumerate(frames) if 1 in frame['flags']]
            node['dungeon']['motion'][name] = {'flag_frame': flag, 'flag_ms': sum(f['delay'] for f in frames[:flag]),
                'duration_ms': sum(f['delay'] for f in frames), 'sha256': hashlib.sha256(ani).hexdigest()}
        # 神迹新生光剑两次空挥与一次命中：两段均为移动声，终结只保留 ANI 的原始声音。
        node['frame_audio'] = {body: [{'id': sound, 'frame': 0} for sound in ids]
                               for body, ids in ImportMaleSwordsoulEffectsTool.AUDIO_PLAN['chargecrashex'].items()
                               if body.startswith('chargecrashex')}
        node.get('weapon_frame_audio', {}).pop('beamsword', None)
        hashes = {}
        tracks = []
        for layer in (1, 2):
            name = f'common/activestatus/animation/stun{layer}.ani'
            track, = RepairMaleJobEffectsTool.read_tracks(archive, name, hashes=hashes)
            tracks.append(track)
        node.setdefault('object_tracks', {})['stun'] = tracks
        node['stun_sha256'] = hashes

    @staticmethod
    def sword_array(archive, node, hashes):
        """暴风式地阵拥有独立的 OBJ、ANI、ATK，身体斩击没有攻击盒。"""
        import hashlib
        base = 'passiveobject/character/swordman/'
        local_hashes = {}
        def read(path):
            raw = archive.read(path)
            local_hashes[path] = hashlib.sha256(raw).hexdigest()
            return raw
        obj = base + 'hundredswordhit.obj'
        parts = dict(archive.sections(read(obj), 'cp950'))
        motions = [base + path.lower() for path in parts['basic motion'] + parts['etc motion']]
        atk = base + parts['attack info'][0].lower()
        physics = dict(archive.sections(read(atk), 'cp950'))
        frames = ParseAniTool.parse_ani(read(motions[0]))[1]
        if len(motions) != 4 or len(frames) != 2 or len(frames[1]['attack_box']) != 3:
            raise ValueError('暴风式地阵结构变更，需复核碰撞与消散时序')
        tracks = []
        for index, path in enumerate(motions):
            # 地阵由独立对象定位，不能挂在随取剑动作移动的 Equipment 下面。
            track, = RepairMaleJobEffectsTool.read_tracks(archive, path, hashes=local_hashes)
            track['interpolate_tint_scale'] = True
            track['object_space'] = True
            tracks.append(track)
        sections = archive.sections(read('skill/swordman/hundredsword.skl'), 'cp950')
        dungeon = next(i for i, (key, _) in enumerate(sections) if key == 'dungeon')
        levels = next(v for k, v in sections[dungeon:] if k == 'level info')
        assert levels[0] == 6 and (len(levels) - 1) % 6 == 0
        node['dungeon'] = {'power_by_level': [levels[i:i+3] for i in range(1, len(levels), 6)],
                           'power_order': ['insert', 'slash', 'finish']}
        node.setdefault('attack_objects', {})['array'] = {
            'source_obj': obj, 'source_ani': motions[0], 'attacks': [{'source': atk}],
            'push': physics['push aside'][0], 'lift': physics['lift up'][0], 'attack_origin_y': 0,
            'frames': [{'delay': fr['delay'] or 1, 'attack_box': fr['attack_box'],
                        'sounds': [fr['sound']] if fr['sound'] else []} for fr in frames], 'tracks': tracks[:2]}
        node['object_tracks']['array_disappear'] = tracks[2:]
        node['array_sha256'] = local_hashes
        hashes.update(local_hashes)
        # W_WEAPON_DRIVE 在地阵第二帧，与实机插剑命中同步。
        events = node['frame_audio']['hundredswordready']
        node['frame_audio']['hundredswordready'] = [e for e in events if e['id'] != frames[1]['sound']]

    @staticmethod
    def repair_audio(effects, role):
        # 身体 ANI 自带事件是唯一来源；补充帧音不能把同一声音提前再播一次。
        for key, node in effects['skills'].items():
            # 基础多段控制器会主动屏蔽部分身体帧音，并由补充轨道补齐；不能跨段去重。
            if key.endswith('/gorecross.skl'):
                continue
            for body, events in node.get('frame_audio', {}).items():
                existing = {ident for ids in role['anim_clips'].get(body, {}).get('sounds', {}).values() for ident in ids}
                node['frame_audio'][body] = [event for event in events if event['id'] not in existing]
        prefix = 'skill/swordman/'
        # 道场 F/R 的 A 组挥击与 SM_BAL_SHOT 相差不超过一个混音块。只挂已采到的组合。
        for slug in ('momentaryslash', 'momentaryslashex'):
            node = effects['skills'].get(prefix + slug + '.skl')
            if node is None:
                continue
            for weapon in ImportMaleSwordsoulEffectsTool.WEAPON_SWING:
                events = node.setdefault('weapon_frame_audio', {}).setdefault(weapon, {})
                events[slug] = [{'id': ImportMaleSwordsoulEffectsTool.WEAPON_SWING[weapon][0], 'frame': 2}]
        # 道场实录：猛龙每次突进都叠加 A 组挥击，含末段上斩。
        node = effects['skills'].get(prefix + 'rapidmoveslash.skl')
        if node is not None:
            for weapon in ImportMaleSwordsoulEffectsTool.WEAPON_SWING:
                events = node.setdefault('weapon_frame_audio', {}).setdefault(weapon, {})
                for anim in ('rapidmoveslashmove1', 'rapidmoveslashmove2'):
                    events[anim] = [{'id': ImportMaleSwordsoulEffectsTool.WEAPON_SWING[weapon][0], 'frame': 0}]
        # 五种武器的破军上挑、破空斩出刀均未检出此前猜配的 60/70ms 额外挥击。
        for slug in ('chargecrash', 'swordman_swordofmind'):
            node = effects['skills'].get(prefix + slug + '.skl')
            if node is not None:
                node.pop('weapon_audio', None)
        # 剑舞的续斩人声由控制器自第二段起播放，100ms 轨道是独立的剑气声。
        node = effects['skills'].get(prefix + 'illusionslash.skl', {})
        node['frame_audio'] = {body: [] for body in node.get('frame_audio', {})}
        # 道场录音中挥击与每刀人声同步。独立剑气仍走时间轨，不随挥击挪到首帧。
        for weapon in ImportMaleSwordsoulEffectsTool.WEAPON_SWING:
            timed = node.get('weapon_audio', {}).get(weapon)
            if timed is None:
                continue
            events = node.setdefault('weapon_frame_audio', {}).setdefault(weapon, {})
            for i in range(1, 5):
                anim = 'illusionslash' + str(i)
                timed.pop(anim, None)
                events[anim] = [{'id': ImportMaleSwordsoulEffectsTool.WEAPON_SWING[weapon][0], 'frame': 0}]
            # 五种终结的混音都未证实 250ms 的 B 组挥击。保留 ANI 的剑气、冲击波与终结喊声。
            timed.pop('illusionslashfinal', None)
        # 当前源 bladephantomex.nut：起手01、斩击02；普通布雷德使用独立声音。
        for slug, mapping in {
            'swordman_bladephantomex': {'bladephantomex_cast_body': 'SM_BLADE_PHANTOM_01',
                                      'bladephantomex_slash_body': 'SM_BLADE_PHANTOM_02'},
        }.items():
            if prefix + slug + '.skl' in effects['skills']:
                effects['skills'][prefix + slug + '.skl']['frame_audio'] = {
                    body: [{'id': ident, 'frame': 0}] for body, ident in mapping.items()}

    @staticmethod
    def read_tracks(archive, name, start=0, layer=10000, stack=(), hashes=None):
        import hashlib
        import posixpath
        name = name.lower()
        if name in stack:
            raise ValueError('循环 ALS: ' + name)
        if name not in archive.index:
            raise ValueError('缺失原始 ANI/ALS: ' + name)
        data = archive.read(name)
        if hashes is not None:
            hashes[name] = hashlib.sha256(data).hexdigest()
        _, frames = ParseAniTool.parse_ani(data)
        rows = []
        for frame in frames:
            img = 'sprite/' + frame['path'].lower() if frame['path'] not in ('?', '') else ''
            if '%' in img:
                img = _resolve_skill_frame_path(name, img, frame['param'])
            rows.append({'img': img, 'index': frame['param'], 'delay': max(1, frame['delay'] or 1),
                         'pos': [frame['x'], frame['y']], 'rate': [frame['rx'], frame['ry']],
                         'rgba': frame['rgba'], 'rotation': frame['rotation'],
                         'blend': frame['graphic_effect'], 'flip': frame['flip_type'],
                         'sounds': [frame['sound']] if frame['sound'] else []})
        result = [{'ani': name, 'start_ms': start, 'layer': layer, 'frames': rows}]
        als = name + '.als'
        if als not in archive.index:
            return result
        raw = archive.read(als)
        if hashes is not None:
            hashes[als] = hashlib.sha256(raw).hexdigest()
        sections = archive.sections(raw, 'cp950')
        refs = {v[1].lower(): posixpath.normpath(posixpath.join(posixpath.dirname(name), v[0].lower()))
                for tag, v in sections if tag == 'use animation'}
        for tag, values in sections:
            if tag not in ('add', 'none effect add', 'create draw only object', 'create draw only object follow parent'):
                continue
            dx = dy = dz = 0
            if tag.startswith('create draw only object'):
                index, ref, dx, dy, dz = values[:5]
                z = 10000
            else:
                index, z, ref = values[:3]
            if not 0 <= index < len(frames):
                continue
            delay = sum(max(1, frame['delay'] or 1) for frame in frames[:index])
            for child in RepairMaleJobEffectsTool.read_tracks(archive, refs[ref.lower()], start + delay, z, stack + (name,), hashes):
                offset = child.get('offset', [0, 0])
                child['offset'] = [offset[0] + dx, offset[1] + dy - dz]
                child['binding'] = {'file': als, 'tag': tag, 'frame': index}
                result.append(child)
        return result

    @staticmethod
    def tombstone_objects(archive, effects, hashes):
        """墓碑三绝阵：地下城等级 1，三点来自 SKL，攻击帧和子层来自同一组 ANI/ALS。"""
        import hashlib
        root = 'passiveobject/character/swordman/'
        skill = 'skill/swordman/tombstonerainex.skl'

        def read(path):
            data = archive.read(path)
            hashes[path] = hashlib.sha256(data).hexdigest()
            return data

        sections = archive.sections(read(skill), 'cp950')
        offsets = next(v for k, v in sections if k == 'static data')
        levels = next(v for k, v in sections if k == 'level info')
        row = levels[1:1 + levels[0]]
        if len(row) != 14 or len(offsets) != 2 * row[2]:
            raise ValueError('墓碑三绝阵的技能表结构变化')
        body = ParseAniTool.parse_ani(read('character/swordman/animation/tombstoneex.ani'))[1]
        spawn = next(i for i, frame in enumerate(body) if 1 in frame['flags'])
        tracks = RepairMaleJobEffectsTool.read_tracks

        def object_data(name, motion_key, multiplier):
            path = root + name + '.obj'
            obj = dict(archive.sections(read(path), 'cp950'))
            ani = root + obj[motion_key][0].lower()
            atk = root + obj['attack info'][0].lower()
            read(atk)
            frames = ParseAniTool.parse_ani(read(ani))[1]
            return dict(source_obj=path, source_ani=ani, source_atk=atk,
                        ground_anchored=True, attack_origin_y=0, attacks=[dict(source=atk)],
                        damage_multipliers=[multiplier / 100],
                        frames=[dict(delay=max(1, f['delay'] or 1), attack_box=f['attack_box'],
                                     flags=f['flags'], sounds=[f['sound']] if f['sound'] else []) for f in frames],
                        tracks=tracks(archive, ani, hashes=hashes)), obj

        fall, obj = object_data('tombstoneex', 'etc motion', row[3])
        blast, _ = object_data('tombstoneexexplosion', 'basic motion', row[9])
        _, stay, end, circle, fade = [root + name.lower() for name in obj['etc motion']]
        fall_ms = sum(f['delay'] for f in fall['frames'])
        # 录屏约 1.1s 展开光环、11s 消失、11.7s 爆炸。光环和驻留同步，不给贴图末帧额外续时。
        for name in (stay, circle):
            for track in tracks(archive, name, start=fall_ms, hashes=hashes):
                track['lifetime_ms'] = row[10]
                if name == circle:
                    track['layer'] = -1
                    track['interpolate_tint_scale'] = True
                fall['tracks'].append(track)
        fall['life_ms'] = fall_ms + row[10]
        ending = tracks(archive, end, hashes=hashes)
        end_ms = sum(f['delay'] for f in ending[0]['frames'])
        for track in ending:
            track['lifetime_ms'] = min(end_ms - track['start_ms'], sum(f['delay'] for f in track['frames']))
        for track in tracks(archive, fade, hashes=hashes):
            track.update(layer=-1, interpolate_tint_scale=True)
            ending.append(track)
        for track in blast['tracks']:
            track['start_ms'] += end_ms
        # 加入收阵空帧后根 ANI 不再与判定帧一一对应，声音只交给带起始偏移的渲染轨道。
        for frame in blast['frames']:
            frame['sounds'] = []
        blast['tracks'] = ending + blast['tracks']
        blast['frames'].insert(0, dict(delay=end_ms, attack_box=[], flags=[], sounds=[]))
        blast['life_ms'] = max(t['start_ms'] + t.get('lifetime_ms', sum(f['delay'] for f in t['frames']))
                               for t in blast['tracks'])
        node = effects['skills'][skill]
        node.update(batch='native_objects', evidence='身体 flag1 落碑，三点及驻留时间取地下城 SKL。提前引爆与自动引爆共用 End 和 Explosion。伤害仅映射百分比项。',
                    tombs=dict(spawn_frame=spawn, fall_ms=fall_ms, end_ms=end_ms,
                               offsets=[offsets[i:i+2] for i in range(0, len(offsets), 2)],
                               fall=fall, blast=blast))
        rain_key = 'skill/swordman/tombstonerain.skl'
        rain = archive.sections(read(rain_key), 'cp950')
        level = next(v for k, v in rain if k == 'level info')
        tp = archive.sections(read('skill/swordman/tombstonerainexp.skl'), 'cp950')
        changes = next(v for k, v in tp if k == 'special level up')
        if level[0] != 8 or changes[0:3] != [-1, 0, '+'] or changes[4:7] != [-1, 3, '%'] or changes[8:11] != [-1, 2, '+']:
            raise ValueError('死亡墓碑或强化技能字段变化')
        stone, obj = object_data('tombstone', 'basic motion', 100)
        for motion in obj['etc motion']:
            stone['tracks'].extend(tracks(archive, root + motion.lower(), hashes=hashes))
        stone['life_ms'] = max(sum(f['delay'] for f in t['frames']) for t in stone['tracks'])
        effects['skills'][rain_key].update(
            animations={'basic_summon1': [], 'basic_throw1': []}, batch='native_objects',
            evidence='地下城 SKL 和 TP special level up。道场 F 键读条后持续落碑，身体姿势、随机散布、循环音起止为工程映射。固定伤害未换算独立攻击力。',
            rain=dict(cast_ms=next(v[0] for k, v in rain if k == 'casting time'),
                      radius=level[1], duration_ms=level[2], per_second=level[3],
                      tp_max=next(v[0] for k, v in tp if k == 'maximum level'),
                      tp_radius=changes[3], tp_damage=changes[7], tp_count=changes[11], stone=stone))

    @staticmethod
    def berserker_objects(archive, effects, hashes):
        """普通地下城独立对象。帧、声音和攻击盒来自同一条 ANI。"""
        import hashlib
        import posixpath
        root = 'passiveobject/character/swordman/'
        def read(path):
            data = archive.read(path)
            hashes[path] = hashlib.sha256(data).hexdigest()
            return data

        def obj(number, name, motion=None, layers=()):
            path = root + name + '.obj'
            sections = dict(archive.sections(read(path), 'cp950'))
            ani = posixpath.normpath(root + (motion or sections['basic motion'][0]).lower())
            atk = posixpath.normpath(root + sections['attack info'][0].lower())
            read(atk)
            frames = ParseAniTool.parse_ani(read(ani))[1]
            tracks = RepairMaleJobEffectsTool.read_tracks(archive, ani, hashes=hashes)
            for layer in layers:
                extra = posixpath.normpath(root + sections['etc motion'][layer].lower())
                tracks.extend(RepairMaleJobEffectsTool.read_tracks(archive, extra, hashes=hashes))
            return dict(object_id=number, source_obj=path, source_ani=ani, source_atk=atk,
                        attacks=[dict(source=atk)], attack_origin_y=0,
                        tracks=tracks,
                        frames=[dict(delay=max(1, f['delay'] or 1), attack_box=f['attack_box'],
                                     flags=f['flags'], sounds=[f['sound']] if f['sound'] else []) for f in frames])

        def dungeon(key):
            # static data 第二组是决斗场，不能用 dict 覆盖第一组。
            return next(v for tag, v in archive.sections(read(key), 'cp950') if tag == 'static data')

        # 怒气爆发的中心命中叠加外围。原始 ANI 先浮空一次，随后外围 3 帧、内圈 4 帧。
        # 道场 1.93s 共 8 Hit，强化说明为外围 5、中心 10，不额外再加一次起手。
        for suffix, ids in (('', (20031, 20009, 20010)), ('ex', (20104, 20102, 20103))):
            key = 'skill/swordman/bloodblast' + suffix + '.skl'
            values = dungeon(key)
            launch = obj(ids[0], 'blastbloodpresub' + suffix, layers=(0,))
            core = obj(ids[1], 'blastblood' + suffix, layers=(1, 2) if suffix else (2, 3, 4))
            outer = obj(ids[2], 'blastbloodsub' + suffix)
            objects = dict(launch=launch, core=core, outer=outer)
            for part in objects.values():
                # 原平面盒以角色的行走轴为中心。仅判定从脚底锚点回到角色根，血柱图层仍落地。
                part.update(x=0, attack_origin_y=-47)
            node = dict(source=dict(pvf=key, sha256=hashes[key]), animations=dict(basic_summon1=[], basic_summon2=[]),
                        attack_objects=objects, effect_mapping='独立对象读取原始 ANI 和 ALS，召唤两段姿势按道场画面映射。')
            effects['skills'][key] = node
            if not suffix:
                tp = dungeon('skill/swordman/bloodblastexp.skl')[0]
                node.update(hits=values[0], tp_hits=tp,
                            object_evidence='地下城首项为外围总段数。起手计入外围，中心额外叠加同等段数。')
                for part, count in ((core, values[0]), (outer, values[0] - 1)):
                    if sum(bool(f['attack_box']) for f in part['frames']) != count:
                        raise ValueError('怒气爆发攻击帧数量变化')
                    part['pulse_by_frame'] = True
                core['life_ms'] = max(sum(f['delay'] for f in t['frames']) + t['start_ms'] for t in core['tracks'])
                continue

            level = next(v for tag, v in archive.sections(read(key), 'cp950') if tag == 'level info')
            node.update(max_ms=values[4], hp_per_second=level[4], min_ms=sum(f['delay'] for f in core['frames']),
                        object_evidence='血气爆发地下城上限/间隔取 static[4:6]。短按 9 Hit，长按 2/3/4/5s 为 8/11/14/18 Hit。持续段按实测拟合，非原程序公式。')
            # 长按保持在喷发段，只循环 6 帧血柱，音轨交给渲染器首次播放。结束尾迹独立派发。
            intro_audio = []
            for track in core['tracks']:
                if '/blastbloodex/' not in track['ani']:
                    continue
                frames = track['frames']
                visible = [i for i, f in enumerate(frames) if f.get('img')]
                # ex_blood1 的 P_BLOODEXP 在首张图之前的空白帧，保留原始时间且只响一次。
                lead = frames[:visible[0]]
                if any(f.get('sounds') for f in lead):
                    intro_audio.append(dict(track, frames=lead))
                track.update(start_ms=track['start_ms'] + sum(f['delay'] for f in frames[:visible[0]]),
                             frames=frames[visible[0]:visible[-1]+1], loop=True, lifetime_ms=values[4])
            core['tracks'].extend(intro_audio)
            end = obj(ids[1], 'blastbloodex', motion='animation/blastbloodexend.ani')
            end.update(x=0, attacks=[])
            objects['end'] = end
            for part, interval, pulses in ((core, 320, 13), (outer, values[5], 4)):
                frames = part['frames']
                active = [f for f in frames if f['attack_box']]
                start = frames.index(active[0])
                if part is core:
                    # 原盒 1100ms 开始，按实测把第一个持续判定推后半帧。
                    frames[start-1]['delay'] += frames[start]['delay'] // 2
                part.update(frames=frames[:start] + [dict(active[min(i, len(active)-1)], delay=interval)
                                                     for i in range(pulses)],
                            pulse_by_frame=True, life_ms=values[4])

        # 嗜魂之手和灭魂之手共用抓取身体帧，吐血对象和前置层各自取源。
        grab = ParseAniTool.parse_ani(read('character/swordman/animation/grab.ani'))[1]
        def marker(flag):
            return next(i for i, frame in enumerate(grab) if flag in frame['flags'])
        for suffix, number in (('', 20017), ('ex', 20115)):
            name = 'grabblastblood' + suffix
            key = 'skill/swordman/' + name + '.skl'
            node = effects['skills'][key]
            values = dungeon(key)
            exp = obj(number, name, layers=() if suffix else (0, 1, 2))
            exp.update(x=34, z=82, life_ms=max(sum(f['delay'] for f in t['frames']) + t['start_ms']
                                               for t in exp['tracks']))
            source_atk = 'character/swordman/attackinfo/' + name + '.atk'
            read(source_atk)
            node['attack_objects'] = dict(explosion=exp)
            node['grab'] = dict(hold_frame=marker(100), release_frame=marker(65534),
                                hold_ms=values[1], source_atk=source_atk)
            base = 'character/swordman/effect/animation/' + name + '/'
            def tracks(files):
                return [t for file in files for t in RepairMaleJobEffectsTool.read_tracks(
                    archive, base + file + '.ani', hashes=hashes)]
            node['animations']['grab'] = tracks(['body_dodge', 'cast_light_dodge', 'cast1', 'cast2']) if suffix else []
            node['contact_tracks'] = tracks(['drain_blood_normal'] if suffix else ['bloodlustgrabcannon_00'])
            node.pop('weapon_audio', None)
            node['effect_mapping'] = 'grab_contact'
            node['evidence'] = '抓取命中后吸血，身体 flag100/65534 映射保持和喷发。持有时长、掌心坐标是工程映射。嗜魂之手道场近身2段，空挥无喷发。'

        sword = 'skill/swordman/bloodsword.skl'
        leap = 'skill/swordman/outragebreak.skl'
        charge, drop = dungeon(sword), dungeon(leap)
        script = read('sqr/character/swordman/bloodsword/bloodsword.nut').decode('utf8')
        fallback = int(re.search(r'sq_GetCurrentFrameIndex\([^)]+\)\s*>=\s*(\d+)', script)[1])
        if '== 20066' not in script or drop[3] <= 0 or drop[4] <= 0:
            raise ValueError('狂战士独立对象参数变化')
        explosion = obj(20066, 'bloodswordexplosion')
        explosion.update(x=charge[2], z=charge[3], fallback_frame=fallback)
        explosion['missing_images'] = ['sprite/character/swordman/effect/bloodsword/' + n
                                       for n in ('blooda.img', 'n_wave.img')]
        effects['skills'][sword]['attack_objects'] = dict(explosion=explosion)
        effects['skills'][sword]['object_evidence'] = 'bloodsword.nut 命中或空挥补判创建20066。static[2:4]出生偏移为工程映射。'
        levels = next(v for tag,v in archive.sections(read(leap), 'cp950') if tag == 'level info')
        outbreak = read('sqr/character/swordman/outbreak/outbreak.nut').decode('utf8')
        if levels[0] != 4 or len(drop) < 9 or not re.search(r'sq_GetLevelData\(obj,\s*81,\s*3,', outbreak):
            raise ValueError('崩山裂地斩地下城数据列变化')
        effects['skills'][leap]['leap'] = dict(hp=levels[4], height=drop[1], distance=drop[5:8], depth=drop[8])
        floor = obj(20043, 'outragebreakfloor')
        eruption = obj(20044, 'outragebreakbloodexp')
        floor.update(x=drop[0])
        eruption.update(x=drop[0], delay_ms=drop[2], max_pulses=drop[3], hit_interval_ms=drop[4])
        for target, names in ((floor, ('floor_over', 'floor_blood', 'floor_impact_ldodge')),
                              (eruption, ('bloodexp1_none', 'bloodexp1_ldodge', 'bloodexp2_none',
                                          'bloodexp2_ldodge', 'bloodexp_glow'))):
            for name in names:
                target['tracks'].extend(RepairMaleJobEffectsTool.read_tracks(
                    archive, root + 'animation/outragebreak/' + name + '.ani', hashes=hashes))
        effects['skills'][leap]['attack_objects'] = dict(floor=floor, eruption=eruption)
        effects['skills'][leap]['object_evidence'] = '20043/20044 原始盒，地下城 static[2:5] 延迟/次数/间隔。落点与喷发图层并行时序为工程映射。'

        rave = effects['skills']['skill/swordman/bloodyrave.skl']
        script = read('sqr/character/swordman/bloodyrave/bloodyrave.nut').decode('utf8')
        if not all(x in script for x in ('getMyPassiveObjectCount(20041)', '65534', 'setFrameDelay(0, 0, true)', '1.5, 1.5')):
            raise ValueError('嗜魂封魔斩的收招事件变化')
        slash = ParseAniTool.parse_ani(read('character/swordman/animation/bloodyraveslash.ani'))[1]
        finish = obj(20041, 'bloodyrave')
        finish.update(x=0, body_spawn_frame=next(i for i,f in enumerate(slash) if 65534 in f['flags']))
        # 首帧是等待事件的空帧，连同通过 ALS 绑定的两层一起移除等待时间。
        standby = finish['frames'].pop(0)
        if standby['attack_box'] or standby['delay'] != 9999999 or standby['sounds']:
            raise ValueError('嗜魂封魔斩等待帧变化')
        for track in finish['tracks']:
            if track['ani'] == finish['source_ani']:
                track['frames'].pop(0)
            else:
                track['start_ms'] = max(0, track['start_ms'] - standby['delay'])
        rave['attack_objects'] = {'finish': finish}
        timing = dungeon('skill/swordman/bloodyrave.skl')
        rave['inhale'] = dict(min_ms=timing[0], max_ms=timing[1], range_x=timing[2],
                              range_y=timing[3], loop_audio='BLOODYR_BLACKHOLE_LOOP')
        for track in rave['animations']['bloodyraveinhale']:
            if posixpath.basename(track['ani']) in ('new_loop1.ani', 'new_loop2.ani'):
                track['loop'] = True
        rave['object_evidence'] = 'bloodyrave.nut 身体标记65534释放20041，按角色当前坐标和朝向播放。等待期不实例化。'

        # 神迹新生 share_obj/swordman/setcustomdata.nut 的 case 231/232/233。
        base = 'passiveobject/script_sqr_nut_qq506807329/swordman/'
        shared = base + 'qq506807329new_swordman_24370.obj'
        custom = dict(archive.sections(read(shared), 'cp950'))
        dispatch = read('sqr/common_object/share_obj/swordman/setcustomdata.nut').decode('utf8')
        def attack(case, motion, profile, x=0):
            if 'case %d:' % case not in dispatch:
                raise ValueError('缺少独立对象分支 ' + str(case))
            ani = base + custom['etc motion'][motion].lower()
            atk = base + custom['etc attack info'][profile].lower()
            read(atk)
            frames = ParseAniTool.parse_ani(read(ani))[1]
            return dict(object_id=24370, subtype=case, motion=motion, source_obj=shared, x=x,
                        source_ani=ani, source_atk=atk, attacks=[dict(source=atk)], attack_origin_y=0,
                        tracks=RepairMaleJobEffectsTool.read_tracks(archive, ani, hashes=hashes),
                        frames=[dict(delay=max(1, f['delay'] or 1), attack_box=f['attack_box'],
                                     flags=f['flags'], sounds=[f['sound']] if f['sound'] else []) for f in frames])

        def skill(slug):
            read('sqr/character/swordman/' + slug + '/' + slug + '.nut')
            return effects['skills']['skill/swordman/swordman_' + slug + '.skl']

        # 一觉两次按键。20052 的 basic motion 为空，必须从 etc motion 取出三个阶段。
        hell_key = 'skill/swordman/hellbenter.skl'
        hell = effects['skills'][hell_key]
        values = dungeon(hell_key)
        level = next(v for tag, v in archive.sections(read(hell_key), 'cp950') if tag == 'level info')
        hook = read('sqr/character/swordman/hellbenter/hellbenter.nut')
        helper = read('sqr/common_object/share_obj/swordman/procappend.nut')
        info = dict(archive.sections(read(root + 'hellbenterfinish.obj'), 'cp950'))
        body = ParseAniTool.parse_ani(read('character/swordman/animation/hellbenterfinish.ani'))[1]
        if b'20052' not in hook or b'case 85:' not in helper or not (values[16] > 1 and level[0] == 15):
            raise ValueError('魔狱血刹对象或等级表变化')
        directory = 'character/swordman/effect/animation/hellbenter/'
        def hell_tracks(names, **options):
            return [dict(t, **options) for name in names for t in RepairMaleJobEffectsTool.read_tracks(
                    archive, directory + name + '.ani', hashes=hashes)]
        hell['animations'] = dict(basic_throw2=hell_tracks(['cast1', 'cast2']),
                                  hellbenterfinish=hell_tracks(['finish1', 'finish2', 'finish3']))
        # 道场截图以脚底为原点，目标中心背剑 (-60,-80)、印记 (0,-140)。
        # ANI 裁切后的中心各自还有 +21 和 -39 的纵向偏差，闪光使用自己的锚点。
        hell['aura_tracks'] = (hell_tracks(['completesword1', 'completesword2', 'completesword3'],
                                          layer=9999, loop=True, offset=[-60, -101])
                               + hell_tracks(['completeflash1', 'completeflash2'], offset=[-60, -80])
                               + hell_tracks(['buffmark1'], offset=[0, -101])
                               + hell_tracks(['buffmark2'], offset=[0, -101], start_ms=500, loop=True))
        hell.pop('weapon_audio', None)
        hell.pop('frame_audio', None)  # SM_HELLBENTER 直接在 completesword2，不能终结时再喊一遍。
        hell['effect_mapping'] = 'hellbenter_20052'
        hell['evidence'] = '神迹新生道场 Ctrl 首次召剑，再按终结。召剑姿势、佩剑位置和召唤时序为画面对齐的工程映射。'
        melee = 'character/swordman/attackinfo/hellbenterfinish.atk'
        read(melee)
        hell['summon'] = dict(duration_ms=level[12], attack_pct=level[7]/10, move_pct=level[9]/10,
                              melee=melee, spawn_frame=next(i for i, f in enumerate(body) if f['attack_box']))
        def eruption(index, layers=(), extra=''):
            part = obj(20052, 'hellbenterfinish', info['etc motion'][index], layers)
            part.update(x=values[17], motion=index, attack_origin_y=-47)
            if extra:
                if extra.encode() not in helper:
                    raise ValueError('缺少魔狱血刹子层 ' + extra)
                part['tracks'].extend(RepairMaleJobEffectsTool.read_tracks(
                    archive, base + 'animation/hellbenterr/' + extra, hashes=hashes))
            part['life_ms'] = max(t['start_ms'] + sum(f['delay'] for f in t['frames']) for t in part['tracks'])
            return part
        start = eruption(4, (1, 2), 'hellbenterstarta_01.ani')
        column = eruption(6, extra='hellbenterloopfloor_06.ani')
        final = eruption(9, (8,))
        # 神迹新生包索引无这两个 IMG，保留原始引用与缺帧告警。
        for part in (start, column, final):
            part['missing_images'] = sorted({f['img'] for t in part['tracks'] for f in t['frames']
                if f.get('img', '').endswith(('/hellbenter/new18.img', '/hellbenter/new19.img'))})
        final_atk = posixpath.normpath(root + info['etc attack info'][0].lower())
        read(final_atk)
        # z3kr 的多段次数指向 static[16]。实测 0.36s 2、1.08s 3、2.16s 14、3.59s 27 Hit。
        # 计入开始爆发一次，循环补足余下各次。角色在血柱出现时解除动作，物体继续独立播放。
        intro_ms = sum(f['delay'] for f in start['frames'])
        interval = values[15] // values[16]
        loop_ms = (values[16] - 1) * interval
        column.update(delay_ms=intro_ms + interval, life_ms=loop_ms, hit_interval_ms=interval,
                      max_pulses=values[16] - 1, loop_audio='EXTREME_OVERKILL_BLOOD_LOOP')
        column['frames'][0]['delay'] = loop_ms
        for t in column['tracks']:
            t['loop'] = True
        final.update(delay_ms=intro_ms + values[15], source_atk=final_atk, attacks=[dict(source=final_atk)])
        hell['attack_objects'] = dict(start=start, column=column, final=final)
        hell['object_evidence'] = '20052 读取 etc motion；24370 case85 补起爆、地面循环。地下城 static[15:18] 对照实机多段 25 次、身前约 300px。'

        marble = skill('bloodmarble')
        for filename in ('setstate', 'procappend', 'else', 'onendcurrentani'):
            read('sqr/common_object/share_obj/swordman/' + filename + '.nut')
        read(base + 'particle/bloodmarblemove.ptl')
        duration, max_rate = dungeon('skill/swordman/swordman_bloodmarble.skl')[:2]
        marble['marble'] = dict(max_charge_ms=duration, max_pct=max_rate, wait_ms=300, extract_ms=600,
                                reset_ms=200, height=300, angle=50, speed=100, fast_speed=500)
        parts = dict(extract=attack(230, 67, 44), charge=attack(230, 2, 3), flight=attack(230, 2, 4),
                     impact=attack(230, 3, 2), explosion=attack(230, 4, 5))
        for part, extra in (('impact', 'miniexplosionround'), ('explosion', 'bloodmarbleexplosion_finish_floor')):
            parts[part]['tracks'].extend(RepairMaleJobEffectsTool.read_tracks(
                archive, base + 'animation/bloodmarble/' + extra + '.ani', hashes=hashes))
        for part in parts.values():
            part['life_ms'] = max(sum(f['delay'] for f in t['frames']) + t['start_ms'] for t in part['tracks'])
        for part in ('charge', 'flight'):
            for track in parts[part]['tracks']:
                track['loop'] = True
        parts['flight']['hit_interval_ms'] = marble['marble']['reset_ms']
        parts['impact']['attacks'] = []  # 状态12只是过渡，没有攻击盒或切换攻击信息。
        parts['extract']['attack_origin_y'] = -47
        parts['explosion']['attack_origin_y'] = -47
        marble['attack_objects'] = parts
        marble['object_evidence'] = 'bloodmarble.nut 动作结束创建24370/230。状态10吸取，11飞行可再按加速，12小爆，13终爆。速度投影和蓄力缩放按项目二维映射。'

        rage = skill('rage')
        rage['attack_objects'] = {str(i): attack(232, 5+i, 7 if i else 6) for i in range(5)}
        folder = 'character/swordman/effect/animation/rage/'
        rage['animations']['ragestartbody_body'] = RepairMaleJobEffectsTool.read_tracks(
            archive, folder + 'start/ragestartcast_00.ani', hashes=hashes)
        rage['attack_objects']['0']['tracks'].extend(RepairMaleJobEffectsTool.read_tracks(
            archive, folder + 'start/ragestartfront_00.ani', hashes=hashes))
        for i in range(1, 5):
            prefix = folder + 'loop/%02d/rageloop%02d' % (i, i)
            body = rage['animations']['rageloop%02dbody_body' % i]
            for suffix in ('shadow_00.ani', 'traceloop_%02d.ani' % (i % 2)):
                layers = RepairMaleJobEffectsTool.read_tracks(archive, prefix + suffix, hashes=hashes)
                for track in layers:
                    offset = track.get('offset', [0, 0])
                    track['offset'] = [offset[0], offset[1]-1]
                body[:] = [t for t in body if t['ani'] not in {v['ani'] for v in layers}]
                body.extend(layers)
        rage['object_evidence'] = 'rage.nut 起手flag1与循环1..4产生24370/232，最后一击只用身体ANI。'
        riven = skill('bloodriven')
        riven['attack_objects'] = dict(explosion=attack(231, 1, 1))
        riven_path = 'skill/swordman/swordman_bloodriven.skl'
        values = dungeon(riven_path)
        level = next(v for tag, v in archive.sections(read(riven_path), 'cp950') if tag == 'level info')
        hook = read('sqr/character/swordman/bloodriven/bloodriven.nut')
        if b'resetHitObjectList' not in hook or level[0] != 11 or level[2] < 2:
            raise ValueError('血魔弑天多段数据变化')
        riven.pop('weapon_audio', None)
        riven.pop('charge_size_pct', None)
        riven['animations'] = {}
        hidden = {}
        for suffix in ('cast', 'charge', 'change', 'jump'):
            name = 'bloodriven' + suffix
            tracks = RepairMaleJobEffectsTool.read_tracks(
                archive, 'character/swordman/animation/' + name + '.ani', hashes=hashes)
            # 主 ANI 从皮肤切换到特效 IMG。只把变身图交给特效播放器，声音仍由身体帧派发。
            frames = tracks[0]['frames']
            hidden[name] = next(i for i, f in enumerate(frames) if '/equipment/' not in f['img'])
            for f in frames:
                if '/equipment/' in f['img']:
                    f['img'] = ''
                f['sounds'] = []
            for t in tracks:
                dx, dy = t.get('offset', [0, 0])
                t.update(object_space=True, offset=[dx, dy + 47])
            riven['animations'][name] = tracks
        atk = 'character/swordman/attackinfo/bloodriven'
        read(atk + 'chargehit.atk')
        read(atk + 'multihit.atk')
        riven['transform'] = dict(hide_from=hidden, max_ms=values[0], size_pct=values[1],
            distance=values[2], jump_ms=sum(f['delay'] for f in frames), hits=level[2],
            stun_range=values[3], stun_level=level[8], stun_pct=level[9], stun_ms=level[7],
            charge_atk=atk + 'chargehit.atk', jump_atk=atk + 'multihit.atk')
        riven['stun_tracks'] = [t for i in (1, 2) for t in RepairMaleJobEffectsTool.read_tracks(
            archive, 'common/activestatus/animation/stun%d.ani' % i, hashes=hashes)]
        riven['evidence'] = 'bloodriven.nut 状态 0~4，蓄力扩大眩晕半径与爆炸，地下城距离固定 300。跃击重置命中名单，命中数取决于当前帧是否重叠。'
        riven['effect_mapping'] = 'bloodriven_body_and_als'
        riven['frame_audio'] = {'bloodrivencast': [dict(id='SM_BLOODRIVEN_01', frame=0)],
                                'bloodrivenchange': [dict(id='SM_BLOODRIVEN_02', frame=0)]}
        fatal = skill('fatalblood')
        # flag 1 时由屏幕中心播放，不能随第一击身体移动。
        fx_root = 'character/swordman/effect/animation/'
        border = fx_root + 'fatalblood/directionforeground.ani'
        # 只使用 onSetState 的两条根轨和它们的 ALS。SQR 的 Y-1 映射至角色后侧。
        for motion, back, front in (
                ('1hit', '01', '04'), ('2hit', '02', '02'), ('3hit', '00', '07'), ('3hitfail', '00', '04')):
            fatal_root = fx_root + 'fatalblood/' + motion
            rear = RepairMaleJobEffectsTool.read_tracks(archive, fatal_root + 'back_' + back + '.ani', hashes=hashes)
            for track in rear:
                if track['layer'] >= 10000:
                    track['layer'] -= 10000
            fatal['animations']['fatalblood' + motion + '_body'] = rear + RepairMaleJobEffectsTool.read_tracks(
                archive, fatal_root + 'front_' + front + '.ani', hashes=hashes)
        fatal['object_tracks'] = dict(
            foreground=RepairMaleJobEffectsTool.read_tracks(archive, border, hashes=hashes),
            bleeding=RepairMaleJobEffectsTool.read_tracks(archive, 'common/activestatus/animation/bleeding.ani', hashes=hashes))
        params = next(v for tag, v in archive.sections(read('skill/swordman/swordman_fatalblood.skl'), 'cp950')
                      if tag == 'level info')
        fatal['bleeding'] = dict(chance=params[4], level=params[5], duration_ms=params[6], power=params[7],
                                 interval_ms=RepairMaleJobEffectsTool.bleed_interval_ms(archive))
        fatal['evidence'] = 'fatalblood.nut 96~99，第三击命中分支 flag1 前景、flag2 追加判定。血气旺盛开启时取地下城等级 1 出血。'
        snatch = skill('bloodsnatch')
        read('sqr/character/swordman/bloodsnatch/ap_bloodsnatch.nut')
        snatch['attack_objects'] = dict(explosion=attack(233, 10, 8, 100))
        prefix = fx_root + 'bloodsnatch/bloodsnatch'
        # boomb_02 的 ALS 已包含 01、00，补在 boomf 前面只播一次。
        bottom = RepairMaleJobEffectsTool.read_tracks(archive, prefix + 'boomb_02.ani', hashes=hashes)
        for track in bottom:
            track['layer'] -= 10000
        snatch['attack_objects']['explosion']['tracks'][:0] = bottom
        snatch['animations']['bloodsnatchspin_body'] = RepairMaleJobEffectsTool.read_tracks(
            archive, 'character/swordman/animation/bloodsnatchspin_body.ani', hashes=hashes)[1:]
        snatch['object_tracks'] = dict(contact=[t for i in (1, 2) for t in RepairMaleJobEffectsTool.read_tracks(
            archive, prefix + 'shot%d.ani' % i, layer=9999+i, hashes=hashes)])
        snatch['evidence'] = 'bloodsnatch.nut 135~140，抓取命中附加 shot1/2，落地 flag1 在身前 100 生成 24370/233。'
        for node in (fatal, snatch):
            node.pop('weapon_audio', None)  # 喊声、斩击和爆炸声由身体帧派发。
        snatch['frame_audio'] = {}  # 抓取喊声在 catch 和 dashcatch 身体帧，冲刺段不重复喊。
        dust = 'character/swordman/effect/animation/bloodsnatch/bloodsnatchdash_dust.ani'
        dash = snatch['animations']['bloodsnatchdash_body']
        dash[:] = [t for t in dash if t['ani'] != dust]
        dash.extend(RepairMaleJobEffectsTool.read_tracks(archive, dust, layer=-1, hashes=hashes))

        # 23 嗜血和 222 血气分流是两个技能，sacrifice.nut 只对应后者。
        for slug, width, stages in (
            ('sacrifice', 18, [('staysacrifice', ['giveblood/givebloodstay', 'giveblood/givebloodblood'])]),
            ('swordman_sacrifice', 7, [('basic_throw1', ['sacrificecharge1']), ('basic_throw2', ['sacrifice1'])]),
            ('reckless', 14, [('basic_summon1', []), ('basic_summon2', [])]),
            ('diehard', 5, [('Stay', []), ('Rest', [])]),
            ('defaneblood', 3, [('Stay', [])]),
        ):
            path = 'skill/swordman/' + slug + '.skl'
            # 保留首个地下城段，不能让后面的决斗场字段覆盖它。
            fields = {}
            for field, values in archive.sections(read(path), 'cp950'):
                fields.setdefault(field, values)
            columns, *data = fields['level info']
            if columns != width or not data or len(data) % width:
                raise ValueError('狂战士增益等级数据列数异常 ' + path)
            animations = {}
            for anim, names in stages:
                animations[anim] = []
                for name in names:
                    ani = 'character/swordman/effect/animation/' + name + '.ani'
                    animations[anim].extend(RepairMaleJobEffectsTool.read_tracks(archive, ani, hashes=hashes))
            entry = effects['skills'].setdefault(path, {})
            entry.pop('weapon_audio', None)
            entry.update(source={'pvf': path, 'sha256': hashes[path]}, animations=animations,
                         frame_audio={'staysacrifice': [{'id': 'SM_SACRIFICE_CAST', 'frame': 0}]} if slug == 'sacrifice' else {},
                         evidence='神迹新生普通地下城 SKL 首段，动作和特效挂点为道场录像工程映射',
                         buff={'casting_ms': fields.get('casting time', [0])[0], 'static_data': fields['static data'],
                               'rows': [data[i:i + width] for i in range(0, len(data), width)]})
            if slug == 'sacrifice':
                entry['aura_tracks'] = RepairMaleJobEffectsTool.read_tracks(
                    archive, 'character/swordman/effect/animation/giveblood/bleeding.ani', hashes=hashes)
            if slug == 'diehard':
                # 强化死亡抗拒的等级表按主动技能等级索引，第六列是有 TP 时的额外力量。
                tp = {}
                for field, values in archive.sections(read('skill/swordman/diehardex.skl'), 'cp950'):
                    tp.setdefault(field, values)
                cols, *tp_data = tp['level info']
                modifiers = tp['special level up']
                if cols != 6 or len(tp_data) % cols or [modifiers[i:i+3] for i in (0, 4, 8)] != [
                        [-1, 0, '%'], [0, 0, '+'], [-1, 5, '%']]:
                    raise ValueError('死亡抗拒强化表变化')
                entry['buff']['tp'] = dict(heal_pct=modifiers[3], threshold=modifiers[7], strength_pct=modifiers[11],
                                           strength=tp_data[5::cols], max_level=tp['maximum level'][0])
                entry['heal_tracks'] = RepairMaleJobEffectsTool.read_tracks(
                    archive, 'character/swordman/effect/animation/pinchhpregen.ani', hashes=hashes)
                entry['heal_audio'] = 'DIE_HARD_LOOP'
                for part in ('glow', 'particle'):
                    animations['Rest'].extend(RepairMaleJobEffectsTool.read_tracks(
                        archive, 'common/commoneffect/animation/buffstart' + part + '.ani', hashes=hashes))
            if slug == 'defaneblood':
                for script in ('defaneblood/defaneblood', 'defaneblood/ap_defaneblood', 'swordman_common'):
                    read('sqr/character/swordman/' + script + '.nut')
                for phase, ani in [('aura_tracks', 'berserk'), ('hit_tracks', 'berserkhit_a')]:
                    entry[phase] = RepairMaleJobEffectsTool.read_tracks(
                        archive, 'character/swordman/animation/berserk/' + ani + '.ani', hashes=hashes)
                entry['evidence'] = 'defaneblood.nut 原地瞬发，不切身体动作；ap_defaneblood.onSetHp 及 swordman_common.createFrontDefaneBlood'
            if slug == 'reckless':
                # 道场施放首段已有立绘。berserk/berserk.ani 属于狂气涌动的附加层。
                entry['cutin'] = RepairMaleJobEffectsTool.read_tracks(
                    archive, 'etc/ultimateskillani/sword_berserker_neo_buff.ani', layer=-1, hashes=hashes)
                for anim, stage in [('basic_summon1', 'charge'), ('basic_summon2', 'start')]:
                    for part in ('glow', 'particle'):
                        ani = 'common/commoneffect/animation/buff' + stage + part + '.ani'
                        animations[anim].extend(RepairMaleJobEffectsTool.read_tracks(archive, ani, hashes=hashes))
            if slug == 'swordman_sacrifice':
                for script in ('sacrifice/sacrifice', 'appendage/ap_sacrifice'):
                    read('sqr/character/swordman/' + script + '.nut')

    @staticmethod
    def tombstone_tracks(archive, hashes):
        import hashlib
        root = 'character/swordman/effect/animation/tombstoneswamp/'
        duration = lambda name: sum(frame['delay'] for frame in RepairMaleJobEffectsTool.read_tracks(archive, name)[0]['frames'])
        start_end = duration(root + 'groundstart_00.ani')
        # 技能 247 等级1 level_info[1]，procappend 以对象总龄计时。
        sections = archive.sections(archive.read('skill/swordman/swordman_tombstoneswamp.skl'), 'cp936')
        values = next(v for tag, v in sections if tag == 'level info')
        hold_end = int(values[2])
        blast_start = hold_end + duration(root + 'groundend_00.ani')
        blast = 'passiveobject/script_sqr_nut_qq506807329/swordman/animation/tombstoneswamp/explosion_02.ani'
        blast_end = blast_start + duration(blast)
        positions = [(0, -60), (-150, 50), (150, 50)]
        specs = [(root + 'groundstart_00.ani', 0, start_end, (0, 0), False),
                 (root + 'groundloop_00.ani', start_end, hold_end, (0, 0), True),
                 (root + 'groundend_00.ani', hold_end, blast_start, (0, 0), False),
                 (blast, blast_start, blast_end, (0, 0), False),
                 (root + 'tombstoneenda_01.ani', blast_start, blast_end, (0, 0), False),
                 (root + 'tombstoneendb_01.ani', blast_start, blast_end, (0, 0), False)]
        for offset in positions:
            specs.extend([(root + 'tombstonestart_03.ani', 0, start_end, offset, False),
                          (root + 'tombstoneloop_02.ani', start_end, blast_start, offset, True),
                          (root + 'tombstoneendc_00.ani', blast_start, blast_end, offset, False)])
        result = []
        for path, start, end, offset, loop in specs:
            for track in RepairMaleJobEffectsTool.read_tracks(archive, path, start, hashes=hashes):
                track['world'] = True
                track['object_space'] = True
                track['loop'] = loop
                track['lifetime_ms'] = max(1, end - track['start_ms'])
                prior = track.get('offset', [0, 0])
                track['offset'] = [prior[0] + offset[0], prior[1] + offset[1]]
                result.append(track)
        for name in ('setstate', 'setcustomdata', 'onendcurrentani', 'procappend'):
            path = 'sqr/common_object/share_obj/swordman/' + name + '.nut'
            if path in archive.index:
                hashes[path] = hashlib.sha256(archive.read(path)).hexdigest()
        return result

    @staticmethod
    def controlled_tracks(archive, effects, hashes):
        """保留控制器已接管的对象契约；数值物理不随图层导入改变。

        蓄力门槛/世界阵体4s为现有工程映射；ALS内部层仍严格按源帧绑定。
        不再把 circleback/front/create/hold 的名字当成依次播放的整套动画。
        """
        root = 'character/swordman/effect/animation/'
        prefix = 'skill/swordman/'
        plans = {
            'chargecrash': {
                'chargecrashdash': [('chargecrash/dash.ani', 0), ('chargecrash/dustdash.ani', 320)],
                'chargecrashupper': [('chargecrash/up-slash.ani', 0)],
                'chargecrashfinish': [('chargecrash/down-slash.ani', 0), ('chargecrash/dustdashlast.ani', 500)]},
            'grandwave': {'wave': [('grandwave.ani', 0)]},
            'standalonewave': {
                'standalonewaveready': [('standalonewave/charge1.ani', 0), ('standalonewave/charge2.ani', 540)],
                'standalonewavebasic': [('standalonewave/floor.ani', 0), ('standalonewave/slash1.ani', 0), ('standalonewave/slash2.ani', 0)],
                'standalonewavestrong': [('standalonewave/blast1.ani', 0), ('standalonewave/blast2.ani', 360),
                                       ('standalonewave/slash1.ani', 0), ('standalonewave/slash2.ani', 0)]},
        }
        for slug, bodies in plans.items():
            node = effects['skills'].get(prefix + slug + '.skl')
            if node is None:
                continue
            for body, names in bodies.items():
                tracks = []
                for name, start in names:
                    tracks.extend(RepairMaleJobEffectsTool.read_tracks(archive, root + name, start, hashes=hashes))
                for track in tracks:
                    if track['ani'] in (root + 'grandwave.ani', root + 'standalonewave/blast2.ani'):
                        track['world'] = True
                        track['lifetime_ms'] = sum(frame['delay'] for frame in track['frames'])
                node['animations'][body] = tracks
            node['controlled_timing_evidence'] = '对象出生/蓄力门槛沿用已接控制器工程映射；层内按源ALS。'
        node = effects['skills'].get(prefix + 'wavespinarea.skl')
        if node is not None:
            tracks = []
            for name, start, end, loop in [
                ('circle.ani', 0, 4000, True), ('circleback.ani', 0, 4000, True),
                ('circlefront.ani', 0, 4000, True), ('create.ani', 0, 640, False),
                ('hold.ani', 640, 4000, True), ('holddodge.ani', 640, 4000, True),
                ('holdfloor.ani', 0, 4000, True), ('holdlight.ani', 640, 4000, True),
            ]:
                for track in RepairMaleJobEffectsTool.read_tracks(archive, root + 'wavespinarea/' + name, start, hashes=hashes):
                    track.update(world=True, loop=loop, lifetime_ms=max(1, end - track['start_ms']))
                    tracks.append(track)
            node['animations']['wavespinareabomb'] = tracks
            node['controlled_timing_evidence'] = '工程映射：create起阵640ms、hold维持至控制器4s；非原程序焰珠轨道。'
        node = effects['skills'].get(prefix + 'frenzy.skl')
        if node is not None:
            # Frenzy1..4 是开关开启后的四刀，不能再作为BUFF起手串播。
            # Throw2使用源姿态/DELAY；起手选择由当前录屏动作指纹核对，状态索引尚非程序取证。
            casting = []
            for name in ('cast.ani', 'buff.ani'):
                casting.extend(RepairMaleJobEffectsTool.read_tracks(archive, root + 'frenzy/' + name, hashes=hashes))
            node['animations'] = {'basic_throw2': casting}
            # 四刀由独立导入器按CHR登记；修复BUFF轨道不得清掉已确认的普通攻击。
            normal_path = os.path.join(PROJ_ROOT, 'main/player/GhostKnight_male/native_frenzy_normal.json')
            if os.path.isfile(normal_path):
                with open(normal_path, encoding='utf-8-sig') as normal_file:
                    normal_data = json.load(normal_file)
                for stage in normal_data.get('stages', []):
                    node['animations'][stage['animation']] = stage['tracks']
            node['effect_mapping'] = 'source_frenzy_buff_cast'
            node['evidence'] = '源cast/buff ANI；Throw2与2026-12-12录屏10.85..11.35姿态匹配，非原程序状态索引取证。四刀轨道在native_frenzy_normal.json。'

    @staticmethod
    def run(argv):
        from pathlib import Path
        ap = argparse.ArgumentParser(description=RepairMaleJobEffectsTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('仅允许当前配置的神迹新生客户端')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_male'
        path = folder / 'native_skill_effects.json'
        effects = json.loads(path.read_text('utf-8-sig'))
        role = json.loads((folder / 'GhostKnight_male.json').read_text('utf-8-sig'))
        catalog = json.loads((folder / 'GhostKnight_male_skill_tree.json').read_text('utf-8-sig'))
        hashes, changed = {}, []
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        try:
            for key, node in effects['skills'].items():
                if key in ('skill/swordman/frenzy.skl', 'skill/swordman/wavemark.skl'):
                    continue # 开启轨道与持久增益分别由下方专项源数据重建，勿先处理旧叠层。
                owners = catalog.get('skills', {}).get(key, {}).get('professions', [])
                if not owners or 0 in owners or node.get('effect_mapping') not in ('naming_correspondence', 'source_als_or_parallel_unverified'):
                    continue
                # 有身体 ALS 就严格依源绑定；无证据的独立层保持并行，禁止以文件名字典序发明时间。
                for body, previous in list(node.get('animations', {}).items()):
                    source = role['anim_clips'].get(body, {}).get('pvf_path', '')
                    if source + '.als' in archive.index:
                        node['animations'][body] = RepairMaleJobEffectsTool.read_tracks(archive, source, hashes=hashes)[1:]
                        continue
                    roots = [track['ani'] for track in previous if not track.get('binding')]
                    trees = {name: RepairMaleJobEffectsTool.read_tracks(archive, name, hashes=hashes) for name in dict.fromkeys(roots)}
                    children = {track['ani'] for tree in trees.values() for track in tree[1:]}
                    node['animations'][body] = [track for name, tree in trees.items() if name not in children for track in tree]
                node['effect_mapping'] = 'source_als_or_parallel_unverified'
                node['evidence'] = '身体ALS按原帧绑定；其余独立根层仅并行工程映射，未证实时序不按文件名推算。'
                changed.append(key)
            RepairMaleJobEffectsTool.sword_array(archive, effects['skills']['skill/swordman/hundredsword.skl'], hashes)
            RepairMaleJobEffectsTool.delayed_slashes(archive, effects, hashes)
            RepairMaleJobEffectsTool.charge_ex(archive, effects['skills']['skill/swordman/chargecrashex.skl'])
            key = 'skill/swordman/swordman_tombstoneswamp.skl'
            effects['skills'][key]['object_tracks'] = RepairMaleJobEffectsTool.tombstone_tracks(archive, hashes)
            effects['skills'][key]['object_evidence'] = '24370 subtype247 状态10→11→12→13；身体flag1创建；源level1总龄5000ms。'
            effects['skills'][key]['animations']['tombstoneswamp_body'] = []
            key = 'skill/swordman/swordman_bloodboom.skl'
            if key in effects['skills']:
                body_source = role['anim_clips']['bloodboom']['pvf_path']
                effects['skills'][key]['animations']['bloodboom'] = (RepairMaleJobEffectsTool.read_tracks(archive, body_source, hashes=hashes)[1:]
                                                                          if body_source + '.als' in archive.index else [])
                floor = []
                for suffix in ('', '2', '3', '4'):
                    floor.extend(RepairMaleJobEffectsTool.read_tracks(archive, 'character/swordman/effect/animation/bloodboom/finish_bloodboom_finish_floorblood' + suffix + '.ani', hashes=hashes))
                for track in floor:
                    track['world'] = True
                effects['skills'][key]['object_tracks'] = floor
            RepairMaleJobEffectsTool.controlled_tracks(archive, effects, hashes)
            RepairMaleJobEffectsTool.repair_audio(effects, role)
            RepairMaleJobEffectsTool.berserker_objects(archive, effects, hashes)
            RepairMaleJobEffectsTool.tombstone_objects(archive, effects, hashes)
            RepairMaleJobEffectsTool.flow_mind(archive, effects['skills'], hashes)
            RepairMaleJobEffectsTool.swordsoul_tp(archive, effects)
            RepairMaleJobEffectsTool.backstep_cutter(archive, effects, hashes)
            RepairMaleJobEffectsTool.meteor_sword(archive, effects)
            repaired_clips = RepairMaleJobEffectsTool.weapon_combo(archive, effects, role)
            # fatalblood.nut 在子状态 0 隐藏武器，离开子状态 1 后恢复。
            for name in ('fatalblood1hit_body', 'fatalblood2hit_body'):
                repaired_clips[name] = dict(role['anim_clips'][name], hide_weapon=True)
            weapon_data = json.loads((folder / 'GhostKnight_male_weapon_attack_boxes.json').read_text('utf-8-sig'))
            from import_ghost_step import build_ghost_step, write_weapon_rows
            ghost_clips, ghost_rows = build_ghost_step(archive, effects, hashes, weapon_data, globals())
            from import_zig import build_zig
            build_zig(archive, effects, hashes, globals())
            from import_asura import build_asura
            build_asura(archive, effects, hashes, globals())
            repaired_clips.update(ghost_clips)
            repaired_clips['ghostsidewind'] = dict(role['anim_clips']['ghostsidewind'], hit_resets={'3': True})
            repaired_clips.update(RepairMaleJobEffectsTool.swordsoul_layer_clips(
                archive, role, weapon_data['weapon_dir'], hashes))
            effects['source_timeline_repair'] = {'client_root': str(client), 'files_sha256': hashes,
                                                'skills': changed, 'unverified_mapping': 'source_als_or_parallel_unverified'}
            # 刻印独立状态数据沿用同一个Archive与预览/写入门禁。
            from import_wavemark import build_wavemark
            wavemark_data = build_wavemark(archive, client)
            wave_node = effects['skills'].get('skill/swordman/wavemark.skl')
            if wave_node is not None:
                wave_node['animations'] = {'basic_throw1': [dict(track, object_space=False) for track in wavemark_data['cast_tracks']]}
                wave_node['effect_mapping'] = 'source_wavemark_cast'
                wave_node['evidence'] = '仅源cast.ani用于起手；逐印add/remove与常驻状态在native_wavemark.json，绕头摆位为工程映射。'
        finally:
            archive.file.close()
        print('REPAIR MALE JOB EFFECTS skills=', len(changed), 'source_files=', len(hashes), 'write=', args.write)
        if args.write:
            role_path = folder / 'GhostKnight_male.json'
            text = role_path.read_text(encoding='utf-8')
            for key, clip in repaired_clips.items():
                text = ImportChrAttributesTool.replace_field(text, ['anim_clips'], key, clip)
            write_weapon_rows(folder, ghost_rows, ImportChrAttributesTool.replace_field)
            if text != role_path.read_text(encoding='utf-8'):
                role_path.write_text(text, encoding='utf-8', newline='\n')
            path.write_text(json.dumps(effects, ensure_ascii=False, indent=1) + '\n', encoding='utf-8', newline='\n')
            target = folder / 'native_wavemark.json'
            output = json.dumps(wavemark_data, ensure_ascii=False, indent=1) + '\n'
            if not target.exists() or target.read_text(encoding='utf-8') != output:
                target.write_text(output, encoding='utf-8', newline='\n')


class ImportMaleBasicPresentationTool:
    """86男鬼基础主动技能表现：ANI/ALS、对象生命周期和audio.xml；不重做战斗判定。"""

    @staticmethod
    def run(argv):
        import copy
        import hashlib
        import posixpath
        import shutil
        import xml.etree.ElementTree as ET
        from collections import defaultdict
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportMaleBasicPresentationTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('仅允许本轮86源')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_male'
        role = json.loads((folder / 'GhostKnight_male.json').read_text(encoding='utf-8-sig'))
        skill_path = folder / 'GhostKnight_male_skills.json'
        skill_text = skill_path.read_text(encoding='utf-8-sig')
        skills = json.loads(skill_text)
        effect_path = folder / 'native_skill_effects.json'
        effects = json.loads(effect_path.read_text(encoding='utf-8-sig'))
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        hashes, absent, sound_ids = {}, set(), set()
        fx = 'character/swordman/effect/animation/'
        obj = 'passiveobject/character/swordman/animation/'
        common = 'common/commoneffect/animation/'

        def raw(n):
            data = archive.read(n)
            hashes[n] = hashlib.sha256(data).hexdigest()
            return data

        def track(n, start=0, layer=10000, stack=()):
            if n in stack:
                raise ValueError('循环ALS: ' + n)
            if n not in archive.index:
                absent.add(n)
                return []
            data = raw(n)
            _, fs = ParseAniTool.parse_ani(data)
            if len(fs) != struct.unpack_from('<H', data)[0]:
                raise ValueError('不完整ANI: ' + n)
            frames = []
            for f in fs:
                img = 'sprite/' + f['path'].lower() if f['path'] not in ('?', '') else ''
                if '%' in img:
                    raise ValueError('特效含未解析模板: ' + n)
                frame = {'img': img, 'index': f['param'], 'delay': max(1, f['delay'] or 1),
                         'pos': [f['x'], f['y']], 'rate': [f['rx'], f['ry']],
                         'rgba': f['rgba'], 'rotation': f['rotation'],
                         'blend': f['graphic_effect'], 'flip': f['flip_type'],
                         'sounds': [f['sound']] if f['sound'] else []}
                # 对象层：保留特效 ANI 自带的 ATTACK BOX（原始六元组），供独立对象建判定。
                if f.get('attack_box'):
                    frame['attack_box'] = f['attack_box']
                frames.append(frame)
                if f['sound']:
                    sound_ids.add(f['sound'])
            result = [{'ani': n, 'start_ms': start, 'layer': layer, 'frames': frames}]
            als = n + '.als'
            if als in archive.index:
                ss = archive.sections(raw(als), 'cp950')
                refs = {v[1].lower(): posixpath.normpath(posixpath.join(posixpath.dirname(n), v[0].lower()))
                        for k, v in ss if k == 'use animation'}
                for tag, v in ss:
                    if tag not in ['add', 'none effect add', 'create draw only object', 'create draw only object follow parent']:
                        continue
                    dx = dy = dz = 0
                    if tag.startswith('create draw only object'):
                        frame, ref, dx, dy, dz = v[:5]
                        z = 10000
                    else:
                        frame, z, ref = v[:3]
                    if not 0 <= frame < len(fs):
                        raise ValueError('ALS帧越界: ' + als)
                    delay = sum(max(1, f['delay'] or 1) for f in fs[:frame])
                    for child in track(refs[ref.lower()], start + delay, z, stack + (n,)):
                        previous = child.get('offset', [0, 0])
                        child['offset'] = [previous[0] + dx, previous[1] + dy - dz]
                        child['binding'] = {'file': als, 'tag': tag, 'frame': frame}
                        result.append(child)
            return result

        def pair(*names):
            return [v for name in names for v in track(name)]

        def sound(ident, frame=0):
            sound_ids.add(ident)
            return {'id': ident, 'frame': frame}

        def dungeon(n):
            sections = archive.sections(raw(n), 'cp950')
            out, mode = {}, ''
            for tag, values in sections:
                if tag in ['pvp', 'death tower', 'warroom']:
                    mode = tag
                elif tag == 'dungeon':
                    mode = 'dungeon'
                elif tag.startswith('/') and tag[1:] == mode:
                    mode = ''
                elif mode in ['', 'dungeon'] and not tag.startswith('/'):
                    out[tag] = values
            values = out.get('level info', [])
            width = int(values[0]) if values else 0
            return {'static_data': out.get('static data', []),
                    'level_one': values[1:1+width], 'level_width': width,
                    'casting_ms': int(out.get('casting time', [0])[0])}

        entries = {}
        def register(slug, animations, handler='normal', **metadata):
            key = 'skill/swordman/' + slug + '.skl'
            names = ['basic_' + n for n in animations]
            for name in names:
                if name not in role['anim_clips']:
                    raise ValueError('请先导入基础身体: ' + name)
            node = {'animations': {name: [] for name in names},
                    'basic_runtime': {'handler': handler, 'presentation_only': True,
                                      'source': dungeon(key), **metadata}}
            entry = copy.deepcopy(skills[key])
            entry['animation'] = names
            entry['effect'] = {'native_timeline': 'res://main/player/GhostKnight_male/native_skill_effects.json'}
            entry['native_basic_presentation'] = True
            entry['speed_type'] = 'cast speed' if handler in ['buff', 'khazan'] else 'attack speed'
            # 旧猜测声音/手拼效果不再和原生时间轴叠播；等级、MP/CD政策保持现状。
            for field in ['sound', 'cast_sound', 'cast_voice', 'segment_sounds', 'charge', 'chain_auto_final']:
                entry.pop(field, None)
            entries[key] = entry
            effects['skills'][key] = node
            effects.setdefault('audit', {})[key] = {'name': entry['name'], 'animations': names,
                'note': '86基础主动表现：原始身体/ANI/ALS/对象素材及声音；判定、伤害和被动数值不属于本次完成声明。'}
            return node

        try:
            hard = register('hardattack', ['hardattack'])
            hard['animations']['basic_hardattack'] = pair(fx+'hardattack1.ani', fx+'hardattack2.ani')
            hard['basic_runtime']['frame_audio'] = {'basic_hardattack': [sound('R_SM_GUE')]}
            hard['basic_runtime']['weapon_swing'] = {'basic_hardattack': 0}
            entries['skill/swordman/hardattack.skl']['command_seq'] = {'dirs':['U'],'key':'Z'}
            hard['basic_runtime']['evidence'] = '86 CSlayer STATE20 enter cc6352: 普通分支0；不叠蓄力后鬼斩轨道。'
            tri = register('tripleslash', ['tripleslash1', 'tripleslash2', 'tripleslash3'], 'chain', max_steps=3)
            tri['basic_runtime']['chain_frames'] = [3, 3]
            tri['basic_runtime']['horizontal_motion'] = {'velocity_index': 0, 'acceleration_index': 1}
            tri['basic_runtime']['direction_control'] = True  # 用户授权：释放中左右切换，保原段速度/距离。
            tri['basic_runtime']['frame_audio'] = {}
            entries['skill/swordman/tripleslash.skl']['command_seq'] = {'dirs':['R'],'key':'Z'}
            for i in [1, 2, 3]:
                name = 'basic_tripleslash'+str(i)
                tri['animations'][name] = pair(fx+'tripleslash/move1.ani', fx+'tripleslash/move2.ani', fx+f'tripleslash/slash{i}.ani')
                tri['basic_runtime']['frame_audio'][name] = [sound('SM_TRIPLE'+str(i)), sound('R_TSLASH')]
            tri['basic_runtime']['evidence'] = '86 STATE22：cb9eef/cb9ef6按16eb9d8=[3,3,3,3]允许接段；cc7bdd..cc7c0e取static[0]=600/static[1]=-1000送入X运动828330。cc7cba/cc7d4c/cc7d9f人物声及cc7e17 R_TSLASH。'
            moon = register('moonlightslash', ['moonlightslash1', 'moonlightslash2'], 'chain', max_steps=2)
            moon['basic_runtime']['chain_frames'] = [3]
            for i in [1, 2]:
                name = 'basic_moonlightslash'+str(i)
                moon['animations'][name] = track(fx+f'moonlightslash{i}.ani')
            moon['basic_runtime']['frame_audio'] = {'basic_moonlightslash1': [sound('MOON_ATK_01'), sound('SM_MOON_ATK')],
                                                    'basic_moonlightslash2': [sound('MOON_ATK_02')]}
            moon['basic_runtime']['evidence'] = '86 STATE42 cd09c8..cd0d7b；cbf8d9..cbf92c在身体frame>=3可接第二段，非等300ms收势结束；基础两段，不追加鬼泣满月斩。'
            dash = register('dashattackmultihit', ['dashattack', 'dashattackmultihit'], 'dash_chain', max_steps=2)
            dash['animations']['basic_dashattackmultihit'] = pair(fx+'dashattackmultihit1.ani', fx+'dashattackmultihit2.ani')
            dash['basic_runtime']['weapon_swing'] = {'basic_dashattack': 0, 'basic_dashattackmultihit': 0}
            dash['basic_runtime']['frame_audio'] = {'basic_dashattackmultihit': [sound('SM_THRUST')]}
            air = register('jumpattackmulti', ['jumpattack', 'jumpattackmultislash1', 'jumpattackmultislash2'], 'air_chain', max_steps=3)
            air['weapons'] = {}
            for weapon in ['ssword', 'club', 'hsword', 'katana', 'beamsword']:
                mapping = {'basic_jumpattack': track(fx+'jumpattackmulti/jumpchainattacknormal_upper_effect.ani')}
                for i in [1, 2]:
                    suffix = 'katana_' if weapon == 'katana' else ''
                    tail = '' if weapon == 'katana' else '_effect'
                    mapping[f'basic_jumpattackmultislash{i}'] = pair(*[fx+f'jumpattackmulti/jumpchainattackslash{i}_{suffix}{side}{tail}.ani' for side in ['under','upper']])
                air['weapons'][weapon] = {'animations': mapping}
            air['basic_runtime']['weapon_swing'] = {n: 0 for n in air['animations']}
            air['basic_runtime']['frame_audio'] = {n: [sound('R_SM_JUMP_ATK')] for n in air['animations']}
            silver = register('ashenfork', ['jumpattack'], 'falling')
            silver['animations']['basic_jumpattack'] = track(fx+'jumpattackhold.ani')
            silver['basic_runtime']['frame_audio'] = {'basic_jumpattack': [sound('R_SM_JUMP_ATK')]}
            silver['basic_runtime']['falling_horizontal_ratio'] = 1.0
            silver['basic_runtime']['motion_note'] = '按用户纠正加入朝向斜落：每下降1px推进1px，沿现有碰撞移动。1:1斜率为工程映射，非原程序绝对斜落速度取证；普通跳跃不改。'
            silver['contact_animations'] = {'landing': pair(obj+'ashenforksub.ani', obj+'ashenforksubdust.ani', obj+'ashenforksubflash.ani')}
            raw('passiveobject/character/swordman/ashenforksub.obj')
            hop = register('hopsmash', ['hopsmashready','hopsmash'], 'hop')
            hop['animations']['basic_hopsmash'] = pair(fx+'hopsmash/sword.ani', fx+'hopsmash/smash.ani')
            hop['contact_animations'] = {'landing': pair(obj+'hopsmashsubfront1.ani', obj+'hopsmashsubfront2.ani')}
            hop['basic_runtime']['frame_audio'] = {'basic_hopsmash': [sound('SM_BOONGSAN', 2)]}
            hop['basic_runtime']['weapon_swing'] = {'basic_hopsmash': 2}
            hop['basic_runtime']['impact_professions'] = [3]  # 用户确认：狂战后才有地波。
            raw('passiveobject/character/swordman/hopsmashsub.obj')
            vane = register('vaneslash', ['vaneslashtry','vaneslash'], 'grab')
            vane['animations']['basic_vaneslashtry'] = pair(fx+'vaneslash/upper.ani', fx+'vaneslash/dust.ani')
            vane['animations']['basic_vaneslash'] = track(fx+'vaneslash/smash.ani')
            vane['basic_runtime']['presentation_followup'] = False
            vane['basic_runtime']['evidence'] = '2026-10-25恢复真实接触门禁：Try未接触则结束，仅真实HurtBox触发后段；对象出生坐标由data/skill/swordman.sd与cb3ae5..cb3b3e校验。非完整3D抓取AI。'
            vane['basic_runtime']['frame_audio'] = {'basic_vaneslashtry': [sound('UPPER_SLASH_02')],
                                                  'basic_vaneslash': [sound('SM_YEOLPA_UP'), sound('SM_YEOLPA_DOWN', 4)]}
            vane['objects'] = {'vane': track(obj+'vaneslash.ani'), 'vane_normal': track(obj+'vaneslashnormal.ani')}
            raw('passiveobject/character/swordman/vaneslash.obj')
            wave = register('normalwave', ['wave'], 'wave')
            entries['skill/swordman/normalwave.skl']['speed_type'] = 'cast speed'
            wave['basic_runtime']['frame_audio'] = {'basic_wave': [sound('HADOUKEN')]}
            wave['basic_runtime'].update(spawn_frame=3, casting_prepare_frames=[1,2,3])
            wave['basic_runtime']['evidence'] = '86 STATE24 cc8a94..cc8afa：casting先减身体1..3帧DELAY再按cast缩放；cc8b7c设生成帧3。用户确认保留原蓝白波动的形态，仅基础改同系列hadouken_hadou黄色原图；不使用旧NormalWave1/2或额外起手层。'
            wave['objects'] = {'wave': track('passiveobject/unclebang_shared_passive_object/swordman/animation/normalwave/normalwave.ani'),
                               'wave_by_profession': {'4': track(obj+'normalwavefire_light/light_normalwavefire.ani')}}
            raw('passiveobject/character/swordman/normalwave.obj')
            kazan = register('khazan', ['throw1','throw2'], 'khazan')
            kazan['basic_runtime']['frame_audio'] = {'basic_throw2': [sound('SM_GHOST_KAZHAN')]}
            kazan['basic_runtime']['spawn_audio'] = [sound('GHOST_KAJAN')]
            kazan['basic_runtime']['spawn_offset'] = [122, 0]
            kazan['basic_runtime']['ghost_alpha'] = 180
            kazan['basic_runtime']['evidence'] = '86 cd5f64..cd6040：人物SM_GHOST_KAZHAN，对象20011前方X=122；CNGhost a67b71..a67bde播GHOST_KAJAN，a66680..a66732仅对前两条鬼神动画按出现/退场阶段整数插值0..180透明度；a67d9d..a67f02切出现/停留/消失，时长取对应ANI。'
            kazan['basic_runtime']['body_evidence'] = '用户纠正卡赞应伸手而非举手；86 CHR throw motion 1-1/1-2对应Throw1/Throw2，使用整对原始伸手动作；Summon1/2保留供其他增益技能，不全局替换。'
            kazan['objects'] = {'appear': pair(obj+'khazan1.ani',obj+'khazan2.ani',obj+'khazanareaappear1.ani',obj+'khazanareaappear2.ani'),
                                'stay': track(obj+'khazanareastay.ani', layer=-1),
                                'disappear': track(obj+'khazanareadisappear.ani', layer=-1)}
            raw('passiveobject/character/swordman/khazan.obj')
            upper = effects['skills']['skill/swordman/upperslash.skl']
            upper.pop('cancel_normal_attack', None)
            upper.pop('cancel_evidence', None)
            upper['frame_audio'] = {'Up_Attack': [sound('UPPER_SLASH_01')]}
            upper['audio_evidence'] = '86 cd40a6..cd411f：上挑开始身体与UPPER_SLASH_01；原ANI的SM_UPPER_SLASH另保留，不能只播人物声。'
            cross = effects['skills']['skill/swordman/gorecross.skl']
            cross['frame_audio'] = {'gorecross': [sound('GORECROSS_ATK3', 2), sound('GORECROSS_ATK3', 8)]}
            cross.pop('weapon_frame_audio', None)
            cross['audio_evidence'] = '用户试听明确三刀均应使用第三刀音色：第2/8帧同播GORECROSS_ATK3，第14帧保留源ANI同ID，不重复添加第三刀。不再沿用上一轮程序武器A组/SWD_BAL_END配音；此处为用户确认的表现配置。'
            for slug in ['jumppowerup', 'magicalattackup', 'superarmoroncast']:
                buff = register(slug, ['summon1','summon2'], 'buff')
                buff['animations']['basic_summon1'] = pair(common+'buffchargeglow.ani', common+'buffchargeparticle.ani')
                buff['animations']['basic_summon2'] = pair(common+'buffstartglow.ani', common+'buffstartparticle.ani')
                if slug != 'superarmoroncast':
                    ident = 'SM_LEAP_BUFF' if slug == 'jumppowerup' else 'SM_ANCIENT_MEMORY'
                    buff['basic_runtime']['frame_audio'] = {'basic_summon2': [sound(ident)]}
            quick = register('quickstanding', ['sit'], 'crouch')
            quick['animations']['basic_sit'] = track(common+'quickstandingeffect.ani')
            guard = register('guard', ['guard'], 'guard')
            guard['basic_runtime']['frame_audio'] = {'basic_guard': [sound('SWD_GUARD'),sound('SM_GUARD')]}
            guard['contact_animations'] = {'guard': pair(fx+'guard/dust.ani', fx+'guard/spark.ani')}
            cancel_groups = [values for tag, values in archive.sections(raw('clientonly/cancelskilllist.co'), 'cp950')
                             if tag == 'character job' and values and values[0] == '[swordman]']
            if len(cancel_groups) != 5 or any(not {46,169,1,5,8,58}.issubset(set(row[2:])) for row in cancel_groups):
                raise ValueError('男鬼原生取消名单改变，不能继续沿用用户确认的六项映射')
            # 光效逐帧PLAY SOUND同样导出，不能只保留技能级猜测声音。
            for entry in entries.values():
                for name in entry['animation']:
                    sound_ids.update(s for ids in role['anim_clips'][name].get('sounds', {}).values() for s in ids)
            effects['missing_source_animations'] = sorted(set(effects.get('missing_source_animations', [])) | absent)
        finally:
            archive.file.close()

        def visit(node):
            if isinstance(node, dict):
                if 'ani' in node and 'frames' in node:
                    yield node
                else:
                    for v in node.values():
                        yield from visit(v)
            elif isinstance(node, list):
                for v in node:
                    yield from visit(v)

        wanted = {f['img'] for k in entries for t in visit(effects['skills'][k]) for f in t['frames'] if f['img']}
        key_bytes = bytearray(256)
        head = b'puchikon@neople dungeon and fighter '
        key_bytes[:len(head)] = head
        for i in range(len(head), 255):
            key_bytes[i] = b'DNF'[i % 3]
        index = defaultdict(list)
        for pack in (client / 'ImagePacks2').iterdir():
            if pack.suffix.lower() != '.npk':
                continue
            with pack.open('rb') as file:
                if file.read(16) != b'NeoplePack_Bill\0':
                    continue
                count = struct.unpack('<I', file.read(4))[0]
                table = file.read(count * 264)
                for i in range(count):
                    name = bytes(a ^ b for a, b in zip(table[i*264+8:(i+1)*264],key_bytes)).split(b'\0')[0].decode('utf8',errors='surrogateescape').lower()
                    if name in wanted:
                        offset, size = struct.unpack_from('<II', table, i*264)
                        index[name].append((pack,offset,size))
        selected, missing, choices = set(), [], []
        for img in sorted(wanted):
            matches = index[img]
            canonical = 'sprite_'+posixpath.dirname(img).removeprefix('sprite/').replace('/','_')+'.npk'
            exact = [x for x in matches if x[0].name.lower() == canonical]
            if exact:
                chosen = exact[0]
            elif matches:
                variants = {}
                for pack, offset, size in matches:
                    with pack.open('rb') as file:
                        file.seek(offset)
                        variants[pack] = hashlib.sha256(file.read(size)).hexdigest()
                if len(set(variants.values())) != 1:
                    raise ValueError('同名IMG有冲突，须显式核对: '+img+' '+str(variants))
                chosen = min(matches,key=lambda x:x[0].stat().st_size)
            else:
                missing.append(img)
                continue
            selected.add(chosen[0])
            with chosen[0].open('rb') as file:
                file.seek(chosen[1])
                image_hash = hashlib.sha256(file.read(chosen[2])).hexdigest()
            choices.append({'img':img,'source_npk':str(chosen[0]),'offset':chosen[1],'length':chosen[2],
                            'img_sha256':image_hash})
        xml = ET.parse(client / 'audio.xml').getroot()
        by_id = {e.get('ID'):e for e in xml.iter() if e.get('ID')}
        sound_packages = set()
        def audio(ident, weight=1.0, seen=()):
            if ident in seen:
                raise ValueError('循环音效ID: '+ident)
            e = by_id[ident]
            if e.tag == 'RANDOM':
                result = []
                for item in e:
                    w = weight*float(item.get('PROB',1))
                    result.extend(audio(item.get('TAG'),w,seen+(ident,)) if item.get('TAG') else [{'silent':True,'file':'','channel':'voice','weight':w}])
                return result
            file = e.get('FILE').replace('\\','/').lower()
            event = {'file':posixpath.basename(file),'channel':'sfx' if '/effect/' in file or '/weapon/' in file else 'voice','weight':weight}
            if not file.startswith('sounds/char/'):
                pack_name = posixpath.dirname(file).replace('/','_') + '.npk'
                pack = client/'SoundPacks'/pack_name
                if not pack.is_file():
                    raise ValueError('audio.xml通用音效明确子包缺失: '+str(pack))
                event['npk'] = pack_name
                sound_packages.add(pack)
            return [event]
        audio_path = Path(PROJ_ROOT) / 'config/dnf_audio_map.json'
        audio_text = audio_path.read_text(encoding='utf-8-sig')
        for ident in sorted(sound_ids):
            audio_text = ImportChrAttributesTool.replace_field(audio_text,['events'],ident,audio(ident))
        asset_path = Path(PROJ_ROOT) / 'config/skill_asset_source.json'
        asset_text = asset_path.read_text(encoding='utf-8-sig')
        asset_config = json.loads(asset_text)
        names = asset_config.get('img_packs',{}).get('GhostKnight_male',[])
        for pack in sorted(selected):
            if pack.name not in names:
                names.append(pack.name)
        asset_text = ImportChrAttributesTool.replace_field(asset_text,['img_packs'],'GhostKnight_male',names)
        for k, entry in entries.items():
            skill_text = ImportChrAttributesTool.replace_field(skill_text,[],k,entry)
        normal_cancels = ['skill/swordman/'+slug+'.skl' for slug in
                          ['upperslash','backstep','guard','hardattack','tripleslash','vaneslash']]
        for key in normal_cancels:
            skill_text = ImportChrAttributesTool.replace_field(skill_text,[key],'cancel_normal_attack',True)
            skill_text = ImportChrAttributesTool.replace_field(skill_text,[key],'cancel_evidence',
                '用户86原机确认该技能默认可中断地面普攻，不依赖体术逆改；精确原机帧/命中窗口尚未核定。指令与快捷栏共用目标技能权限。')
        packages = [{'source':str(pack), 'project':'res://main/player/GhostKnight_male/npk/'+pack.name,
                     'sha256':hashlib.sha256(pack.read_bytes()).hexdigest(), 'bytes':pack.stat().st_size}
                    for pack in sorted(selected)]
        manifest = {'client_root':str(client),'scope':'基础主动技能表现；用户明确先不做判定盒；不宣称被动/伤害/抓取机制完整还原',
                    'files_sha256':hashes,'audio_xml_sha256':hashlib.sha256((client/'audio.xml').read_bytes()).hexdigest(),
                    'audio_ids':sorted(sound_ids),'missing_source_animations':sorted(absent),'missing_source_imgs':missing,
                    'images':choices,'packages':packages,'skills':list(entries),'normal_attack_cancels':normal_cancels,
                    'audio_packages':[{'source':str(pack),'project':'res://main/player/GhostKnight_male/npk/'+pack.name,
                                       'sha256':hashlib.sha256(pack.read_bytes()).hexdigest(),'bytes':pack.stat().st_size}
                                      for pack in sorted(sound_packages)]}
        if args.write:
            for pack in selected | sound_packages:
                target = folder/'npk'/pack.name
                if target.exists() and hashlib.sha256(target.read_bytes()).digest()!=hashlib.sha256(pack.read_bytes()).digest():
                    raise ValueError('项目包与86源不同，不自动覆盖: '+str(target))
                if not target.exists():
                    shutil.copy2(pack,target)
            for path, value in [(skill_path,skill_text),(effect_path,json.dumps(effects,ensure_ascii=False,indent=1)+'\n'),
                                (audio_path,audio_text),(asset_path,asset_text),
                                (folder/'npk/86幻境男鬼基础技能表现来源.manifest.json',json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')]:
                data = value.encode('utf8')
                if path.exists() and path.read_bytes().startswith(b'\xef\xbb\xbf'):
                    data = b'\xef\xbb\xbf'+data
                if not path.exists() or path.read_bytes()!=data:
                    path.write_bytes(data)
        print('BASIC PRESENTATION skills=',len(entries),'tracks=',sum(1 for k in entries for t in visit(effects['skills'][k])),
              'audio=',len(sound_ids),'packages=',len(selected),'missing=',missing,'write=',args.write)


class ImportMaleSkillTreeTool:
    """86男鬼原生SP/TP树：去剑影、保留基础及四转职，职业由显式树成员确定。"""
    COMMON = ['basicattackup', 'backstep', 'cancelbackstep', 'quickstanding',
              'jumppowerup', 'magicalattackup', 'superarmoroncast', 'throwmastery',
              'cancelthrowitem', 'physicalcriticalhitup', 'magicalcriticalhitup',
              'physicalbackattackcritical', 'magicalbackattackcritical']
    SHADOW_ALIASES = ['armormasteryleather', 'moonspiritslashex', 'spiritcrossslashex',
                      'oneslashvsex', 'ghostpierceex', 'spinningslashvsex', 'speedslashvsex',
                      'spiritmoveex', 'ghostdecollationex', 'whiteghostslashex']
    ROLE = 'GhostKnight_male'
    STEM = 'swordman'
    PROFESSIONS = ['鬼剑士', '剑魂', '鬼泣', '狂战士', '阿修罗']
    GROUPS = ['none', 'weaponmaster', 'soulbringer', 'berserker', 'asura']
    EXCLUDED_DIR = '/swordghost/'

    @classmethod
    def run(cls, argv):
        import hashlib
        from pathlib import Path
        ap = argparse.ArgumentParser(description=cls.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('只允许本轮86幻境源')
        folder = Path(PROJ_ROOT) / 'main/player' / cls.ROLE
        source_skills = json.loads((folder / (cls.ROLE + '_skills.json')).read_text(encoding='utf-8-sig'))
        aliases = {'skill/' + cls.STEM + '/' + name + '.skl' for name in cls.SHADOW_ALIASES}
        excluded = sorted(key for key in source_skills if (cls.EXCLUDED_DIR and cls.EXCLUDED_DIR in key) or key in aliases)
        result = {'schema_version': 1, 'professions': cls.PROFESSIONS,
                  'source': {'client_root': str(client), 'pvf_sha256': hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest()},
                  **({'excluded_swordghost': excluded} if cls.EXCLUDED_DIR else {}),
                  'common': [], 'pages': {}, 'skills': {}}
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        try:
            for page in ['sp', 'tp']:
                path, sha, layouts, numbers = ImportSkillCatalogTool.tree_layout(archive, cls.STEM, page)
                reverse = {number: key for key, number in numbers.items()}
                expected_groups = cls.GROUPS
                actual_groups = [v[1] for k, v in archive.sections(archive.read(path), 'cp950') if k == 'character job']
                if actual_groups != expected_groups:
                    raise ValueError('原生职业组改变，不能依次猜映射: ' + str(actual_groups))
                groups = {}
                for job, native_name in enumerate(expected_groups):
                    nodes = []
                    for number, jobs in layouts.items():
                        if str(job) not in jobs:
                            continue
                        key = reverse[number]
                        if key in excluded:
                            continue
                        if key not in source_skills:
                            raise ValueError('未导入的原生技能: ' + key)
                        record = dict(jobs[str(job)], skill_key=key)
                        nodes.append(record)
                        info = result['skills'].setdefault(key, {'professions': [], 'awakening_stages': []})
                        if job not in info['professions']:
                            info['professions'].append(job)
                        sections = dict(archive.sections(archive.read(key), 'cp950'))
                        info['awakening_stages'] = sections.get('skill fitness second growtype', [])
                    present = {n['index'] for n in nodes}
                    for node in nodes:
                        node['next'] = [n for n in node['next'] if n in present]
                    groups[str(job)] = {'native_job': native_name, 'nodes': nodes}
                result['pages'][page] = {'source_path': path, 'sha256': sha, 'jobs': groups}
                if page == 'sp':
                    for name in cls.COMMON:
                        key = 'skill/' + cls.STEM + '/' + name + '.skl'
                        if key not in numbers:
                            continue  # 旧SKL文件可能留在PVF但已不在原生技能列表，不伪造技能索引。
                        result['common'].append({'skill_key': key, 'index': numbers[key]})
                        result['skills'][key] = {'professions': list(range(len(cls.PROFESSIONS))), 'awakening_stages': []}
        finally:
            archive.file.close()
        assert not set(result['skills']).intersection(excluded)
        text = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
        destination = folder / (cls.ROLE + '_skill_tree.json')
        if args.write and (not destination.exists() or destination.read_bytes() != text.encode('utf-8')):
            destination.write_bytes(text.encode('utf-8'))
        for page, info in result['pages'].items():
            print(page, [(job, len(data['nodes'])) for job, data in info['jobs'].items()])
        print(cls.ROLE, 'NATIVE TREE DONE excluded=', len(excluded), 'common=', len(result['common']), 'write=', args.write)


class ImportGunnerSkillTreeTool(ImportMaleSkillTreeTool):
    """86女枪完整通用栏与原生SP/TP树，不将主动/被动分到两棵树。"""
    ROLE = 'Gunner_female'
    STEM = 'atgunner'
    PROFESSIONS = ['神枪手', '漫游枪手', '枪炮师', '机械师', '弹药专家']
    GROUPS = ['none', 'ranger', 'launcher', 'mechanic', 'spitfire']
    SHADOW_ALIASES = []
    EXCLUDED_DIR = ''


class ImportFemaleSkillTreeTool:
    """86女鬼SP/TP树：原none组显式映射刃影5，基础只保留已交叉核对的公共技能。"""
    GROUPS = ['none', 'elementalmaster', 'summoner', 'battlemage', 'witch']
    PROFESSIONS = ['鬼剑士', '驭剑士', '流浪武士', '契魔者', '暗殿骑士', '刃影']

    @staticmethod
    def run(argv):
        import copy
        import hashlib
        from pathlib import Path
        ap = argparse.ArgumentParser(description=ImportFemaleSkillTreeTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('只允许本轮86幻境源')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_female'
        skills = json.loads((folder / 'GhostKnight_female_skills.json').read_text(encoding='utf-8-sig'))
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        result = {'schema_version': 1, 'professions': ImportFemaleSkillTreeTool.PROFESSIONS,
                  'source': {'client_root': str(client), 'pvf_sha256': hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest()},
                  'native_group_to_profession': {'0': 5, '1': 1, '2': 2, '3': 3, '4': 4},
                  'common': [], 'pages': {}, 'skills': {}}
        try:
            chr_path = 'character/swordman/atswordman.chr'
            result['source']['chr_path'] = chr_path
            result['source']['chr_sha256'] = hashlib.sha256(archive.read(chr_path)).hexdigest()
            base_stems = set()
            for page in ['sp', 'tp']:
                path, sha, layouts, numbers = ImportSkillCatalogTool.tree_layout(archive, 'atswordman', page)
                reverse = {v: k for k, v in numbers.items()}
                groups = [v[1] for k, v in archive.sections(archive.read(path), 'cp950') if k == 'character job']
                if groups != ImportFemaleSkillTreeTool.GROUPS:
                    raise ValueError('女鬼原生职业组改变，不能猜映射: ' + str(groups))
                if page == 'sp':
                    # 该改版把none整树改成刃影；基础取原四职业共同节点，再验SKL明确适用全部六槽。
                    base_indices = {i for i, jobs in layouts.items() if all(str(j) in jobs for j in range(5))}
                    for index in base_indices:
                        fields = dict(archive.sections(archive.read(reverse[index]), 'cp950'))
                        if fields.get('skill fitness growtype') != list(range(6)):
                            raise ValueError('基础公共技能语义改变: ' + reverse[index])
                    base_stems = {Path(reverse[i]).stem for i in base_indices}
                    result['base_projection'] = {'rule': 'five_source_groups_intersection_and_skl_all_six',
                                                 'sp_indices': sorted(base_indices)}
                else:
                    base_indices = {i for i, jobs in layouts.items() if '0' in jobs and
                                    (Path(reverse[i]).stem.removesuffix('ex') in base_stems or
                                     Path(reverse[i]).stem == 'basicattackupex')}
                    result['base_projection']['tp_indices'] = sorted(base_indices)
                display = {}
                for job in range(6):
                    source_group = '0' if job in (0, 5) else str(job)
                    nodes = []
                    for index, jobs in layouts.items():
                        if source_group not in jobs or (job == 0 and index not in base_indices):
                            continue
                        key = reverse[index]
                        if key not in skills:
                            raise ValueError('未导入的女鬼原生技能: ' + key)
                        record = copy.deepcopy(jobs[source_group])
                        record['skill_key'] = key
                        nodes.append(record)
                        fields = dict(archive.sections(archive.read(key), 'cp950'))
                        info = result['skills'].setdefault(key, {'professions': [], 'awakening_stages': [],
                                                                'source_sha256': hashlib.sha256(archive.read(key)).hexdigest()})
                        if job not in info['professions']:
                            info['professions'].append(job)
                        info['awakening_stages'] = fields.get('skill fitness second growtype', [])
                    present = {n['index'] for n in nodes}
                    for node in nodes:
                        node['next'] = [i for i in node['next'] if i in present]
                    display[str(job)] = {'native_job': groups[int(source_group)], 'source_group': int(source_group),
                                         'base_projection': job == 0, 'nodes': nodes}
                result['pages'][page] = {'source_path': path, 'sha256': sha, 'jobs': display}
                if page == 'sp':
                    for stem in ImportMaleSkillTreeTool.COMMON:
                        key = 'skill/atswordman/' + stem + '.skl'
                        if key not in numbers:
                            continue
                        result['common'].append({'skill_key': key, 'index': numbers[key]})
                        result['skills'][key] = {'professions': list(range(6)), 'awakening_stages': [],
                                                'source_sha256': hashlib.sha256(archive.read(key)).hexdigest()}
        finally:
            archive.file.close()
        text = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
        path = folder / 'GhostKnight_female_skill_tree.json'
        if args.write and (not path.exists() or path.read_bytes() != text.encode('utf-8')):
            path.write_bytes(text.encode('utf-8'))
        for page, info in result['pages'].items():
            print(page, [(job, len(data['nodes'])) for job, data in info['jobs'].items()])
        print('FEMALE NATIVE TREE DONE common=', len(result['common']), 'write=', args.write)


class ImportNpcInteractionsTool:
    """86 NPC台词/头像/场景与点击语音，按真实npc.lst映射；不启用交易/任务系统。"""
    @staticmethod
    def run(argv):
        from pathlib import Path
        import hashlib
        import shutil
        import xml.etree.ElementTree as ET
        import ctypes
        # 原NPC文件使用台湾繁体；保留原文，另存简体显示文本，不伪称另有简体PVF。
        mapper = ctypes.WinDLL('kernel32', use_last_error=True).LCMapStringEx
        mapper.argtypes = [ctypes.c_wchar_p, ctypes.c_uint, ctypes.c_wchar_p, ctypes.c_int,
                           ctypes.c_wchar_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ssize_t]
        mapper.restype = ctypes.c_int
        def simplified(text):
            if not text:
                return text
            size = mapper('zh-CN', 0x02000000, text, -1, None, 0, None, None, 0)
            if not size:
                raise ctypes.WinError(ctypes.get_last_error())
            buffer = ctypes.create_unicode_buffer(size)
            if not mapper('zh-CN', 0x02000000, text, -1, buffer, size, None, None, 0):
                raise ctypes.WinError(ctypes.get_last_error())
            return buffer.value
        client = CLIENT_ROOT
        project = Path(PROJ_ROOT)
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        try:
            portrait_path = 'etc/dialogwindowimageindex.etc'
            portrait_raw = archive.read(portrait_path)
            portrait_sections = archive.sections(portrait_raw, 'cp950')
            portrait_values = next(v for k,v in portrait_sections if k=='npc image index pair')
            portrait_indices = dict(zip(portrait_values[1::2], portrait_values[2::2]))
            raw = archive.read('npc/npc.lst')
            listing = {}
            index = None
            for offset in range(2, len(raw)-4, 5):
                kind = raw[offset]
                value = struct.unpack_from('<I', raw, offset+1)[0]
                if kind == 2:
                    index = value
                elif kind == 7 and index is not None:
                    start, end = struct.unpack_from('<II', archive.strings, 4+4*value)
                    listing[index] = 'npc/' + archive.strings[4+start:4+end].decode('cp950').replace('\\','/').lower()
            ids = set()
            for scene in (project/'main/scene').rglob('*.tscn'):
                ids.update(int(float(x)) for x in re.findall(r'metadata/npc_id\s*=\s*"?([\d.]+)', scene.read_text(encoding='utf-8-sig')))
            xml = ET.parse(client/'audio.xml').getroot()
            by_id = {e.get('ID'): e for e in xml.iter() if e.get('ID')}
            events, timing, missing_audio, packs = {}, {}, set(), set()
            def resolve(ident, trail=()):
                if not ident:
                    return [{'silent':True,'weight':1.0}]
                if ident in trail or ident not in by_id:
                    missing_audio.add(ident)
                    return []
                e = by_id[ident]
                if e.tag == 'RANDOM':
                    result = []
                    total = sum(float(i.get('PROB',1)) for i in e)
                    for item in e:
                        nested = resolve(item.get('TAG'), trail+(ident,)) if item.get('TAG') else [{'silent':True,'weight':1.0}]
                        for event in nested:
                            event = dict(event)
                            event['weight'] *= float(item.get('PROB',1))/max(total,1.0)
                            result.append(event)
                    return result
                file = (e.get('FILE') or '').replace('\\','/').lower()
                if not file.startswith('sounds/'):
                    missing_audio.add(ident)
                    return []
                pack = file.rsplit('/',1)[0].replace('/','_')+'.npk'
                if not (client/'SoundPacks'/pack).is_file():
                    missing_audio.add(ident)
                    return []
                packs.add(client/'SoundPacks'/pack)
                return [{'file':file.rsplit('/',1)[1],'npk':pack,'weight':1.0}]
            npcs, missing_npcs = {}, []
            for index in sorted(ids):
                path = listing.get(index)
                if not path or path not in archive.index:
                    missing_npcs.append(index)
                    continue
                data = archive.read(path)
                sections = archive.sections(data,'cp950')
                first = {k:v for k,v in sections if not k.startswith('/')}
                popup = first.get('popup wav',[])
                field = first.get('field wav',[])
                roles = [v for k,v in sections if k=='role']
                dialogs = []
                for key, values in sections:
                    if key=='dialog' and len(values)>=7 and values[0] in (1,2) and values[4:6]==[0,0]:
                        texts = [v for v in values[6:] if isinstance(v,str)]
                        if texts:
                            dialogs.append({'conditions':values[:6],'text':texts[0], 'display_text':simplified(texts[0])})
                entry = {'pvf_path':path,'sha256':hashlib.sha256(data).hexdigest(),
                         'name':(first.get('field name') or first.get('name') or [''])[0],
                         'portrait':first.get('big face',first.get('popup face',[])),
                         'popup_portrait':first.get('popup face',[]),'roles':roles,'dialogs':dialogs,
                         'field_voice':field,'click_voice':popup[:1],'close_voice':popup[1:2],
                         'quest_speech':first.get('quest speech',[])}
                entry['display_name'] = simplified(entry['name']) if entry['name'] else ''
                entry['quest_speech_display'] = [simplified(v) if isinstance(v,str) and v else v for v in entry['quest_speech']]
                # -2/1000等源占位值保留，由实际IMG帧数验证，不用头像替代立绘。
                entry['illustration'] = {'img':'sprite/'+portrait_values[0].lower(),
                                         'frame':portrait_indices.get(index, -2), 'npk':'sprite_interface.NPK'}
                if entry['illustration']['frame'] < 0:
                    entry['illustration']['missing_source'] = True
                npcs[str(index)] = entry
                for ident in field+popup:
                    if ident not in events:
                        events[ident] = resolve(ident)
                        timing[ident] = {k:v for k,v in by_id.get(ident, ET.Element('missing')).attrib.items() if k!='ID'}
            asset_root = project/'assets/dnf/npc/npk'
            asset_root.mkdir(parents=True,exist_ok=True)
            packs.update(client/'ImagePacks2'/name for name in ['sprite_interface2.NPK','sprite_map_npc.NPK','sprite_interface.NPK'])
            sources = []
            for source in sorted(packs):
                digest = hashlib.sha256(source.read_bytes()).hexdigest()
                target = asset_root/source.name
                if not target.exists() or hashlib.sha256(target.read_bytes()).hexdigest()!=digest:
                    shutil.copyfile(source,target)
                sources.append({'source':str(source),'project':'res://assets/dnf/npc/npk/'+source.name,'sha256':digest})
            # 逐条核对源包目录；XML引用的缺失文件仍保概率，不改名猜测或重抽其它候选。
            names_by_pack = {}
            key = (b'puchikon@neople dungeon and fighter '+b'DNF'*100)[:256]
            for pack in packs:
                if pack.parent.name!='SoundPacks':
                    continue
                names = set()
                with pack.open('rb') as file:
                    assert file.read(16)==b'NeoplePack_Bill\x00'
                    count = struct.unpack('<I',file.read(4))[0]
                    for _ in range(count):
                        file.read(8)
                        name = bytes(x^y for x,y in zip(file.read(256),key)).split(b'\0')[0].decode('cp949').replace('\\','/').lower()
                        names.add(name.rsplit('/',1)[-1])
                names_by_pack[pack.name.lower()] = names
            missing_files = []
            for ident, candidates in events.items():
                for event in candidates:
                    if not event.get('silent') and event['file'] not in names_by_pack.get(event['npk'].lower(),set()):
                        event['missing_source'] = True
                        missing_files.append({'id':ident,'npk':event['npk'],'file':event['file']})
            config_path = project/'config/skill_asset_source.json'
            text = config_path.read_text(encoding='utf-8-sig')
            text = ImportChrAttributesTool.replace_field(text,['npk_roots'],'Npc','res://assets/dnf/npc/npk')
            if config_path.read_text(encoding='utf-8-sig') != text:
                config_path.write_text(text,encoding='utf8',newline='\n')
            result = {'schema_version':2,'source':{'client_root':str(client),'npc_list_sha256':hashlib.sha256(raw).hexdigest(),
                      'portrait_index_path':portrait_path,'portrait_index_sha256':hashlib.sha256(portrait_raw).hexdigest(),
                      'display_localization':'Windows NLS LCMAP_SIMPLIFIED_CHINESE; 原始繁体字段保留，display字段为转换结果，并非独立简体源。',
                      'audio_xml_sha256':hashlib.sha256((client/'audio.xml').read_bytes()).hexdigest(),'packages':sources},
                      'interaction':{'approach_radius':[220,110],'click_radius':[500,260],
                        'reenter_cooldown':10.0,'voice_gap':0.25,'move_close_distance':24.0,
                        'timing_note':'接近范围/离开重入冷却为工程交互参数；进入范围单次播放，重复间隔采用XML LOOP_DELAY+随机0..RANGE秒，非原引擎时序完整还原。'},
                      'ui':{'img':'sprite/interface2/npc_dialogue_ui.img','frame':0,'size':[816,156]},
                      'npcs':npcs,'events':events,'timing':timing,
                      'missing_illustrations':[int(k) for k,v in npcs.items() if v['illustration'].get('missing_source')],
                      'missing_npcs':missing_npcs,'missing_audio':sorted(missing_audio),'missing_files':missing_files}
            output = project/'config/npc_interactions.json'
            rendered = json.dumps(result,ensure_ascii=False,indent=2)+'\n'
            if not output.exists() or output.read_text(encoding='utf8')!=rendered:
                output.write_text(rendered,encoding='utf8',newline='\n')
            print('NPC INTERACTIONS IMPORT',len(npcs),'NPC',len(events),'audio IDs',len(packs),'packs; missing NPC',missing_npcs,'audio',sorted(missing_audio))
            print('SOURCE MISSING FILES',missing_files)
        finally:
            archive.file.close()


class ImportTrainingRoomTool:
    """修炼道场场景/行走格/沙包原生数据；只更新数据及同源素材，不覆盖场景摆位。"""
    @staticmethod
    def run(argv):
        from pathlib import Path
        import hashlib, shutil, posixpath, xml.etree.ElementTree as ET
        client = CLIENT_ROOT
        project = Path(PROJ_ROOT)
        archive = ImportChrAttributesTool.Archive(client/'Script.pvf')
        hashes, tracks, images = {}, {}, set()
        def read(path):
            data = archive.read(path.lower())
            hashes[path.lower()] = hashlib.sha256(data).hexdigest()
            return data
        def section(path):
            return archive.sections(read(path),'cp950')
        def track(path):
            if path not in tracks:
                sprites, frames = ParseAniTool.parse_ani(read(path))
                for frame in frames:
                    frame['img'] = 'sprite/'+frame['path'].lower()
                    images.add(frame['img'])
                tracks[path] = frames
            return path
        try:
            map_path = 'map/poongjintrainingroom/poongjintrainingroom.map'
            dgn_path = 'dungeon/poongjintrainingroom/poongjintrainingroom.dgn'
            data = dict(section(map_path)); dgn = dict(section(dgn_path))
            tiles, props, rows = [], [], [[] for _ in range(30)]
            for index, name in enumerate(data['tile']):
                til = dict(section('map/poongjintrainingroom/'+name.lower()))
                img, frame = til['IMAGE']; img = 'sprite/'+img.lower(); images.add(img)
                tiles.append({'img':img,'frame':frame,'position':[index*224,-int(til['img pos'][0])]})
                cells = til['pass type']
                assert len(cells)==14*30, '训练地图原生行走格规格变动，禁止猜栅格'
                for y in range(30): rows[y].extend(cells[y*14:(y+1)*14])
            # DNF TIL沿用现有城镇16px格，保每行不可通行格，合并连续0格而不填空白。
            walks = []
            for y, row in enumerate(rows):
                start = None
                for x, value in enumerate(row+[2]):
                    if value==0 and start is None: start=x
                    if value!=0 and start is not None:
                        walks.append([start*16,y*16,x*16,(y+1)*16]); start=None
            for i in range(0,len(data['animation']),5):
                name, layer, x,y,z = data['animation'][i:i+5]
                props.append({'track':track('map/poongjintrainingroom/'+name.lower()),
                              'layer':layer,'position':[x,y],'source_z':z})
            base = 'monster/poongjintrainingroom/sandbag/'
            mob = dict(section(base+'sandbag.mob'))
            idle = track(base+'animation/stay.ani')
            damage = track(base+'animation/front_0.ani')
            for name in ['stay','damage','front_0']: section(base+'action/'+name+'.act')
            # 当前UI只接用户授权的召唤/清除/资源恢复/清CD，不导统计/属性/其它怪物功能。
            panel_track = track('map/trainingroom/trainingroomback.ani')
            packages = {}; sources = {}; key=(b'puchikon@neople dungeon and fighter '+b'DNF'*100)[:256]
            cfgpath=project/'config/skill_asset_source.json'
            floor=json.loads(cfgpath.read_text(encoding='utf-8-sig'))['client_training_floor']
            for pack in (client/'ImagePacks2').iterdir():
                if not pack.is_file() or pack.suffix.lower()!='.npk': continue
                with pack.open('rb') as f:
                    if f.read(16)!=b'NeoplePack_Bill\x00': continue
                    for _ in range(struct.unpack('<I',f.read(4))[0]):
                        off,length=struct.unpack('<II',f.read(8))
                        name=bytes(x^y for x,y in zip(f.read(256),key)).split(b'\0')[0].decode('cp949',errors='replace').lower()
                        if name in images: sources.setdefault(name,[]).append((pack,off,length))
            for img in sorted(images):
                canonical = 'sprite_'+posixpath.dirname(img).removeprefix('sprite/').replace('/','_')+'.npk'
                choices = sources.get(img,[])
                # 用户原机截图底部为600px整图；规范包560px版不足一屏。
                # 只显式选择这一个IMG的宽屏版本，不推断全局NPK覆盖优先级。
                selected = floor['npk'].lower() if img == floor['img'] else canonical
                chosen = next((v for v in choices if v[0].name.lower()==selected),None)
                if chosen is None and selected != canonical:
                    raise RuntimeError('修炼道场截图对应宽屏地板源缺失：'+selected)
                if chosen is None:
                    if len(choices)!=1: raise RuntimeError('训练素材缺失/来源冲突：'+img+' '+str([v[0].name for v in choices]))
                    chosen=choices[0]
                pack, off,length=chosen
                with pack.open('rb') as f: f.seek(off); digest=hashlib.sha256(f.read(length)).hexdigest()
                if img == floor['img'] and digest != floor['sha256']:
                    raise RuntimeError('修炼道场地板源变更，请重新核实七帧宽屏尺寸：'+selected)
                packages[img]={'npk':pack.name,'sha256':digest}
            for tile in tiles:
                tile.update(npk=packages[tile['img']]['npk'], size=[224,600], opaque=True)
            folder=project/'assets/dnf/training/npk';folder.mkdir(parents=True,exist_ok=True)
            pack_sources=[]
            for name in sorted({v['npk'] for v in packages.values()}):
                source=client/'ImagePacks2'/name; target=folder/name; digest=hashlib.sha256(source.read_bytes()).hexdigest()
                if not target.exists(): shutil.copyfile(source,target)
                elif hashlib.sha256(target.read_bytes()).hexdigest()!=digest: raise RuntimeError('项目训练包与86源不同，未覆盖：'+name)
                pack_sources.append({'source':str(source),'project':'res://assets/dnf/training/npk/'+name,'sha256':digest})
            audio = ET.parse(client/'audio.xml').getroot()
            music = next(e.get('FILE') for e in audio.iter() if e.get('ID')=='M_AGANZO').replace('\\','/')
            source = next((client/p for p in [music,music.replace('music/','Music/')] if (client/p).is_file()),None)
            if source is None: raise RuntimeError('86源缺少修炼道场BGM')
            target=project/'assets/dnf/training/aganzo.ogg';digest=hashlib.sha256(source.read_bytes()).hexdigest()
            if not target.exists(): shutil.copyfile(source,target)
            elif hashlib.sha256(target.read_bytes()).hexdigest()!=digest: raise RuntimeError('项目训练BGM与源不同，未覆盖')
            text=cfgpath.read_text(encoding='utf-8-sig')
            text=ImportChrAttributesTool.replace_field(text,['npk_roots'],'TrainingRoom','res://assets/dnf/training/npk')
            if cfgpath.read_text(encoding='utf-8-sig')!=text: cfgpath.write_text(text,encoding='utf8',newline='\n')
            result={'schema_version':1,'id':6000,'map_id':18500,'name':'修炼道场',
              'source':{'client_root':str(client),'entries_sha256':hashes,'packages':pack_sources,
                        'bgm':{'source':str(source),'sha256':digest}},
              'tiles':tiles,'props':props,'tracks':tracks,'images':packages,'walk_rects':walks,
              'grid':{'cell_size':16,'columns':98,'rows':30,'pass_rows':rows},
              'map_size':[1568,480],'view_y':[-80,520],'spawn_rect':data['dungeon start area'],
              'controller':{'ground_y':[280,480],'initial_spawn':'scene_marker',
                            'note':'脚底上界对应600px视口y360（场景y280），下界保留原通行格480；玩家出生Marker和沙包位置/盒由TSCN静态保存，导入不覆盖。'},
              'presentation':{'props_origin':[0,120],
                              'evidence':'用户2026-10-23左右对比截图：人物/摆件下移120px对齐原机；局部显示映射，保留原MAP/ANI坐标与TIL通行格。',
                              'floor':'按 client_training_floor 显式选取600px宽屏地板，不拉伸560px规范版。'},
              'bgm':'res://assets/dnf/training/aganzo.ogg','ui_track':panel_track,
              'dummy':{'id':56923,'name':'沙包','pvf':base+'sandbag.mob','idle':idle,'damage':damage,
                       'attributes':mob,'infinite_hp':True},
              'entry':{'town':2,'area':0,'gate_id':102,'note':'用户确认：赫顿玛尔风振左侧入口；使用既有DungeonGateArea，不移动城镇美术/走带。'},
              'scope':{'statistics':False,'other_monsters':False,'note':'静态可编辑沙包；Esc仅返回来源城镇/结束游戏；修炼设置、统计、计时和属性增益不启用。'}}
            out=project/'main/scene/HendonMyre/training_room.json';text=json.dumps(result,ensure_ascii=False,indent=2)+'\n'
            if not out.exists() or out.read_text(encoding='utf8')!=text:out.write_text(text,encoding='utf8',newline='\n')
            print('TRAINING ROOM IMPORT',len(tiles),'tiles',len(props),'props',len(images),'IMG',len(pack_sources),'NPK',len(walks),'walk rows')
        finally: archive.file.close()


class ImportAwakeningCutinsTool:
    """核对三角色的一觉和二觉立绘。"""
    @staticmethod
    def run(argv):
        from import_awakening_cutins import run
        run(argv, globals())


class ImportHandlingSwordTool:
    """为剑魂二觉导入身体、御剑与收招，补齐立绘的实际施放入口。"""
    @staticmethod
    def run(argv):
        from import_female_jobs import run
        run(argv, globals(), "GhostKnight_male")


class ImportGunnerJobSkillsTool:
    """从当前客户端导入女枪手四个转职的地下城主动技能。"""
    @staticmethod
    def run(argv):
        from import_female_jobs import run
        run(argv, globals(), "Gunner_female")


class ImportFemaleJobSkillsTool:
    """从当前客户端导入女鬼剑五个转职的地下城主动技能。"""
    @staticmethod
    def run(argv):
        from pathlib import Path
        import runpy
        runpy.run_path(str(Path(__file__).with_name('import_female_jobs.py')))['run'](argv, globals())


class ImportFemaleBasicPresentationTool:
    """86女鬼剑/女枪基础主动表现；保原生目录与同源素材，不写场景/穿戴/武器盒。"""
    @staticmethod
    def run(argv):
        from pathlib import Path
        import runpy
        runpy.run_path(str(Path(__file__).with_name('import_female_basic.py')))['run'](argv, globals())


class AuditBasicSkillCollisionsTool:
    """86三角色基础技能碰撞来源只读审计；报告写.tmp，不启用判定。"""
    @staticmethod
    def run(argv):
        from pathlib import Path
        import runpy
        runpy.run_path(str(Path(__file__).with_name('audit_basic_skill_collisions.py')))['run'](argv, globals())


class ImportBasicCollisionsTool:
    @staticmethod
    def run(argv):
        from pathlib import Path
        import runpy
        runpy.run_path(str(Path(__file__).with_name('import_basic_collisions.py')))['run'](argv, globals())


class ImportGoblinTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('import_goblin.py')))['run'](argv, globals())


class ImportBuffCastUITool:
    @staticmethod
    def run(argv):
        from pathlib import Path
        import runpy
        runpy.run_path(str(Path(__file__).with_name('import_buff_cast_ui.py')))['run'](argv, globals())


class ImportMaleObjectCollisionsTool:
    @staticmethod
    def run(argv):
        from pathlib import Path
        import runpy
        runpy.run_path(str(Path(__file__).with_name('import_male_object_collisions.py')))['run'](argv, globals())


class AuditNormalAttacksTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('audit_normal_attacks.py')))['run'](argv, globals())


class ImportNormalAttacksTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('import_normal_attacks.py')))['run'](argv, globals())


class ImportTooltipsTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('import_tooltips.py')))['run'](argv, globals())


class ImportHitVisualsTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('import_hit_visuals.py')))['run'](argv, globals())


class ImportHitFeedbackTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('import_hit_feedback.py')))['run'](argv, globals())


class YasuoAudioTool:
    @staticmethod
    def run(argv):
        from import_yasuo_audio import run
        run(argv)


class DojoTestTool:
    @staticmethod
    def run(argv):
        import runpy
        from pathlib import Path
        runpy.run_path(str(Path(__file__).with_name('dojo_test.py')))['run'](argv, globals())


class ImportMaleFrenzyNormalTool:
    """神迹男鬼血之狂暴四段普攻：原CHR/身体/武器盒/双刀轨道。默认预览，--write落盘。"""

    @staticmethod
    def run(argv):
        import hashlib
        import posixpath
        import shutil
        from pathlib import Path
        from import_hit_feedback import read_attack_feedback
        ap = argparse.ArgumentParser(description=ImportMaleFrenzyNormalTool.__doc__)
        ap.add_argument('--client-root', required=True)
        ap.add_argument('--write', action='store_true')
        args = ap.parse_args(argv)
        client = Path(args.client_root).resolve()
        if client != CLIENT_ROOT.resolve():
            raise ValueError('狂暴普攻只允许当前神迹新生客户端源')
        folder = Path(PROJ_ROOT) / 'main/player/GhostKnight_male'
        role_path = folder / 'GhostKnight_male.json'
        weapon_path = folder / 'GhostKnight_male_weapon_attack_boxes.json'
        role_text = role_path.read_text(encoding='utf-8-sig')
        weapon_text = weapon_path.read_text(encoding='utf-8-sig')
        role = json.loads(role_text)
        weapons = json.loads(weapon_text)
        feedback_path = Path(PROJ_ROOT) / 'config/dnf_hit_feedback.json'
        feedback_text = feedback_path.read_text(encoding='utf-8-sig')
        feedback_data = json.loads(feedback_text)
        skill_path = folder / 'GhostKnight_male_skills.json'
        skill_text = skill_path.read_text(encoding='utf-8-sig')
        skills = json.loads(skill_text)
        timeline_path = folder / 'native_skill_effects.json'
        timeline_text = timeline_path.read_text(encoding='utf-8-sig')
        archive = ImportChrAttributesTool.Archive(client / 'Script.pvf')
        hashes, missing, clips = {}, [], {}
        try:
            def raw(path):
                value = archive.read(path)
                hashes[path] = hashlib.sha256(value).hexdigest()
                return value

            def parse(path):
                return ParseAniTool.parse_ani(raw(path))[1]

            def visual(path, layer):
                frames = parse(path)
                return {'ani': path, 'start_ms': 0, 'layer': layer,
                        'frames': [{'img': 'sprite/' + f['path'].lower() if f['path'] not in ('?', '') else '',
                                    'index': f['param'], 'delay': max(1, f['delay'] or 1),
                                    'pos': [f['x'], f['y']], 'rate': [f['rx'], f['ry']],
                                    'rgba': f['rgba'], 'rotation': f['rotation'], 'blend': f['graphic_effect'],
                                    'flip': f['flip_type'], 'sounds': [f['sound']] if f['sound'] else []}
                                   for f in frames]}

            chr_path = 'character/swordman/swordman.chr'
            declarations = archive.sections(raw(chr_path), 'cp950')
            motions = next(v for k, v in declarations if k == 'etc motion')
            attack_infos = next(v for k, v in declarations if k == 'etc attack info')
            wavs = [v for k, v in declarations if k == 'weapon wav']
            data = {'schema_version': 1, 'client_root': str(client).replace('\\', '/'),
                    'source_chr': chr_path, 'stages': [],
                    'weapon_wav': {kind: wavs[index] for kind, index in
                                   [('ssword', 0), ('katana', 1), ('club', 2), ('hsword', 3), ('beamsword', 5)]},
                    'limits': ['四段替换由当前录屏双刀姿态与CHR索引57..60交叉核对，未改变已接受三速。',
                               '身体/武器/双刀ANI无PLAY SOUND；挥击在首个原武器盒帧分派前三A/末段B是工程映射。',
                               '精确原机四段人声及取消窗未取证；不复制旧普通三刀的喊声或帧窗。',
                               'under/upper层按对应双刀材质语义作前后层工程映射，原帧数据不改。'],
                    'missing_sources': missing}
            model_index = {}
            for path in archive.index:
                if path.startswith('equipment/character/swordman/weapon/') and path.endswith('.ani'):
                    model_index.setdefault((posixpath.basename(posixpath.dirname(path)), posixpath.basename(path)), []).append(path)
            models = set(weapons.get('weapon_dir', {}))
            models.update(m for group in weapons.get('normal_collision', {}).get('weapon_item', {}).values() for m in group)
            for stage in range(1, 5):
                alias = 'frenzy%d' % stage
                body_path = posixpath.normpath(posixpath.join('character/swordman', motions[56 + stage])).lower()
                expected = 'character/swordman/animation/' + alias + '.ani'
                if body_path != expected:
                    raise ValueError('CHR狂暴动作索引变动，拒绝按名称套用: ' + body_path)
                frames = parse(body_path)
                sequence = [f['param'] for f in frames]
                clip = role['anim_clips'].get(alias, {}).copy()
                clip.update(pvf_path=body_path, source_sha256=hashes[body_path], start=min(sequence), count=len(frames),
                            frames=sequence, delay=[max(1, f['delay'] or 1) for f in frames],
                            image_pos=[frames[0]['x'], frames[0]['y']], image_pos_frames=[[f['x'], f['y']] for f in frames],
                            attack_box={str(i): f['attack_box'] for i, f in enumerate(frames)},
                            damage_box={str(i): f['damage_box'] for i, f in enumerate(frames)},
                            sounds={str(i): [f['sound']] for i, f in enumerate(frames) if f['sound']})
                clip['native_normal_collision'] = {'enabled': True, 'source': body_path,
                    'policy': 'original Frenzy body/weapon boxes; no handwritten fallback; existing contiguous-window ledger'}
                role_text = ImportChrAttributesTool.replace_field(role_text, ['anim_clips'], alias, clip)
                clips[alias] = clip
                windows = {}
                for model in sorted(models):
                    candidates = model_index.get((model, alias + '.ani'), [])
                    if len(candidates) != 1:
                        missing.append({'animation': alias, 'model': model, 'reason': 'missing_or_ambiguous_weapon_ani', 'candidates': candidates})
                        continue
                    source = candidates[0]
                    original_frames = parse(source)
                    if [f['param'] for f in original_frames] != sequence:
                        missing.append({'animation': alias, 'model': model, 'reason': 'body_weapon_frame_sequence_mismatch', 'source': source})
                        continue
                    row = {'frames': {str(i): f['attack_box'] for i, f in enumerate(original_frames)},
                           'pvf_path': source, 'source_sha256': hashes[source],
                           'source_delays': [f['delay'] for f in original_frames]}
                    if model not in weapons['weapon_dir']:
                        weapons['weapon_dir'][model] = {}
                        weapon_text = ImportChrAttributesTool.replace_field(weapon_text, ['weapon_dir'], model, {})
                    weapon_text = ImportChrAttributesTool.replace_field(weapon_text, ['weapon_dir', model], alias, row)
                    windows[model] = [i for i, f in enumerate(original_frames) if f['attack_box']]
                attack_path = posixpath.normpath(posixpath.join('character/swordman', attack_infos[48 + stage])).lower()
                if attack_path != 'character/swordman/attackinfo/' + alias + '.atk':
                    raise ValueError('CHR狂暴ATK索引变动，拒绝猜来源: ' + attack_path)
                roots = ['character/swordman/effect/animation/frenzy/sword%d-%d.ani' % (stage, layer) for layer in range(1, 5)]
                tracks = [visual(path, 9999 if i < 2 else 10001) for i, path in enumerate(roots)]
                data['stages'].append({'animation': alias, 'body_frames': sequence, 'body_source': body_path,
                    'attack_info': {'source': attack_path, 'sections': archive.sections(raw(attack_path), 'cp950')},
                    'weapon_active_frames': windows, 'tracks': tracks})
            frenzy_key = 'skill/swordman/frenzy.skl'
            # 世界/开启轨道由专项repair维护，本命令只更新普攻四键，保留basic_throw2开启姿态。
            for stage in data['stages']:
                timeline_text = ImportChrAttributesTool.replace_field(timeline_text,
                    ['skills', frenzy_key, 'animations'], stage['animation'], stage['tracks'])
            # 保留已经与录屏逐帧核对的施法姿态；HP/维护周期仍每次从当前PVF的dungeon段重取。
            frenzy = skills[frenzy_key].get('native_frenzy', {}).copy()
            source_skl = 'skill/swordman/frenzy.skl'
            sections = archive.sections(raw(source_skl), 'cp950')
            scope, dungeon = '', {}
            for tag, values in sections:
                if tag in ('dungeon', 'pvp'):
                    scope = tag
                elif tag in ('/dungeon', '/pvp'):
                    scope = ''
                elif scope == 'dungeon' and tag in ('static data', 'level info'):
                    dungeon[tag] = values
            level_info = dungeon['level info']
            width = int(level_info[0])
            row = level_info[1:1 + width]
            if width != 16 or len(row) != width:
                raise ValueError('狂暴dungeon等级表列数已变化，拒绝套旧HP列义')
            native_static = dungeon['static data']
            previous_source = frenzy.get('source', {}).copy()
            localization = previous_source.get('localization', {}).copy()
            locale_path = 'skill/skill.kor.str'
            locale = raw(locale_path).decode('cp950')
            label = next((line.split('>', 1)[1] for line in locale.splitlines() if line.startswith('zq3>')), '')
            if not label or '10' not in label:
                raise ValueError('当前源缺狂暴等级表列义zq3，拒绝猜HP维护周期')
            localization.update(path=locale_path, sha256=hashes[locale_path], key='zq3', text=label)
            switch_path = 'sqr/character/swordman/appendage/ap_swordman_comminterrupt.nut'
            switch_data = raw(switch_path)
            if b'STATE_FFRENZY' not in switch_data:
                raise ValueError('当前源未找到狂暴开关状态，拒绝当普通限时buff')
            switch = previous_source.get('switch', {}).copy()
            switch.update(path=switch_path, sha256=hashes[switch_path])
            previous_source.update(client_root=str(client).replace('\\', '/'), pvf_path=source_skl,
                sha256=hashes[source_skl], scope='dungeon', level_width=width, level_row=row,
                static_data=native_static, localization=localization, switch=switch)
            frenzy.update(hp_on_cast=row[0], hp_maintain=row[1], hp_maintain_interval_ms=native_static[1],
                          persistent=True, level=1, source=previous_source)
            skill_text = ImportChrAttributesTool.replace_field(skill_text, [frenzy_key], 'native_frenzy', frenzy)
            normal = weapons.get('normal_collision', {}).copy()
            normal['aliases'] = list(dict.fromkeys(normal.get('aliases', []) + list(clips)))
            weapon_text = ImportChrAttributesTool.replace_field(weapon_text, [], 'normal_collision', normal)
            data['files_sha256'] = hashes
            data['pvf_sha256'] = hashlib.sha256((client / 'Script.pvf').read_bytes()).hexdigest()
            pack_name = 'sprite_character_swordman_effect_frenzy.NPK'
            source_pack = client / 'ImagePacks2' / pack_name
            if not source_pack.is_file():
                raise ValueError('当前源缺狂暴特效包: ' + str(source_pack))
            data['npk'] = {'file': pack_name, 'sha256': hashlib.sha256(source_pack.read_bytes()).hexdigest()}
            aliases = feedback_data['roles']['GhostKnight_male'].get('aliases', {}).copy()
            feedback_hashes = {}
            for stage in data['stages']:
                path = stage['attack_info']['source']
                value = read_attack_feedback(archive, path)
                feedback_text = ImportChrAttributesTool.replace_field(feedback_text, ['attacks'], path, value)
                aliases[stage['animation']] = path
                feedback_hashes[path] = value['source_sha256']
            feedback_text = ImportChrAttributesTool.replace_field(feedback_text, ['roles', 'GhostKnight_male'], 'aliases', aliases)
            extension = {'source_client': str(client).replace('\\', '/'), 'source_files_sha256': feedback_hashes,
                         'policy': '原PVE ATK字段；缺省hitstop和命中声继承当前武器，四段A/B段位为工程映射。'}
            feedback_text = ImportChrAttributesTool.replace_field(feedback_text, ['extensions'], 'frenzy_normal', extension)
        finally:
            archive.file.close()
        if args.write:
            for path, text in [(role_path, role_text), (weapon_path, weapon_text), (feedback_path, feedback_text),
                               (skill_path, skill_text), (timeline_path, timeline_text)]:
                if path.read_text(encoding='utf-8-sig') != text:
                    path.write_text(text, encoding='utf-8', newline='\n')
            target = folder / 'native_frenzy_normal.json'
            output = json.dumps(data, ensure_ascii=False, indent=1) + '\n'
            if not target.exists() or target.read_text(encoding='utf-8') != output:
                target.write_text(output, encoding='utf-8', newline='\n')
            target_pack = folder / 'npk' / pack_name
            if not target_pack.exists() or hashlib.sha256(target_pack.read_bytes()).hexdigest() != data['npk']['sha256']:
                shutil.copy2(source_pack, target_pack)
        print('MALE FRENZY NORMAL stages=4 weapon_models=%d missing=%d write=%s' % (len(models), len(missing), args.write))


class SelectionVideoTool:
    """只读选角背景。通过标准输出向 Godot 传送帧，不生成客户端素材副本。"""

    @staticmethod
    def run(argv):
        import imageio_ffmpeg

        parser = argparse.ArgumentParser(description=SelectionVideoTool.__doc__)
        parser.add_argument('path', type=Path)
        args = parser.parse_args(argv)
        source = args.path.read_bytes()
        if source[:16] != b'Neople Video Fil' or len(source) < 1056:
            parser.error('选角视频文件头无效')
        size, padded = struct.unpack_from('<II', source, 24)
        if padded != len(source) - 32 or padded % 1024 or not 160 <= size <= padded:
            parser.error('选角视频长度无效')
        # 每块与前一个已还原的 1024 字节块异或，首块保留原值。
        avi = bytearray()
        block = 0
        for offset in range(32, len(source), 1024):
            block ^= int.from_bytes(source[offset:offset+1024], 'little')
            avi.extend(block.to_bytes(1024, 'little'))
        del avi[size:]
        stream = avi.find(b'strh')
        if avi[:4] != b'RIFF' or avi[8:12] != b'AVI ' or stream < 0 or avi[stream+8:stream+12] != b'vids':
            parser.error('选角视频缺少 AVI 视频轨')
        scale, rate = struct.unpack_from('<II', avi, stream + 28)
        if not scale or not 1 <= rate / scale <= 120:
            parser.error('选角视频帧率无效')
        # Godot 逐帧复用同一张纹理。缓存压缩帧，避免同时常驻三个角色的原始 RGB 数据。
        command = [imageio_ffmpeg.get_ffmpeg_exe(), '-v', 'error', '-i', 'pipe:0',
                   '-an', '-fps_mode', 'passthrough', '-c:v', 'mjpeg', '-q:v', '2',
                   '-f', 'image2pipe', 'pipe:1']
        frames = subprocess.run(command, input=avi, stdout=subprocess.PIPE, check=True,
                                timeout=10, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0)).stdout
        packets = frames.split(b'\xff\xd9')
        if len(packets) < 2 or packets[-1] or not all(p.startswith(b'\xff\xd8') for p in packets[:-1]):
            parser.error('选角视频帧不完整')
        output = sys.stdout.buffer
        output.write(struct.pack('<III', scale, rate, len(packets) - 1))
        for packet in packets[:-1]:
            output.write(struct.pack('<I', len(packet) + 2))
            output.write(packet + b'\xff\xd9')


SUBCOMMANDS = {
    "import-yasuo-audio": YasuoAudioTool,
    "selection-video": SelectionVideoTool,
    "dojo-test": DojoTestTool,
    "import-male-frenzy-normal": ImportMaleFrenzyNormalTool,
    "import-awakening-cutins": ImportAwakeningCutinsTool,
    "import-handling-sword": ImportHandlingSwordTool,
    "import-gunner-job-skills": ImportGunnerJobSkillsTool,
    "import-female-job-skills": ImportFemaleJobSkillsTool,
    "repair-male-job-effects": RepairMaleJobEffectsTool,
    "import-hit-feedback": ImportHitFeedbackTool,
    "import-hit-visuals": ImportHitVisualsTool,
    "import-normal-attacks": ImportNormalAttacksTool,
    "audit-normal-attacks": AuditNormalAttacksTool,
    "import-tooltips": ImportTooltipsTool,
    "import-goblin": ImportGoblinTool,
    "import-buff-cast-ui": ImportBuffCastUITool,
    "import-male-object-collisions": ImportMaleObjectCollisionsTool,
    "import-basic-collisions": ImportBasicCollisionsTool,
    "audit-basic-skill-collisions": AuditBasicSkillCollisionsTool,
    "import-female-basic-presentation": ImportFemaleBasicPresentationTool,
    "import-training-room": ImportTrainingRoomTool,
    "import-npc-interactions": ImportNpcInteractionsTool,
    "import-male-basic-assets": ImportMaleBasicAssetsTool,
    "import-male-basic-presentation": ImportMaleBasicPresentationTool,
    "import-male-swordsoul-assets": ImportMaleSwordsoulAssetsTool,
    "import-male-swordsoul-effects": ImportMaleSwordsoulEffectsTool,
    "import-gunner-skill-tree": ImportGunnerSkillTreeTool,
    "import-female-skill-tree": ImportFemaleSkillTreeTool,
    "import-male-skill-tree": ImportMaleSkillTreeTool,
    "import-skill-catalog": ImportSkillCatalogTool,
    "import-backstep": ImportBackstepTool,
    "import-jump-motion": ImportJumpMotionTool,
    "import-chr-attributes": ImportChrAttributesTool,
    "inject-anim-sounds": InjectAnimSoundsTool,
    # 提取类
    "chr-parser": ChrParserTool,
    "extract-chr": ExtractChrTool,
    "skl-skills": SklSkillsTool,
    "bullet-boxes": BulletBoxesTool,
    "char-attack-boxes": CharAttackBoxesTool,
    "item-icons-extract": ItemIconsExtractTool,
    "equip-img-paths": EquipImgPathsTool,
    # 构建类
    "equip-merge": EquipMergeTool,
    "item-icons-pack": ItemIconsPackTool,
    "inventory-window": InventoryWindowTool,
    "dnf-windows": DnfWindowsTool,
    "parse-ani": ParseAniTool,
    "gunner-anims": GunnerAnimsTool,
    "gunner-anims-rebuild": GunnerAnimsRebuildTool,
    "anim-delays": AnimDelaysTool,
    "gunner-config": GunnerConfigTool,
    "resolve-links": ResolveLinksTool,
    "parse-ptl": ParsePtlTool,
    "effect-anims": EffectAnimsTool,
    "map-skill-sounds": MapSkillSoundsTool,
    # 注入类（原 inject_skills.py 三合一）
    "inject-growtype": InjectGrowtypeTool,
    "inject-balance": InjectBalanceTool,
    "inject-sound-ids": InjectSoundIdsTool,
    # 调查类（原 inspect.py 五合一）
    "pvf-search": PvfSearchTool,
    "audio-xml": AudioXmlTool,
    "skills-survey": SkillsSurveyTool,
    "sounds-verify": SoundsVerifyTool,
    "sounds-diag": SoundsDiagTool,
    # NPK 类（原 npk.py 三合一）
    "npk-full": NpkFullTool,
    "npk-inventory": NpkInventoryTool,
    "npk-parts": NpkPartsTool,
}

EPILOG = """子命令分组与参数速查（来源: tools/dnf/ 20 个 Python 脚本机械合并）:
  【亚索】
    import-yasuo-audio [--source 音效合集.mp4] [--multi 语言合集.mp4] [--cn 全部语音.mp4] [--write]   切出音效、国服配音和台词表
  【选角】
    selection-video <本机选角背景路径>       仅供 Godot 管道调用，标准输出为二进制帧流
  【实机测试】
    dojo-test E:160 [F:120 ...] [--activate] [--run]   剑魂道场测试，默认只预览，时长单位毫秒
  【提取类】
    import-male-object-collisions --client-root <86目录> [--write]
    import-buff-cast-ui --client-root <86目录> [--write]
                                            男鬼基础独立OBJ/ATK/ANI判定与职业分支元数据
    import-basic-collisions --client-root <86目录> [--write]
                                            首批基础/common身体和真实职业武器盒；默认预览
    audit-basic-skill-collisions --client-root <86目录> [--output .tmp/...json]
                                            三角色基础/common主动盒来源审计，不导入或启用判定
    import-training-room                    仅86修炼道场6000：原始地图/通行格/沙包数据及同源NPK；不重烘场景
    chr-parser                              冒烟自检（无参数）
    extract-chr                             .chr → 明文缓存+JSON（需 pvfUtility localhost:27000）
    import-chr-attributes --client-root <目录> [--write]
                                            PVF直读角色属性；默认预览，写入保留穿戴/动画（需NumPy）
    import-jump-motion --client-root <86目录> [--write]
                                            仅恢复三角色原始Jump帧/阶段；保留其余配置
    import-backstep --client-root <86目录> [--write]
                                            后跳静态力/原始身体帧，移除固定距离等旧标尺
    import-skill-catalog --client-root <86目录> [--write]
                                            SKL来源、图标及旧角色目录；男鬼职业以独立原生树覆盖
    import-male-skill-tree --client-root <86目录> [--write]
                                            男鬼基础+四转职完整SP/TP树，剔除剑影，觉醒阶段单列
    import-awakening-cutins [--write]      从当前客户端导入三角色觉醒立绘
    import-handling-sword [--write]        导入剑魂万剑归宗的御剑、追击与终结
    import-gunner-job-skills [--write]      导入女枪四转职主动技能、召唤对象和音频
    import-female-job-skills [--write]      导入女鬼剑五转职主动技能的动作、判定、特效及音频
    import-female-skill-tree --client-root <86目录> [--write]
                                            女鬼保留刃影为第五转职，原生none显式映射5，基础单独投影
    import-gunner-skill-tree --client-root <86目录> [--write]
                                            女枪完整11项通用栏及基础/四转职SP/TP原生树
    import-male-basic-assets --client-root <86目录> [--write] [--include-weapon-boxes]
                                            男鬼20条基础身体，默认不写武器盒，保留穿戴及其他动作
    import-male-basic-presentation --client-root <86目录> [--write]
                                            15项基础主动表现的ANI/ALS/对象/声音与NPK来源，不接被动数值
    skl-skills                              .skl 批量反编译 → *_skills.json（需 pvfUtility）
    bullet-boxes                            子弹判定盒提取（无参数）
    item-icons-extract [icon_map.txt]       装备图标 PNG + icon_map.json（默认 _icon_map.txt）
  【构建类】
    equip-merge                             equip/*.json → equipment.json（无参数）
    item-icons-pack                         图标图集打包 + equipment.json 注入（无参数）
    inventory-window                        装备栏底图组装（无参数）
    dnf-windows                             DNF 四窗口复刻组装（无参数）
    parse-ani <file.ani>                    二进制 .ani 解析
    gunner-anims                            女枪 anim_clips 构建（无参数）
    gunner-anims-rebuild                    按 atgunner.chr 重建 anim_clips（无参数）
    anim-delays                             anim_clips 补 delay 数组（无参数）
    gunner-config                           Gunner_female.json + 装备配置构建（无参数）
    resolve-links <coords.json> <输出.json> coords LINK 结构解析
    parse-ptl <file.ptl>                    .ptl 粒子配置解析
    map-skill-sounds                        ⚠️ DEPRECATED 废弃保留，勿运行
  【注入类】（growtype/balance 需 pvfUtility localhost:27000）
    inject-growtype                         .skl growtype → 转职归属字段
    inject-balance                          .skl dungeon 段 → MP/冷却/command_seq
    inject-sound-ids                        audio.xml EFFECT ID → sound_id 字段
  【调查类】（只读，不修改任何文件）
    pvf-search <目录> [关键词...]           ScriptFile 字符串层关键词搜索
    audio-xml                               audio.xml EFFECT 表概览 + 关键词命中
    skills-survey                           三角色技能系统可行性统计
    sounds-verify                           sound ↔ audio.xml 权威 ID 交叉校验
    sounds-diag                             男鬼未命中音效模糊诊断
  【NPK 类】（依赖 cpp-learing Node 工具）
    npk-full                                NPKS 清单整包解码 → 全 IMG 逐帧导出
    npk-inventory                           inventory 系 IMG 清单导出
    npk-parts                               导出缓存帧号表 → assets/ui/dnf_parts 部件导出
"""


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(
        prog="python tools/dnf/dnf_tools.py",
        description=f"DNF 素材工具链单一入口（{len(SUBCOMMANDS)} 个平铺子命令）",
        epilog=EPILOG,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument("command", choices=list(SUBCOMMANDS), metavar="command",
                    help="子命令（--help 查看分组总览；用法详见底部速查）")
    ns, rest = ap.parse_known_args()
    SUBCOMMANDS[ns.command].run(rest)


if __name__ == "__main__":
    main()
