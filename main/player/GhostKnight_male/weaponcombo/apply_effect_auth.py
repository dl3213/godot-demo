# -*- coding: utf-8 -*-
"""把 gen_effect_auth.py 产出的权威段块写进 skills.json 的 segment_effects_by_weapon。

只替换该键对应的一个值块（大括号配对定位），其余文本原样保留（避免整文件重排 diff）。
顺序：ssword -> katana（保留已落地）-> club -> hsword；beamsword 留白（用户 2026-10-02 决定）。
"""
import json

SK = "main/player/GhostKnight_male/GhostKnight_male_skills.json"
SRC = "main/player/GhostKnight_male/weaponcombo/weaponcombo_effect_auth.json"


def find_value_span(raw, key):
    ki = raw.index('"%s"' % key)
    brace = raw.index("{", ki)
    depth = 0
    in_str = False
    esc = False
    i = brace
    while i < len(raw):
        c = raw[i]
        if in_str:
            if esc:
                esc = False
            elif c == "\\":
                esc = True
            elif c == '"':
                in_str = False
        elif c == '"':
            in_str = True
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return brace, i + 1
        i += 1
    raise RuntimeError("no value block for " + key)


raw = open(SK, encoding="utf-8").read()
d = json.loads(raw)
sew = d["skill/swordman/weaponcombo.skl"]["effect"]["segment_effects_by_weapon"]
auth = json.load(open(SRC, encoding="utf-8"))

new_sew = {"ssword": auth["ssword"], "katana": sew["katana"], "club": auth["club"], "hsword": auth["hsword"]}

start, end = find_value_span(raw, "segment_effects_by_weapon")
body = json.dumps(new_sew, ensure_ascii=False, indent=1)
body = body.replace("\n", "\n   ")
new_raw = raw[:start] + body + raw[end:]

d2 = json.loads(new_raw)
assert d2["skill/swordman/weaponcombo.skl"]["effect"]["segment_effects_by_weapon"] == new_sew
assert new_raw.count("segment_effects_by_weapon") == raw.count("segment_effects_by_weapon") == 1
open(SK, "w", encoding="utf-8", newline="\n").write(new_raw)
print("written %s weapons=%s" % (SK, list(new_sew.keys())))
