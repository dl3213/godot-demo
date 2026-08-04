#!/usr/bin/env python3
"""test_chr_parser.py — chr_parser.parse_pvf_tree() 的 TDD 单元测试（fixtures）。

测试目标：tools/chr_parser.py 的 parse_pvf_tree(text: str) -> list[dict]，
解析 #PVF_File 格式文本，返回顶层节（root）节点列表。

节点数据结构契约（每个节点为一个 dict）：
    {"name": str, "inline": str, "values": list, "children": list}
    - name:     节名（去掉方括号后的文本，如 "job" / "HP MAX"）
    - inline:   节行 `[name] 尾随文本` 中的尾随文本，无尾随文本时默认为 ""
    - values:   该节内值行列表（按出现顺序，经 to_scalar 转换）
    - children: 嵌套子节列表（按出现顺序，重复同名单节为独立兄弟节点）

解析规则契约（对齐 C++ 参考 PvfDocument.cpp，实现须满足，测试据此断言）：
    - 层级由 hasEndTag 决定：全文件扫描 [/name] 关闭标签得到 end_tags 集合。
      某节若明文存在 [/name] -> hasEndTag=true（保持打开直到 [/name]）；
      否则 -> hasEndTag=false，遇到下一个节行时自动关闭（弹出）。
    - 节行 `[name]` 打开新节并入栈；`[name] xxx` 时尾随文本 xxx 存入 inline
    - 关闭标签 `[/name]` 弹出栈顶；若新栈顶同名则继续弹出（弹掉同名节及
      其上方未闭合子节）；栈空忽略
    - 普通文本行 strip 后非空 -> 值行，加入当前栈顶节 values；空行忽略
    - 顶层（栈空）的普通文本行（如 "#PVF_File"）忽略
    - 文件末尾自动关闭所有未关闭的节
    - 值行 to_scalar：纯整数->int；反引号包裹->去反引号字符串；
      其他（小数/多列 tab 行）-> 原样字符串

用法: python tools/test_chr_parser.py
"""
import unittest

try:
    from chr_parser import parse_pvf_tree
except ImportError:
    raise SystemExit(
        "错误：无法导入 tools/chr_parser.py 的 parse_pvf_tree()。\n"
        "请先实现 chr_parser.py 后再运行测试。"
    )


def sec(name, values=None, inline="", children=None):
    return {"name": name, "inline": inline, "values": values or [], "children": children or []}


