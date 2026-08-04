#!/usr/bin/env python3
"""chr_parser.py — DNF #PVF_File 明文解析器（纯标准库，无第三方依赖）。

用法:
    python tools/chr_parser.py           # 冒烟自检：解析内嵌样例并打印节点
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
    - 其他（含小数 "180.0"、含 tab 的多列行 "40\t10"）-> 原样字符串（不拆分、不截断）

输入先做 CRLF 归一化（\\r\\n 与 \\r 统一为 \\n），\\r\\n 与 \\n 输入解析结果一致。
兼容 Python 3（3.9+，使用 list[dict] 注解）。
"""
import re

_INT_RE = re.compile(r"-?\d+")
_SECTION_RE = re.compile(r"^\[([^\]]+)\](.*)$")
_CLOSE_RE = re.compile(r"^\[/([^\]]+)\]$")


def to_scalar(value):
    """值行文本（已 strip）转标量：纯整数->int；反引号包裹->去反引号；其他原样字符串。"""
    if len(value) >= 2 and value[0] == "`" and value[-1] == "`":
        return value[1:-1]
    if _INT_RE.fullmatch(value):
        return int(value)
    return value


def _collect_end_tags(text: str) -> set:
    """第一遍扫描：收集所有 [/name] 关闭标签对应的节名（hasEndTag 集合）。"""
    tags = set()
    for raw_line in text.split("\n"):
        line = raw_line.strip()
        m = _CLOSE_RE.match(line)
        if m:
            tags.add(m.group(1))
    return tags


def parse_pvf_tree(text: str) -> list[dict]:
    """解析 #PVF_File 格式文本，返回顶层节节点列表（契约见文件头 docstring）。"""
    # CRLF / 旧 Mac 换行统一归一化为 LF
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    end_tags = _collect_end_tags(text)

    roots = []  # 顶层节列表
    stack = []  # 当前打开节的栈，栈顶为最后一个元素

    for raw_line in text.split("\n"):
        line = raw_line.strip()
        if not line:
            continue

        if line.startswith("[/"):
            # 关闭标签：弹出栈顶；若新栈顶同名则继续弹出（对齐 C++ pop 语义，
            # 弹掉同名节及其上方未闭合的子节）；栈空忽略
            m = _CLOSE_RE.match(line)
            if m:
                close_name = m.group(1)
                if stack:
                    stack.pop()
                    while stack and stack[-1]["name"] == close_name:
                        stack.pop()
            continue

        if line.startswith("["):
            m = _SECTION_RE.match(line)
            if not m:
                # 无闭合方括号：按普通值行处理
                if stack:
                    stack[-1]["values"].append(to_scalar(line))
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
            stack[-1]["values"].append(to_scalar(line))

    return roots


if __name__ == "__main__":
    # 冒烟自检：解析内嵌样例并打印结果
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
    for _node in parse_pvf_tree(_sample):
        print(_node)