class TestChrParser(unittest.TestCase):
    """parse_pvf_tree() 的单元测试，每个测试方法对应一个 fixture。"""

    @staticmethod
    def _parse(text):
        return parse_pvf_tree(text)

    def test_flat_section_and_values(self):
        """fixture 1: 扁平节 —— 反引号值 / 纯数字值 / 多列 tab 值行（无 end tag 平铺）"""
        text = """
#PVF_File

[job]
\t`[swordman]`

[level]
\t50

[width]
\t40\t10
"""
        expected = [
            sec("job", ["[swordman]"]),
            sec("level", [50]),
            sec("width", ["40\t10"]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_has_endtag_container_nests(self):
        """fixture 2: 有 [/name] 的容器节保持打开，值行挂其下，直到 [/name]"""
        text = """
[attack motion]
\t`Animation/Attack1.ani`
\t`Animation/Attack2.ani`
[/attack motion]

[body image path]
\t`Character/x.img`
"""
        expected = [
            sec("attack motion", ["Animation/Attack1.ani", "Animation/Attack2.ani"]),
            sec("body image path", ["Character/x.img"]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_nested_children_with_endtag(self):
        """fixture 3: 有 end tag 的节内部出现子节 —— 子节挂其 children"""
        text = """
[skill]

[a]
\t1

[/skill]

[weapon]
\t2
"""
        # [skill] 有 [/skill] -> hasEndTag；[a] 无 end tag，遇到 [/skill] 时被弹掉
        # [/skill] 弹出 [skill] 及其上方未闭合子节 [a]
        expected = [
            sec("skill", [], children=[sec("a", [1])]),
            sec("weapon", [2]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_same_name_nested_close_all(self):
        """fixture 4: 同名嵌套 [skill] [skill] [/skill] -> 连续弹出全部同名节"""
        text = """
[skill]

[skill]
\t1

[/skill]

[weapon]
\t2
"""
        expected = [
            sec("skill", [], children=[sec("skill", [1])]),
            sec("weapon", [2]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_no_endtag_auto_close_flat(self):
        """fixture 5: 无 end tag 的节遇新节自动关闭 —— [growtype 1] 与 [HP MAX] 平铺"""
        text = """
[initial value]

[HP MAX]
\t180.0

[MP MAX]
\t140.0
"""
        # [initial value] 无 [/initial value] -> hasEndTag=false
        # [HP MAX] 到来时 [initial value] 自动关闭 -> [HP MAX] 也是顶层
        expected = [
            sec("initial value"),
            sec("HP MAX", ["180.0"]),
            sec("MP MAX", ["140.0"]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_empty_container(self):
        """fixture 6: 空容器节 [weapon wav] 直接 [/weapon wav]"""
        text = """
[weapon wav]
[/weapon wav]

[job]
\t1
"""
        expected = [
            sec("weapon wav"),
            sec("job", [1]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_repeated_same_section_instances(self):
        """fixture 7: 重复同名单节独立保留（如 6 个 [weapon wav]）"""
        text = """
[weapon wav]
\t`a.ogg`
[/weapon wav]

[weapon wav]
\t`b.ogg`
[/weapon wav]

[weapon wav]
\t`c.ogg`
[/weapon wav]
"""
        expected = [
            sec("weapon wav", ["a.ogg"]),
            sec("weapon wav", ["b.ogg"]),
            sec("weapon wav", ["c.ogg"]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_blank_line_inside_section_no_break(self):
        """fixture 8: 节内空行不截断 —— [a] 后空行再值行，值仍挂 [a]"""
        text = """
[a]
\t1

\t2
"""
        expected = [
            sec("a", [1, 2]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_endtag_global_scope(self):
        """fixture 9: hasEndTag 全局性 —— 文件后部 [/skill] 使前部 [skill] 保持打开"""
        text = """
[skill]
\t1
[/skill]

[skill]
\t2
[/skill]
"""
        expected = [
            sec("skill", [1]),
            sec("skill", [2]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_crlf_normalization(self):
        """fixture 10: CRLF 归一化 —— \\r\\n 输入与 \\n 输入解析结果一致"""
        text_lf = "[job]\n\t`[swordman]`\n\n[level]\n\t50\n"
        text_crlf = text_lf.replace("\n", "\r\n")
        self.assertEqual(self._parse(text_crlf), self._parse(text_lf))

    def test_unicode(self):
        """fixture 11: Unicode —— 中文节名与中文反引号字符串值"""
        text = """
[growtype name]
\t`鬼剑士`
\t`剑魂`
"""
        expected = [
            sec("growtype name", ["鬼剑士", "剑魂"]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_blank_lines_ignored(self):
        """fixture 12: 空行/纯空白行被忽略，不产生值也不产生节点"""
        text = """
[empty]


[value]
\t1

\t2
"""
        expected = [
            sec("empty"),
            sec("value", [1, 2]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_stray_close_tag_ignored(self):
        """fixture 13: 孤立 [/x]（无对应开节）被忽略，不报错"""
        text = """
[/x]

[job]
\t1
"""
        expected = [
            sec("job", [1]),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_inline_trailing_text(self):
        """fixture 14: 节名 + 尾随文本 —— 尾随文本捕获到 inline 字段"""
        text = """
[node] etc motion
"""
        expected = [
            sec("node", inline="etc motion"),
        ]
        self.assertEqual(self._parse(text), expected)

    def test_realistic_chr_snippet(self):
        """fixture 15: 真实 .chr 片段 —— initial value + skill + growtype 平铺结构"""
        text = """
[job]
\t`[swordman]`

[width]
\t40\t10

[initial value]

[HP MAX]
\t180.0

[MP MAX]
\t140.0

[skill]
\t181\t2
\t182\t2
[/skill]

[growtype 1]

[HP MAX]
\t45.0

[module damage rate]
\t0.95\t1.0\t1.0\t0.95
"""
        expected = [
            sec("job", ["[swordman]"]),
            sec("width", ["40\t10"]),
            sec("initial value"),
            sec("HP MAX", ["180.0"]),
            sec("MP MAX", ["140.0"]),
            sec("skill", ["181\t2", "182\t2"]),
            sec("growtype 1"),
            sec("HP MAX", ["45.0"]),
            sec("module damage rate", ["0.95\t1.0\t1.0\t0.95"]),
        ]
        self.assertEqual(self._parse(text), expected)


if __name__ == "__main__":
    unittest.main()
